//RenderPass_PixelShaderPass_SSR_PyramidResolve.hlsl

// Full-resolution resolve of the guided SSR reflection pyramid (see LibrarySSRPyramid.hlsl).
// With SSR_RESOLVE_HALF_RESOLUTION it filters one pixel of every 2x2 block per frame, into the top-left quarter of its target.
// The pixel changes every frame, so within four frames each one gets exactly the value the full-resolution resolve gives
// it. The full-resolution temporal filter puts them back in place and accumulates them.
//
// For each full-resolution receiver:
//   1. read its own depth/normal/roughness at full resolution,
//   2. estimate its blur footprint from roughness and the traced hit distance (contact hardening),
//   3. sample the two pyramid levels bracketing that footprint with geometry-aware 3x3 weights,
//   4. where a coarse texel belongs to another surface (low confidence), fall back to finer levels
//      instead of accepting its colour. That is what keeps foreground/background reflections apart.
//
// Level 0 is the temporally filtered SSR trace, so a mirror-like receiver gets the sharp trace through a
// depth-aware upsample, and the resolve also acts as the trace-to-full resolution upsample.
// Every texel scale is recovered from texture sizes, so SSR_FILTERED_DOWNSCALE_FACTOR can change freely.
// The result feeds the full-resolution SSR temporal filter.

#include "ShaderIncludes.hlsl"
#include "LibrarySSRPyramid.hlsl"

//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||

//Blur radius (full-resolution pixels) per full-resolution pixel of ray length at roughness 1.
//Larger values broaden glossy reflections sooner as ray length and roughness grow.

//(SSR_FILTERED_ENABLE ONLY)
//how blurry reflections get on rough surfaces
//HIGHER VALUES: softer, blurrier reflections
//LOWER VALUES: sharper reflections
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 2.0
//[CONFIG RANGE]: [0.25, 8.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
#define SSR_PYRAMID_FOOTPRINT_SCALE 2.0

//Offsets the selected pyramid level. Positive values blur more, negative values keep reflections sharper.

//(SSR_FILTERED_ENABLE ONLY)
//fine tuning for the reflection blur (0 = neutral)
//HIGHER VALUES: blurrier reflections
//LOWER VALUES: sharper reflections, but more flicker
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.0
//[CONFIG RANGE]: [-2.0, 2.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
#define SSR_PYRAMID_LEVEL_BIAS 0.0

//Coarsest pyramid level the resolve may use (1 .. 6). Each level doubles the maximum glossy blur radius.

//(SSR_FILTERED_ENABLE ONLY)
//limit for how blurry reflections can get, every step doubles the max blur
//HIGHER VALUES: really rough surfaces get properly soft reflections
//LOWER VALUES: reflections stay sharper than they should on rough surfaces
//
//PERFORMANCE IMPACT: Low
//[CONFIG TYPE]: int
//[CONFIG DEFAULT]: 6
//[CONFIG RANGE]: [1, 6]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
#define SSR_PYRAMID_MAX_LEVEL 6

//Ray length (full-resolution pixels) assumed for receivers whose own ray missed, so their hole is filled
//from a moderately blurred level of the surrounding reflection.

//(SSR_FILTERED_ENABLE ONLY)
//how much we fill in the holes where no reflection was found, using the reflections around them
//HIGHER VALUES: fills bigger holes, but softer
//LOWER VALUES: sharper filling, but you can still see some holes
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 64.0
//[CONFIG RANGE]: [1.0, 512.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
#define SSR_PYRAMID_MISS_RAY_DISTANCE 64.0

//Share of a pyramid sample that must lie on the receiver's surface before that level is trusted.
//Below it the resolve blends toward the next finer level, which stops cross-surface bleeding.

//(SSR_FILTERED_ENABLE ONLY)
//how much of a blurred reflection has to belong to the same surface before we use it
//HIGHER VALUES: less spilling between objects, but more noise at edges
//LOWER VALUES: smoother, but reflections can spill onto other objects
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.35
//[CONFIG RANGE]: [0.05, 1.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
#define SSR_PYRAMID_CONFIDENCE_THRESHOLD 0.35

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||

