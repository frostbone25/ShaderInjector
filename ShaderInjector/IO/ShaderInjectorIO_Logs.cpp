#include "ShaderInjectorIO.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <ctime>
#include <deque>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <string>
#include <vector>

#include "../Globals.h"

namespace ShaderInjectorIO
{
	//serialize log writes and rotation so hook threads never interleave or lose entries.

	//one lock keeps complete lines together and prevents rotation from racing with a write.
	std::mutex gLogMutex;

	//verbose mode admits regular entries; status entries bypass it, while DisableLogs silences all entries.
	static bool ShouldWriteLogEntry(bool bypassVerboseFilter)
	{
		if (Globals::gDisableLogs)
			return false;

		return bypassVerboseFilter || Globals::gVerboseLog;
	}

	//format local time for each line using the thread-safe function available on this platform.
	static std::string CurrentTimestamp()
	{
		const std::time_t currentTime = std::chrono::system_clock::to_time_t(std::chrono::system_clock::now());
		std::tm localTime{};

		#if defined(_WIN32)
			localtime_s(&localTime, &currentTime);
		#else
			localtime_r(&currentTime, &localTime);
		#endif

		char timestamp[16]{};
		if (std::strftime(timestamp, sizeof(timestamp), "%H:%M:%S", &localTime) == 0)
			return "00:00:00";

		return timestamp;
	}

	//preserve one previous run before opening an empty current log; the caller holds gLogMutex.
	static void RotateLogFilesLocked()
	{
		//rotation can happen before Initialize, so create its directory as part of rotation.
		std::error_code error;
		std::filesystem::create_directories(FileSystemPath(GetLogsDirectory()), error);

		const std::filesystem::path currentLogPath = FileSystemPath(GetLogFilePath());
		const std::filesystem::path previousLogPath = FileSystemPath(GetPreviousLogFilePath());

		//keep only one previous log by removing the older copy first.
		error.clear();
		std::filesystem::remove(previousLogPath, error);

		error.clear();

		if (std::filesystem::is_regular_file(currentLogPath, error))
		{
			//a same-directory rename is atomic when the filesystem supports it.
			error.clear();
			std::filesystem::rename(currentLogPath, previousLogPath, error);

			//copy first on filesystems where rename does not work, then remove the original.
			if (error)
			{
				error.clear();

				std::filesystem::copy_file(
					currentLogPath,
					previousLogPath,
					std::filesystem::copy_options::overwrite_existing,
					error);

				if (!error)
					std::filesystem::remove(currentLogPath, error);
			}
		}

		//truncate even when there was no old log so this process always starts with a clean file.
		std::ofstream currentLog(currentLogPath, std::ios::trunc);
	}

	//the log stays open for the whole session. Reopening it for every line cost an open/close (and an
	//antivirus scan) per entry, which was measurable on hook threads while VerboseLog is on by default.
	static std::ofstream gLogStream;
	static bool gLogStreamOpenFailed = false;

	//recent lines for the debug bridge and diagnostics; bounded so a long session cannot grow it.
	static constexpr size_t recentLogLineCapacity = 2048;
	static std::deque<std::string> gRecentLogLines;
	static uint64_t gLogLineSequence = 0;
	static std::atomic<uint64_t> gErrorCount{0};
	static std::atomic<uint64_t> gWarningCount{0};

	static void CloseLogStreamLocked()
	{
		if (gLogStream.is_open())
		{
			gLogStream.flush();
			gLogStream.close();
		}
	}

	static bool EnsureLogStreamLocked()
	{
		if (gLogStream.is_open())
			return true;

		//a failed open is retried at most once per session so a locked file cannot cost an open per line.
		if (gLogStreamOpenFailed)
			return false;

		std::error_code error;
		std::filesystem::create_directories(FileSystemPath(GetLogsDirectory()), error);
		gLogStream.open(FileSystemPath(GetLogFilePath()), std::ios::app);
		gLogStreamOpenFailed = !gLogStream.is_open();
		return gLogStream.is_open();
	}

