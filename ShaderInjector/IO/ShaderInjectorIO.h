#pragma once
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <memory>
#include <string>
#include <vector>

#include "Enum/ShaderSignaturePacking.h"
#include "Enum/RegistryHive.h"
#include "IO/FileSystemPath.h"
#include "IO/ProcessResult.h"

namespace ShaderConfiguration
{
	class CompileConfiguration;
}

#include <d3d12.h>

namespace ShaderInjectorIO
{
	//process helpers keep subprocess launch and platform-specific paths in one place.
	ProcessResult RunProcess(const std::string& executablePath, const std::vector<std::string>& arguments, const std::string& standardOutputPath = "");
	std::string GetEnvironmentVariable(const std::string& variableName);
	std::string GetCurrentExecutablePath();
	std::string GetLoadedModulePath(const std::string& loadedModuleName);

	//CPU and memory figures that size background worker pools.
	struct SystemCapabilities
	{
		//logical processors this process may run on (its affinity).
		unsigned int logicalProcessors = 0;
		//physical cores inside the process affinity.
		unsigned int physicalCores = 0;
		//cores in the highest efficiency class (P-cores on hybrid CPUs); equals physicalCores otherwise.
		unsigned int performanceCores = 0;
		uint64_t totalPhysicalMemoryBytes = 0;
		uint64_t availablePhysicalMemoryBytes = 0;
	};

	//queries fresh values on every call (memory availability changes); not for hot paths.
	SystemCapabilities QuerySystemCapabilities();

	//capture executable, system, and D3D12 details in the log.
	void LogProcessAndSystemInfo();
	void LogD3D12DeviceInfo(ID3D12Device* d3d12Device);

	//shared file suffixes keep generated files consistent throughout IO.
	static const std::string extensionBIN = ".bin";
	static const std::string extensionHLSL = ".hlsl";
	static const std::string extensionBLOB = ".blob";
	static const std::string extensionDXIL = ".dxil";
	static const std::string extensionJSON = ".json";
	static const std::string extensionLOG = ".log";
	static const std::string extensionEXE = ".exe";
	static const char* imguiSettingsName = "ShaderInjectorGUI.ini";
	static const char* injectorSettingsName = "ShaderInjector.ini";

	//convert path strings at the filesystem boundary so callers can use UTF-8 consistently.
	std::filesystem::path PathFromUTF8(const std::string& pathString);
	std::string PathToUTF8(const std::filesystem::path& fileSystemPath);
	//the form to hand to the OS: extended-length on Windows so paths past MAX_PATH still open (see FileSystemPath.h).
	std::filesystem::path FileSystemPath(const std::string& pathString);
	bool PathExists(const std::string& pathString);
	bool FileExists(const std::string& filePath);
	void DeleteFileIfExists(const std::string& filePath);
	bool CopyFileIfMissing(const std::string& sourcePath, const std::string& destinationPath);
	bool WriteBinaryFile(const std::string& filePath, const void* fileData, size_t dataByteCount);
	//commit a worker-written file with a same-volume rename; never copy its contents on the frame thread.
	bool CommitStagedFile(const std::string& stagedPath, const std::string& destinationPath);
	bool ReadTextFile(const std::string& filePath, std::string& fileText);
	bool WriteTextFile(const std::string& filePath, const std::string& fileText);
	bool WriteTextFileIfMissing(const std::string& filePath, const std::string& fileText);
	bool DirectoryExists(const std::string& directoryPath);
	void DirectoryCreate(const std::string& directoryPath);
	bool DeleteDirectoryRecursively(const std::string& directoryPath);
	bool MovePath(const std::string& sourcePath, const std::string& destinationPath, bool overwriteExisting = false);
	bool OpenFile(const std::string& filePath);
	bool OpenDirectory(const std::string& directoryPath);
	std::string JoinPath(const std::string& directory, const std::string& childPath);
	std::string DirectoryFromPath(const std::string& filePath);
	std::string FileNameFromPath(const std::string& filePath);
	std::string MakeRelativePath(const std::string& filePath, const std::string& baseDirectory);
	bool IsAbsolutePath(const std::string& pathString);
	bool PathsEqual(const std::string& left, const std::string& right);
	std::string SanitizeFileStem(const std::string& name);
	std::string ReadRegistryString(RegistryHive hive, const std::string& registrySubKey, const std::string& registryValueName = "");
	void CollectFilesByExtension(const std::string& directory, const std::string& extension, std::vector<std::string>& collectedFilePaths, bool includeSubdirectories = false, bool includeFullPath = true);

	//build application paths from the game directory and shared file suffixes.
	std::string GetGameDirectory();
	std::string GetShaderInjectorDirectory();
	std::string GetInternalDirectory();
	std::string GetDumpsDirectory();
	std::string GetUncapturedPSODirectory();
	std::string GetLogsDirectory();
	std::string GetLogFilePath();
	std::string GetPreviousLogFilePath();
	std::string GetToolsDirectory();
	std::string GetToolPathDXC();
	std::string GetToolPathDXCompiler();
	std::string GetShaderTargetsDirectory();
	std::string GetRenderPassesDirectory();
	std::string GetShaderResourcesDirectory();
	std::string GetShaderPatchesDirectory();
	std::string GetModifiedShadersDirectory();
	std::string GetModifiedShadersIncludesDirectory();
	std::string GetShaderConfigurationDirectory();
	std::string GetShaderConfigurationPresetsDirectory();
	std::string GetShaderConfigurationsPath();
	std::string GetLegacyShaderConfigurationsPath();
	std::string GetInjectorSettingsPath();

