#include "ShaderInjectorIO.h"
#include "LegacyShaderIncludeHandler.h"

#include <filesystem>
#include <fstream>
#include <algorithm>
#include <chrono>
#include <cstring>
#include <iterator>
#include <unordered_set>
#include <atomic>
#include <cctype>
#include <limits>
#include <memory>
#include <mutex>
#include <new>
#include <string>
#include <vector>

#if defined(_WIN32)
#include <Windows.h>
#include <d3dcompiler.h>
#include <dxcapi.h>
#endif

#include "ShaderConfiguration/CompileConfiguration.h"
#include "ShaderConfiguration/DatabaseShaderConfigurations.h"
#include "GUI/ShaderInjectorGUI.h"
#include "StringHelper.h"

namespace ShaderInjectorIO
{
	//the shader helpers share one path for choosing a compiler, collecting diagnostics, and saving the resulting bytecode.

	//disassemble a compiled shader blob so the DXIL instructions can be inspected as text.
	bool GenerateShaderTextDXIL(const std::string& shaderBytecodeFilePath)
	{
		if (!FileExists(shaderBytecodeFilePath))
		{
			WriteToLogFileError("ShaderInjectorIO->GenerateShaderTextDXIL: error! shader bytecode file not found! " + shaderBytecodeFilePath);
			return false;
		}

		const std::string shaderCompilerExecutablePath = GetToolPathDXC();

		if (!FileExists(shaderCompilerExecutablePath))
		{
			WriteToLogFileError("ShaderInjectorIO->GenerateShaderTextDXIL: DXC executable was not found: " + shaderCompilerExecutablePath);
			return false;
		}

		std::filesystem::path disassemblyFilePath = PathFromUTF8(shaderBytecodeFilePath);

		disassemblyFilePath.replace_extension(extensionDXIL);

		const std::string dxilTextFilePath = PathToUTF8(disassemblyFilePath);

		//write the disassembly beside the blob so each captured shader keeps its source and readable output together.
		const ProcessResult processResult = RunProcess(shaderCompilerExecutablePath, {"-dumpbin", shaderBytecodeFilePath}, dxilTextFilePath);

		if (!processResult.Succeeded())
		{
			DeleteFileIfExists(dxilTextFilePath);
			WriteToLogFileError("ShaderInjectorIO->GenerateShaderTextDXIL: DXC failed (exit = " + std::to_string(processResult.processExitCode) + "): " + processResult.errorMessage);
			return false;
		}

		return FileExists(dxilTextFilePath);
	}

	//write bytecode under its hash so repeated captures reuse a stable file name.
	bool DumpShaderBytecode(const void* shaderBytecode, size_t bytecodeSize, uint64_t shaderHash, const std::string& shaderNamePrefix, const std::string& dumpDirectory)
	{
		if (!shaderBytecode || bytecodeSize == 0)
		{
			WriteToLogFileError("ShaderInjectorIO->DumpShaderBytecode: error! given shader bytecode is null or size is 0!");
			return false;
		}

		//the stable hash keeps repeat captures from generating duplicate bytecode names.
		const std::string fileName = StringHelper::Format("%016llX.bin", static_cast<unsigned long long>(shaderHash));
		const std::string shaderBytecodeFilePath = JoinPath(dumpDirectory, shaderNamePrefix + "_" + fileName);

		if (!WriteBinaryFile(shaderBytecodeFilePath, shaderBytecode, bytecodeSize))
			return false;

		return GenerateShaderTextDXIL(shaderBytecodeFilePath);
	}

	//save compiler output so failures include source locations and warning text, not only an exit code.
	static std::string ReadCompilerDiagnostics(const std::string& compilerOutputFilePath)
	{
		//trim noisy compiler output before it reaches the runtime log.
		constexpr size_t maximumDiagnosticsLength = 4000;

		std::string compilerDiagnostics;

		if (!ReadTextFile(compilerOutputFilePath, compilerDiagnostics))
			return {};

		const size_t lastContentCharacter = compilerDiagnostics.find_last_not_of(" \t\r\n");

		if (lastContentCharacter == std::string::npos)
			compilerDiagnostics.clear();
		else
			compilerDiagnostics.erase(lastContentCharacter + 1);

		if (compilerDiagnostics.size() > maximumDiagnosticsLength)
			compilerDiagnostics = compilerDiagnostics.substr(0, maximumDiagnosticsLength) + "\n... (truncated)";

		return compilerDiagnostics;
	}

	namespace
	{
		//shader model 5 profiles use DXBC and the legacy compiler; newer profiles use DXC.
		bool UsesLegacyShaderCompiler(const std::string& shaderProfile)
		{
			return shaderProfile.size() >= 6 && shaderProfile[3] == '5' && shaderProfile[4] == '_';
		}

#if defined(_WIN32)
		using D3DCompileFunction = HRESULT(WINAPI*)(
			LPCVOID,
			SIZE_T,
			LPCSTR,
			const D3D_SHADER_MACRO*,
			ID3DInclude*,
			LPCSTR,
			LPCSTR,
			UINT,
			UINT,
			ID3DBlob**,
			ID3DBlob**);

		bool PrepareConfiguredSource(
			const std::string& shaderSourceFilePath,
			const std::shared_ptr<const ShaderConfiguration::CompileConfiguration>& configuration,
			std::string& outSourceText,
			std::string& outError)
		{
			std::string sourceText;

			if (!ReadTextFile(shaderSourceFilePath, sourceText))
			{
				outError = "Could not read shader source: " + shaderSourceFilePath;
				return false;
			}

			outSourceText = std::move(sourceText);

			if (!configuration)
				return true;

			const std::string relativeSourcePath = MakeRelativePath(shaderSourceFilePath, GetModifiedShadersDirectory());
			std::string preparedSourceText;

			if (!configuration->PrepareSource(relativeSourcePath, outSourceText, preparedSourceText, outError))
				return false;

			outSourceText = std::move(preparedSourceText);
			return true;
		}

