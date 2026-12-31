#ifndef LIBRARY_SSR_FAST_NOISE
//[NO CONFIG]
#define LIBRARY_SSR_FAST_NOISE

// fast_noise.dds: 128 x 128 x 64, DXGI_FORMAT_R8G8B8A8_UNORM.
// Keep XY stable in screen space, advance the volume slice each frame, and
// dither within the 8-bit quantization bins to avoid angular banding.
float4 SampleSSRFastNoise(Texture3D<float4> noiseTexture, uint2 pixel, uint frameIndex, uint rayIndex)
{
    uint3 coordinate = uint3((pixel + uint2(rayIndex * 37u, rayIndex * 71u)) & 127u, (frameIndex + rayIndex * 11u) & 63u);
    float4 texel = noiseTexture.Load(int4(coordinate, 0));
    uint hash0 = JenkinsHash(uint4(pixel, frameIndex, rayIndex ^ 0x9e3779b9u));
    uint hash1 = JenkinsHash(uint4(pixel.yx, frameIndex, rayIndex ^ 0x7f4a7c15u));
    float4 dither = float4(hash0 & 255u, (hash0 >> 8u) & 255u,
                           hash1 & 255u, (hash1 >> 8u) & 255u) * (1.0f / 256.0f);
    float4 sample = (floor(saturate(texel) * 255.0f + 0.5f) + dither) * (1.0f / 256.0f);
    return frac(sample + (float)frameIndex * float4(0.754877666f, 0.569840296f,
                                                    0.438579021f, 0.618033989f));
}

#endif