	//the caller holds gLogMutex and flushes when its last line is in.
	static void AppendLogLineLocked(const std::string& timestamp, const std::string& logText)
	{
		std::string line;
		line.reserve(logText.size() + 12);
		line += '[';
		line += timestamp;
		line += "] ";
		line += logText;

		gRecentLogLines.push_back(line);
		++gLogLineSequence;

		if (gRecentLogLines.size() > recentLogLineCapacity)
			gRecentLogLines.pop_front();

		//logging is best effort, so a file error never interrupts rendering or hook execution.
		if (EnsureLogStreamLocked())
			gLogStream << line << '\n';
	}

	static void WriteLogEntry(const std::string& logText, bool bypassVerboseFilter)
	{
		if (!ShouldWriteLogEntry(bypassVerboseFilter))
			return;

		const std::string timestamp = CurrentTimestamp();
		std::lock_guard<std::mutex> logLock(gLogMutex);
		AppendLogLineLocked(timestamp, logText);

		//flushing each line keeps the file complete if the game crashes; it is a write call, not an open.
		if (gLogStream.is_open())
			gLogStream.flush();
	}

	void RotateLogFiles()
	{
		std::lock_guard<std::mutex> logLock(gLogMutex);
		CloseLogStreamLocked();
		gLogStreamOpenFailed = false;
		RotateLogFilesLocked();
	}

	void FlushLogFile()
	{
		std::lock_guard<std::mutex> logLock(gLogMutex);
		CloseLogStreamLocked();
	}

	std::vector<std::string> GetRecentLogLines(size_t maximumLines, const std::string& filter)
	{
		std::lock_guard<std::mutex> logLock(gLogMutex);
		std::vector<std::string> lines;

		for (auto lineIt = gRecentLogLines.rbegin(); lineIt != gRecentLogLines.rend() && lines.size() < maximumLines; ++lineIt)
		{
			if (filter.empty() || lineIt->find(filter) != std::string::npos)
				lines.push_back(*lineIt);
		}

		std::reverse(lines.begin(), lines.end());
		return lines;
	}

	LogStatistics GetLogStatistics()
	{
		std::lock_guard<std::mutex> logLock(gLogMutex);
		LogStatistics statistics{};
		statistics.linesWritten = gLogLineSequence;
		statistics.errors = gErrorCount.load(std::memory_order_relaxed);
		statistics.warnings = gWarningCount.load(std::memory_order_relaxed);
		statistics.bufferedLines = gRecentLogLines.size();
		return statistics;
	}

	void WriteToLogFile(const std::string& logText)
	{
		WriteLogEntry(logText, false);
	}

	void WriteLinesToLogFile(const std::vector<std::string>& lines)
	{
		if (lines.empty() || !ShouldWriteLogEntry(false))
			return;

		const std::string timestamp = CurrentTimestamp();
		std::lock_guard<std::mutex> logLock(gLogMutex);

		for (const std::string& line : lines)
			AppendLogLineLocked(timestamp, line);

		if (gLogStream.is_open())
			gLogStream.flush();
	}

	void WriteToLogFileStatus(const std::string& logText)
	{
		WriteLogEntry(logText, true);
	}

	void WriteToLogFileError(const std::string& logText)
	{
		gErrorCount.fetch_add(1, std::memory_order_relaxed);
		WriteLogEntry("[ERROR] " + logText, true);
	}

	void WriteToLogFileSuccess(const std::string& logText)
	{
		WriteLogEntry("[SUCCESS] " + logText, true);
	}

	void WriteToLogFileWarning(const std::string& logText)
	{
		gWarningCount.fetch_add(1, std::memory_order_relaxed);
		WriteLogEntry("[WARNING] " + logText, true);
	}
} //namespace ShaderInjectorIO