Texture2D<float4> GBufferBTexture : register(t2, space0);
Texture2D<float4> GBufferETexture : register(t3, space0);
Texture2D<float4> DepthNormals : register(t6, space0);    //raw world normal RGB, device depth A
Texture2D<uint4> SSRTrace : register(t8, space0);         //level 0: trace temporal history (SSRTraceHistoryTexel)
Texture2D<uint4> SSRPyramidLevel1 : register(t10, space0);
Texture2D<uint4> SSRPyramidLevel2 : register(t11, space0);
Texture2D<uint4> SSRPyramidLevel3 : register(t12, space0);
Texture2D<uint4> SSRPyramidLevel4 : register(t13, space0);
Texture2D<uint4> SSRPyramidLevel5 : register(t14, space0);
Texture2D<uint4> SSRPyramidLevel6 : register(t15, space0);

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

struct VertexToFragment
{
    float4 Position : SV_Position;
};

//|||||||||||||||||||||||||||||||||| RECEIVER ||||||||||||||||||||||||||||||||||

struct Receiver
{
    float3 Position;
    float3 Normal;        //geometric normal, matches the pyramid guides
    float3 ShadingNormal; //includes the wetness normal blend
    float  Depth;
    float  Roughness;
    SSRPyramidReceiverPlane Plane; //plane-distance coefficients (LibrarySSRPyramid.hlsl), set once per receiver
};

float DecodeReflectionRoughness(int2 fullPixel, inout float3 shadingNormal, out uint shadingModelId)
{
    float4 gbufferB = GBufferBTexture.Load(int3(fullPixel, 0));
    shadingModelId = DecodeShadingModelID(gbufferB.a);
    float roughness = gbufferB.b;

    //match the wetness, skin and hair roughness used by the sharp SSR trace.
    if (View_WetnessIntensity > 0.0f)
    {
        float4 gbufferE = GBufferETexture.Load(int3(fullPixel, 0));
        uint wetnessBits = ((uint)round(saturate(gbufferE.a) * 255.0f)) & 0x0fu;

        if (wetnessBits != 0u)
        {
            float wetness = wetnessBits / 15.0f;
            roughness *= sqrt(1.0f - wetness);
            shadingNormal = normalize(lerp(shadingNormal, DecodeUnitVector(gbufferE.xyz), wetness));
        }
    }

    if (shadingModelId == SHADINGMODELID_PREINTEGRATED_SKIN)
        roughness *= 0.93655f;
    else if (shadingModelId == SHADINGMODELID_HAIR)
        roughness = 0.48f;

    #if defined(GLOBAL_DEBUG_ROUGHNESS_OVERRIDE)
        roughness = GLOBAL_DEBUG_ROUGHNESS_OVERRIDE_VALUE;
    #endif

    return saturate(roughness);
}

//|||||||||||||||||||||||||||||||||| LEVEL SAMPLING ||||||||||||||||||||||||||||||||||

struct LevelSample
{
    float4 Value;            //premultiplied: rgb = radiance * coverage, a = coverage
    float  Confidence;       //share of the spatial footprint that lies on the receiver's surface
    float  RayDistance;
    float  RayDistanceWeight;
};

