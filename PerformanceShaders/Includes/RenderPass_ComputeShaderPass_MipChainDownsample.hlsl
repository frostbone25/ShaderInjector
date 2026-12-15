//RenderPass_ComputeShaderPass_MipChainDownsample.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

//multi-level generator: one dispatch writes the base copy (when CopyBaseLevel) and up to four 2x2 box reductions.
//the first reduction reads SourceTexture, later ones reduce the previous level inside group memory instead of
//re-reading it from VRAM after a barrier. declaring u1 is what tells the injector to use this contract.
//the result matches the old one-level-per-dispatch generator bit for bit: each level is averaged from the level
//above exactly as stored (QuantizeToHalf rounds 16-bit float levels like a store and reload would).
Texture2D<float4> SourceTexture : register(t0);

//slot s holds level (first written level + s): with CopyBaseLevel, slot 0 is the base copy and slot 1 the first reduction.
RWTexture2D<float4> DestinationTexture0 : register(u0);
RWTexture2D<float4> DestinationTexture1 : register(u1);
RWTexture2D<float4> DestinationTexture2 : register(u2);
RWTexture2D<float4> DestinationTexture3 : register(u3);
RWTexture2D<float4> DestinationTexture4 : register(u4);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

cbuffer ShaderInjectorMipChainConstants : register(b0)
{
	uint CopyBaseLevel;
	uint SourceWidth;
	uint SourceHeight;

	//under dynamic resolution the injector packs the source level's covered extent here (width | height << 16,
	//zero = whole level). texels past it hold an older, larger view, so the footprint clamps inside the covered part.
	//the injector then also generates one level per dispatch.
	uint Reserved;

	//reductions written by this dispatch (0 = base copy only, up to 4).
	uint DownsampleLevelCount;
	uint QuantizeToHalf;

	//reserved, any structs/buffers should be 4 byte aligned
	uint Reserved1;
	uint Reserved2;
};

//|||||||||||||||||||||||||||||||||| HELPERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| HELPERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| HELPERS ||||||||||||||||||||||||||||||||||

groupshared float4 ReductionTile[64];

void WriteLevel(uint slot, uint2 pixel, uint2 levelSize, float4 value)
{
	if (any(pixel >= levelSize))
		return;

	[branch]
	switch (slot)
	{
	case 0u: DestinationTexture0[pixel] = value; break;
	case 1u: DestinationTexture1[pixel] = value; break;
	case 2u: DestinationTexture2[pixel] = value; break;
	case 3u: DestinationTexture3[pixel] = value; break;
	default: DestinationTexture4[pixel] = value; break;
	}
}

//the value the next level would have read back from the texture.
float4 StoredValue(float4 value)
{
	if (QuantizeToHalf != 0u)
		return f16tof32(f32tof16(value));

	return value;
}

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

[numthreads(8, 8, 1)]
void main(uint3 groupId : SV_GroupID, uint3 groupThreadId : SV_GroupThreadID)
{
	uint2 thread = groupThreadId.xy;
	uint2 sourceSize = max(uint2(SourceWidth, SourceHeight), uint2(1u, 1u));
	uint2 sourceExtent = sourceSize;

	//the base copy reads the whole game texture; reductions clamp inside the covered part of their source.
	if (CopyBaseLevel == 0u && Reserved != 0u)
		sourceExtent = clamp(uint2(Reserved & 0xFFFFu, Reserved >> 16), uint2(1u, 1u), sourceSize);

	int2 maximumPixel = int2(sourceExtent) - 1;
	uint2 levelPixel = groupId.xy * 8u + thread;
	int2 sourceBase = int2(levelPixel * 2u);

	float4 source00 = SourceTexture.Load(int3(clamp(sourceBase, int2(0, 0), maximumPixel), 0));
	float4 source10 = SourceTexture.Load(int3(clamp(sourceBase + int2(1, 0), int2(0, 0), maximumPixel), 0));
	float4 source01 = SourceTexture.Load(int3(clamp(sourceBase + int2(0, 1), int2(0, 0), maximumPixel), 0));
	float4 source11 = SourceTexture.Load(int3(clamp(sourceBase + int2(1, 1), int2(0, 0), maximumPixel), 0));

	uint slot = 0u;

	//Mip Level 0: each thread copies its 2x2 block of the game texture
	if (CopyBaseLevel != 0u)
	{
		uint2 basePixel = levelPixel * 2u;
		WriteLevel(0u, basePixel, sourceSize, source00);
		WriteLevel(0u, basePixel + uint2(1u, 0u), sourceSize, source10);
		WriteLevel(0u, basePixel + uint2(0u, 1u), sourceSize, source01);
		WriteLevel(0u, basePixel + uint2(1u, 1u), sourceSize, source11);
		slot = 1u;
	}

	if (DownsampleLevelCount == 0u)
		return;

	//first reduction, from texture loads
	uint2 levelSize = max(sourceSize >> 1, uint2(1u, 1u));
	float4 reduced = (source00 + source10 + source01 + source11) * 0.25;
	WriteLevel(slot, levelPixel, levelSize, reduced);

	if (DownsampleLevelCount == 1u)
		return;

	//further reductions inside the group's tile: 8x8 -> 4x4 -> 2x2 -> 1x1.
	//the injector only fuses a stage whose source level has even dimensions, so footprints never leave the tile.
	ReductionTile[thread.y * 8u + thread.x] = StoredValue(reduced);

	[unroll]
	for (uint stage = 1u; stage < 4u; ++stage)
	{
		if (stage < DownsampleLevelCount)
		{
			GroupMemoryBarrierWithGroupSync();

			uint2 previousSize = levelSize;
			levelSize = max(levelSize >> 1, uint2(1u, 1u));
			uint previousTileWidth = 8u >> (stage - 1u);
			uint stageTileWidth = 8u >> stage;
			bool active = all(thread < stageTileWidth);
			float4 stageValue = 0.0f;

			if (active)
			{
				//clamp like the texture path would, in tile-local coordinates.
				int2 maximumLocal = max(int2(previousSize) - 1 - int2(groupId.xy * previousTileWidth), int2(0, 0));
				int2 localBase = int2(thread * 2u);
				int2 local00 = min(localBase, maximumLocal);
				int2 local10 = min(localBase + int2(1, 0), maximumLocal);
				int2 local01 = min(localBase + int2(0, 1), maximumLocal);
				int2 local11 = min(localBase + int2(1, 1), maximumLocal);

				stageValue = (
					ReductionTile[local00.y * previousTileWidth + local00.x] +
					ReductionTile[local10.y * previousTileWidth + local10.x] +
					ReductionTile[local01.y * previousTileWidth + local01.x] +
					ReductionTile[local11.y * previousTileWidth + local11.x]) * 0.25;

				WriteLevel(slot + stage, groupId.xy * stageTileWidth + thread, levelSize, stageValue);
			}

			GroupMemoryBarrierWithGroupSync();

			if (active)
				ReductionTile[thread.y * stageTileWidth + thread.x] = StoredValue(stageValue);
		}
	}
}
