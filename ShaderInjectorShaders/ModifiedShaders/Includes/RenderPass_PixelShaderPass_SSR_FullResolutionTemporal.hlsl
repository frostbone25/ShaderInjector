//RenderPass_PixelShaderPass_SSR_FullResolutionTemporal.hlsl

// Final full-resolution temporal filter for the filtered SSR path, mirroring SSGI_FullResolutionTemporal.
// It runs on the resolved guided-pyramid reflection (the only temporal stage of the chain), reprojects with
// the shared Custom_PrePass_Velocity mips, validates each history tap against depth and normal, and clamps
// history to the current neighbourhood in premultiplied (radiance * coverage) space.
//
// Reflections reprojected with surface motion drag on mirror-like surfaces, so the history length is shorter
// there and grows with roughness, where the reflection is blurred and the drag is invisible.
//
// With SSR_RESOLVE_HALF_RESOLUTION the resolve holds one pixel of every 2x2 block, a different one each frame. The pixel that
// was filtered this frame blends in its exact value. The others get a depth-aware interpolation of their neighbours with a
// small weight: it fills new areas at once and hardly blurs what the exact values build up.
//
// Output: one packed R32G32B32A32_UINT history texel (fullscreen passes bind a single render target),
// see LibrarySSRTemporalHistory.hlsl. The SSR replacement pass decodes its radiance and coverage.

#include "ShaderIncludes.hlsl"
#include "LibraryPrePassVelocity.hlsl"
#include "LibrarySSRTemporalHistory.hlsl"
#include "LibrarySSRPyramid.hlsl"

//|||||||||||||||||||||||||||||||||| TEMPORAL SETTINGS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| TEMPORAL SETTINGS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| TEMPORAL SETTINGS ||||||||||||||||||||||||||||||||||

//forward the current resolved reflection and restart the history counter.

//disables the last smoothing pass of the filtered reflections (mostly for testing)
//ON: slightly faster, but reflections flicker and shimmer
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Full Resolution Temporal
//#define SSR_FULL_RES_TEMPORAL_DISABLE

//cap the effective frame count used to blend history on rough surfaces.
//higher values smooth shimmer but take longer to follow changes in the reflected scene.