//geometry-aware 3x3 sample of one level around the receiver; the 1.5-texel tent keeps it continuous across texels.
//level 0 is the trace temporal history (SSRTrace, which carries its own receiver geometry), 1 .. 6 are pyramid levels.
//
//Cost notes (this runs up to seven times per full-resolution pixel):
//  - the nine loads use clamped, always-valid coordinates and are issued before any test, so they are in flight
//    together; out-of-view and rejected taps are zeroed afterwards instead of skipped with branches.
//  - the plane distance uses the receiver's precomputed linear form (no matrix multiply per tap), and the
//    similarity uses exp2 with a pre-scaled tolerance and multiplies for the normal power.
//  - the texel scale comes in from the trace texture (each level doubles it), so a level costs no size query.
LevelSample SampleLevelTexture(Texture2D<uint4> levelTexture, uint level, uint traceTexelScale, float2 fullPixelPosition, Receiver receiver)
{
    LevelSample result = (LevelSample)0;

    uint texelScale = traceTexelScale << level;
    float scale = (float)texelScale;
    float planeScale = SSRPyramidPlaneScale(receiver.Depth, SSRPyramidToleranceLevel(texelScale));
    float2 texelPosition = (fullPixelPosition - View_ViewRectMin.xy) / scale - 0.5f;
    int2 centre = int2(round(texelPosition));
    //only the texels covering this frame's view rectangle hold it; dynamic resolution leaves older texels past them.
    //level textures are ceil(buffer / scale) texels, so the view extent never exceeds them.
    int2 viewExtent = max((int2)ceil(View_ViewSizeAndInvSize.xy / scale), int2(1, 1));

    //the centre texel's full-resolution pixel position; neighbours are +-scale away.
    float2 centrePixelPosition = SSRPyramidTexelPixelPosition(float2(centre), texelScale, View_ViewRectMin);

    //the 3x3 tent is separable, so compute its three weights per axis only once
    //zeroing the missing row or column keeps the confidence normalized at the view edge
    float2 fraction = texelPosition - float2(centre);
    float2 negativeWeight = max(0.5f - fraction, 0.0f) * float2(centre > 0);
    float2 centreWeight = (1.5f - abs(fraction)) * float2(centre < viewExtent);
    float2 positiveWeight = max(0.5f + fraction, 0.0f) * float2(centre + 1 < viewExtent);
    float3 horizontalWeights = float3(negativeWeight.x, centreWeight.x, positiveWeight.x);
    float3 verticalWeights = float3(negativeWeight.y, centreWeight.y, positiveWeight.y);

    float2 weightSum = negativeWeight + centreWeight + positiveWeight;
    float spatialSum = weightSum.x * weightSum.y;

    uint4 packed[9];

    [unroll]
    for (int loadTap = 0; loadTap < 9; ++loadTap)
    {
        int2 pixel = clamp(centre + int2(loadTap % 3 - 1, loadTap / 3 - 1), int2(0, 0), viewExtent - 1);
        packed[loadTap] = levelTexture.Load(int3(pixel, 0));
    }

    float geometrySum = 0.0f;
    float coverageSum = 0.0f;
    float3 colorSum = 0.0f;

    [unroll]
    for (int tap = 0; tap < 9; ++tap)
    {
        int2 offset = int2(tap % 3 - 1, tap / 3 - 1);
        float spatial = horizontalWeights[tap % 3] * verticalWeights[tap / 3];

        SSRPyramidTexel texel;
        if (level == 0u)
            texel = SSRPyramidTraceHistoryTexel(SSRTraceHistoryUnpack(packed[tap]));
        else
            texel = SSRPyramidUnpack(packed[tap]);

        float2 texelPixelPosition = centrePixelPosition + float2(offset) * scale;
        float planeDistance = SSRPyramidReceiverPlaneDistance(receiver.Plane, texelPixelPosition, texel.Depth);
        float similarity = SSRPyramidSimilarityFromPlane(planeDistance, planeScale, dot(receiver.Normal, texel.Normal));

        float weight = spatial * texel.Weight * similarity;
        weight = (texel.Depth > 0.0f && texel.Weight > 0.0f && weight > 1.0e-6f) ? weight : 0.0f;

        float coveredWeight = weight * texel.Coverage;
        geometrySum += weight;
        coverageSum += coveredWeight;
        colorSum += texel.Color * coveredWeight;

        float rayWeight = texel.RayDistance > 0.0f ? coveredWeight : 0.0f;
        result.RayDistance += texel.RayDistance * rayWeight;
        result.RayDistanceWeight += rayWeight;
    }

    if (geometrySum > 1.0e-6f)
        result.Value = float4(colorSum, coverageSum) / geometrySum;

    result.Confidence = spatialSum > 0.0f ? saturate(geometrySum / spatialSum) : 0.0f;
    return result;
}

