//RenderPass_PixelShaderPass_SSR_PyramidDownsample.hlsl

// Builds one level of the guided SSR reflection pyramid (see LibrarySSRPyramid.hlsl).
//
// Every destination texel gathers a 4x4 tent footprint of the finer level, picks the surface that
// dominates its centre 2x2, and averages only the source texels on that surface. Texels from another
// surface (a foreground object, the wall behind a floor edge) are left out instead of being blended
// in, so a coarse level never mixes two depth contexts.
//
// Define before including:
//   SSR_PYRAMID_LEVEL        destination level, 1..SSR_PYRAMID_LEVEL_COUNT
//   SSR_PYRAMID_FROM_BASE    level 1 only: read the temporally filtered SSR trace instead of a packed level

#include "ShaderIncludes.hlsl"
#include "LibrarySSRPyramid.hlsl"

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||

Texture2D<float4> GBufferBTexture : register(t2, space0);
Texture2D<float4> DepthNormals : register(t6, space0); //raw world normal RGB, device depth A

#if defined(SSR_PYRAMID_FROM_BASE)
    Texture2D<uint4> SSRTrace : register(t8, space0);   //trace temporal history (SSRTraceHistoryTexel)
#else
    Texture2D<uint4> SSRPyramidSource : register(t8, space0);
#endif

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

struct VertexToFragment
{
    float4 Position : SV_Position;
};

//|||||||||||||||||||||||||||||||||| SOURCE ||||||||||||||||||||||||||||||||||

uint2 SourceSize()
{
    uint width;
    uint height;
#if defined(SSR_PYRAMID_FROM_BASE)
    SSRTrace.GetDimensions(width, height);
#else
    SSRPyramidSource.GetDimensions(width, height);
#endif
    return uint2(width, height);
}

SSRPyramidTexel LoadSourceTexel(int2 sourcePixel, uint sourceTexelScale)
{
#if defined(SSR_PYRAMID_FROM_BASE)
    //the trace temporal stores the current receiver geometry at the trace resolution (depth 0 for sky and unlit
    //texels, which must not take part in any cluster), so no DepthNormals / GBuffer loads are needed here.
    return SSRPyramidTraceHistoryTexel(SSRTraceHistoryUnpack(SSRTrace.Load(int3(sourcePixel, 0))));
#else
    return SSRPyramidUnpack(SSRPyramidSource.Load(int3(sourcePixel, 0)));
#endif
}

//|||||||||||||||||||||||||||||||||| MAIN ||||||||||||||||||||||||||||||||||