	//log writers serialize entries and apply the configured verbosity rules.
	struct LogStatistics
	{
		uint64_t linesWritten = 0;
		uint64_t errors = 0;
		uint64_t warnings = 0;
		size_t bufferedLines = 0;
	};

	void RotateLogFiles();
	//close the persistent log handle (shutdown); the next entry reopens it.
	void FlushLogFile();
	//most recent log lines (oldest first), optionally only those containing filter.
	std::vector<std::string> GetRecentLogLines(size_t maximumLines, const std::string& filter = {});
	LogStatistics GetLogStatistics();
	void WriteToLogFile(const std::string& logText);
	//one locked write and one flush for a report of many lines; filtered like WriteToLogFile.
	void WriteLinesToLogFile(const std::vector<std::string>& lines);
	void WriteToLogFileStatus(const std::string& logText);
	void WriteToLogFileError(const std::string& logText);
	void WriteToLogFileSuccess(const std::string& logText);
	void WriteToLogFileWarning(const std::string& logText);

	//compile shader sources and move bytecode between disk and memory.
	bool GenerateShaderTextDXIL(const std::string& shaderBytecodeFilePath);
	bool DumpShaderBytecode(const void* shaderBytecode, size_t bytecodeSize, uint64_t shaderHash, const std::string& shaderNamePrefix, const std::string& dumpDirectory);
	bool CompileSourceToDXILBlob(
		const std::string& shaderSourceFilePath,
		const std::string& shaderProfile,
		const std::string& entryPoint,
		std::string& compiledBlobFilePath,
		ShaderSignaturePacking signaturePacking = ShaderSignaturePacking::PrefixStable,
		const std::vector<std::string>& defines = {},
		const std::vector<std::string>& extraCompilerArguments = {},
		std::shared_ptr<const ShaderConfiguration::CompileConfiguration> configuration = {});
	bool LoadDXILBlobFromDisk(const std::string& shaderBlobFilePath, std::vector<uint8_t>& shaderBlobBytes);
	//background (lowest priority) removal of compiled blobs the next load cannot use or has not used for 30 days.
	void PruneStaleCompiledBlobsAsync();

	//dxcompiler.dll binds dxil.dll by bare name once, when it is first loaded, and D3D12 rejects the unsigned
	//DXIL it produces without it (E_INVALIDARG at PSO creation). Call before loading dxcompiler.dll anywhere.
	bool EnsureDXILSigningLibraryLoaded();
	//true for a DXBC container holding a DXIL part whose digest was never written (compiled without dxil.dll).
	bool IsUnsignedDXILContainer(const void* containerBytes, size_t containerSize);

	//recreate built-in shader source files from the embedded templates.
	static const std::string internalMarkerPixelShaderName = "InternalMarkerPixelShader";
	static const std::string internalNullPixelShaderName = "InternalNullPixelShader";
	static const std::string internalMarkerComputeShaderName = "InternalMarkerComputeShader";
	std::string GetInternalMarkerPixelShaderSourceCodeFilePath();
	std::string GetInternalMarkerPixelShaderBlobFilePath();
	std::string GetInternalNullPixelShaderSourceCodeFilePath();
	std::string GetInternalNullPixelShaderBlobFilePath();
	std::string GetInternalMarkerComputeShaderSourceCodeFilePath();
	std::string GetInternalMarkerComputeShaderBlobFilePath();
	bool WriteInternalShaderSourceCodeToDisk(const std::string& shaderSourceFilePath, const std::string& shaderSourceText);
	bool WriteInternalMarkerPixelShaderSourceCodeToDisk();
	bool WriteInternalNullPixelShaderSourceCodeToDisk();
	bool WriteInternalMarkerComputeShaderSourceCodeToDisk();

	//load and save injector settings in the on-disk INI format.
	bool ReadInjectorSettings();
	void CreateInjectorSettings();
	bool WriteInjectorSettings();
	bool WriteInjectorEnabled(bool enabled);
	bool WriteInjectorMenuKey(int key);
	bool WriteInjectorMenuPad(int buttons);
	bool WriteInjectorToggleKey(int key);
	bool WriteInjectorMenuMode(bool advancedMode);
	bool WriteInjectorMenuScale(float menuScale);
	bool WriteInjectorInstantTooltips(bool enabled);
	bool WriteInjectorFastShaderCompilation(bool enabled);
	bool WriteInjectorSelectedPreset(const std::string& selectedPreset);

	//prepare the directories and settings the rest of the injector relies on.
	bool Initialize();
} //namespace ShaderInjectorIO
