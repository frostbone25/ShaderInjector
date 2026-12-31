//velocity mips retain a complete foreground sample instead of inventing motion or depth between two surfaces.
Texture2D<float4> sourceVelocity : register(t0, space0);

//multi-level generator: one dispatch writes the base copy (when copyBaseLevel) and up to four foreground-select
//reductions; levels after the first reduce the previous level in group memory. declaring u1 selects this contract.
//selection copies one candidate unchanged, so the result matches the one-level-per-dispatch generator exactly.
RWTexture2D<float4> destinationVelocity0 : register(u0, space0);
RWTexture2D<float4> destinationVelocity1 : register(u1, space0);
RWTexture2D<float4> destinationVelocity2 : register(u2, space0);
RWTexture2D<float4> destinationVelocity3 : register(u3, space0);
RWTexture2D<float4> destinationVelocity4 : register(u4, space0);

//the injector supplies these constants for every dispatch, including the full-resolution base copy.
cbuffer ShaderInjectorMipChainConstants : register(b0, space0)
{
    uint copyBaseLevel;
    uint sourceWidth;
    uint sourceHeight;
    uint reserved;
    //reductions written by this dispatch (0 = base copy only, up to 4).
    uint downsampleLevelCount;
    uint quantizeToHalf;
    uint reserved1;
    uint reserved2;
};

groupshared float4 selectionTile[64];

void WriteLevel(uint slot, uint2 pixel, uint2 levelSize, float4 value)
{
    if (any(pixel >= levelSize))
        return;

    [branch]
    switch (slot)
    {
    case 0u: destinationVelocity0[pixel] = value; break;
    case 1u: destinationVelocity1[pixel] = value; break;
    case 2u: destinationVelocity2[pixel] = value; break;
    case 3u: destinationVelocity3[pixel] = value; break;
    default: destinationVelocity4[pixel] = value; break;
    }
}

//Rebirth uses reversed Z, so larger expected device depth represents the nearest valid surface.
void SelectForeground(float4 candidateVelocity, inout float4 selectedVelocity)
{
    if (!all(isfinite(candidateVelocity)) || candidateVelocity.a <= 0.0f || candidateVelocity.z <= 0.0f || candidateVelocity.z > 1.0f)
        return;

    if (candidateVelocity.z > selectedVelocity.z || (candidateVelocity.z == selectedVelocity.z && candidateVelocity.a > selectedVelocity.a))
        selectedVelocity = candidateVelocity;
}

[numthreads(8, 8, 1)]
void main(uint3 groupId : SV_GroupID, uint3 groupThreadId : SV_GroupThreadID)
{
    uint2 thread = groupThreadId.xy;
    uint2 sourceSize = max(uint2(sourceWidth, sourceHeight), uint2(1u, 1u));
    uint2 levelPixel = groupId.xy * 8u + thread;
    uint slot = 0u;

    if (copyBaseLevel != 0u)
    {
        //each thread copies its 2x2 block of the base level.
        uint2 basePixel = levelPixel * 2u;

        [unroll]
        for (uint copyIndex = 0u; copyIndex < 4u; ++copyIndex)
        {
            uint2 copyPixel = basePixel + uint2(copyIndex & 1u, copyIndex >> 1);

            if (all(copyPixel < sourceSize))
                WriteLevel(0u, copyPixel, sourceSize, sourceVelocity.Load(int3(copyPixel, 0)));
        }

        slot = 1u;
    }

    if (downsampleLevelCount == 0u)
        return;

    //first reduction, from texture loads.
    //map the complete source footprint so the last row/column survives odd dimensions and one-pixel mip tails.
    uint2 levelSize = max(sourceSize >> 1, uint2(1u, 1u));
    float4 selectedVelocity = 0.0f;

    if (all(levelPixel < levelSize))
    {
        uint2 sourceMinimum = levelPixel * sourceSize / levelSize;
        //under dynamic resolution the injector packs the source level's covered extent into reserved (width | height << 16,
        //zero = whole level); texels past it hold an older, larger view and must not win the foreground selection.
        uint2 coveredSize = sourceSize;
        if (copyBaseLevel == 0u && reserved != 0u)
            coveredSize = clamp(uint2(reserved & 0xFFFFu, reserved >> 16), uint2(1u, 1u), sourceSize);
        uint2 sourceMaximum = min((levelPixel + 1u) * sourceSize / levelSize, coveredSize);
        sourceMinimum = min(sourceMinimum, coveredSize - 1u);
        sourceMaximum = max(sourceMaximum, sourceMinimum + 1u);

        [loop]
        for (uint verticalPixel = sourceMinimum.y; verticalPixel < sourceMaximum.y; ++verticalPixel)
        {
            [loop]
            for (uint horizontalPixel = sourceMinimum.x; horizontalPixel < sourceMaximum.x; ++horizontalPixel)
                SelectForeground(sourceVelocity.Load(int3(horizontalPixel, verticalPixel, 0)), selectedVelocity);
        }

        //UV displacement is resolution independent; do not scale it when writing a smaller mip.
        WriteLevel(slot, levelPixel, levelSize, selectedVelocity);
    }

    if (downsampleLevelCount == 1u)
        return;

    //further reductions inside the group's tile: 8x8 -> 4x4 -> 2x2 -> 1x1. the injector fuses a stage only when its
    //source level has even dimensions, where the footprint is exactly the 2x2 block below (same scan order as above).
    selectionTile[thread.y * 8u + thread.x] = selectedVelocity;

    [unroll]
    for (uint stage = 1u; stage < 4u; ++stage)
    {
        if (stage < downsampleLevelCount)
        {
            GroupMemoryBarrierWithGroupSync();

            levelSize = max(levelSize >> 1, uint2(1u, 1u));
            uint previousTileWidth = 8u >> (stage - 1u);
            uint stageTileWidth = 8u >> stage;
            bool active = all(thread < stageTileWidth);
            float4 stageVelocity = 0.0f;

            if (active)
            {
                uint2 localBase = thread * 2u;
                SelectForeground(selectionTile[localBase.y * previousTileWidth + localBase.x], stageVelocity);
                SelectForeground(selectionTile[localBase.y * previousTileWidth + localBase.x + 1u], stageVelocity);
                SelectForeground(selectionTile[(localBase.y + 1u) * previousTileWidth + localBase.x], stageVelocity);
                SelectForeground(selectionTile[(localBase.y + 1u) * previousTileWidth + localBase.x + 1u], stageVelocity);
                WriteLevel(slot + stage, groupId.xy * stageTileWidth + thread, levelSize, stageVelocity);
            }

            GroupMemoryBarrierWithGroupSync();

            if (active)
                selectionTile[thread.y * stageTileWidth + thread.x] = stageVelocity;
        }
    }
}
