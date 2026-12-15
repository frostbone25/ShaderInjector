//LibrarySSRTemporalHistory.hlsl

// Packed history texel of the full-resolution SSR temporal filter (R32G32B32A32_UINT render target).
// Fullscreen injector passes bind a single render target, so radiance and the reprojection metadata share it:
//   x = radiance.r | radiance.g        (halves, unpremultiplied, pre-exposed)
//   y = radiance.b | coverage          (halves)
//   z = device depth                   (float32 bits, exact for the history depth test)
//   w = normal oct 8:8 | frame count   (frame count as a half)
// The SSR replacement pass decodes the radiance and coverage from the same texel.

#ifndef LIBRARY_SSR_TEMPORAL_HISTORY_HLSL
// [NO CONFIG]
#define LIBRARY_SSR_TEMPORAL_HISTORY_HLSL

struct SSRTemporalHistoryTexel
{
    float4 Color;       //unpremultiplied radiance, coverage
    float3 Normal;
    float  DeviceDepth; //0 = no history geometry
    float  Frames;      //accumulated frames, 0 = invalid
};

SSRTemporalHistoryTexel SSRTemporalHistoryEmpty()
{
    SSRTemporalHistoryTexel texel = (SSRTemporalHistoryTexel)0;
    texel.Normal = float3(0.0f, 0.0f, 1.0f);
    return texel;
}

float2 SSRTemporalHistorySignNotZero(float2 value)
{
    return float2(value.x >= 0.0f ? 1.0f : -1.0f, value.y >= 0.0f ? 1.0f : -1.0f);
}

uint SSRTemporalHistoryPackNormal(float3 normal)
{
    normal /= max(abs(normal.x) + abs(normal.y) + abs(normal.z), 1.0e-6f);
    float2 oct = normal.z >= 0.0f ? normal.xy : (1.0f - abs(normal.yx)) * SSRTemporalHistorySignNotZero(normal.xy);
    uint2 bits = (uint2)round(saturate(oct * 0.5f + 0.5f) * 255.0f);
    return bits.x | (bits.y << 8);
}

float3 SSRTemporalHistoryUnpackNormal(uint packed)
{
    float2 oct = float2(packed & 0xffu, (packed >> 8) & 0xffu) / 255.0f * 2.0f - 1.0f;
    float3 normal = float3(oct, 1.0f - abs(oct.x) - abs(oct.y));
    //unfold both octahedral hemispheres without splitting a wave on every tap
    //for negative z, abs(x) + z equals 1 - abs(y), and likewise for y
    float fold = min(normal.z, 0.0f);
    normal.xy += fold * sign(normal.xy);

    return normalize(normal);
}

uint4 SSRTemporalHistoryPack(SSRTemporalHistoryTexel texel)
{
    float3 color = min(max(texel.Color.rgb, 0.0f), 65000.0f);
    uint4 packed;
    packed.x = f32tof16(color.r) | (f32tof16(color.g) << 16);
    packed.y = f32tof16(color.b) | (f32tof16(saturate(texel.Color.a)) << 16);
    packed.z = asuint(texel.DeviceDepth);
    packed.w = SSRTemporalHistoryPackNormal(texel.Normal) | (f32tof16(clamp(texel.Frames, 0.0f, 65000.0f)) << 16);
    return packed;
}

SSRTemporalHistoryTexel SSRTemporalHistoryUnpack(uint4 packed)
{
    SSRTemporalHistoryTexel texel;
    texel.Color = float4(f16tof32(packed.x & 0xffffu), f16tof32(packed.x >> 16),
                         f16tof32(packed.y & 0xffffu), f16tof32(packed.y >> 16));
    texel.DeviceDepth = asfloat(packed.z);
    texel.Normal = SSRTemporalHistoryUnpackNormal(packed.w & 0xffffu);
    texel.Frames = f16tof32(packed.w >> 16);
    return texel;
}

#endif //LIBRARY_SSR_TEMPORAL_HISTORY_HLSL
