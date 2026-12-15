//HookD3D12ReplacementLookup.cpp

#include <algorithm>
#include <unordered_map>

//custom
#include "Globals.h"
#include "Hash/Hash.h"
#include "ShaderTarget/DatabaseShaderTargets.h"
#include "ShaderTarget/ShaderIdentityKey.h"
#include "ShaderTarget/ShaderIdentityKeyHasher.h"
#include "HookD3D12.h"
#include "CachedBlobContentMatch.h"
#include "CapturedShaderLocation.h"
#include "ShaderDiscovery/ShaderDiscovery.h"
#include "IO/ShaderInjectorIO.h"

namespace HookD3D12
{
	using ShaderTarget::ShaderIdentityKey;
	using ShaderTarget::ShaderIdentityKeyHasher;

	//Very small driver cache records can be mostly common bookkeeping with only
	//a few identifying bytes. Records at or above 2 KiB still have to satisfy the
	//strict byte-ratio, stable-run, and cross-target ambiguity checks below. This
	//includes compact persisted graphics PSOs that would otherwise never recover
	//on a warm-cache launch.
	constexpr size_t minimumContentMatchSize = 2048;
	constexpr double minimumMatchingByteRatio = 0.98;
	constexpr double minimumStableRunRatio = 0.50;
	constexpr double ambiguityRatioMargin = 0.002;

	std::unordered_map<std::string, std::vector<uint8_t>> gCachedBlobSidecars;
	std::unordered_map<std::string, uint64_t> gPipelineStreamSidecarHashes;

	uint64_t SerializedShaderHashForType(
		const ShaderTarget::ShaderTargetDisk& pipelineEntry,
		ShaderTarget::ShaderType shaderType)
	{
		switch (shaderType)
		{
			case ShaderTarget::VertexShader:
				return Hash::ParseHashText(pipelineEntry.vsHash);
			case ShaderTarget::HullShader:
				return Hash::ParseHashText(pipelineEntry.hsHash);
			case ShaderTarget::DomainShader:
				return Hash::ParseHashText(pipelineEntry.dsHash);
			case ShaderTarget::GeometryShader:
				return Hash::ParseHashText(pipelineEntry.gsHash);
			case ShaderTarget::PixelShader:
				return Hash::ParseHashText(pipelineEntry.psHash);
			case ShaderTarget::ComputeShader:
				return Hash::ParseHashText(pipelineEntry.csHash);
			case ShaderTarget::AmplificationShader:
				return Hash::ParseHashText(pipelineEntry.asHash);
			case ShaderTarget::MeshShader:
				return Hash::ParseHashText(pipelineEntry.msHash);
			default:
				return 0;
		}
	}

	uint64_t SerializedShaderHashForType(
		const ShaderTarget::ShaderPipelineTemplateDisk& pipelineEntry,
		ShaderTarget::ShaderType shaderType)
	{
		switch (shaderType)
		{
			case ShaderTarget::VertexShader:
				return Hash::ParseHashText(pipelineEntry.vsHash);
			case ShaderTarget::HullShader:
				return Hash::ParseHashText(pipelineEntry.hsHash);
			case ShaderTarget::DomainShader:
				return Hash::ParseHashText(pipelineEntry.dsHash);
			case ShaderTarget::GeometryShader:
				return Hash::ParseHashText(pipelineEntry.gsHash);
			case ShaderTarget::PixelShader:
				return Hash::ParseHashText(pipelineEntry.psHash);
			case ShaderTarget::ComputeShader:
				return Hash::ParseHashText(pipelineEntry.csHash);
			case ShaderTarget::AmplificationShader:
				return Hash::ParseHashText(pipelineEntry.asHash);
			case ShaderTarget::MeshShader:
				return Hash::ParseHashText(pipelineEntry.msHash);
			default:
				return 0;
		}
	}

	bool TargetContainsSerializedShaderHash(
		const ShaderTarget::ShaderTargetDisk& replacement,
		uint64_t shaderHash)
	{
		if (!shaderHash)
			return false;

		if (Hash::ParseHashText(replacement.originalShaderBytecodeHash) == shaderHash)
			return true;

		return std::any_of(
			replacement.shaderBytecodeHashAliases.begin(),
			replacement.shaderBytecodeHashAliases.end(),
			[shaderHash](const std::string& aliasHash)
			{
				return Hash::ParseHashText(aliasHash) == shaderHash;
			});
	}

	bool CachedBlobHashMatches(
		const std::string& primaryHash,
		const std::vector<std::string>& hashAliases,
		uint64_t cachedBlobHash)
	{
		if (!cachedBlobHash)
			return false;

		if (Hash::ParseHashText(primaryHash) == cachedBlobHash)
			return true;

		return std::any_of(
			hashAliases.begin(),
			hashAliases.end(),
			[cachedBlobHash](const std::string& hashAlias)
			{
				return Hash::ParseHashText(hashAlias) == cachedBlobHash;
			});
	}