		std::vector<std::string> CompilerDefinesWithConfiguration(
			const std::vector<std::string>& defines,
			const std::shared_ptr<const ShaderConfiguration::CompileConfiguration>& configuration)
		{
			std::vector<std::string> compilerDefines = defines;

			if (configuration)
			{
				const std::vector<std::string>& configurationDefines = configuration->GetDefines();
				compilerDefines.insert(compilerDefines.end(), configurationDefines.begin(), configurationDefines.end());
			}

			return compilerDefines;
		}

		bool CompileShaderModel5(
			const std::string& shaderSourceFilePath,
			const std::string& shaderProfile,
			const std::string& entryPoint,
			const std::string& compiledBlobFilePath,
			const std::vector<std::string>& defines,
			const std::shared_ptr<const ShaderConfiguration::CompileConfiguration>& configuration,
			std::string& compilerDiagnosticsOutput,
			std::string& compilerErrorOutput)
		{
			compilerDiagnosticsOutput.clear();
			compilerErrorOutput.clear();

			//try installed compiler DLL versions from newest to oldest and use the first one with the required export.
			constexpr const wchar_t* compilerLibraryNames[] =
			{
				L"d3dcompiler_47.dll",
				L"d3dcompiler_46.dll",
				L"d3dcompiler_45.dll",
				L"d3dcompiler_44.dll",
				L"d3dcompiler_43.dll",
			};

			HMODULE compilerModule = nullptr;
			D3DCompileFunction compileShader = nullptr;

			for (const wchar_t* compilerLibraryName : compilerLibraryNames)
			{
				compilerModule = LoadLibraryW(compilerLibraryName);

				if (!compilerModule)
					continue;

				compileShader = reinterpret_cast<D3DCompileFunction>(GetProcAddress(compilerModule, "D3DCompile"));

				if (compileShader)
					break;

				FreeLibrary(compilerModule);
				compilerModule = nullptr;
			}

			if (!compilerModule || !compileShader)
			{
				compilerErrorOutput = "No compatible d3dcompiler DLL exposing D3DCompile was found.";
				return false;
			}

			LegacyShaderIncludeHandler includeHandler(
				PathFromUTF8(DirectoryFromPath(shaderSourceFilePath)),
				PathFromUTF8(GetModifiedShadersIncludesDirectory()),
				configuration);

			std::string sourceText;

			if (!PrepareConfiguredSource(shaderSourceFilePath, configuration, sourceText, compilerErrorOutput))
			{
				FreeLibrary(compilerModule);
				return false;
			}

			const std::vector<std::string> compilerDefines = CompilerDefinesWithConfiguration(defines, configuration);

			//each entry is "NAME=VALUE"; the macro array points into these strings, which outlive the call.
			std::vector<std::string> macroNames;
			std::vector<std::string> macroValues;
			macroNames.reserve(compilerDefines.size());
			macroValues.reserve(compilerDefines.size());

			for (const std::string& define : compilerDefines)
			{
				const size_t separator = define.find('=');

				if (separator == std::string::npos)
				{
					macroNames.push_back(define);
					macroValues.emplace_back();
					continue;
				}

				macroNames.push_back(define.substr(0, separator));
				macroValues.push_back(define.substr(separator + 1));
			}

			//the macro array must end with a null entry.
			std::vector<D3D_SHADER_MACRO> macros;
			macros.reserve(compilerDefines.size() + 1);

			for (size_t defineIndex = 0; defineIndex < compilerDefines.size(); ++defineIndex)
				macros.push_back({ macroNames[defineIndex].c_str(), macroValues[defineIndex].c_str() });

			macros.push_back({ nullptr, nullptr });

			ID3DBlob* shaderBlob = nullptr;
			ID3DBlob* errorBlob = nullptr;
			//the compiler receives transformed bytes in memory while diagnostics retain the original source path.
			const HRESULT compilationResult = compileShader(
				sourceText.data(),
				sourceText.size(),
				shaderSourceFilePath.c_str(),
				macros.data(),
				&includeHandler,
				entryPoint.c_str(),
				shaderProfile.c_str(),
				D3DCOMPILE_ENABLE_STRICTNESS | D3DCOMPILE_OPTIMIZATION_LEVEL3,
				0,
				&shaderBlob,
				&errorBlob);

			if (errorBlob && errorBlob->GetBufferPointer() && errorBlob->GetBufferSize() > 0)
			{
				compilerDiagnosticsOutput.assign(static_cast<const char*>(errorBlob->GetBufferPointer()), errorBlob->GetBufferSize());
				const size_t lastContentCharacter = compilerDiagnosticsOutput.find_last_not_of("\0 \t\r\n", std::string::npos, 5);

				if (lastContentCharacter == std::string::npos)
					compilerDiagnosticsOutput.clear();
				else
					compilerDiagnosticsOutput.erase(lastContentCharacter + 1);

				constexpr size_t maximumDiagnosticsLength = 4000;

				if (compilerDiagnosticsOutput.size() > maximumDiagnosticsLength)
					compilerDiagnosticsOutput = compilerDiagnosticsOutput.substr(0, maximumDiagnosticsLength) + "\n... (truncated)";
			}

			if (errorBlob)
				errorBlob->Release();

			bool compilationSucceeded = SUCCEEDED(compilationResult) && shaderBlob && shaderBlob->GetBufferPointer() && shaderBlob->GetBufferSize() > 0;

			if (compilationSucceeded)
			{
				compilationSucceeded = WriteBinaryFile(compiledBlobFilePath, shaderBlob->GetBufferPointer(), shaderBlob->GetBufferSize());

				if (!compilationSucceeded)
					compilerErrorOutput = "Could not write the compiled shader blob: " + compiledBlobFilePath;
			}
			else
				compilerErrorOutput = "D3DCompile failed: " + StringHelper::FormatHRESULT(compilationResult);

			if (!compilationSucceeded && !includeHandler.GetSourcePreparationError().empty())
				compilerErrorOutput += ": " + includeHandler.GetSourcePreparationError();

			if (shaderBlob)
				shaderBlob->Release();

			FreeLibrary(compilerModule);
			return compilationSucceeded;
		}

