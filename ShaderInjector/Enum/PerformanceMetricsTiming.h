#pragma once

#include <cstdint>

namespace PerformanceMetrics
{
	enum class Timing : uint8_t
	{
		DescriptorCopyPropagation,
		DescriptorCopySimplePropagation,
		DescriptorRegistryTrackedPropagation,
		RegisterShaderResourceView,
		SetPipelineStateHook,
		ExecutionHookLookup,
		PresentShaderMaintenance,
		TrackPipelineState,
		TrackDescriptorHeaps,
		TrackRootDescriptorTable,
		TrackGraphicsState,
		RecordExecutionBoundary,
		BuildMipGraphicsState,
		PrepareMipChains,
		ResolveMipPass,
		EnsureMipResources,
		RecordMipGeneration,
		BindMipDescriptors,
		RestoreMipState,
		BindShaderResources,
		RestoreShaderResources,
		ExecuteCustomPass,
		ResolveReplacementPipeline,
		RetireMipSubmissions,
		CloneShaderResourceTables,
		ApplyShaderResourceOverrides,
		UpdateDescriptorMirrors,
		ResolveDescriptorMirrorTables,
		PrepareDescriptorCopyBatch,
		CopyDescriptorBatchMetadata,
		ShaderTargetsUI,
		ShaderTargetPSOListUI,
		RebuildPipelineOverrideMap,
		ApplyShaderTargetPSOs,
		ProcessPendingRebuilds,
		ProcessRetiredPSOReleases,
		OverlayRender,
		PresentHookTotal,
		CollectDescriptorMetadata,
		Count,
	};
} //namespace PerformanceMetrics