//one level by constant index: called from fully unrolled loops, so the switch folds away and each call site reads a
//fixed texture.
LevelSample SampleLevel(uint level, uint traceTexelScale, float2 fullPixelPosition, Receiver receiver)
{
    switch (level)
    {
        case 0u: return SampleLevelTexture(SSRTrace, 0u, traceTexelScale, fullPixelPosition, receiver);
        case 1u: return SampleLevelTexture(SSRPyramidLevel1, 1u, traceTexelScale, fullPixelPosition, receiver);
        case 2u: return SampleLevelTexture(SSRPyramidLevel2, 2u, traceTexelScale, fullPixelPosition, receiver);
        case 3u: return SampleLevelTexture(SSRPyramidLevel3, 3u, traceTexelScale, fullPixelPosition, receiver);
        case 4u: return SampleLevelTexture(SSRPyramidLevel4, 4u, traceTexelScale, fullPixelPosition, receiver);
        case 5u: return SampleLevelTexture(SSRPyramidLevel5, 5u, traceTexelScale, fullPixelPosition, receiver);
        default: return SampleLevelTexture(SSRPyramidLevel6, 6u, traceTexelScale, fullPixelPosition, receiver);
    }
}

//|||||||||||||||||||||||||||||||||| MAIN ||||||||||||||||||||||||||||||||||