	uint64_t CanonicalPipelineStreamSidecarHash(const std::string& path)
	{
		if (path.empty())
			return 0;

		const auto cachedHash = gPipelineStreamSidecarHashes.find(path);

		if (cachedHash != gPipelineStreamSidecarHashes.end())
			return cachedHash->second;

		std::vector<uint8_t> streamBlob;

		if (!ShaderInjectorIO::LoadDXILBlobFromDisk(path, streamBlob) || streamBlob.empty())
		{
			gPipelineStreamSidecarHashes.emplace(path, 0);
			return 0;
		}

		const uint64_t streamHash = CanonicalPipelineFixedFunctionStateHash(streamBlob);
		gPipelineStreamSidecarHashes.emplace(path, streamHash);
		return streamHash;
	}

	std::unordered_map<ShaderIdentityKey, CapturedShaderLocation, ShaderIdentityKeyHasher> gCapturedShaderLocations;
	size_t gIndexedGraphicsPipelineCount = 0;
	size_t gIndexedStreamPipelineCount = 0;

	uint64_t GraphicsShaderHash(const GraphicsPipelineInfo& pipeline, ShaderTarget::ShaderType shaderType)
	{
		switch (shaderType)
		{
			case ShaderTarget::VertexShader:
				return pipeline.vertexShaderHash;
			case ShaderTarget::PixelShader:
				return pipeline.pixelShaderHash;
			case ShaderTarget::GeometryShader:
				return pipeline.geometryShaderHash;
			case ShaderTarget::HullShader:
				return pipeline.hullShaderHash;
			case ShaderTarget::DomainShader:
				return pipeline.domainShaderHash;
			default:
				return 0;
		}
	}

	const std::vector<uint8_t>& GraphicsShaderBytecode(const GraphicsPipelineInfo& pipeline, ShaderTarget::ShaderType shaderType)
	{
		static const std::vector<uint8_t> emptyBytecode;

		switch (shaderType)
		{
			case ShaderTarget::VertexShader:
				return pipeline.vertexShaderBytecode;
			case ShaderTarget::PixelShader:
				return pipeline.pixelShaderBytecode;
			case ShaderTarget::GeometryShader:
				return pipeline.geometryShaderBytecode;
			case ShaderTarget::HullShader:
				return pipeline.hullShaderBytecode;
			case ShaderTarget::DomainShader:
				return pipeline.domainShaderBytecode;
			default:
				return emptyBytecode;
		}
	}

	const std::vector<uint8_t>& StreamShaderBytecode(const PipelineStateInfo& pipeline, ShaderTarget::ShaderType shaderType)
	{
		static const std::vector<uint8_t> emptyBytecode;

		switch (shaderType)
		{
			case ShaderTarget::VertexShader:
				return pipeline.vertexShaderBytecode;
			case ShaderTarget::PixelShader:
				return pipeline.pixelShaderBytecode;
			case ShaderTarget::ComputeShader:
				return pipeline.computeShaderBytecode;
			case ShaderTarget::GeometryShader:
				return pipeline.geometryShaderBytecode;
			case ShaderTarget::HullShader:
				return pipeline.hullShaderBytecode;
			case ShaderTarget::DomainShader:
				return pipeline.domainShaderBytecode;
			case ShaderTarget::AmplificationShader:
				return pipeline.amplificationShaderBytecode;
			case ShaderTarget::MeshShader:
				return pipeline.meshShaderBytecode;
			default:
				return emptyBytecode;
		}
	}

	//index pipelines from the given positions onward. The capture vectors are append-only, so indexing
	//just the new tail gives the same map as a full rebuild (graphics: first wins; stream: last wins and
	//overrides graphics) without re-walking every PSO the game has created so far.
	static void IndexCapturedShaderLocations(size_t firstGraphicsPipeline, size_t firstStreamPipeline)
	{

		const ShaderTarget::ShaderType graphicsTypes[] =
		{
			ShaderTarget::VertexShader,
			ShaderTarget::PixelShader,
			ShaderTarget::GeometryShader,
			ShaderTarget::HullShader,
			ShaderTarget::DomainShader,
		};

		const ShaderTarget::ShaderType streamTypes[] =
		{
			ShaderTarget::VertexShader,
			ShaderTarget::PixelShader,
			ShaderTarget::ComputeShader,
			ShaderTarget::GeometryShader,
			ShaderTarget::HullShader,
			ShaderTarget::DomainShader,
			ShaderTarget::AmplificationShader,
			ShaderTarget::MeshShader,
		};

		for (size_t pipelineIndex = firstGraphicsPipeline; pipelineIndex < gGraphicsPipelines.size(); ++pipelineIndex)
		{
			for (ShaderTarget::ShaderType shaderType : graphicsTypes)
			{
				const uint64_t shaderHash = GraphicsShaderHash(gGraphicsPipelines[pipelineIndex], shaderType);

				if (shaderHash != 0)
					gCapturedShaderLocations.emplace(ShaderIdentityKey{shaderHash, shaderType}, CapturedShaderLocation{false, pipelineIndex});
			}
		}

		for (size_t pipelineIndex = firstStreamPipeline; pipelineIndex < gPipelineStates.size(); ++pipelineIndex)
		{
			for (ShaderTarget::ShaderType shaderType : streamTypes)
			{
				const uint64_t shaderHash = StreamShaderHashForType(gPipelineStates[pipelineIndex], shaderType);

				if (shaderHash != 0)
					gCapturedShaderLocations[ShaderIdentityKey{shaderHash, shaderType}] = CapturedShaderLocation{true, pipelineIndex};
			}
		}

		gIndexedGraphicsPipelineCount = gGraphicsPipelines.size();
		gIndexedStreamPipelineCount = gPipelineStates.size();
	}