//how many past frames get combined to smooth out the final reflection
//HIGHER VALUES: calmer reflections, but they react slowly to changes
//LOWER VALUES: reacts quickly, but shimmers more
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [1.0, 64.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Full Resolution Temporal
#define SSR_FULL_RES_TEMPORAL_MAX_HISTORY 16.0

//minimum current-frame contribution after history settles. raise for faster response, 0 lets the frame count decide.

//how much of the newest frame always goes into the final reflection (0 = decided automatically)
//HIGHER VALUES: reacts faster, but more flicker
//LOWER VALUES: smoother, but slower to react
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Full Resolution Temporal
#define SSR_FULL_RES_TEMPORAL_MIN_ALPHA 0.05

//full-resolution displacement in pixels at which the motion fade reaches fast-motion retention.

//how fast things have to move (pixels per frame) before the final reflection starts relying less on past frames
//HIGHER VALUES: stays smooth in faster movement, but can leave trails
//LOWER VALUES: gets rid of past frames sooner, less trailing
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.01, 128.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Full Resolution Temporal
#define SSR_FULL_RES_TEMPORAL_MOTION_PIXELS 32.0

//fraction of the usual history blend retained at or above the fade distance. 0 fully fades history, 1 keeps it.

//how much of the past frames we still keep during fast movement, 0 is none and 1 is all of it
//HIGHER VALUES: smoother in motion, but reflections can leave trails
//LOWER VALUES: no trails, but more noise in motion
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Full Resolution Temporal
#define SSR_FULL_RES_TEMPORAL_FAST_MOTION_RETENTION 0.5

//minimum world-depth difference at which a history tap fades out, in Unreal units (typically cm).

//how much the distance of a surface can change between frames before its old reflection gets thrown away, in cm units
//HIGHER VALUES: smoother, but old reflections can stick to other objects
//LOWER VALUES: cleaner, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Full Resolution Temporal
#define SSR_FULL_RES_TEMPORAL_DEPTH_ABSOLUTE_THRESHOLD 1.0

//scale the fade-out distance by the expected previous world depth. use whichever tolerance is larger.

//same as SSR_FULL_RES_TEMPORAL_DEPTH_ABSOLUTE_THRESHOLD, but this one grows with distance from the camera (whichever one is larger gets used)
//HIGHER VALUES: smoother, but old reflections can stick to other objects
//LOWER VALUES: cleaner, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Full Resolution Temporal
#define SSR_FULL_RES_TEMPORAL_DEPTH_RELATIVE_THRESHOLD 0.05

//history taps whose stored normal agrees less than this (dot product) are rejected; reflections flip with the normal.

//how similar the direction of a surface has to be to reuse its old reflection (1 = exactly the same)
//HIGHER VALUES: stricter, less trailing but more noise on bumpy surfaces
//LOWER VALUES: smoother, but reflections can smear
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Full Resolution Temporal
#define SSR_FULL_RES_TEMPORAL_NORMAL_THRESHOLD 0.9

//expand the current neighbourhood range history is clamped to; larger values let more history through.

//how different an old reflection can be from the current one before it gets corrected
//HIGHER VALUES: smoother and calmer, but trails can appear
//LOWER VALUES: less trails, but more flicker
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Full Resolution Temporal
#define SSR_FULL_RES_TEMPORAL_CLIP_EXPANSION 0.25

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||

Texture2D<float4> GBufferBTexture : register(t2, space0);
Texture2D<float4> GBufferETexture : register(t3, space0);
Texture2D<float4> DepthNormals : register(t6, space0);               //raw world normal RGB, device depth A
Texture2D<float4> SSRResolvedReflection : register(t8, space0);      //resolve: RGB radiance (unpremultiplied), A coverage; top-left quarter with SSR_RESOLVE_HALF_RESOLUTION
Texture2D<uint4> SSRPreviousHistory : register(t9, space0);         //this pass's own history, previous frame
Texture2D<float4> ReprojectionVelocity : register(t11, space0);      //Custom_PrePass_VelocityMips
Texture2D<float4> PreviousViewHistory : register(t12, space0);       //RenderPass_84:ViewHistory, last frame's view rectangle

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

struct VertexToFragment
{
    float4 Position : SV_Position;
};

//|||||||||||||||||||||||||||||||||| HELPERS ||||||||||||||||||||||||||||||||||

float ReflectionRoughness(int2 fullPixel)
{
    float4 gbufferB = GBufferBTexture.Load(int3(fullPixel, 0));
    uint shadingModelId = DecodeShadingModelID(gbufferB.a);
    float roughness = gbufferB.b;

    if (View_WetnessIntensity > 0.0f)
    {
        uint wetnessBits = ((uint)round(saturate(GBufferETexture.Load(int3(fullPixel, 0)).a) * 255.0f)) & 0x0fu;

        if (wetnessBits != 0u)
            roughness *= sqrt(1.0f - wetnessBits / 15.0f);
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

//premultiplied current reflection: rgb = radiance * coverage, a = coverage.
float4 LoadCurrentPremultiplied(int2 pixel)
{
    float4 reflection = SSRResolvedReflection.Load(int3(pixel, 0));

    if (!all(isfinite(reflection)))
        return 0.0f;

    float coverage = saturate(reflection.a);
    return float4(max(reflection.rgb, 0.0f) * coverage, coverage);
}

#if defined(SSR_RESOLVE_HALF_RESOLUTION)
//|||||||||||||||||||||||||||||||||| UPSAMPLE ||||||||||||||||||||||||||||||||||

//weight of an interpolated value next to an exact one, per axis. lower is sharper, higher fills in new areas more evenly.
static const float SSR_RESOLVE_INTERPOLATED_WEIGHT = 0.125f;

//mean weight a pixel receives per frame; scales the frame counts so that SSR_FULL_RES_TEMPORAL_MAX_HISTORY keeps its meaning.
static const float SSR_RESOLVE_MEAN_WEIGHT = 0.25f * (1.0f + SSR_RESOLVE_INTERPOLATED_WEIGHT) * (1.0f + SSR_RESOLVE_INTERPOLATED_WEIGHT);

struct UpsampledReflection
{
    float4 Value;   //premultiplied
    float4 Minimum; //range of the texels on this surface, for the history clamp
    float4 Maximum;
    float  Weight;  //0 = none of the texels lies on the receiver's surface
};

void AccumulateResolvedTexel(
    inout UpsampledReflection result, float4 reflection, float4 geometry, float2 texelPixelPosition, float spatial,
    SSRPyramidReceiverPlane plane, float planeScale, float3 receiverNormal)
{
    float depth = DeviceDepthToWorldDepth(geometry.a, View_InvDeviceZToWorldZTransform);
    float planeDistance = SSRPyramidReceiverPlaneDistance(plane, texelPixelPosition, depth);
    float normalCosine = dot(receiverNormal, geometry.xyz) * rsqrt(max(dot(geometry.xyz, geometry.xyz), 1.0e-8f));
    float similarity = SSRPyramidSimilarityFromPlane(planeDistance, planeScale, normalCosine);

    //negative coverage marks a texel without a lit receiver.
    if (!(similarity > 1.0e-6f) || geometry.a <= 0.0f || reflection.a < 0.0f || !all(isfinite(reflection)))
        return;

    float coverage = saturate(reflection.a);
    float4 value = float4(max(reflection.rgb, 0.0f) * coverage, coverage);
    result.Value += value * (spatial * similarity);
    result.Weight += spatial * similarity;
    result.Minimum = min(result.Minimum, value);
    result.Maximum = max(result.Maximum, value);
}

//the four texels around a pixel and their guides (the scene pixels they were filtered for this frame).
struct ResolvedTaps
{
    float2 Fraction;     //0 where the first texel is this very pixel, else 0.5
    float  SampleWeight; //1 for an exact value, less for an interpolated one
    int2   GuidePixels[4];
    float4 Reflections[4];
    float4 Geometries[4];
};

ResolvedTaps LoadResolvedTaps(int2 outputPixel, int2 rectangleMin, int2 rectangleMax)
{
    int2 jitter = SSRResolveJitter(View_StateFrameIndex);
    int2 offset = outputPixel - rectangleMin - jitter;
    int2 baseTexel = offset >> 1;
    int2 lastTexel = (rectangleMax - rectangleMin) / SSR_RESOLVE_SCALE;
    bool2 interpolated = (offset & 1) != 0;

    ResolvedTaps taps;
    taps.Fraction = 0.5f * float2(interpolated);
    taps.SampleWeight = (interpolated.x ? SSR_RESOLVE_INTERPOLATED_WEIGHT : 1.0f) * (interpolated.y ? SSR_RESOLVE_INTERPOLATED_WEIGHT : 1.0f);

    [unroll]
    for (int tap = 0; tap < 4; ++tap)
    {
        int2 texel = clamp(baseTexel + int2(tap & 1, tap >> 1), int2(0, 0), lastTexel);
        taps.GuidePixels[tap] = min(rectangleMin + texel * SSR_RESOLVE_SCALE + jitter, rectangleMax);
        taps.Reflections[tap] = SSRResolvedReflection.Load(int3(texel, 0));
        taps.Geometries[tap] = DepthNormals.Load(int3(taps.GuidePixels[tap], 0));
    }

    return taps;
}

//depth-aware upsample of the half-resolution resolve.
UpsampledReflection UpsampleResolvedReflection(ResolvedTaps taps, int2 outputPixel, int2 rectangleMin, int2 rectangleMax, float3 normal, float deviceDepth)
{
    UpsampledReflection result = (UpsampledReflection)0;
    result.Minimum = 65504.0f;

    float receiverDepth = DeviceDepthToWorldDepth(deviceDepth, View_InvDeviceZToWorldZTransform);
    float3 receiverPosition = CalculateReconstructTranslatedWorldPosition(float2(outputPixel) + 0.5f, receiverDepth,
        View_ViewRectMin, View_ViewSizeAndInvSize, View_ScreenToTranslatedWorld);
    SSRPyramidReceiverPlane plane = SSRPyramidMakeReceiverPlane(normal, receiverPosition,
        View_ViewRectMin, View_ViewSizeAndInvSize, View_ScreenToTranslatedWorld);
    float planeScale = SSRPyramidPlaneScale(receiverDepth, SSRPyramidToleranceLevel(SSR_RESOLVE_SCALE));

    [unroll]
    for (int tap = 0; tap < 4; ++tap)
    {
        float2 axisWeight = lerp(1.0f - taps.Fraction, taps.Fraction, float2(tap & 1, tap >> 1));
        AccumulateResolvedTexel(result, taps.Reflections[tap], taps.Geometries[tap], float2(taps.GuidePixels[tap]) + 0.5f,
            axisWeight.x * axisWeight.y, plane, planeScale, normal);
    }

    if (result.Weight <= 0.0f)
        return (UpsampledReflection)0;

    result.Value /= result.Weight;
    return result;
}
#endif

//|||||||||||||||||||||||||||||||||| HISTORY ||||||||||||||||||||||||||||||||||

bool GatherHistory(
    float2 previousSceneUV,
    float expectedDeviceDepth,
    float3 currentNormal,
    uint2 outputSize,
    int2 rectangleMin,
    int2 rectangleMax,
    out float4 historyValue,
    out float historyLength,
    out float historyCoverage)
{
    historyValue = 0.0f;
    historyLength = 0.0f;
    historyCoverage = 0.0f;

    float2 previousPixelPosition = previousSceneUV * (float2)outputSize - 0.5f;

    if (any(previousPixelPosition < (float2)rectangleMin - 0.5f) || any(previousPixelPosition > (float2)rectangleMax + 0.5f))
        return false;

    int2 previousPixelBase = (int2)floor(previousPixelPosition);
    float2 previousFraction = frac(previousPixelPosition);

    float expectedWorldDepth = DeviceDepthToWorldDepth(expectedDeviceDepth, View_InvDeviceZToWorldZTransform);

    if (!isfinite(expectedWorldDepth))
        return false;

    float depthTolerance = max(max(SSR_FULL_RES_TEMPORAL_DEPTH_ABSOLUTE_THRESHOLD,
        abs(expectedWorldDepth) * SSR_FULL_RES_TEMPORAL_DEPTH_RELATIVE_THRESHOLD), 1.0e-4f);

    //start all four packed history reads together, then validate the original coordinates below
    uint4 historyTaps[4];

    [unroll]
    for (int tap = 0; tap < 4; ++tap)
    {
        int2 pixel = previousPixelBase + int2(tap & 1, tap >> 1);
        historyTaps[tap] = SSRPreviousHistory.Load(int3(clamp(pixel, rectangleMin, rectangleMax), 0));
    }

    [unroll]
    for (int verticalOffset = 0; verticalOffset < 2; ++verticalOffset)
    {
        [unroll]
        for (int horizontalOffset = 0; horizontalOffset < 2; ++horizontalOffset)
        {
            int2 previousPixel = previousPixelBase + int2(horizontalOffset, verticalOffset);

            if (any(previousPixel < rectangleMin) || any(previousPixel > rectangleMax))
                continue;

            SSRTemporalHistoryTexel candidate = SSRTemporalHistoryUnpack(historyTaps[verticalOffset * 2 + horizontalOffset]);

            if (!all(isfinite(candidate.Color)) || !isfinite(candidate.DeviceDepth) || candidate.Frames < 1.0f ||
                candidate.DeviceDepth <= 0.0f || candidate.DeviceDepth > 1.0f)
                continue;

            float2 axisWeight = lerp(1.0f - previousFraction, previousFraction, float2(horizontalOffset, verticalOffset));
            float candidateWeight = axisWeight.x * axisWeight.y;

            float candidateWorldDepth = DeviceDepthToWorldDepth(candidate.DeviceDepth, View_InvDeviceZToWorldZTransform);
            candidateWeight *= 1.0f - smoothstep(0.0f, depthTolerance, abs(candidateWorldDepth - expectedWorldDepth));

            float normalAgreement = dot(currentNormal, candidate.Normal);
            candidateWeight *= smoothstep(SSR_FULL_RES_TEMPORAL_NORMAL_THRESHOLD, lerp(SSR_FULL_RES_TEMPORAL_NORMAL_THRESHOLD, 1.0f, 0.5f), normalAgreement);

            if (candidateWeight <= 0.0f)
                continue;

            //history is stored unpremultiplied like the resolve; blend in premultiplied space.
            float candidateCoverage = saturate(candidate.Color.a);
            historyValue += float4(max(candidate.Color.rgb, 0.0f) * candidateCoverage, candidateCoverage) * candidateWeight;
            historyLength += candidate.Frames * candidateWeight;
            historyCoverage += candidateWeight;
        }
    }

    if (historyCoverage <= 0.0f)
        return false;

    historyValue /= historyCoverage;
    historyLength /= historyCoverage;
    return true;
}

#if defined(SSR_RESOLVE_HALF_RESOLUTION)
float4 ClipHistory(UpsampledReflection current, float4 historyValue)
{
    float4 allowance = max(current.Maximum - current.Minimum, current.Maximum) * SSR_FULL_RES_TEMPORAL_CLIP_EXPANSION + 0.002f;
    return clamp(historyValue, max(current.Minimum - allowance, 0.0f), current.Maximum + allowance);
}
#else
float4 ClipHistory(int2 outputPixel, int2 rectangleMin, int2 rectangleMax, float4 currentValue, float4 historyValue)
{
    float4 minimumValue = currentValue;
    float4 maximumValue = currentValue;

    [unroll]
    for (int verticalOffset = -1; verticalOffset <= 1; ++verticalOffset)
    {
        [unroll]
        for (int horizontalOffset = -1; horizontalOffset <= 1; ++horizontalOffset)
        {
            //currentValue already initializes the range
            if (horizontalOffset == 0 && verticalOffset == 0)
                continue;

            int2 candidatePixel = clamp(outputPixel + int2(horizontalOffset, verticalOffset), rectangleMin, rectangleMax);
            float4 candidateValue = LoadCurrentPremultiplied(candidatePixel);
            minimumValue = min(minimumValue, candidateValue);
            maximumValue = max(maximumValue, candidateValue);
        }
    }

    float4 allowance = max(maximumValue - minimumValue, maximumValue) * SSR_FULL_RES_TEMPORAL_CLIP_EXPANSION + 0.002f;
    return clamp(historyValue, max(minimumValue - allowance, 0.0f), maximumValue + allowance);
}
#endif

float4 Unpremultiply(float4 value)
{
    if (value.a <= 1.0e-5f)
        return 0.0f;

    return float4(value.rgb / value.a, saturate(value.a));
}

//|||||||||||||||||||||||||||||||||| MAIN ||||||||||||||||||||||||||||||||||

uint4 main(VertexToFragment vertex) : SV_Target0
{
    SSRTemporalHistoryTexel output = SSRTemporalHistoryEmpty();

#if defined(GLOBAL_DISABLE_SSR)
    return SSRTemporalHistoryPack(output);
#endif

    int2 outputPixel = int2(vertex.Position.xy);
    uint outputWidth;
    uint outputHeight;
    DepthNormals.GetDimensions(outputWidth, outputHeight);
    uint2 outputSize = uint2(outputWidth, outputHeight);

    #if !defined(SSR_RESOLVE_HALF_RESOLUTION)
        float4 currentValue = LoadCurrentPremultiplied(outputPixel);
        output.Color = Unpremultiply(currentValue);
    #endif

    //the output follows the scene-buffer layout; dynamic resolution renders only the view rectangle inside it.
    ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
    int2 rectangleMin = ViewRectangleTexelMin(currentView, outputSize);
    int2 rectangleMax = ViewRectangleTexelMax(currentView, outputSize);

    if (any(outputPixel < rectangleMin) || any(outputPixel > rectangleMax))
        return SSRTemporalHistoryPack(output);

    float4 currentGeometry = DepthNormals.Load(int3(outputPixel, 0));

    #if defined(SSR_RESOLVE_HALF_RESOLUTION)
        //start these reads next to the receiver's own, so the upsample adds no round trip.
        ResolvedTaps resolvedTaps = LoadResolvedTaps(outputPixel, rectangleMin, rectangleMax);
        float2 currentSceneUV = ((float2)outputPixel + 0.5f) / (float2)outputSize;
        float3 velocity = LoadPrePassVelocity(ReprojectionVelocity, currentSceneUV, outputSize).xyz;
    #endif

    if (!all(isfinite(currentGeometry)) || currentGeometry.a <= 0.0f || currentGeometry.a > 1.0f ||
        dot(currentGeometry.xyz, currentGeometry.xyz) < 0.5f)
        return SSRTemporalHistoryPack(output);

    float3 currentNormal = normalize(currentGeometry.xyz);
    output.Normal = currentNormal;
    output.DeviceDepth = currentGeometry.a;
    output.Frames = 1.0f;

    #if defined(SSR_RESOLVE_HALF_RESOLUTION)
        UpsampledReflection upsampled = UpsampleResolvedReflection(resolvedTaps, outputPixel, rectangleMin, rectangleMax, currentNormal, currentGeometry.a);
        float4 currentValue = upsampled.Value;
        output.Color = Unpremultiply(currentValue);
        output.Frames = 1.0f + resolvedTaps.SampleWeight; //one plus the accumulated weight; below one reads as no history
    #endif

    #if defined(SSR_FULL_RES_TEMPORAL_DISABLE)
        return SSRTemporalHistoryPack(output);
    #endif

    uint historyWidth;
    uint historyHeight;
    SSRPreviousHistory.GetDimensions(historyWidth, historyHeight);

    //the injector provides zero history on first use and resize; the counter also rejects unwritten pixels.
    if (View_CameraCut >= 0.5f || any(uint2(historyWidth, historyHeight) != outputSize))
        return SSRTemporalHistoryPack(output);

    #if !defined(SSR_RESOLVE_HALF_RESOLUTION)
        float2 currentSceneUV = ((float2)outputPixel + 0.5f) / (float2)outputSize;
        float3 velocity = LoadPrePassVelocity(ReprojectionVelocity, currentSceneUV, outputSize).xyz;
    #endif

    //the depth component is zero when the prepass couldn't project the pixel.
    if (!all(isfinite(velocity)) || velocity.z <= 0.0f || velocity.z > 1.0f)
        return SSRTemporalHistoryPack(output);

    //the velocity spans both frames' rectangles; history taps stay inside last frame's, and motion is measured in view
    //space so a resolution change doesn't read as motion.
    float2 previousSceneUV = currentSceneUV - velocity.xy;
    ViewRectangle previousView = LoadViewRectangle(PreviousViewHistory, currentView);
    int2 previousRectangleMin = ViewRectangleTexelMin(previousView, outputSize);
    int2 previousRectangleMax = ViewRectangleTexelMax(previousView, outputSize);
    float motionPixels = ViewRectangleMotionTexels(currentView, ViewRectangleSceneUVToViewUV(currentView, currentSceneUV),
                                                   ViewRectangleSceneUVToViewUV(previousView, previousSceneUV), outputSize);
    float motionFactor = smoothstep(0.0f, max(SSR_FULL_RES_TEMPORAL_MOTION_PIXELS, 1.0e-4f), motionPixels);
    float historyConfidence = lerp(1.0f, saturate(SSR_FULL_RES_TEMPORAL_FAST_MOTION_RETENTION), motionFactor);

    if (!all(isfinite(previousSceneUV)) || any(previousSceneUV < 0.0f) || any(previousSceneUV > 1.0f))
        return SSRTemporalHistoryPack(output);

    float4 historyValue;
    float historyLength;
    float historyCoverage;

    if (!GatherHistory(previousSceneUV, velocity.z, currentNormal, outputSize, previousRectangleMin, previousRectangleMax,
                       historyValue, historyLength, historyCoverage))
        return SSRTemporalHistoryPack(output);

    historyConfidence *= saturate(historyCoverage);

    //history is stored in the previous frame's exposure; radiance (not coverage) follows the exposure change.
    float currentPreExposure = GetPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);
    float previousPreExposure = GetPreviousPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreviousPreExposure, View_PreviousOneOverPreExposure);
    float exposureRatio = currentPreExposure / max(previousPreExposure, 1.0e-6f);

    if (!isfinite(exposureRatio) || exposureRatio <= 0.0f)
        return SSRTemporalHistoryPack(output);

    historyValue.rgb *= exposureRatio;

    #if defined(SSR_RESOLVE_HALF_RESOLUTION)
        //thin features and silhouettes can miss their surface in all four texels of one frame, but get their own value within
        //four. keep the depth- and normal-checked history for such a pixel instead of blending in an empty reflection.
        if (upsampled.Weight <= 0.0f)
        {
            output.Color = Unpremultiply(historyValue);
            output.Frames = max(historyLength * historyConfidence, 1.0f);
            return SSRTemporalHistoryPack(output);
        }

        historyValue = ClipHistory(upsampled, historyValue);
    #else
        historyValue = ClipHistory(outputPixel, rectangleMin, rectangleMax, currentValue, historyValue);
    #endif

    //shorter history on mirror-like receivers, the full cap once the reflection is blurred enough to hide drag.
    float roughness = ReflectionRoughness(outputPixel);
    //float roughnessBlend = saturate(roughness / max(SSR_FULL_RES_TEMPORAL_ROUGHNESS_FOR_MAX_HISTORY, 1.0e-3f));
    //float maximumHistory = max(lerp(SSR_FULL_RES_TEMPORAL_MIRROR_MAX_HISTORY, SSR_FULL_RES_TEMPORAL_MAX_HISTORY, roughnessBlend), 1.0f);

    float maximumHistory = SSR_FULL_RES_TEMPORAL_MAX_HISTORY;

    #if defined(SSR_RESOLVE_HALF_RESOLUTION)
        float sampleWeight = resolvedTaps.SampleWeight;
        float cappedHistoryLength = min(max(historyLength - 1.0f, 0.0f), (maximumHistory - 1.0f) * SSR_RESOLVE_MEAN_WEIGHT);
        float currentAlpha = max(sampleWeight / (cappedHistoryLength + sampleWeight),
            saturate(SSR_FULL_RES_TEMPORAL_MIN_ALPHA * sampleWeight / SSR_RESOLVE_MEAN_WEIGHT));
    #else
        float sampleWeight = 0.0f;
        float cappedHistoryLength = min(historyLength, maximumHistory - 1.0f);
        float currentAlpha = max(rcp(cappedHistoryLength + 1.0f), saturate(SSR_FULL_RES_TEMPORAL_MIN_ALPHA));
    #endif

    float historyBlend = (1.0f - currentAlpha) * historyConfidence;
    float accumulatedFrames = 1.0f + sampleWeight + cappedHistoryLength * historyConfidence;

    output.Color = Unpremultiply(lerp(currentValue, historyValue, historyBlend));
    output.Frames = accumulatedFrames;
    return SSRTemporalHistoryPack(output);
}
