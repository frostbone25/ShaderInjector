#pragma once

#include <cstddef>
#include <cstdint>
#include <functional>
#include <string>
#include <unordered_map>
#include <unordered_set>

//deletes compiled shader files that nothing uses any more, when the user asks for it (Developer Settings, Shader Compiler).
//ShaderInjectorIO::PruneStaleCompiledBlobsAsync is the automatic cleanup at startup; it only takes files of a certain age.
namespace ShaderBlobCleanup
{
	//the compiled files each loaded package uses with the applied settings. folders that are not listed stay untouched.
	class ActiveBlobs
	{
	public:
		//blob may be a path or a file name; only its file name counts. empty values are ignored.
		void Add(const std::string& packageDirectory, const std::string& blob);

		struct Package
		{
			std::string directory;
			std::unordered_set<std::string> fileNames;
		};

		const std::unordered_map<std::string, Package>& GetPackages() const { return packages; }

	private:
		//keyed by the normalized directory, so two spellings of one folder share a list.
		std::unordered_map<std::string, Package> packages;
	};

	enum class State
	{
		Idle,
		Scanning,
		//the scan is complete and nothing was deleted yet.
		Ready,
		Deleting,
		Finished,
		//the settings changed or shaders started compiling, so the scan no longer describes what is in use.
		Outdated,
		Failed,
	};

	struct Status
	{
		State state = State::Idle;
		size_t activeFiles = 0;
		uint64_t activeBytes = 0;
		size_t inactiveFiles = 0;
		uint64_t inactiveBytes = 0;
		size_t deletedFiles = 0;
		uint64_t deletedBytes = 0;
		size_t failedFiles = 0;
	};

	//both run on a background thread and return false while another one is running.
	//isStillCurrent is called from that thread, until Reset or the next scan.
	bool BeginScan(ActiveBlobs activeBlobs, std::function<bool()> isStillCurrent);
	//deletes what the last scan found. only valid in State::Ready.
	bool BeginDelete();
	Status GetStatus();
	//forgets the last result. does nothing while a scan or delete is running.
	void Reset();
} //namespace ShaderBlobCleanup