	void RebuildCapturedShaderLocationIndex()
	{
		gCapturedShaderLocations.clear();
		IndexCapturedShaderLocations(0, 0);
	}

	static bool gCapturedShaderLocationsStale = false;

	void InvalidateCapturedShaderLocationIndex()
	{
		gCapturedShaderLocationsStale = true;
	}

	const std::vector<uint8_t>* FindCapturedShaderBytecode(
		uint64_t shaderHash,
		ShaderTarget::ShaderType shaderType,
		bool& outStreamPipeline)
	{
		outStreamPipeline = false;

		//released captures have zero hashes, so a full rebuild indexes only live pipelines.
		if (gCapturedShaderLocationsStale ||
			gIndexedGraphicsPipelineCount > gGraphicsPipelines.size() ||
			gIndexedStreamPipelineCount > gPipelineStates.size())
		{
			gCapturedShaderLocationsStale = false;
			RebuildCapturedShaderLocationIndex();
		}
		else if (gIndexedGraphicsPipelineCount != gGraphicsPipelines.size() ||
				 gIndexedStreamPipelineCount != gPipelineStates.size())
		{
			//the stream pass must still run after graphics so a stream entry keeps priority.
			IndexCapturedShaderLocations(gIndexedGraphicsPipelineCount, gIndexedStreamPipelineCount);
		}

		const auto location = gCapturedShaderLocations.find(ShaderIdentityKey{shaderHash, shaderType});

		if (location == gCapturedShaderLocations.end())
			return nullptr;

		outStreamPipeline = location->second.isStreamPipeline;

		if (outStreamPipeline)
		{
			if (location->second.pipelineIndex >= gPipelineStates.size())
				return nullptr;

			return &StreamShaderBytecode(gPipelineStates[location->second.pipelineIndex], shaderType);
		}

		if (location->second.pipelineIndex >= gGraphicsPipelines.size())
			return nullptr;

		return &GraphicsShaderBytecode(gGraphicsPipelines[location->second.pipelineIndex], shaderType);
	}

	const std::vector<uint8_t>& LoadCachedBlobSidecar(const std::string& path)
	{
		auto existing = gCachedBlobSidecars.find(path);

		if (existing != gCachedBlobSidecars.end())
			return existing->second;

		std::vector<uint8_t> bytes;

		if (!path.empty())
			ShaderInjectorIO::LoadDXILBlobFromDisk(path, bytes);

		return gCachedBlobSidecars.emplace(path, std::move(bytes)).first->second;
	}