		struct DXCRuntime
		{
			IDxcCompiler3* compiler = nullptr;
			IDxcUtils* utilities = nullptr;
			std::string error;

			explicit DXCRuntime(DxcCreateInstanceProc createCompilerInstance)
			{
				if (!createCompilerInstance)
				{
					error = "Could not load DXC library or its DxcCreateInstance export: " + GetToolPathDXCompiler();
					return;
				}

				HRESULT result = createCompilerInstance(CLSID_DxcCompiler, IID_PPV_ARGS(&compiler));

				if (FAILED(result))
				{
					error = "Could not create IDxcCompiler3: " + StringHelper::FormatHRESULT(result);
					return;
				}

				result = createCompilerInstance(CLSID_DxcUtils, IID_PPV_ARGS(&utilities));

				if (FAILED(result))
					error = "Could not create IDxcUtils: " + StringHelper::FormatHRESULT(result);
			}

			~DXCRuntime()
			{
				if (utilities)
					utilities->Release();

				if (compiler)
					compiler->Release();
			}
		};

		struct DXCModule
		{
			HMODULE compilerModule = nullptr;
			DxcCreateInstanceProc createCompilerInstance = nullptr;

			DXCModule()
			{
				EnsureDXILSigningLibraryLoaded();
				compilerModule = LoadLibraryW(PathFromUTF8(GetToolPathDXCompiler()).wstring().c_str());

				if (compilerModule)
					createCompilerInstance = reinterpret_cast<DxcCreateInstanceProc>(GetProcAddress(compilerModule, "DxcCreateInstance"));
			}
		};

		DXCRuntime& GetDXCRuntime()
		{
			//the DLL stays loaded, while each worker thread owns the DXC interfaces it uses.
			static DXCModule compilerModuleState;
			thread_local DXCRuntime compilerRuntime(compilerModuleState.createCompilerInstance);
			return compilerRuntime;
		}

		class ConfiguredDXCIncludeHandler final : public IDxcIncludeHandler
		{
			std::atomic<ULONG> referenceCount{ 1 };
			IDxcUtils* utilities = nullptr;
			std::shared_ptr<const ShaderConfiguration::CompileConfiguration> configuration;
			std::filesystem::path sourceDirectory;
			std::filesystem::path sharedIncludesDirectory;
			std::mutex errorMutex;
			std::string sourcePreparationError;

		  public:
			ConfiguredDXCIncludeHandler(
				IDxcUtils* compilerUtilities,
				std::shared_ptr<const ShaderConfiguration::CompileConfiguration> configurationSnapshot,
				std::filesystem::path sourceDirectoryPath,
				std::filesystem::path sharedIncludesDirectoryPath)
				: utilities(compilerUtilities),
				  configuration(std::move(configurationSnapshot)),
				  sourceDirectory(std::move(sourceDirectoryPath)),
				  sharedIncludesDirectory(std::move(sharedIncludesDirectoryPath))
			{
				utilities->AddRef();
			}

			~ConfiguredDXCIncludeHandler()
			{
				utilities->Release();
			}

			HRESULT STDMETHODCALLTYPE QueryInterface(REFIID interfaceID, void** outputInterface) override
			{
				if (!outputInterface)
					return E_POINTER;

				*outputInterface = nullptr;

				if (IsEqualIID(interfaceID, IID_IUnknown) || IsEqualIID(interfaceID, __uuidof(IDxcIncludeHandler)))
				{
					*outputInterface = static_cast<IDxcIncludeHandler*>(this);
					AddRef();
					return S_OK;
				}

				return E_NOINTERFACE;
			}

			ULONG STDMETHODCALLTYPE AddRef() override
			{
				return ++referenceCount;
			}

			ULONG STDMETHODCALLTYPE Release() override
			{
				const ULONG remainingReferences = --referenceCount;

				if (remainingReferences == 0)
					delete this;

				return remainingReferences;
			}

			HRESULT STDMETHODCALLTYPE LoadSource(LPCWSTR fileName, IDxcBlob** outputIncludeSource) override
			{
				if (!fileName || !outputIncludeSource)
					return E_INVALIDARG;

				*outputIncludeSource = nullptr;

				//read includes ourselves: DXC's default include handler opens files with plain Win32 paths and
				//fails past MAX_PATH. DXC also probes candidate paths here, so a missing file is a normal result.
				std::string includeBytes;

				if (!ReadTextFile(PathToUTF8(std::filesystem::path(fileName)), includeBytes))
					return HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND);

				if (includeBytes.size() > (std::numeric_limits<UINT32>::max)())
					return E_FAIL;

				//match the default handler's encoding detection for the BOMs a shader source can carry.
				UINT32 includeCodePage = DXC_CP_UTF8;
				size_t includeTextOffset = 0;

				if (includeBytes.size() >= 3 && static_cast<unsigned char>(includeBytes[0]) == 0xEF &&
					static_cast<unsigned char>(includeBytes[1]) == 0xBB && static_cast<unsigned char>(includeBytes[2]) == 0xBF)
					includeTextOffset = 3;
				else if (includeBytes.size() >= 2 && static_cast<unsigned char>(includeBytes[0]) == 0xFF && static_cast<unsigned char>(includeBytes[1]) == 0xFE)
				{
					includeCodePage = DXC_CP_UTF16;
					includeTextOffset = 2;
				}