uint4 main(VertexToFragment vertex) : SV_Target0
{
#if defined(GLOBAL_DISABLE_SSR)
    return SSRPyramidPack(SSRPyramidEmptyTexel());
#endif

    int2 destinationPixel = int2(vertex.Position.xy);
    int2 sourceSize = int2(SourceSize());

    //texel footprint of the finer level, recovered from its size so the trace downscale factor can change.
    uint sourceTexelScale = SSRPyramidTexelScale((uint)sourceSize.x, View_BufferSizeAndInvSize.x);
    uint sourceLevel = SSRPyramidToleranceLevel(sourceTexelScale);

    //source texel p sits on full pixel viewMin + p*scale; dynamic resolution only shrinks how many texels hold the view,
    //and texels past that hold an older, larger frame.
    int2 sourceExtent = clamp((int2)ceil(View_ViewSizeAndInvSize.xy / (float)sourceTexelScale), int2(1, 1), sourceSize);

    if (any(destinationPixel * 2 - 1 >= sourceExtent))
        return SSRPyramidPack(SSRPyramidEmptyTexel());

    //4x4 tent footprint centred on the destination texel: source texels 2t-1 .. 2t+2.
    static const float TENT[4] = { 1.0f, 3.0f, 3.0f, 1.0f };

    SSRPyramidTexel taps[16];
    float3 positions[16];
    float tapWeights[16];
    float footprintWeight = 0.0f;

    [unroll]
    for (uint tap = 0u; tap < 16u; ++tap)
    {
        int2 offset = int2(tap & 3u, tap >> 2u);
        int2 sourcePixel = destinationPixel * 2 - 1 + offset;
        bool inside = all(sourcePixel >= 0) && all(sourcePixel < sourceExtent);
        float tent = TENT[offset.x] * TENT[offset.y];

        //load a clamped (always valid) texel and discard it afterwards, so the 16 loads are issued together
        //instead of each waiting behind its own bounds branch.
        taps[tap] = LoadSourceTexel(clamp(sourcePixel, int2(0, 0), sourceExtent - 1), sourceTexelScale);
        if (!inside)
            taps[tap] = SSRPyramidEmptyTexel();
        footprintWeight += inside ? tent : 0.0f;

        //the tap's geometric weight: tent footprint times the share of its own footprint the surface covers.
        tapWeights[tap] = (inside && taps[tap].Depth > 0.0f) ? tent * taps[tap].Weight : 0.0f;

        float2 pixelPosition = SSRPyramidTexelPixelPosition(float2(sourcePixel), sourceTexelScale, View_ViewRectMin);
        positions[tap] = CalculateReconstructTranslatedWorldPosition(pixelPosition, max(taps[tap].Depth, 1.0f),
            View_ViewRectMin, View_ViewSizeAndInvSize, View_ScreenToTranslatedWorld);
    }

    //choose the dominant surface: the centre tap whose surface collects the most footprint weight.
    static const uint CENTRE_TAPS[4] = { 5u, 6u, 9u, 10u };
    //keep the winning weights so the final filter never repeats the 16 similarity tests
    float referenceWeights[16];
    float3 referenceNormal = taps[5].Normal;

    [unroll]
    for (uint tap = 0u; tap < 16u; ++tap)
        referenceWeights[tap] = 0.0f;

    float bestScore = -1.0f;

    [unroll]
    for (uint candidateIndex = 0u; candidateIndex < 4u; ++candidateIndex)
    {
        uint candidate = CENTRE_TAPS[candidateIndex];

        if (tapWeights[candidate] <= 0.0f)
            continue;

        float score = 0.0f;
        float candidateWeights[16];

        [unroll]
        for (uint tap = 0u; tap < 16u; ++tap)
        {
            candidateWeights[tap] = tapWeights[tap] * SSRPyramidSurfaceSimilarity(
                positions[candidate], taps[candidate].Normal, taps[candidate].Depth,
                positions[tap], taps[tap].Normal, sourceLevel);

            score += candidateWeights[tap];
        }

        if (score > bestScore)
        {
            bestScore = score;
            referenceNormal = taps[candidate].Normal;

            [unroll]
            for (uint tap = 0u; tap < 16u; ++tap)
                referenceWeights[tap] = candidateWeights[tap];
        }
    }

    if (bestScore <= 0.0f || footprintWeight <= 0.0f)
        return SSRPyramidPack(SSRPyramidEmptyTexel());

    //average only the taps on the reference surface.
    float geometrySum = 0.0f;
    float coverageSum = 0.0f;
    float3 colorSum = 0.0f;
    float depthSum = 0.0f;
    float3 normalSum = 0.0f;

    [unroll]
    for (uint tap = 0u; tap < 16u; ++tap)
    {
        float weight = referenceWeights[tap];

        if (weight <= 1.0e-6f)
            continue;

        float coveredWeight = weight * taps[tap].Coverage;
        geometrySum += weight;
        coverageSum += coveredWeight;
        colorSum += taps[tap].Color * coveredWeight;
        depthSum += taps[tap].Depth * weight;
        normalSum += taps[tap].Normal * weight;

    }

    SSRPyramidTexel result = SSRPyramidEmptyTexel();
    result.Weight = saturate(geometrySum / footprintWeight);
    result.Coverage = saturate(coverageSum / max(geometrySum, 1.0e-6f));
    result.Color = coverageSum > 1.0e-6f ? colorSum / coverageSum : 0.0f;
    result.Depth = depthSum / max(geometrySum, 1.0e-6f);
    result.Normal = dot(normalSum, normalSum) > 1.0e-12f ? normalize(normalSum) : referenceNormal;

    return SSRPyramidPack(result);
}