	CachedBlobContentMatch CompareCachedBlobContent(
		const std::vector<uint8_t>& persistedBlob,
		const std::vector<uint8_t>& currentBlob)
	{
		CachedBlobContentMatch match{};
		const size_t smallerSize = (std::min)(persistedBlob.size(), currentBlob.size());
		const size_t largerSize = (std::max)(persistedBlob.size(), currentBlob.size());

		if (smallerSize < minimumContentMatchSize || largerSize == 0 ||
			static_cast<double>(smallerSize) / static_cast<double>(largerSize) < minimumMatchingByteRatio)
		{
			return match;
		}

		const auto compareAligned = [&](size_t persistedOffset, size_t currentOffset, size_t byteCount)
		{
			CachedBlobContentMatch candidate{};
			size_t matchingBytes = 0;
			size_t currentMatchingRun = 0;

			for (size_t byteIndex = 0; byteIndex < byteCount; ++byteIndex)
			{
				if (persistedBlob[persistedOffset + byteIndex] != currentBlob[currentOffset + byteIndex])
				{
					currentMatchingRun = 0;
					continue;
				}

				++matchingBytes;
				++currentMatchingRun;
				candidate.longestMatchingRun = (std::max)(candidate.longestMatchingRun, currentMatchingRun);
			}

			candidate.matchingRatio = static_cast<double>(matchingBytes) / static_cast<double>(largerSize);
			return candidate;
		};

		const auto keepBetter = [&](const CachedBlobContentMatch& candidate)
		{
			if (candidate.matchingRatio > match.matchingRatio ||
				(candidate.matchingRatio == match.matchingRatio &&
				 candidate.longestMatchingRun > match.longestMatchingRun))
				match = candidate;
		};

		//A warmed driver cache can add or remove a small envelope around otherwise
		//identical pipeline data. Check front and back alignment, then one changed
		//middle region. The larger blob remains the denominator, so the normal 98%
		//threshold strictly bounds how much envelope variance is accepted.
		keepBetter(compareAligned(0, 0, smallerSize));
		keepBetter(compareAligned(
			persistedBlob.size() - smallerSize,
			currentBlob.size() - smallerSize,
			smallerSize));

		//A driver may wrap the stable payload at both ends, so neither front nor
		//back alignment necessarily lines up. Locate a few anchors from the saved
		//payload within the narrow shift permitted by the 98% threshold, then score
		//the entire resulting overlap. This stays linear over a small search window
		//instead of performing an unrestricted edit-distance comparison.
		constexpr size_t anchorSize = 32;

		if (persistedBlob.size() >= anchorSize && currentBlob.size() >= anchorSize)
		{
			const size_t maximumShift = static_cast<size_t>(static_cast<double>(largerSize) * (1.0 - minimumMatchingByteRatio)) + 1;
			const size_t anchorOffsets[] =
			{
				persistedBlob.size() / 4,
				persistedBlob.size() / 2,
				(persistedBlob.size() * 3) / 4,
			};

			for (size_t anchorOffset : anchorOffsets)
			{
				anchorOffset = (std::min)(anchorOffset, persistedBlob.size() - anchorSize);
				size_t searchStart = 0;

				if (anchorOffset > maximumShift)
					searchStart = anchorOffset - maximumShift;

				const size_t searchLastStart = (std::min)(currentBlob.size() - anchorSize, anchorOffset + maximumShift);

				if (searchStart > searchLastStart)
					continue;

				auto searchPosition = currentBlob.begin() + searchStart;
				const auto searchEnd = currentBlob.begin() + searchLastStart + anchorSize;

				while (searchPosition < searchEnd)
				{
					const auto found = std::search(searchPosition, searchEnd, persistedBlob.begin() + anchorOffset, persistedBlob.begin() + anchorOffset + anchorSize);

					if (found == searchEnd)
						break;

					const size_t currentAnchorOffset = static_cast<size_t>(found - currentBlob.begin());
					size_t persistedOffset = 0;
					size_t currentOffset = 0;

					if (currentAnchorOffset < anchorOffset)
						persistedOffset = anchorOffset - currentAnchorOffset;
					else if (currentAnchorOffset > anchorOffset)
						currentOffset = currentAnchorOffset - anchorOffset;

					const size_t overlapSize = (std::min)(persistedBlob.size() - persistedOffset, currentBlob.size() - currentOffset);
					keepBetter(compareAligned(persistedOffset, currentOffset, overlapSize));
					searchPosition = found + 1;
				}
			}
		}

		size_t matchingPrefix = 0;

		while (matchingPrefix < smallerSize &&
			   persistedBlob[matchingPrefix] == currentBlob[matchingPrefix])
			++matchingPrefix;

		size_t matchingSuffix = 0;

		while (matchingSuffix < smallerSize - matchingPrefix &&
			   persistedBlob[persistedBlob.size() - 1 - matchingSuffix] ==
				   currentBlob[currentBlob.size() - 1 - matchingSuffix])
		{
			++matchingSuffix;
		}

		CachedBlobContentMatch splitMatch{};
		splitMatch.matchingRatio = static_cast<double>(matchingPrefix + matchingSuffix) / static_cast<double>(largerSize);
		splitMatch.longestMatchingRun = (std::max)(matchingPrefix, matchingSuffix);
		keepBetter(splitMatch);
		return match;
	}

	bool CachedBlobLengthsCanMatch(size_t persistedBlobSize, size_t currentBlobSize)
	{
		const size_t smallerSize = (std::min)(persistedBlobSize, currentBlobSize);
		const size_t largerSize = (std::max)(persistedBlobSize, currentBlobSize);
		return smallerSize >= minimumContentMatchSize && largerSize > 0 &&
			   static_cast<double>(smallerSize) / static_cast<double>(largerSize) >= minimumMatchingByteRatio;
	}

	bool TryParseCachedBlobLength(const std::string& serializedLength, size_t& outLength)
	{
		outLength = 0;

		if (serializedLength.empty())
			return false;

		char* parseEnd = nullptr;
		const unsigned long long parsedLength = _strtoui64(serializedLength.c_str(), &parseEnd, 10);

		if (parseEnd == serializedLength.c_str() || *parseEnd != '\0' || parsedLength > SIZE_MAX)
			return false;

		outLength = static_cast<size_t>(parsedLength);
		return true;
	}

	bool CachedBlobLengthCanMatch(const std::string& serializedLength, size_t currentBlobSize)
	{
		size_t persistedBlobSize = 0;
		return TryParseCachedBlobLength(serializedLength, persistedBlobSize) &&
			   CachedBlobLengthsCanMatch(persistedBlobSize, currentBlobSize);
	}

