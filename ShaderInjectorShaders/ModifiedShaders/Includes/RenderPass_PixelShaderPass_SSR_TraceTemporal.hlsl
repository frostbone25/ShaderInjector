//RenderPass_PixelShaderPass_SSR_TraceTemporal.hlsl

// Temporal filter at the SSR trace resolution (SSR_FILTERED_DOWNSCALE_FACTOR), right after the sharp trace and
// before the guided pyramid. The trace reads scene color, which still carries the game's own instability
// (stochastic transparency, TAA jitter); the pyramid's wide clusters would spread that flicker across the
// surface, so it is settled here first. A second temporal filter runs at full resolution after the resolve.
//
// Reprojection uses the shared Custom_PrePass_VelocityMips at the trace resolution. History taps are rejected by
// depth and normal, and clamped to the current 3x3 neighbourhood in premultiplied (radiance * coverage) space,
// so a reflection's coverage edge cannot ghost. Hit distance is accumulated with the radiance so the resolve's
// blur footprint stays stable too.
//
// Output: one packed R32G32B32A32_UINT texel (SSRTraceHistoryTexel in LibrarySSRPyramid.hlsl), which is both this
// pass's history and level 0 of the pyramid.

#include "ShaderIncludes.hlsl"
#include "LibraryPrePassVelocity.hlsl"
#include "LibrarySSRPyramid.hlsl"

//|||||||||||||||||||||||||||||||||| TEMPORAL SETTINGS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| TEMPORAL SETTINGS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| TEMPORAL SETTINGS ||||||||||||||||||||||||||||||||||

//forward the current trace and restart the history counter.

//disables the first smoothing pass, the one that happens before the reflections get blurred (mostly for testing)
//ON: slightly faster, but reflections flicker more
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Trace Temporal
//#define SSR_TRACE_TEMPORAL_DISABLE

//cap the effective frame count used to blend history.
//higher values settle scene-color flicker more but take longer to follow changes in the reflected scene.