				IDxcBlobEncoding* loadedInclude = nullptr;
				const HRESULT loadResult = utilities->CreateBlob(
					includeBytes.data() + includeTextOffset,
					static_cast<UINT32>(includeBytes.size() - includeTextOffset),
					includeCodePage,
					&loadedInclude);

				if (FAILED(loadResult) || !loadedInclude)
					return FAILED(loadResult) ? loadResult : E_FAIL;

				if (!configuration)
				{
					*outputIncludeSource = loadedInclude;
					return S_OK;
				}

				IDxcBlobUtf8* utf8Include = nullptr;
				HRESULT result = utilities->GetBlobAsUtf8(loadedInclude, &utf8Include);
				loadedInclude->Release();

				if (FAILED(result) || !utf8Include)
					return result;

				std::string includePath = PathToUTF8(std::filesystem::path(fileName));

				if (!IsAbsolutePath(includePath))
				{
					const std::filesystem::path sourceCandidate = sourceDirectory / PathFromUTF8(includePath);
					const std::filesystem::path sharedIncludeCandidate = sharedIncludesDirectory / PathFromUTF8(includePath);

					if (FileExists(PathToUTF8(sourceCandidate)))
						includePath = PathToUTF8(sourceCandidate);
					else if (FileExists(PathToUTF8(sharedIncludeCandidate)))
						includePath = PathToUTF8(sharedIncludeCandidate);
				}

				const std::string relativeIncludePath = MakeRelativePath(includePath, GetModifiedShadersDirectory());
				const std::string includeText(static_cast<const char*>(utf8Include->GetBufferPointer()), utf8Include->GetBufferSize());
				utf8Include->Release();
				std::string preparedIncludeText;
				std::string preparationError;

				if (!configuration->PrepareSource(relativeIncludePath, includeText, preparedIncludeText, preparationError))
				{
					std::lock_guard<std::mutex> lock(errorMutex);
					sourcePreparationError = preparationError;
					return E_FAIL;
				}

				if (preparedIncludeText.size() > (std::numeric_limits<UINT32>::max)())
					return E_FAIL;

				IDxcBlobEncoding* preparedInclude = nullptr;
				result = utilities->CreateBlob(
					preparedIncludeText.data(),
					static_cast<UINT32>(preparedIncludeText.size()),
					DXC_CP_UTF8,
					&preparedInclude);

				if (FAILED(result))
					return result;

				*outputIncludeSource = preparedInclude;
				return S_OK;
			}

			std::string GetSourcePreparationError()
			{
				std::lock_guard<std::mutex> lock(errorMutex);
				return sourcePreparationError;
			}
		};