	bool CachedBlobMetadataMatches(
		const ShaderTarget::ShaderTargetDisk& replacement,
		SIZE_T cachedBlobSize,
		uint64_t rootSignatureHash)
	{
		if (!cachedBlobSize || !rootSignatureHash)
			return false;

		const auto entryMatches = [&](const std::string& length, const std::string& rootHash)
		{
			size_t parsedLength = 0;
			return TryParseCachedBlobLength(length, parsedLength) &&
				   parsedLength == cachedBlobSize &&
				   Hash::ParseHashText(rootHash) == rootSignatureHash;
		};

		std::vector<std::string> matchingPipelineStreamPaths;

		if (PersistedPipelineEntryTargetsShader(replacement, replacement) &&
			entryMatches(replacement.pipelineCachedBlobLength, replacement.rootSignatureHash))
		{
			matchingPipelineStreamPaths.push_back(replacement.pipelineStreamBlobPath);
		}

		for (const ShaderTarget::ShaderPipelineTemplateDisk& pipelineTemplate : replacement.pipelineTemplates)
		{
			if (PersistedPipelineEntryTargetsShader(replacement, pipelineTemplate) &&
				entryMatches(pipelineTemplate.pipelineCachedBlobLength, pipelineTemplate.rootSignatureHash))
			{
				matchingPipelineStreamPaths.push_back(pipelineTemplate.pipelineStreamBlobPath);
			}
		}

		if (matchingPipelineStreamPaths.empty())
			return false;

		if (matchingPipelineStreamPaths.size() == 1)
			return true;

		//Root signature and cache length can be shared by multiple fixed-function
		//variants of the same shader. Permit metadata recovery only when all matching
		//entries serialize the same pipeline stream; otherwise the cache bytes are
		//required to select the correct raster/depth/blend state.
		uint64_t matchingPipelineStreamHash = 0;
		for (const std::string& pipelineStreamPath : matchingPipelineStreamPaths)
		{
			const uint64_t pipelineStreamHash = CanonicalPipelineStreamSidecarHash(pipelineStreamPath);

			if (!pipelineStreamHash)
				return false;

			if (!matchingPipelineStreamHash)
				matchingPipelineStreamHash = pipelineStreamHash;
			else if (matchingPipelineStreamHash != pipelineStreamHash)
				return false;
		}

		return true;
	}

	CachedBlobContentMatch BestCachedBlobContentMatch(
		const ShaderTarget::ShaderTargetDisk& replacement,
		const std::vector<uint8_t>& currentBlob)
	{
		CachedBlobContentMatch bestMatch{};

		auto considerPath = [&](const std::string& path, const std::string& serializedLength)
		{
			//Driver cache sidecars can be large and a target may contain many templates.
			//Length metadata lets us reject almost every candidate without loading it
			//from disk or comparing it byte-by-byte on the render thread.
			if (!CachedBlobLengthCanMatch(serializedLength, currentBlob.size()))
				return;

			double matchingRatio = 0.0;
			size_t longestMatchingRun = 0;

			if (!MatchPersistedCachedBlobContent(
					path,
					serializedLength,
					currentBlob,
					matchingRatio,
					longestMatchingRun))
			{
				return;
			}

			const CachedBlobContentMatch match{matchingRatio, longestMatchingRun};

			if (match.matchingRatio > bestMatch.matchingRatio ||
				(match.matchingRatio == bestMatch.matchingRatio && match.longestMatchingRun > bestMatch.longestMatchingRun))
			{
				bestMatch = match;
			}
		};

		if (PersistedPipelineEntryTargetsShader(replacement, replacement))
			considerPath(replacement.pipelineCachedBlobPath, replacement.pipelineCachedBlobLength);

		for (const ShaderTarget::ShaderPipelineTemplateDisk& pipelineTemplate : replacement.pipelineTemplates)
		{
			if (PersistedPipelineEntryTargetsShader(replacement, pipelineTemplate))
				considerPath(pipelineTemplate.pipelineCachedBlobPath, pipelineTemplate.pipelineCachedBlobLength);
		}

		return bestMatch;
	}

	void ResetCachedBlobContentLookup()
	{
		gCachedBlobSidecars.clear();
		gPipelineStreamSidecarHashes.clear();
		gCapturedShaderLocations.clear();
		gIndexedGraphicsPipelineCount = 0;
		gIndexedStreamPipelineCount = 0;
	}

	bool PersistedPipelineEntryTargetsShader(
		const ShaderTarget::ShaderTargetDisk& replacement,
		const ShaderTarget::ShaderTargetDisk& pipelineEntry)
	{
		return TargetContainsSerializedShaderHash(replacement, SerializedShaderHashForType(pipelineEntry, replacement.shaderType));
	}

	bool PersistedPipelineEntryTargetsShader(
		const ShaderTarget::ShaderTargetDisk& replacement,
		const ShaderTarget::ShaderPipelineTemplateDisk& pipelineEntry)
	{
		return TargetContainsSerializedShaderHash(replacement, SerializedShaderHashForType(pipelineEntry, replacement.shaderType));
	}

	bool PersistedPipelineStreamsAreEquivalent(
		const std::string& firstStreamPath,
		const std::string& secondStreamPath)
	{
		const uint64_t firstHash = CanonicalPipelineStreamSidecarHash(firstStreamPath);

		return firstHash != 0 && firstHash == CanonicalPipelineStreamSidecarHash(secondStreamPath);
	}

