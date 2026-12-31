#include "IO/ShaderBlobCleanup.h"

#include <windows.h>

#include <algorithm>
#include <exception>
#include <filesystem>
#include <mutex>
#include <system_error>
#include <thread>
#include <utility>
#include <vector>

#include "IO/ShaderInjectorIO.h"

namespace ShaderBlobCleanup
{
	namespace
	{
		constexpr const char* stagingDirectoryName = ".shader-compile-staging";

		//the applied settings are checked again after this many deletes.
		constexpr size_t deletesPerCheck = 16;

		struct InactiveFile
		{
			std::filesystem::path path;
			std::filesystem::file_time_type writeTime;
			uint64_t size = 0;
		};

		std::mutex gMutex;
		Status gStatus;
		std::vector<InactiveFile> gInactiveFiles;
		std::function<bool()> gIsStillCurrent;

		//Windows file names ignore case.
		std::string LowercaseName(std::string text)
		{
			for (char& character : text)
			{
				if (character >= 'A' && character <= 'Z')
					character = static_cast<char>(character - 'A' + 'a');
			}

			return text;
		}

		std::string DirectoryKey(const std::string& directory)
		{
			std::string key = LowercaseName(directory);
			std::replace(key.begin(), key.end(), '/', '\\');

			while (!key.empty() && key.back() == '\\')
				key.pop_back();

			return key;
		}

		//".blob" files, and what an interrupted compile leaves next to them ("<name>.blob.<n>.candidate", "<name>.blob.compiling").
		bool IsCompiledShaderFile(const std::string& lowercaseFileName)
		{
			constexpr size_t extensionLength = 5;

			return (lowercaseFileName.size() > extensionLength && lowercaseFileName.compare(lowercaseFileName.size() - extensionLength, extensionLength, ".blob") == 0) ||
				lowercaseFileName.find(".blob.") != std::string::npos;
		}

		//activeFileNames is null for the staging folder, where nothing is in use while no shader compiles.
		void ScanDirectory(const std::filesystem::path& directory, const std::unordered_set<std::string>* activeFileNames, Status& totals, std::vector<InactiveFile>& inactiveFiles)
		{
			std::error_code error;

			for (std::filesystem::directory_iterator entry(directory, error), end; !error && entry != end; entry.increment(error))
			{
				std::error_code entryError;

				if (!entry->is_regular_file(entryError) || entryError)
					continue;

				const std::string fileName = LowercaseName(entry->path().filename().u8string());

				if (!IsCompiledShaderFile(fileName))
					continue;

				const uint64_t size = static_cast<uint64_t>(entry->file_size(entryError));
				if (entryError)
					continue;

				const std::filesystem::file_time_type writeTime = entry->last_write_time(entryError);
				if (entryError)
					continue;

				if (activeFileNames && activeFileNames->count(fileName))
				{
					++totals.activeFiles;
					totals.activeBytes += size;
					continue;
				}

				++totals.inactiveFiles;
				totals.inactiveBytes += size;
				inactiveFiles.push_back({entry->path(), writeTime, size});
			}
		}

		void Scan(const ActiveBlobs& activeBlobs, const std::function<bool()>& isStillCurrent)
		{
			Status totals;
			std::vector<InactiveFile> inactiveFiles;

			for (const auto& [key, package] : activeBlobs.GetPackages())
			{
				const std::filesystem::path directory = ShaderInjectorIO::FileSystemPath(package.directory);
				ScanDirectory(directory, &package.fileNames, totals, inactiveFiles);
				ScanDirectory(directory / stagingDirectoryName, nullptr, totals, inactiveFiles);
			}

			totals.state = !isStillCurrent || isStillCurrent() ? State::Ready : State::Outdated;

			std::lock_guard<std::mutex> lock(gMutex);
			gStatus = totals;
			gInactiveFiles = std::move(inactiveFiles);
		}