float4 main(VertexToFragment vertex) : SV_Target0
{
#if defined(GLOBAL_DISABLE_SSR)
    return 0.0f;
#endif

    int2 fullPixel = int2(vertex.Position.xy);
    int2 viewMin = (int2)View_ViewRectMin.xy;
    int2 viewMax = (int2)(View_ViewRectMin.xy + View_ViewSizeAndInvSize.xy) - 1;

    #if defined(SSR_RESOLVE_HALF_RESOLUTION)
        //this output pixel is a texel of the half-resolution image: move to the scene pixel it holds this frame.
        //everything past the first quarter leaves right away.
        fullPixel = viewMin + fullPixel * SSR_RESOLVE_SCALE;

        if (any(fullPixel > viewMax))
            return 0.0f;

        fullPixel = min(fullPixel + SSRResolveJitter(View_StateFrameIndex), viewMax);
    #endif

    if (any(fullPixel < viewMin) || any(fullPixel > viewMax))
        return 0.0f;

    float4 depthNormal = DepthNormals.Load(int3(fullPixel, 0));

    if (depthNormal.a <= 0.0f)
        return 0.0f;

    Receiver receiver;
    receiver.Normal = normalize(depthNormal.xyz);
    receiver.ShadingNormal = receiver.Normal;
    receiver.Depth = DeviceDepthToWorldDepth(depthNormal.a, View_InvDeviceZToWorldZTransform);

    uint shadingModelId;
    receiver.Roughness = DecodeReflectionRoughness(fullPixel, receiver.ShadingNormal, shadingModelId);

    if (shadingModelId == SHADINGMODELID_UNLIT)
    #if defined(SSR_RESOLVE_HALF_RESOLUTION)
        return float4(0.0f, 0.0f, 0.0f, -1.0f); //the upsample ignores negative coverage, zero would read as a missing reflection
    #else
        return 0.0f;
    #endif

    float2 fullPixelPosition = float2(fullPixel) + 0.5f;
    receiver.Position = CalculateReconstructTranslatedWorldPosition(fullPixelPosition, receiver.Depth,
        View_ViewRectMin, View_ViewSizeAndInvSize, View_ScreenToTranslatedWorld);

    #if defined(ENABLE_STORM_WET_SURFACES)
        //storm rain directly overhead makes the surface wet and glossy (shared with every lighting/reflection pass).
        receiver.Roughness = ApplyStormWetRoughness(receiver.Roughness, GET_STORM_SURFACE_WETNESS(receiver.Position - View_PreViewTranslation, receiver.Normal));
    #endif

    receiver.Plane = SSRPyramidMakeReceiverPlane(receiver.Normal, receiver.Position,
        View_ViewRectMin, View_ViewSizeAndInvSize, View_ScreenToTranslatedWorld);

    uint traceWidth;
    uint traceHeight;
    SSRTrace.GetDimensions(traceWidth, traceHeight);
    uint traceTexelScale = SSRPyramidTexelScale(traceWidth, View_BufferSizeAndInvSize.x);

    //level 0 doubles as the sharp depth-aware upsample and the receiver's own hit distance.
    LevelSample baseSample = SampleLevel(0u, traceTexelScale, fullPixelPosition, receiver);
    float traceScale = (float)traceTexelScale;

    //contact hardening: short rays stay sharp, long rays on rough surfaces pick coarse levels.
    float3 viewDirection = normalize(View_TranslatedWorldCameraOrigin - receiver.Position);
    float grazingCosine = 1.0f - saturate(dot(receiver.ShadingNormal, viewDirection));
    float grazingSquared = grazingCosine * grazingCosine;
    float grazing = grazingSquared * grazingSquared * grazingCosine;
    float blurRoughness = receiver.Roughness * (1.0f - 0.25f * grazing);
    float rayDistance = baseSample.RayDistanceWeight > 1.0e-6f
        ? baseSample.RayDistance / baseSample.RayDistanceWeight
        : SSR_PYRAMID_MISS_RAY_DISTANCE;

    //footprint in full-resolution pixels; level k texels span traceScale * 2^k of them.
    float footprint = rayDistance * blurRoughness * blurRoughness * SSR_PYRAMID_FOOTPRINT_SCALE;
    float level = clamp(log2(max(footprint / traceScale, 1.0f)) + SSR_PYRAMID_LEVEL_BIAS, 0.0f, (float)SSR_PYRAMID_MAX_LEVEL);

    uint lowerLevel = (uint)floor(level);
    float levelBlend = level - (float)lowerLevel;

    //one downward walk serves both bracketing levels:
    //  lower chain: levels lowerLevel .. 1, each trusted by its confidence; untrusted share falls through to the
    //               next finer level, finally to level 0. It stops once less than 1e-3 remains.
    //  upper level: fallback(L + 1) = V(L + 1) * trust + fallback(L) * (1 - trust), so it reuses the lower chain
    //               instead of re-sampling every finer level.
    //
    //The walk is wave-uniform: the loop runs over the level index itself (fully unrolled, one fixed texture per
    //iteration) and each pixel joins the iterations it needs. A per-pixel loop with a texture switch made every wave
    //execute one switch case per distinct level among its pixels in every iteration (each a 9-load round trip); now a
    //wave pays once per distinct level, and an iteration no pixel of the wave needs is skipped entirely.
    bool sampleUpper = levelBlend > 1.0e-3f && lowerLevel < (uint)SSR_PYRAMID_MAX_LEVEL;
    int startLevel = (int)lowerLevel + (sampleUpper ? 1 : 0);
    float4 lowerChain = 0.0f;
    float remaining = 1.0f;
    bool lowerChainSettled = false;
    float4 upperValue = 0.0f;
    float upperTrust = 0.0f;

    [unroll]
    for (int current = SSR_PYRAMID_MAX_LEVEL; current >= 1; --current)
    {
        [branch]
        if (current <= startLevel && !lowerChainSettled)
        {
            LevelSample levelSample = SampleLevel((uint)current, traceTexelScale, fullPixelPosition, receiver);
            float trust = saturate(levelSample.Confidence * (1.0f / SSR_PYRAMID_CONFIDENCE_THRESHOLD));

            if ((uint)current > lowerLevel)
            {
                upperValue = levelSample.Value;
                upperTrust = trust;
            }
            else
            {
                lowerChain += levelSample.Value * (remaining * trust);
                remaining *= 1.0f - trust;
                lowerChainSettled = remaining <= 1.0e-3f;
            }
        }
    }

    float4 value = baseSample.Value;
    if (lowerLevel > 0u)
        value = lowerChainSettled ? lowerChain : lowerChain + baseSample.Value * remaining;

    if (sampleUpper)
        value = lerp(value, upperValue * upperTrust + value * (1.0f - upperTrust), levelBlend);

    if (value.a <= 1.0e-5f || !all(isfinite(value)))
        return 0.0f;

    return float4(value.rgb / value.a, saturate(value.a));
}