	bool MatchPersistedCachedBlobContent(
		const std::string& persistedBlobPath,
		const std::string& persistedBlobLength,
		const std::vector<uint8_t>& currentBlob,
		double& outMatchingRatio,
		size_t& outLongestMatchingRun)
	{
		outMatchingRatio = 0.0;
		outLongestMatchingRun = 0;

		if (persistedBlobPath.empty() ||
			!CachedBlobLengthCanMatch(persistedBlobLength, currentBlob.size()))
		{
			return false;
		}

		const std::vector<uint8_t>& persistedBlob = LoadCachedBlobSidecar(persistedBlobPath);
		const CachedBlobContentMatch match = CompareCachedBlobContent(persistedBlob, currentBlob);
		const size_t largerSize = (std::max)(persistedBlob.size(), currentBlob.size());
		const size_t minimumStableRun = static_cast<size_t>(largerSize * minimumStableRunRatio);

		if (match.matchingRatio < minimumMatchingByteRatio ||
			match.longestMatchingRun < minimumStableRun)
		{
			return false;
		}

		outMatchingRatio = match.matchingRatio;
		outLongestMatchingRun = match.longestMatchingRun;
		return true;
	}

	bool GetPipelineCachedBlobInfo(ID3D12PipelineState* pipelineState, uint64_t& outHash, SIZE_T& outSize, std::vector<uint8_t>* outBytes)
	{
		outHash = 0;
		outSize = 0;

		if (outBytes)
			outBytes->clear();

		if (!pipelineState)
			return false;

		ID3DBlob* cachedBlob = nullptr;
		HRESULT hr = pipelineState->GetCachedBlob(&cachedBlob);

		if (FAILED(hr) || !cachedBlob)
			return false;

		const void* blobData = cachedBlob->GetBufferPointer();
		const SIZE_T blobSize = cachedBlob->GetBufferSize();

		if (blobData && blobSize > 0)
		{
			outHash = Hash::HashMemory(blobData, blobSize);
			outSize = blobSize;

			if (outBytes)
			{
				const uint8_t* bytes = static_cast<const uint8_t*>(blobData);
				outBytes->assign(bytes, bytes + blobSize);
			}
		}

		cachedBlob->Release();
		return outHash != 0;
	}

	bool SupportsCachedBlobContentMatching(SIZE_T cachedBlobSize)
	{
		if (cachedBlobSize < minimumContentMatchSize)
			return false;

		//The content matcher permits only the tiny size delta that could still meet
		//its strict identity threshold. Do this metadata-only check before querying
		//the driver for another blob or spending a rebuild slot.
		for (const auto& target : gLoadedShaderTargets)
		{
			bool lengthCanMatch =
				PersistedPipelineEntryTargetsShader(target, target) &&
				CachedBlobLengthCanMatch(target.pipelineCachedBlobLength, cachedBlobSize);

			for (size_t templateIndex = 0; !lengthCanMatch && templateIndex < target.pipelineTemplates.size(); ++templateIndex)
			{
				const auto& pipelineTemplate = target.pipelineTemplates[templateIndex];
				lengthCanMatch =
					PersistedPipelineEntryTargetsShader(target, pipelineTemplate) &&
					CachedBlobLengthCanMatch(pipelineTemplate.pipelineCachedBlobLength, cachedBlobSize);
			}

			//metadata before the (much more expensive) enable check, as in FindEnabledShaderTarget.
			if (lengthCanMatch && IsShaderTargetEffectivelyEnabled(target))
				return true;
		}

		return false;
	}

	bool SupportsCachedBlobMetadataMatching(SIZE_T cachedBlobSize)
	{
		if (!cachedBlobSize)
			return false;

		for (const ShaderTarget::ShaderTargetDisk& target : gLoadedShaderTargets)
		{
			size_t serializedLength = 0;
			bool lengthMatches =
				PersistedPipelineEntryTargetsShader(target, target) &&
				TryParseCachedBlobLength(target.pipelineCachedBlobLength, serializedLength) &&
				serializedLength == cachedBlobSize;

			for (size_t templateIndex = 0; !lengthMatches && templateIndex < target.pipelineTemplates.size(); ++templateIndex)
			{
				const ShaderTarget::ShaderPipelineTemplateDisk& pipelineTemplate = target.pipelineTemplates[templateIndex];
				lengthMatches =
					PersistedPipelineEntryTargetsShader(target, pipelineTemplate) &&
					TryParseCachedBlobLength(pipelineTemplate.pipelineCachedBlobLength, serializedLength) &&
					serializedLength == cachedBlobSize;
			}

			//metadata before the (much more expensive) enable check, as in FindEnabledShaderTarget.
			if (lengthMatches && IsShaderTargetEffectivelyEnabled(target))
				return true;
		}

		return false;
	}

	bool ReplacementHasCachedBlobHash(const ShaderTarget::ShaderTargetDisk& replacement, uint64_t cachedBlobHash)
	{
		if (!cachedBlobHash)
			return false;

		if (PersistedPipelineEntryTargetsShader(replacement, replacement) &&
			CachedBlobHashMatches(
				replacement.pipelineCachedBlobHash,
				replacement.pipelineCachedBlobHashAliases,
				cachedBlobHash))
		{
			return true;
		}

		for (const ShaderTarget::ShaderPipelineTemplateDisk& pipelineTemplate : replacement.pipelineTemplates)
		{
			if (PersistedPipelineEntryTargetsShader(replacement, pipelineTemplate) &&
				CachedBlobHashMatches(
					pipelineTemplate.pipelineCachedBlobHash,
					pipelineTemplate.pipelineCachedBlobHashAliases,
					cachedBlobHash))
			{
				return true;
			}
		}

		return false;
	}