		bool CompileWithDXC(
			const std::string& shaderSourceFilePath,
			const std::string& shaderProfile,
			const std::string& entryPoint,
			const std::string& compiledBlobFilePath,
			ShaderSignaturePacking signaturePacking,
			const std::vector<std::string>& defines,
			const std::vector<std::string>& extraCompilerArguments,
			const std::shared_ptr<const ShaderConfiguration::CompileConfiguration>& configuration,
			std::string& compilerDiagnosticsOutput,
			std::string& compilerErrorOutput)
		{
			compilerDiagnosticsOutput.clear();
			compilerErrorOutput.clear();
			DXCRuntime& compilerRuntime = GetDXCRuntime();

			if (!compilerRuntime.compiler || !compilerRuntime.utilities)
			{
				compilerErrorOutput = compilerRuntime.error;
				return false;
			}

			std::string sourceText;

			if (!PrepareConfiguredSource(shaderSourceFilePath, configuration, sourceText, compilerErrorOutput))
				return false;

			const std::vector<std::string> compilerDefines = CompilerDefinesWithConfiguration(defines, configuration);
			const std::string shaderSourceDirectory = DirectoryFromPath(shaderSourceFilePath);
			const std::string sharedIncludesDirectory = GetModifiedShadersIncludesDirectory();
			const char* signaturePackingArgument = "-pack-prefix-stable";

			if (signaturePacking == ShaderSignaturePacking::Optimized)
				signaturePackingArgument = "-pack-optimized";

			std::vector<std::string> shaderCompilerArguments =
			{
				"-T", shaderProfile,
				"-E", entryPoint,
				signaturePackingArgument,
				"-I", shaderSourceDirectory,
				"-I", sharedIncludesDirectory,
				shaderSourceFilePath
			};

			for (const std::string& define : compilerDefines)
			{
				shaderCompilerArguments.push_back("-D");
				shaderCompilerArguments.push_back(define);
			}

			shaderCompilerArguments.insert(shaderCompilerArguments.end(), extraCompilerArguments.begin(), extraCompilerArguments.end());
			std::vector<std::wstring> wideArguments;
			std::vector<LPCWSTR> argumentPointers;
			wideArguments.reserve(shaderCompilerArguments.size());
			argumentPointers.reserve(shaderCompilerArguments.size());

			for (const std::string& argument : shaderCompilerArguments)
				wideArguments.push_back(PathFromUTF8(argument).wstring());

			for (const std::wstring& argument : wideArguments)
				argumentPointers.push_back(argument.c_str());

			auto* includeHandler = new (std::nothrow) ConfiguredDXCIncludeHandler(
				compilerRuntime.utilities,
				configuration,
				PathFromUTF8(shaderSourceDirectory),
				PathFromUTF8(sharedIncludesDirectory));

			if (!includeHandler)
			{
				compilerErrorOutput = "Could not allocate DXC include handler.";
				return false;
			}

			DxcBuffer sourceBuffer{};
			sourceBuffer.Ptr = sourceText.data();
			sourceBuffer.Size = sourceText.size();
			sourceBuffer.Encoding = DXC_CP_UTF8;
			IDxcResult* compileResult = nullptr;
			HRESULT result = compilerRuntime.compiler->Compile(
				&sourceBuffer,
				argumentPointers.data(),
				static_cast<UINT32>(argumentPointers.size()),
				includeHandler,
				IID_PPV_ARGS(&compileResult));

			if (FAILED(result) || !compileResult)
			{
				compilerErrorOutput = "IDxcCompiler3::Compile failed: " + StringHelper::FormatHRESULT(result);
				const std::string includePreparationError = includeHandler->GetSourcePreparationError();

				if (!includePreparationError.empty())
					compilerErrorOutput += ": " + includePreparationError;

				includeHandler->Release();
				return false;
			}

			const std::string includePreparationError = includeHandler->GetSourcePreparationError();
			includeHandler->Release();

			IDxcBlobUtf8* diagnostics = nullptr;
			compileResult->GetOutput(DXC_OUT_ERRORS, IID_PPV_ARGS(&diagnostics), nullptr);

			if (diagnostics && diagnostics->GetBufferPointer() && diagnostics->GetBufferSize() > 0)
				compilerDiagnosticsOutput.assign(diagnostics->GetStringPointer(), diagnostics->GetStringLength());

			if (diagnostics)
				diagnostics->Release();

			while (!compilerDiagnosticsOutput.empty() &&
				   (compilerDiagnosticsOutput.back() == '\0' || std::isspace(static_cast<unsigned char>(compilerDiagnosticsOutput.back()))))
				compilerDiagnosticsOutput.pop_back();

			constexpr size_t maximumDiagnosticsLength = 4000;

			if (compilerDiagnosticsOutput.size() > maximumDiagnosticsLength)
				compilerDiagnosticsOutput = compilerDiagnosticsOutput.substr(0, maximumDiagnosticsLength) + "\n... (truncated)";

			HRESULT compilationStatus = E_FAIL;
			compileResult->GetStatus(&compilationStatus);

			if (FAILED(compilationStatus))
			{
				compilerErrorOutput = "DXC compilation failed: " + StringHelper::FormatHRESULT(compilationStatus);

				if (!includePreparationError.empty())
					compilerErrorOutput += ": " + includePreparationError;

				compileResult->Release();
				return false;
			}

			IDxcBlob* shaderBlob = nullptr;
			result = compileResult->GetOutput(DXC_OUT_OBJECT, IID_PPV_ARGS(&shaderBlob), nullptr);
			compileResult->Release();

			if (FAILED(result) || !shaderBlob || !shaderBlob->GetBufferPointer() || shaderBlob->GetBufferSize() == 0)
			{
				compilerErrorOutput = "DXC succeeded without producing shader object output.";
				if (shaderBlob)
					shaderBlob->Release();
				return false;
			}

			//never cache unsigned DXIL: D3D12 rejects it at PSO creation, so it would only fail silently later.
			if (IsUnsignedDXILContainer(shaderBlob->GetBufferPointer(), shaderBlob->GetBufferSize()))
			{
				shaderBlob->Release();
				compilerErrorOutput = "DXC produced unsigned DXIL because dxil.dll was not loaded; D3D12 would reject it. Expected: " +
					JoinPath(GetToolsDirectory(), "dxil.dll");
				return false;
			}

			const bool wroteBlob = WriteBinaryFile(compiledBlobFilePath, shaderBlob->GetBufferPointer(), shaderBlob->GetBufferSize());
			shaderBlob->Release();

			if (!wroteBlob)
				compilerErrorOutput = "Could not write the compiled shader blob: " + compiledBlobFilePath;

			return wroteBlob;
		}
#endif
	} //namespace

	//compile SM5 sources with the legacy compiler and newer shader models with DXC.
	bool CompileSourceToDXILBlob(
		const std::string& shaderSourceFilePath,
		const std::string& shaderProfile,
		const std::string& entryPoint,
		std::string& compiledBlobFilePath,
		ShaderSignaturePacking signaturePacking,
		const std::vector<std::string>& defines,
		const std::vector<std::string>& extraCompilerArguments,
		std::shared_ptr<const ShaderConfiguration::CompileConfiguration> configuration)
	{
		if (!configuration)
			configuration = DatabaseShaderConfigurations::GetAppliedConfiguration();

		if (!FileExists(shaderSourceFilePath))
		{
			ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: shader source file not found: " + shaderSourceFilePath);
			return false;
		}

		if (compiledBlobFilePath.empty())
		{
			std::filesystem::path compiledBlobFileSystemPath = PathFromUTF8(shaderSourceFilePath);
			compiledBlobFileSystemPath.replace_extension(extensionBLOB);
			compiledBlobFilePath = PathToUTF8(compiledBlobFileSystemPath);
		}

		//compile to temporary files so an error never replaces the last working blob.
		const std::string temporaryBlobFilePath = compiledBlobFilePath + ".compiling";
		const std::string compilerOutputFilePath = temporaryBlobFilePath + ".log";
		DeleteFileIfExists(temporaryBlobFilePath);
		DeleteFileIfExists(compilerOutputFilePath);

		std::string compilerDiagnostics;

		if (UsesLegacyShaderCompiler(shaderProfile))
		{
			#if defined(_WIN32)
				std::string compilerError;

				if (!CompileShaderModel5(
					shaderSourceFilePath,
					shaderProfile,
					entryPoint,
					temporaryBlobFilePath,
					defines,
					configuration,
					compilerDiagnostics,
					compilerError))
				{
					DeleteFileIfExists(temporaryBlobFilePath);
					ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: legacy compiler failed: " + compilerError);

					if (!compilerDiagnostics.empty())
						ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: " + shaderSourceFilePath + " reported:\n" + compilerDiagnostics);

					return false;
				}
			#else
				ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: Shader Model 5 compilation is unavailable on this platform.");
				return false;
			#endif
		}
		else
		{
#if defined(_WIN32)
			std::string compilerError;

			if (!CompileWithDXC(
					shaderSourceFilePath,
					shaderProfile,
					entryPoint,
					temporaryBlobFilePath,
					signaturePacking,
					defines,
					extraCompilerArguments,
					configuration,
					compilerDiagnostics,
					compilerError))
			{
				DeleteFileIfExists(temporaryBlobFilePath);
				ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: DXC failed: " + compilerError);

				if (!compilerDiagnostics.empty())
					ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: " + shaderSourceFilePath + " reported:\n" + compilerDiagnostics);

				return false;
			}
#else
			if (configuration && !configuration->GetDefines().empty())
			{
				ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: source configuration properties require the Windows in-memory DXC backend.");
				return false;
			}

			const std::string shaderCompilerExecutablePath = GetToolPathDXC();

			if (!FileExists(shaderCompilerExecutablePath))
			{
				ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: DXC executable was not found: " + shaderCompilerExecutablePath);
				return false;
			}

			const std::string shaderSourceDirectory = DirectoryFromPath(shaderSourceFilePath);
			const std::string modifiedShaderIncludesDirectory = GetModifiedShadersIncludesDirectory();
			const char* signaturePackingArgument = "-pack-prefix-stable";

			if (signaturePacking == ShaderSignaturePacking::Optimized)
				signaturePackingArgument = "-pack-optimized";

			std::vector<std::string> shaderCompilerArguments =
			{
				"-T", shaderProfile,
				"-E", entryPoint,
				signaturePackingArgument,
				"-I", shaderSourceDirectory,
				"-I", modifiedShaderIncludesDirectory,
				shaderSourceFilePath,
				"-Fo", temporaryBlobFilePath
			};

			for (const std::string& define : defines)
			{
				shaderCompilerArguments.push_back("-D");
				shaderCompilerArguments.push_back(define);
			}

			//package-specific DXC switches, e.g. -enable-16bit-types for sources that use native 16-bit types.
			shaderCompilerArguments.insert(shaderCompilerArguments.end(), extraCompilerArguments.begin(), extraCompilerArguments.end());

			const ProcessResult processResult = RunProcess(shaderCompilerExecutablePath, shaderCompilerArguments, compilerOutputFilePath);
			compilerDiagnostics = ReadCompilerDiagnostics(compilerOutputFilePath);
			DeleteFileIfExists(compilerOutputFilePath);

			if (!processResult.Succeeded())
			{
				DeleteFileIfExists(temporaryBlobFilePath);
				ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: DXC failed (exit = " + std::to_string(processResult.processExitCode) + "): " + processResult.errorMessage);

				if (!compilerDiagnostics.empty())
					ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: " + shaderSourceFilePath + " reported:\n" + compilerDiagnostics);

				return false;
			}
#endif
		}

		//keep warnings because they can explain differences between the source and game output.
		if (!compilerDiagnostics.empty())
			ShaderInjectorGUI::WriteToRuntimeLogWarning("ShaderInjectorIO->CompileSourceToDXILBlob: " + shaderSourceFilePath + " reported:\n" + compilerDiagnostics);

		if (!FileExists(temporaryBlobFilePath))
		{
			ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: shader compiler reported success but did not create " + temporaryBlobFilePath);
			return false;
		}

		std::error_code replaceError;
		std::filesystem::copy_file(
			FileSystemPath(temporaryBlobFilePath),
			FileSystemPath(compiledBlobFilePath),
			std::filesystem::copy_options::overwrite_existing,
			replaceError);

		DeleteFileIfExists(temporaryBlobFilePath);

		if (replaceError)
		{
			ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: could not replace compiled blob " + compiledBlobFilePath + ": " + replaceError.message());
			return false;
		}

		if (!FileExists(compiledBlobFilePath))
		{
			ShaderInjectorGUI::WriteToRuntimeLogError("ShaderInjectorIO->CompileSourceToDXILBlob: compiled blob is missing after replacement: " + compiledBlobFilePath);
			return false;
		}

		return true;
	}

	//Compiled shader blobs are a cache that only ever grew: every render-pass compile writes a new durably named
	//blob (<time>_<serial>_<stage>.blob) and every configuration/source change writes new variant blobs
	//(<base>[.<defines>].cfg-<fingerprint>.blob). Nothing deleted the old ones (45k files / 1.4 GB after a few
	//weeks). Pruning only removes what the next load cannot use or has not used for a long time:
	//  - a render-pass durable blob (and its variants) whose token the pass JSON no longer names, once a day old;
	//  - any .cfg- variant blob not loaded for compiledBlobCacheMaximumAgeDays (loads refresh its write time);
	//  - compile staging leftovers older than a day.
	namespace
	{
		constexpr auto prunedDurableBlobMinimumAge = std::chrono::hours(24);
		constexpr auto compiledBlobCacheMaximumAge = std::chrono::hours(24 * 30);
		//a loaded cache blob older than this gets its write time refreshed, so it never ages out while in use.
		constexpr auto compiledBlobTouchAge = std::chrono::hours(24 * 7);

		bool IsVariantCacheBlobName(const std::string& fileName)
		{
			return fileName.find(".cfg-") != std::string::npos && fileName.size() > 5 && fileName.compare(fileName.size() - 5, 5, ".blob") == 0;
		}

		//"<digits>_<digits>_<stage>" at the start of a render-pass blob name; returns the "<digits>_<digits>" token.
		std::string DurableRenderPassBlobToken(const std::string& fileName)
		{
			static const char* const stageSuffixes[] = {"_fragment", "_vertex", "_upsample"};

			size_t position = 0;

			for (int part = 0; part < 2; ++part)
			{
				const size_t digitsStart = position;

				while (position < fileName.size() && std::isdigit(static_cast<unsigned char>(fileName[position])))
					++position;

				if (position == digitsStart)
					return {};

				if (part == 0)
				{
					if (position >= fileName.size() || fileName[position] != '_')
						return {};

					++position;
				}
			}

			const std::string token = fileName.substr(0, position);

			for (const char* stageSuffix : stageSuffixes)
			{
				const size_t suffixLength = std::strlen(stageSuffix);

				if (fileName.compare(position, suffixLength, stageSuffix) == 0 &&
					(fileName.size() == position + suffixLength + 5 || fileName[position + suffixLength] == '.'))
					return token;
			}

			return {};
		}

		//tokens of the durable blobs a pass JSON names (its *CompiledBlobFile fields).
		bool CollectReferencedDurableTokens(const std::filesystem::path& passDirectory, std::unordered_set<std::string>& outTokens)
		{
			std::error_code error;
			bool readAnyJson = false;

			for (const auto& entry : std::filesystem::directory_iterator(passDirectory, error))
			{
				if (!entry.is_regular_file(error) || entry.path().extension() != ".json")
					continue;

				std::ifstream file(entry.path(), std::ios::binary);
				if (!file.is_open())
					return false;

				const std::string text((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
				readAnyJson = true;

				//every quoted string that is itself a durable blob name.
				for (size_t quote = text.find('"'); quote != std::string::npos;)
				{
					const size_t end = text.find('"', quote + 1);
					if (end == std::string::npos)
						break;

					const std::string value = text.substr(quote + 1, end - quote - 1);
					const size_t separator = value.find_last_of("/\\");
					const std::string token = DurableRenderPassBlobToken(separator == std::string::npos ? value : value.substr(separator + 1));

					if (!token.empty())
						outTokens.insert(token);

					quote = text.find('"', end + 1);
				}
			}

			return readAnyJson && !error;
		}

		struct PruneTotals
		{
			size_t files = 0;
			uintmax_t bytes = 0;
		};

		void PruneFile(const std::filesystem::directory_entry& entry, PruneTotals& totals)
		{
			std::error_code error;
			const uintmax_t size = entry.file_size(error);

			if (std::filesystem::remove(entry.path(), error) && !error)
			{
				++totals.files;
				totals.bytes += size;
			}
		}

		bool OlderThan(const std::filesystem::directory_entry& entry, std::filesystem::file_time_type now, std::filesystem::file_time_type::duration age)
		{
			std::error_code error;
			const auto writeTime = entry.last_write_time(error);
			return !error && now - writeTime > age;
		}

		void PruneRenderPassBlobs(const std::filesystem::path& renderPassesDirectory, std::filesystem::file_time_type now, PruneTotals& totals)
		{
			std::error_code error;

			for (const auto& passEntry : std::filesystem::directory_iterator(renderPassesDirectory, error))
			{
				if (!passEntry.is_directory(error))
					continue;

				std::unordered_set<std::string> referencedTokens;
				//without a readable JSON we cannot tell which durable blobs are current: keep them all.
				const bool tokensKnown = CollectReferencedDurableTokens(passEntry.path(), referencedTokens) && !referencedTokens.empty();
				std::error_code passError;

				for (const auto& fileEntry : std::filesystem::directory_iterator(passEntry.path(), passError))
				{
					if (fileEntry.is_directory(passError))
					{
						if (fileEntry.path().filename() != ".shader-compile-staging")
							continue;

						std::error_code stagingError;
						for (const auto& stagedEntry : std::filesystem::directory_iterator(fileEntry.path(), stagingError))
						{
							if (stagedEntry.is_regular_file(stagingError) && OlderThan(stagedEntry, now, prunedDurableBlobMinimumAge))
								PruneFile(stagedEntry, totals);
						}

						continue;
					}

					if (!fileEntry.is_regular_file(passError) || fileEntry.path().extension() != ".blob")
						continue;

					const std::string fileName = fileEntry.path().filename().string();
					const std::string token = DurableRenderPassBlobToken(fileName);

					if (!token.empty())
					{
						if (tokensKnown && !referencedTokens.count(token) && OlderThan(fileEntry, now, prunedDurableBlobMinimumAge))
							PruneFile(fileEntry, totals);

						continue;
					}

					if (IsVariantCacheBlobName(fileName) && OlderThan(fileEntry, now, compiledBlobCacheMaximumAge))
						PruneFile(fileEntry, totals);
				}
			}
		}

		void PruneVariantCacheBlobs(const std::filesystem::path& directory, std::filesystem::file_time_type now, PruneTotals& totals)
		{
			std::error_code error;

			for (auto entry = std::filesystem::recursive_directory_iterator(directory, std::filesystem::directory_options::skip_permission_denied, error);
				 !error && entry != std::filesystem::recursive_directory_iterator();
				 entry.increment(error))
			{
				std::error_code entryError;

				if (entry->is_regular_file(entryError) && IsVariantCacheBlobName(entry->path().filename().string()) &&
					OlderThan(*entry, now, compiledBlobCacheMaximumAge))
					PruneFile(*entry, totals);
			}
		}

		DWORD WINAPI PruneStaleCompiledBlobsThread(LPVOID)
		{
			SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_LOWEST);

			try
			{
				const auto now = std::filesystem::file_time_type::clock::now();
				PruneTotals totals{};
				PruneRenderPassBlobs(FileSystemPath(GetRenderPassesDirectory()), now, totals);
				PruneVariantCacheBlobs(FileSystemPath(GetModifiedShadersDirectory()), now, totals);

				WriteToLogFile("ShaderInjectorIO->PruneStaleCompiledBlobs: removed files=" + std::to_string(totals.files) +
							   " MB=" + std::to_string(totals.bytes / (1024 * 1024)));
			}
			catch (const std::exception& exception)
			{
				WriteToLogFileWarning(std::string("ShaderInjectorIO->PruneStaleCompiledBlobs: ") + exception.what());
			}

			return 0;
		}

		void RefreshVariantCacheBlobWriteTime(const std::string& shaderBlobFilePath)
		{
			const size_t separator = shaderBlobFilePath.find_last_of("/\\");
			const std::string fileName = separator == std::string::npos ? shaderBlobFilePath : shaderBlobFilePath.substr(separator + 1);

			if (!IsVariantCacheBlobName(fileName))
				return;

			std::error_code error;
			const std::filesystem::path path = FileSystemPath(shaderBlobFilePath);
			const auto now = std::filesystem::file_time_type::clock::now();
			const auto writeTime = std::filesystem::last_write_time(path, error);

			if (!error && now - writeTime > compiledBlobTouchAge)
				std::filesystem::last_write_time(path, now, error);
		}
	} //namespace

	void PruneStaleCompiledBlobsAsync()
	{
		HANDLE thread = CreateThread(nullptr, 0, PruneStaleCompiledBlobsThread, nullptr, 0, nullptr);

		if (thread)
			CloseHandle(thread);
	}

	//load a compiled blob into memory for pipeline creation.
	bool LoadDXILBlobFromDisk(const std::string& shaderBlobFilePath, std::vector<uint8_t>& shaderBlobBytes)
	{
		if (!FileExists(shaderBlobFilePath))
		{
			WriteToLogFileError("ShaderInjectorIO->LoadDXILBlobFromDisk: error! shader blob file not found! " + shaderBlobFilePath);
			return false;
		}

		//clear previous bytes so a failed load cannot leave stale shader data behind.
		shaderBlobBytes.clear();

		std::ifstream shaderBlobFile(FileSystemPath(shaderBlobFilePath), std::ios::binary | std::ios::ate);

		if (!shaderBlobFile.is_open())
			return false;

		const std::streamsize shaderBlobFileSize = shaderBlobFile.tellg();

		if (shaderBlobFileSize <= 0)
			return false;

		shaderBlobBytes.resize(static_cast<size_t>(shaderBlobFileSize));
		shaderBlobFile.seekg(0, std::ios::beg);

		if (!shaderBlobFile.read(reinterpret_cast<char*>(shaderBlobBytes.data()), shaderBlobFileSize))
		{
			shaderBlobBytes.clear();
			return false;
		}

		//a cached blob compiled without dxil.dll can never create a PSO; report it missing so callers recompile.
		if (IsUnsignedDXILContainer(shaderBlobBytes.data(), shaderBlobBytes.size()))
		{
			WriteToLogFileWarning("ShaderInjectorIO->LoadDXILBlobFromDisk: discarding unsigned DXIL blob (compiled without dxil.dll): " + shaderBlobFilePath);
			shaderBlobBytes.clear();
			return false;
		}

		//a cache blob that is still loaded must not age out of PruneStaleCompiledBlobsAsync.
		RefreshVariantCacheBlobWriteTime(shaderBlobFilePath);

		return true;
	}

	bool IsUnsignedDXILContainer(const void* containerBytes, size_t containerSize)
	{
		//DXBC container: 'DXBC', 16-byte digest, u16 major, u16 minor, u32 size, u32 partCount, u32 partOffsets[].
		constexpr size_t headerSize = 32;

		if (!containerBytes || containerSize < headerSize)
			return false;

		const uint8_t* bytes = static_cast<const uint8_t*>(containerBytes);
		const auto readU32 = [bytes](size_t offset)
		{
			return static_cast<uint32_t>(bytes[offset]) | (static_cast<uint32_t>(bytes[offset + 1]) << 8) |
				(static_cast<uint32_t>(bytes[offset + 2]) << 16) | (static_cast<uint32_t>(bytes[offset + 3]) << 24);
		};

		if (bytes[0] != 'D' || bytes[1] != 'X' || bytes[2] != 'B' || bytes[3] != 'C')
			return false;

		if (std::any_of(bytes + 4, bytes + 20, [](uint8_t value) { return value != 0; }))
			return false;

		const uint32_t partCount = readU32(28);

		if (partCount > (containerSize - headerSize) / sizeof(uint32_t))
			return false;

		for (uint32_t partIndex = 0; partIndex < partCount; ++partIndex)
		{
			const uint32_t partOffset = readU32(headerSize + partIndex * sizeof(uint32_t));

			if (partOffset > containerSize - 4)
				continue;

			if (bytes[partOffset] == 'D' && bytes[partOffset + 1] == 'X' && bytes[partOffset + 2] == 'I' && bytes[partOffset + 3] == 'L')
				return true;
		}

		return false;
	}

	bool EnsureDXILSigningLibraryLoaded()
	{
		#if defined(_WIN32)
			static std::once_flag loadOnce;
			static bool loaded = false;

			std::call_once(loadOnce, []
			{
				//a dxil.dll already in the process (game, SDK on PATH) is the one dxcompiler.dll will bind to.
				if (GetModuleHandleW(L"dxil.dll"))
				{
					loaded = true;
					return;
				}

				const std::string dxilPath = JoinPath(GetToolsDirectory(), "dxil.dll");
				loaded = LoadLibraryExW(PathFromUTF8(dxilPath).wstring().c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH) != nullptr;

				if (!loaded)
					WriteToLogFileError("ShaderInjectorIO->EnsureDXILSigningLibraryLoaded: could not load " + dxilPath +
						" (error " + std::to_string(GetLastError()) + "); compiled shaders will be unsigned and rejected by D3D12.");
				else if (GetModuleHandleW(L"dxcompiler.dll"))
					WriteToLogFileWarning("ShaderInjectorIO->EnsureDXILSigningLibraryLoaded: dxcompiler.dll was loaded before dxil.dll; shader signing may be unavailable.");
			});

			return loaded;
		#else
			return true;
		#endif
	}
} //namespace ShaderInjectorIO