		void Delete(const std::vector<InactiveFile>& inactiveFiles, const std::function<bool()>& isStillCurrent)
		{
			State finalState = State::Finished;

			for (size_t fileIndex = 0; fileIndex < inactiveFiles.size(); ++fileIndex)
			{
				if (fileIndex % deletesPerCheck == 0 && isStillCurrent && !isStillCurrent())
				{
					finalState = State::Outdated;
					break;
				}

				const InactiveFile& file = inactiveFiles[fileIndex];
				std::error_code error;
				const std::filesystem::file_time_type writeTime = std::filesystem::last_write_time(file.path, error);

				//gone already, or written again since the scan.
				if (error || writeTime != file.writeTime)
					continue;

				const bool removed = std::filesystem::remove(file.path, error) && !error;
				std::lock_guard<std::mutex> lock(gMutex);

				if (removed)
				{
					++gStatus.deletedFiles;
					gStatus.deletedBytes += file.size;
				}
				else if (error)
					++gStatus.failedFiles;
			}

			Status result;
			{
				std::lock_guard<std::mutex> lock(gMutex);
				gStatus.state = finalState;
				result = gStatus;
			}

			ShaderInjectorIO::WriteToLogFile("ShaderBlobCleanup->Delete: removed files=" + std::to_string(result.deletedFiles) +
				" MB=" + std::to_string(result.deletedBytes / (1024 * 1024)) +
				" inactive=" + std::to_string(result.inactiveFiles) +
				" active=" + std::to_string(result.activeFiles) +
				" failed=" + std::to_string(result.failedFiles) +
				(finalState == State::Outdated ? " (stopped, the settings or shaders changed)" : ""));
		}

		//runs work on a background thread; an exception ends in State::Failed.
		bool StartThread(std::function<void()> work)
		{
			const auto fail = [](const std::string& reason)
			{
				ShaderInjectorIO::WriteToLogFileError("ShaderBlobCleanup: " + reason);
				std::lock_guard<std::mutex> lock(gMutex);
				gStatus.state = State::Failed;
			};

			try
			{
				std::thread([work = std::move(work), fail]()
				{
					SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);

					try
					{
						work();
					}
					catch (const std::exception& exception)
					{
						fail(exception.what());
					}
				}).detach();
			}
			catch (const std::system_error& exception)
			{
				fail(exception.what());
				return false;
			}

			return true;
		}

		bool IsRunning(State state)
		{
			return state == State::Scanning || state == State::Deleting;
		}
	} //namespace

	void ActiveBlobs::Add(const std::string& packageDirectory, const std::string& blob)
	{
		const std::string key = DirectoryKey(packageDirectory);
		const size_t separator = blob.find_last_of("/\\");
		const std::string fileName = LowercaseName(separator == std::string::npos ? blob : blob.substr(separator + 1));

		//a package without a known blob name is never listed, so its folder is left alone.
		if (key.empty() || fileName.empty())
			return;

		Package& package = packages[key];
		package.directory = packageDirectory;
		package.fileNames.insert(fileName);
	}

	bool BeginScan(ActiveBlobs activeBlobs, std::function<bool()> isStillCurrent)
	{
		{
			std::lock_guard<std::mutex> lock(gMutex);

			if (IsRunning(gStatus.state))
				return false;

			gStatus = {};
			gStatus.state = State::Scanning;
			gInactiveFiles.clear();
			gIsStillCurrent = isStillCurrent;
		}

		return StartThread([activeBlobs = std::move(activeBlobs), isStillCurrent = std::move(isStillCurrent)]()
		{
			Scan(activeBlobs, isStillCurrent);
		});
	}

	bool BeginDelete()
	{
		std::vector<InactiveFile> inactiveFiles;
		std::function<bool()> isStillCurrent;
		{
			std::lock_guard<std::mutex> lock(gMutex);

			if (gStatus.state != State::Ready)
				return false;

			gStatus.state = State::Deleting;
			inactiveFiles = std::move(gInactiveFiles);
			gInactiveFiles.clear();
			isStillCurrent = std::move(gIsStillCurrent);
			gIsStillCurrent = {};
		}

		return StartThread([inactiveFiles = std::move(inactiveFiles), isStillCurrent = std::move(isStillCurrent)]()
		{
			Delete(inactiveFiles, isStillCurrent);
		});
	}

	Status GetStatus()
	{
		std::lock_guard<std::mutex> lock(gMutex);
		return gStatus;
	}

	void Reset()
	{
		std::lock_guard<std::mutex> lock(gMutex);

		if (IsRunning(gStatus.state))
			return;

		gStatus = {};
		gInactiveFiles.clear();
		gInactiveFiles.shrink_to_fit();
		gIsStillCurrent = {};
	}
} //namespace ShaderBlobCleanup