	int FindEnabledShaderTargetByCachedBlob(uint64_t cachedBlobHash)
	{
		if (!cachedBlobHash)
			return -1;

		for (int i = 0; i < (int)gLoadedShaderTargets.size(); i++)
		{
			const ShaderTarget::ShaderTargetDisk& replacement = gLoadedShaderTargets[i];

			//identity before the (much more expensive) enable check, as in FindEnabledShaderTarget.
			if (ReplacementHasCachedBlobHash(replacement, cachedBlobHash) && IsShaderTargetEffectivelyEnabled(replacement))
				return i;
		}

		return -1;
	}

	int FindEnabledShaderTargetByCachedBlobMetadata(
		SIZE_T cachedBlobSize,
		uint64_t rootSignatureHash,
		bool computePipeline)
	{
		if (!cachedBlobSize || !rootSignatureHash)
			return -1;

		int matchedReplacementIndex = -1;

		for (int replacementIndex = 0;
			 replacementIndex < static_cast<int>(gLoadedShaderTargets.size());
			 ++replacementIndex)
		{
			const ShaderTarget::ShaderTargetDisk& replacement = gLoadedShaderTargets[replacementIndex];
			const bool replacementIsCompute = replacement.shaderType == ShaderTarget::ComputeShader;

			if (replacementIsCompute != computePipeline ||
				!CachedBlobMetadataMatches(replacement, cachedBlobSize, rootSignatureHash) ||
				!IsShaderTargetEffectivelyEnabled(replacement))
			{
				continue;
			}

			//Cache length and root signature are a guarded recovery identity, not a
			//globally unique key. Refuse an ambiguous pair rather than replacing an
			//unrelated PSO that happens to share both pieces of metadata.
			if (matchedReplacementIndex >= 0)
				return -1;

			matchedReplacementIndex = replacementIndex;
		}

		return matchedReplacementIndex;
	}

	int FindEnabledShaderTargetByCachedBlobContent(
		const std::vector<uint8_t>& cachedBlob,
		double& outMatchingRatio,
		size_t& outLongestMatchingRun)
	{
		outMatchingRatio = 0.0;
		outLongestMatchingRun = 0;

		if (cachedBlob.size() < minimumContentMatchSize)
			return -1;

		int bestReplacementIndex = -1;
		double secondBestRatio = 0.0;

		for (int replacementIndex = 0; replacementIndex < static_cast<int>(gLoadedShaderTargets.size()); ++replacementIndex)
		{
			const ShaderTarget::ShaderTargetDisk& replacement = gLoadedShaderTargets[replacementIndex];

			if (!IsShaderTargetEffectivelyEnabled(replacement))
				continue;

			const CachedBlobContentMatch match = BestCachedBlobContentMatch(replacement, cachedBlob);
			const size_t minimumStableRun = static_cast<size_t>(cachedBlob.size() * minimumStableRunRatio);

			if (match.matchingRatio < minimumMatchingByteRatio || match.longestMatchingRun < minimumStableRun)
				continue;

			if (match.matchingRatio > outMatchingRatio)
			{
				secondBestRatio = outMatchingRatio;
				outMatchingRatio = match.matchingRatio;
				outLongestMatchingRun = match.longestMatchingRun;
				bestReplacementIndex = replacementIndex;
			}
			else
			{
				secondBestRatio = (std::max)(secondBestRatio, match.matchingRatio);
			}
		}

		if (bestReplacementIndex < 0)
			return -1;

		//Two nearly identical enabled replacements targeting the same cached PSO
		//are ambiguous. Refuse to guess rather than binding the wrong pipeline.
		if (secondBestRatio > 0.0 && outMatchingRatio - secondBestRatio < ambiguityRatioMargin)
		{
			outMatchingRatio = 0.0;
			outLongestMatchingRun = 0;
			return -1;
		}

		return bestReplacementIndex;
	}

	bool ReplacementHashMatches(uint64_t pipelineHash, const std::string& replacementHash)
	{
		const uint64_t parsedHash = Hash::ParseHashText(replacementHash);
		return parsedHash == 0 || parsedHash == pipelineHash;
	}

	bool GraphicsPipelineMatchesReplacementTemplate(const GraphicsPipelineInfo& pipeline, const ShaderTarget::ShaderTargetDisk& replacement)
	{
		//a released capture keeps its slot but can no longer serve as a rebuild template.
		if (!pipeline.pipelineState)
			return false;

		return ReplacementHashMatches(pipeline.vertexShaderHash, replacement.vsHash) &&
			   ReplacementHashMatches(pipeline.pixelShaderHash, replacement.psHash) &&
			   ReplacementHashMatches(pipeline.geometryShaderHash, replacement.gsHash) &&
			   ReplacementHashMatches(pipeline.hullShaderHash, replacement.hsHash) &&
			   ReplacementHashMatches(pipeline.domainShaderHash, replacement.dsHash);
	}