//how many past frames get combined to smooth out the raw reflection
//HIGHER VALUES: calmer reflections, but they react slowly to changes
//LOWER VALUES: reacts quickly, but flickers more
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [1.0, 64.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Trace Temporal
#define SSR_TRACE_TEMPORAL_MAX_HISTORY 16.0

//minimum current-frame contribution after history settles. raise for faster response, 0 lets the frame count decide.

//how much of the newest frame always goes into the raw reflection (0 = decided automatically)
//HIGHER VALUES: reacts faster, but more flicker
//LOWER VALUES: smoother, but slower to react
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Trace Temporal
#define SSR_TRACE_TEMPORAL_MIN_ALPHA 0.05

//full-resolution displacement in pixels at which the motion fade reaches fast-motion retention.

//how fast things have to move (pixels per frame) before the raw reflection starts relying less on past frames
//HIGHER VALUES: stays smooth in faster movement, but can leave trails
//LOWER VALUES: gets rid of past frames sooner, less trailing
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.01, 128.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Trace Temporal
#define SSR_TRACE_TEMPORAL_MOTION_PIXELS 32.0

//fraction of the usual history blend retained at or above the fade distance. 0 fully fades history, 1 keeps it.

//how much of the past frames we still keep during fast movement, 0 is none and 1 is all of it
//HIGHER VALUES: smoother in motion, but reflections can leave trails
//LOWER VALUES: no trails, but more noise in motion
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Trace Temporal
#define SSR_TRACE_TEMPORAL_FAST_MOTION_RETENTION 0.5

//minimum world-depth difference at which a history tap fades out, in Unreal units (typically cm).

//how much the distance of a surface can change between frames before its old reflection gets thrown away, in cm units
//HIGHER VALUES: smoother, but old reflections can stick to other objects
//LOWER VALUES: cleaner, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Trace Temporal
#define SSR_TRACE_TEMPORAL_DEPTH_ABSOLUTE_THRESHOLD 2.0

//scale the fade-out distance by the expected previous world depth. use whichever tolerance is larger.

//same as SSR_TRACE_TEMPORAL_DEPTH_ABSOLUTE_THRESHOLD, but this one grows with distance from the camera (whichever one is larger gets used)
//HIGHER VALUES: smoother, but old reflections can stick to other objects
//LOWER VALUES: cleaner, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Trace Temporal
#define SSR_TRACE_TEMPORAL_DEPTH_RELATIVE_THRESHOLD 0.05

//history taps whose stored normal agrees less than this (dot product) are rejected; reflections flip with the normal.

//how similar the direction of a surface has to be to reuse its old reflection (1 = exactly the same)
//HIGHER VALUES: stricter, less trailing but more noise on bumpy surfaces
//LOWER VALUES: smoother, but reflections can smear
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Trace Temporal
#define SSR_TRACE_TEMPORAL_NORMAL_THRESHOLD 0.9

//expand the current neighbourhood range history is clamped to; larger values let more history through.

//how different an old reflection can be from the current one before it gets corrected
//HIGHER VALUES: smoother and calmer, but trails can appear
//LOWER VALUES: less trails, but more flicker
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR | Trace Temporal
#define SSR_TRACE_TEMPORAL_CLIP_EXPANSION 0.25

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||

Texture2D<float4> GBufferBTexture : register(t2, space0);
Texture2D<float4> DepthNormals : register(t6, space0);           //raw world normal RGB, device depth A
Texture2D<float4> SSRTrace : register(t8, space0);               //sharp trace: RGB radiance, A = hit distance (full-res pixels), 0 on miss
Texture2D<uint4> SSRPreviousHistory : register(t9, space0);      //this pass's own history, previous frame
Texture2D<float4> ReprojectionVelocity : register(t11, space0);  //Custom_PrePass_VelocityMips
Texture2D<float4> PreviousViewHistory : register(t12, space0);   //RenderPass_84:ViewHistory, last frame's view rectangle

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

struct TraceSample
{
    float4 Value;        //premultiplied: rgb = radiance * coverage, a = coverage
    float  RayDistance;  //full-resolution pixels, 0 on miss
};

TraceSample LoadCurrentTrace(int2 pixel, int2 traceSize)
{
    TraceSample result = (TraceSample)0;
    pixel = clamp(pixel, int2(0, 0), traceSize - 1);
    float4 trace = SSRTrace.Load(int3(pixel, 0));

    if (trace.a > 0.0f && all(isfinite(trace)))
    {
        result.Value = float4(max(trace.rgb, 0.0f), 1.0f);
        result.RayDistance = trace.a;
    }

    return result;
}

//trace texels covered by a view rectangle. trace texel p sits on full pixel viewMin + p*scale + scale/2, so dynamic
//resolution only shrinks how many texels hold the view; texels past that hold an older, larger frame.
int2 TraceViewExtent(ViewRectangle view, int traceScale, int2 traceSize)
{
    return clamp((int2)ceil(view.rectSize / (float)max(traceScale, 1)), int2(1, 1), traceSize);
}

//full-resolution pixel at the centre of a trace texel, matching the trace pass.
int2 TraceFullPixel(int2 tracePixel, int traceScale)
{
    int2 viewMin = (int2)View_ViewRectMin.xy;
    int2 viewMax = (int2)(View_ViewRectMin.xy + View_ViewSizeAndInvSize.xy) - 1;
    return clamp(viewMin + tracePixel * traceScale + traceScale / 2, viewMin, viewMax);
}

bool GatherHistory(
    float2 previousSceneUV,
    float expectedDeviceDepth,
    float3 currentNormal,
    int traceScale,
    int2 traceSize,
    int2 previousTraceExtent,
    out float4 historyValue,
    out float historyRayDistance,
    out float historyLength,
    out float historyCoverage)
{
    historyValue = 0.0f;
    historyRayDistance = 0.0f;
    historyLength = 0.0f;
    historyCoverage = 0.0f;

    //previous scene UV -> trace texel space (trace texel p is centred on full pixel viewMin + p*scale + scale/2).
    float2 previousFullPosition = previousSceneUV * View_BufferSizeAndInvSize.xy;
    float2 previousTracePosition = (previousFullPosition - View_ViewRectMin.xy - 0.5f - (float)(traceScale / 2)) / (float)traceScale;

    if (any(previousTracePosition < -0.5f) || any(previousTracePosition > (float2)previousTraceExtent - 0.5f))
        return false;

    int2 previousBase = (int2)floor(previousTracePosition);
    float2 previousFraction = previousTracePosition - (float2)previousBase;

    float expectedWorldDepth = DeviceDepthToWorldDepth(expectedDeviceDepth, View_InvDeviceZToWorldZTransform);

    if (!isfinite(expectedWorldDepth))
        return false;

    float depthTolerance = max(max(SSR_TRACE_TEMPORAL_DEPTH_ABSOLUTE_THRESHOLD,
        abs(expectedWorldDepth) * SSR_TRACE_TEMPORAL_DEPTH_RELATIVE_THRESHOLD), 1.0e-4f);
    float rayDistanceWeight = 0.0f;

    [unroll]
    for (int verticalOffset = 0; verticalOffset < 2; ++verticalOffset)
    {
        [unroll]
        for (int horizontalOffset = 0; horizontalOffset < 2; ++horizontalOffset)
        {
            int2 previousPixel = previousBase + int2(horizontalOffset, verticalOffset);

            if (any(previousPixel < 0) || any(previousPixel >= previousTraceExtent))
                continue;

            SSRTraceHistoryTexel candidate = SSRTraceHistoryUnpack(SSRPreviousHistory.Load(int3(previousPixel, 0)));

            if (candidate.Frames < 1.0f || candidate.Depth <= 0.0f ||
                !all(isfinite(candidate.Color)) || !isfinite(candidate.Coverage))
                continue;

            float2 axisWeight = lerp(1.0f - previousFraction, previousFraction, float2(horizontalOffset, verticalOffset));
            float candidateWeight = axisWeight.x * axisWeight.y;
            candidateWeight *= 1.0f - smoothstep(0.0f, depthTolerance, abs(candidate.Depth - expectedWorldDepth));
            candidateWeight *= smoothstep(SSR_TRACE_TEMPORAL_NORMAL_THRESHOLD, lerp(SSR_TRACE_TEMPORAL_NORMAL_THRESHOLD, 1.0f, 0.5f),
                                          dot(currentNormal, candidate.Normal));

            if (candidateWeight <= 0.0f)
                continue;

            float coverage = saturate(candidate.Coverage);
            historyValue += float4(max(candidate.Color, 0.0f) * coverage, coverage) * candidateWeight;
            historyLength += candidate.Frames * candidateWeight;
            historyCoverage += candidateWeight;

            if (candidate.RayDistance > 0.0f)
            {
                historyRayDistance += candidate.RayDistance * coverage * candidateWeight;
                rayDistanceWeight += coverage * candidateWeight;
            }
        }
    }

    if (historyCoverage <= 0.0f)
        return false;

    historyValue /= historyCoverage;
    historyLength /= historyCoverage;
    historyRayDistance = rayDistanceWeight > 1.0e-6f ? historyRayDistance / rayDistanceWeight : 0.0f;
    return true;
}

float4 ClipHistory(int2 pixel, int2 traceSize, float4 currentValue, float4 historyValue)
{
    float4 minimumValue = currentValue;
    float4 maximumValue = currentValue;

    [unroll]
    for (int verticalOffset = -1; verticalOffset <= 1; ++verticalOffset)
    {
        [unroll]
        for (int horizontalOffset = -1; horizontalOffset <= 1; ++horizontalOffset)
        {
            float4 candidateValue = LoadCurrentTrace(pixel + int2(horizontalOffset, verticalOffset), traceSize).Value;
            minimumValue = min(minimumValue, candidateValue);
            maximumValue = max(maximumValue, candidateValue);
        }
    }

    float4 allowance = max(maximumValue - minimumValue, maximumValue) * SSR_TRACE_TEMPORAL_CLIP_EXPANSION + 0.002f;
    return clamp(historyValue, max(minimumValue - allowance, 0.0f), maximumValue + allowance);
}

SSRTraceHistoryTexel MakeOutput(float4 premultiplied, float rayDistance, float frames, float3 normal, float depth)
{
    SSRTraceHistoryTexel output = SSRTraceHistoryEmpty();
    output.Coverage = saturate(premultiplied.a);
    output.Color = premultiplied.a > 1.0e-5f ? premultiplied.rgb / premultiplied.a : 0.0f;
    output.RayDistance = rayDistance;
    output.Frames = frames;
    output.Normal = normal;
    output.Depth = depth;
    return output;
}

//|||||||||||||||||||||||||||||||||| MAIN ||||||||||||||||||||||||||||||||||

uint4 main(VertexToFragment vertex) : SV_Target0
{
#if defined(GLOBAL_DISABLE_SSR)
    return SSRTraceHistoryPack(SSRTraceHistoryEmpty());
#endif

    uint traceWidth;
    uint traceHeight;
    SSRTrace.GetDimensions(traceWidth, traceHeight);
    int2 traceSize = int2(traceWidth, traceHeight);
    int2 pixel = int2(vertex.Position.xy);
    int traceScale = (int)SSRPyramidTexelScale(traceWidth, View_BufferSizeAndInvSize.x);
    uint traceMip = firstbithigh((uint)traceScale);

    //neighborhoods stay inside this frame's rendered texels; history taps inside last frame's.
    ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
    ViewRectangle previousView = LoadViewRectangle(PreviousViewHistory, currentView);
    int2 currentTraceExtent = TraceViewExtent(currentView, traceScale, traceSize);
    int2 previousTraceExtent = TraceViewExtent(previousView, traceScale, traceSize);

    if (any(pixel >= currentTraceExtent))
        return SSRTraceHistoryPack(SSRTraceHistoryEmpty());

    TraceSample current = LoadCurrentTrace(pixel, currentTraceExtent);

    //receiver geometry at the trace resolution, as the trace and the pyramid see it.
    int2 fullPixel = TraceFullPixel(pixel, traceScale);
    float4 currentGeometry = DepthNormals.Load(int3(fullPixel >> traceMip, traceMip));

    if (!all(isfinite(currentGeometry)) || currentGeometry.a <= 0.0f || currentGeometry.a > 1.0f ||
        dot(currentGeometry.xyz, currentGeometry.xyz) < 0.5f ||
        DecodeShadingModelID(GBufferBTexture.Load(int3(fullPixel, 0)).a) == SHADINGMODELID_UNLIT)
        return SSRTraceHistoryPack(SSRTraceHistoryEmpty());

    float3 currentNormal = normalize(currentGeometry.xyz);
    float currentDepth = DeviceDepthToWorldDepth(currentGeometry.a, View_InvDeviceZToWorldZTransform);
    SSRTraceHistoryTexel output = MakeOutput(current.Value, current.RayDistance, 1.0f, currentNormal, currentDepth);

    #if defined(SSR_TRACE_TEMPORAL_DISABLE)
        return SSRTraceHistoryPack(output);
    #endif

    uint historyWidth;
    uint historyHeight;
    SSRPreviousHistory.GetDimensions(historyWidth, historyHeight);

    //the injector provides zero history on first use and resize; the counter also rejects unwritten texels.
    if (View_CameraCut >= 0.5f || any(int2(historyWidth, historyHeight) != traceSize))
        return SSRTraceHistoryPack(output);

    float2 currentSceneUV = ((float2)fullPixel + 0.5f) * View_BufferSizeAndInvSize.zw;
    float3 velocity = LoadPrePassVelocity(ReprojectionVelocity, currentSceneUV, uint2(traceSize)).xyz;

    //the depth component is zero when the prepass couldn't project the pixel.
    if (!all(isfinite(velocity)) || velocity.z <= 0.0f || velocity.z > 1.0f)
        return SSRTraceHistoryPack(output);

    //the velocity spans both frames' rectangles; measure motion in view space so a resolution change isn't motion.
    float2 previousSceneUV = currentSceneUV - velocity.xy;
    float2 motionViewUV = ViewRectangleSceneUVToViewUV(currentView, currentSceneUV) - ViewRectangleSceneUVToViewUV(previousView, previousSceneUV);
    float motionPixels = length(motionViewUV * currentView.rectSize);
    float motionFactor = smoothstep(0.0f, max(SSR_TRACE_TEMPORAL_MOTION_PIXELS, 1.0e-4f), motionPixels);
    float historyConfidence = lerp(1.0f, saturate(SSR_TRACE_TEMPORAL_FAST_MOTION_RETENTION), motionFactor);

    if (!all(isfinite(previousSceneUV)) || any(previousSceneUV < 0.0f) || any(previousSceneUV > 1.0f))
        return SSRTraceHistoryPack(output);

    float4 historyValue;
    float historyRayDistance;
    float historyLength;
    float historyCoverage;

    if (!GatherHistory(previousSceneUV, velocity.z, currentNormal, traceScale, traceSize, previousTraceExtent,
                       historyValue, historyRayDistance, historyLength, historyCoverage))
        return SSRTraceHistoryPack(output);

    historyConfidence *= saturate(historyCoverage);

    //history is stored in the previous frame's exposure; radiance (not coverage) follows the exposure change.
    float currentPreExposure = GetPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);
    float previousPreExposure = GetPreviousPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreviousPreExposure, View_PreviousOneOverPreExposure);
    float exposureRatio = currentPreExposure / max(previousPreExposure, 1.0e-6f);

    if (!isfinite(exposureRatio) || exposureRatio <= 0.0f)
        return SSRTraceHistoryPack(output);

    historyValue.rgb *= exposureRatio;
    historyValue = ClipHistory(pixel, currentTraceExtent, current.Value, historyValue);

    float maximumHistory = max(SSR_TRACE_TEMPORAL_MAX_HISTORY, 1.0f);
    float cappedHistoryLength = min(historyLength, maximumHistory - 1.0f);
    float currentAlpha = max(rcp(cappedHistoryLength + 1.0f), saturate(SSR_TRACE_TEMPORAL_MIN_ALPHA));
    float historyBlend = (1.0f - currentAlpha) * historyConfidence;
    float accumulatedFrames = 1.0f + cappedHistoryLength * historyConfidence;

    float4 blended = lerp(current.Value, historyValue, historyBlend);

    //hit distance: blend where both frames hit, otherwise keep whichever is known.
    float rayDistance = current.RayDistance;
    if (historyRayDistance > 0.0f)
        rayDistance = current.RayDistance > 0.0f ? lerp(current.RayDistance, historyRayDistance, historyBlend) : historyRayDistance;

    output = MakeOutput(blended, rayDistance, accumulatedFrames, currentNormal, currentDepth);
    return SSRTraceHistoryPack(output);
}