	bool StreamPipelineMatchesReplacementTemplate(const PipelineStateInfo& pipeline, const ShaderTarget::ShaderTargetDisk& replacement)
	{
		//a released capture keeps its slot but can no longer serve as a rebuild template.
		if (!pipeline.pipelineState)
			return false;

		return ReplacementHashMatches(pipeline.vertexShaderHash, replacement.vsHash) &&
			   ReplacementHashMatches(pipeline.pixelShaderHash, replacement.psHash) &&
			   ReplacementHashMatches(pipeline.computeShaderHash, replacement.csHash) &&
			   ReplacementHashMatches(pipeline.geometryShaderHash, replacement.gsHash) &&
			   ReplacementHashMatches(pipeline.hullShaderHash, replacement.hsHash) &&
			   ReplacementHashMatches(pipeline.domainShaderHash, replacement.dsHash) &&
			   ReplacementHashMatches(pipeline.amplificationShaderHash, replacement.asHash) &&
			   ReplacementHashMatches(pipeline.meshShaderHash, replacement.msHash);
	}

	D3D12_PIPELINE_STATE_SUBOBJECT_TYPE SubobjectTypeForShaderType(ShaderTarget::ShaderType shaderType)
	{
		switch (shaderType)
		{
			case ShaderTarget::VertexShader:
				return D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_VS;
			case ShaderTarget::PixelShader:
				return D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_PS;
			case ShaderTarget::GeometryShader:
				return D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_GS;
			case ShaderTarget::HullShader:
				return D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_HS;
			case ShaderTarget::DomainShader:
				return D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_DS;
			case ShaderTarget::ComputeShader:
				return D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_CS;
			case ShaderTarget::AmplificationShader:
				return D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_AS;
			case ShaderTarget::MeshShader:
				return D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_MS;
			default:
				return D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_MAX_VALID;
		}
	}

	int FindEnabledShaderTarget(uint64_t shaderHash, ShaderTarget::ShaderType shaderType)
	{
		if (!shaderHash)
			return -1;

		//identity first, enablement second: the enable check looks up the package's compiled variant under the
		//compile mutex, and the apply scan asks this for every stage of every captured PSO. Checking it before
		//the hash made a cold-cache start (600k+ precached PSOs) spend ~0.5 s per frame here.
		for (int i = 0; i < (int)gLoadedShaderTargets.size(); i++)
		{
			const ShaderTarget::ShaderTargetDisk& replacement = gLoadedShaderTargets[i];

			if (replacement.shaderType != shaderType)
				continue;

			bool aliasMatch = false;

			if (Hash::ParseHashText(replacement.originalShaderBytecodeHash) != shaderHash)
			{
				aliasMatch = std::any_of(
					replacement.shaderBytecodeHashAliases.begin(),
					replacement.shaderBytecodeHashAliases.end(),
					[shaderHash](const std::string& aliasHash)
					{
						return Hash::ParseHashText(aliasHash) == shaderHash;
					});

				if (!aliasMatch)
					continue;
			}

			if (!IsShaderTargetEffectivelyEnabled(replacement))
				continue;

			if (aliasMatch)
			{
				bool streamPipeline = false;

				FindCapturedShaderBytecode(shaderHash, shaderType, streamPipeline);

				if (streamPipeline)
					PersistStreamPipelineTemplatesForShaderAlias(gLoadedShaderTargets[i], shaderType, shaderHash);
			}

			return i;
		}

		//hash-only misses need no bytecode at all; scanning every captured PSO here makes startup work quadratic.
		if (Globals::gShaderDiscoveryMode == Globals::ShaderDiscoveryMode::HashLookup)
			return -1;

		bool streamPipeline = false;
		const std::vector<uint8_t>* shaderBytecode = FindCapturedShaderBytecode(shaderHash, shaderType, streamPipeline);

		if (!shaderBytecode || shaderBytecode->empty())
			return -1;

		const int discoveredReplacementIndex = ShaderDiscovery::DiscoverEnabledReplacement(
			shaderHash,
			shaderType,
			*shaderBytecode,
			gLoadedShaderTargets);

		if (discoveredReplacementIndex < 0)
			return -1;

		ShaderTarget::ShaderTargetDisk& replacement = gLoadedShaderTargets[discoveredReplacementIndex];

		if (!IsShaderTargetEffectivelyEnabled(replacement))
			return -1;

		ShaderDiscovery::PersistShaderHashAlias(replacement, shaderHash);

		if (streamPipeline)
			PersistStreamPipelineTemplatesForShaderAlias(replacement, shaderType, shaderHash);

		return discoveredReplacementIndex;
	}

	const ShaderTarget::ShaderTargetDisk* FindActiveShaderTarget(
		const std::string& shaderTargetName,
		uint64_t shaderHash,
		ShaderTarget::ShaderType shaderType)
	{
		const int replacementIndex = FindEnabledShaderTarget(shaderHash, shaderType);

		if (replacementIndex < 0)
			return nullptr;

		const ShaderTarget::ShaderTargetDisk& shaderTarget = gLoadedShaderTargets[replacementIndex];

		if (shaderTarget.name == shaderTargetName)
			return &shaderTarget;

		return nullptr;
	}
} //namespace HookD3D12
