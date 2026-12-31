//RenderPass_PixelShaderPass_SSR_Trace.hlsl

// Sharp DDA SSR trace at the filtered-SSR resolution (SSR_FILTERED_DOWNSCALE_FACTOR, any power of two).
// Reflector data uses the depth/normal mip matching the trace resolution; ray hit tests still use exact
// full-resolution depth. RGB is pre-exposed radiance; A is hit distance in full-resolution pixels (0 = miss).

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//|||||||||||||||||||||||||||||||||| CONFIGURATION - SSR MAIN ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SSR MAIN ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SSR MAIN ||||||||||||||||||||||||||||||||||

//Maximum number of screen-space DDA cells visited by one reflection ray.
//Longer rays automatically increase their pixel stride so the complete ray still gets tested.

//(SSR_FILTERED_ENABLE ONLY)
//max number of steps each reflection ray takes to find something to reflect
//HIGHER VALUES: finds thin objects and things far away more reliably, but slower
//LOWER VALUES: faster, but small things can be missing in reflections
//
//PERFORMANCE IMPACT: High
//[CONFIG TYPE]: int
//[CONFIG DEFAULT]: 128
//[CONFIG RANGE]: [16, 512]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
#define SSR_DDA_MAX_STEPS 128

//Minimum number of full-resolution screen pixels crossed per DDA step.
//1.0 visits every pixel on rays that fit within SSR_DDA_MAX_STEPS.

//(SSR_FILTERED_ENABLE ONLY)
//how many pixels a reflection ray moves with each step
//HIGHER VALUES: faster on short rays, but thin objects can get skipped
//LOWER VALUES: most precise, 1 checks every single pixel
//
//PERFORMANCE IMPACT: Low
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
//[CONFIG RANGE]: [1.0, 8.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
#define SSR_DDA_PIXEL_STRIDE 1.0

//SSR can hit sky pixels instead of skipping out on them and provide their reflection.
//this can improve the quality significantly allowing the original sky reflections (which usually are provided by cubemap reflections, but the mod supresses due to specular light leak issues) 
//to come back in full intensity and more accurately than the original fallback cubemaps.

//SSR can hit the sky instead of skipping it, so water and wet ground reflect the actual sky instead of a cubemap of it
//this can improve the quality significantly
//OFF: the sky is missing in these reflections, and surfaces can look too dark
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
#define SSR_HIT_SKY

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointClampedSampler : register(s0);

Texture3D<float4> View_SpatiotemporalBlueNoiseVolumeTexture : register(t0);

Texture2D<float4> GBufferATexture : register(t1); //R10G10B10A2_UNORM (no mips)
Texture2D<float4> GBufferBTexture : register(t2); //B8G8R8A8_TYPELESS (no mips)
Texture2D<float4> GBufferETexture : register(t3); //B8G8R8A8_TYPELESS (no mips)
Texture2D<float4> GBufferVelocityTexture : register(t4);
Texture2D<float4> SceneDepthTexture : register(t5); //D32S8_TYPELESS (no mips)
Texture2D<float4> DepthNormals : register(t6); //Shared RGBA16F; raw normal RGB, device depth A.
Texture2D<float4> SceneColor : register(t8); // Injector-owned scene-color mip chain.
//R16_FLOAT copy of DepthNormals.a at full resolution (GameVersion1005_SSR_TraceDepth, RenderPass_146): identical values,
//a quarter of the bytes per DDA step.
Texture2D<float> TraceDepth : register(t9);
//Retained at t7 for binding-layout compatibility; the DDA path uses full-resolution depth.
Texture2D<float4> HZB : register(t7);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//NOTE TO SELF: these global cbuffers are pretty unique for basically all shaders, so these need to remain locally defined
cbuffer _Globals : register(b0) 
{
	int bSceneLightingChannelsValid : packoffset(c0.x);
	float4 SSRParams : packoffset(c1.x);

#if defined(GAME_VERSION_1_0_0_3)
	//present in the 1.0.0.3 layout even though the optimized original shader does not consume it. 
	//its insertion shifts every following SSR parameter.
	float PrevSceneColorPreExposureCorrection : packoffset(c2.x);
	float4 HZBUvFactorAndInvFactor : packoffset(c3.x);
	float4 PrevScreenPositionScaleBias : packoffset(c4.x);
	float4 PreviousViewRectangleContext : packoffset(c5.x);
#else
	float4 HZBUvFactorAndInvFactor : packoffset(c2.x);
	float4 PrevScreenPositionScaleBias : packoffset(c3.x);
	float4 PreviousViewRectangleContext : packoffset(c4.x);
#endif

};

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

struct VertexToFragment 
{
	float4 Position : SV_Position;
	float2 UV : TEXCOORD0;
};

//trace resolution relative to the scene buffer: 1 << gTraceMip full-resolution pixels per trace pixel.
//set once in main from the screen-space UV derivative, because the downscale factor is a configuration property.
static uint gTraceMip = 1u;

struct SurfaceData
{
    float3 translatedWorldPosition;
    float3 translatedWorldPositionNoOffset;
    float3 normal;
    float  roughness;
    uint   shadingModelId;
    float  linearDepth;
};

struct ScreenRay
{
    float3 startNdc;
    float3 deltaNdc;
    float  depthThickness;
};

struct TraceResult
{
    float2 hitNdc;
    float  deviceZ;
    float  confidence;

    //1 when the result represents the depth-clear sky rather than geometry.
    //keeping this separate from deviceZ avoids reconstructing world position from a near-zero/infinite reversed-Z depth.
    float  skyHit;
};

//||||||||||||||||||||||||||||||| GBUFFER |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| GBUFFER |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| GBUFFER |||||||||||||||||||||||||||||||

SurfaceData DecodeSurface(float2 pixelPosition, int2 pixelCoordinate, float4 gbufferB)
{
    SurfaceData surface;

    float4 depthNormal = DepthNormals.Load(int3(pixelCoordinate >> gTraceMip, gTraceMip));
    float deviceZ = depthNormal.a;

    surface.shadingModelId = DecodeShadingModelID(gbufferB.a);
    surface.normal = depthNormal.xyz;
    surface.linearDepth = DeviceDepthToWorldDepth(deviceZ, View_InvDeviceZToWorldZTransform);
    surface.translatedWorldPosition = CalculateReconstructTranslatedWorldPosition(pixelPosition, surface.linearDepth, View_ViewRectMin, View_ViewSizeAndInvSize, View_ScreenToTranslatedWorld);
    surface.roughness = gbufferB.b;

    if (View_WetnessIntensity > 0.0f)
    {
        float4 gbufferE = GBufferETexture.Load(int3(pixelCoordinate, 0));
        uint customBlendBits = ((uint)round(saturate(gbufferE.a) * 255.0f)) & 0x0fu;

        if (customBlendBits != 0u)
        {
            float customBlend = customBlendBits / 15.0f;
            surface.roughness *= sqrt(1.0f - customBlend);
            surface.normal = normalize(lerp(surface.normal, DecodeUnitVector(gbufferE.xyz), customBlend));
        }
    }

    if (surface.shadingModelId == SHADINGMODELID_PREINTEGRATED_SKIN)
        surface.roughness *= 0.93655f;
    else if (surface.shadingModelId == SHADINGMODELID_HAIR)
        surface.roughness = 0.48f;

    #if defined(ENABLE_STORM_WET_SURFACES)
        //storm rain directly overhead makes the surface wet and glossy (shared with every lighting/reflection pass).
        surface.roughness = ApplyStormWetRoughness(surface.roughness, GET_STORM_SURFACE_WETNESS(surface.translatedWorldPosition - View_PreViewTranslation, surface.normal));
    #endif

    #if defined(GLOBAL_DEBUG_ROUGHNESS_OVERRIDE)
        surface.roughness = GLOBAL_DEBUG_ROUGHNESS_OVERRIDE_VALUE;
    #endif

    //same position without the matrix translation, used by hit-distance logic.
    float2 viewNdc;
    viewNdc.x = (pixelPosition.x - View_ViewRectMin.x) * View_ViewSizeAndInvSize.z * 2.0f - 1.0f;
    viewNdc.y = 1.0f - (pixelPosition.y - View_ViewRectMin.y) * View_ViewSizeAndInvSize.w * 2.0f;
    surface.translatedWorldPositionNoOffset = mul(float4(surface.linearDepth * float3(viewNdc, 1.0f), 0.0f), View_ScreenToTranslatedWorld).xyz;

    return surface;
}

//||||||||||||||||||||||||||||||| SSR TRACE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SSR TRACE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SSR TRACE |||||||||||||||||||||||||||||||

ScreenRay BuildScreenRay(SurfaceData surface, float3 traceDirection)
{
    ScreenRay ray = (ScreenRay)0;

    //A position uses w=1 while a direction uses w=0.  Transforming both lets us
    //construct the complete projected ray without inventing a world-space endpoint.
    float4 startClip = mul(float4(surface.translatedWorldPosition, 1.0f),
                           View_TranslatedWorldToClip);
    float4 directionClip = mul(float4(traceDirection, 0.0f),
                               View_TranslatedWorldToClip);

    if (startClip.w <= 1.0e-6f)
        return ray;

    float inverseStartW = rcp(startClip.w);
    float3 unbiasedStartNdc = startClip.xyz * inverseStartW;
    ray.startNdc = unbiasedStartNdc;
    ray.startNdc.z += 0.05f * inverseStartW;

    float3 projectedEndNdc;

    if (directionClip.w > 1.0e-6f)
    {
        //For a ray travelling deeper into the view, clip.xyz / clip.w tends to
        //directionClip.xyz / directionClip.w.  This is its exact screen-space point
        //at infinity and therefore its maximum possible projected coverage.
        projectedEndNdc = directionClip.xyz / directionClip.w;
    }
    else
    {
        //A parallel or camera-facing ray has no forward point at infinity.  Its NDC
        //path is still a straight line.  Extend that line beyond the viewport; the
        //screen-edge clip below reduces it to the first visible boundary.
        float3 projectiveDirection = directionClip.xyz * startClip.w -
                                     startClip.xyz * directionClip.w;
        float screenDirectionMagnitude = max(abs(projectiveDirection.x),
                                             abs(projectiveDirection.y));

        if (screenDirectionMagnitude <= 1.0e-8f)
            return ray;

        float extensionScale = 4.0f / screenDirectionMagnitude;
        projectedEndNdc = unbiasedStartNdc + projectiveDirection * extensionScale;
    }

    float3 unclippedDelta = projectedEndNdc - ray.startNdc;

    //Clip the projected segment against the NDC rectangle.  The guarded per-axis
    //division also keeps nearly vertical, horizontal, and zero-length rays finite.
    float2 boundary = float2(unclippedDelta.x >= 0.0f ? 1.0f : -1.0f,
                             unclippedDelta.y >= 0.0f ? 1.0f : -1.0f);
    float2 axisTime = float2(
        abs(unclippedDelta.x) > 1.0e-6f ?
            (boundary.x - ray.startNdc.x) / unclippedDelta.x : 1.0f,
        abs(unclippedDelta.y) > 1.0e-6f ?
            (boundary.y - ray.startNdc.y) / unclippedDelta.y : 1.0f);
    float clipScale = saturate(min(1.0f, min(axisTime.x, axisTime.y)));
    ray.deltaNdc = unclippedDelta * clipScale;

    //The local slab thickness in TraceScreenSpaceDDA is this total device-depth
    //change multiplied by one DDA interval.  Keep a small floor for nearly
    //constant-depth rays.
    ray.depthThickness = max(abs(ray.deltaNdc.z), 1.0e-4f);
    ray.depthThickness *= 10.0f;

    return ray;
}

TraceResult TraceScreenSpaceDDA(ScreenRay ray)
{
    TraceResult result = (TraceResult)0;

    //Convert the projected ray to view-local full-resolution pixel coordinates.
    //DDA permutes X/Y for steep rays so each iteration advances along the dominant axis.
    float2 viewSize = View_ViewSizeAndInvSize.xy;
    int2 viewMin = (int2)View_ViewRectMin.xy;
    int2 viewMax = (int2)(View_ViewRectMin.xy + viewSize) - 1;
    float2 startPixel = float2(ray.startNdc.x * 0.5f + 0.5f, 0.5f - ray.startNdc.y * 0.5f) * viewSize;
    float2 endNdc = ray.startNdc.xy + ray.deltaNdc.xy;
    float2 endPixel = float2(endNdc.x * 0.5f + 0.5f, 0.5f - endNdc.y * 0.5f) * viewSize;

    float2 pixelDelta = endPixel - startPixel;

    //the dominant axis sets the step count; positions are interpolated per component, so no axis permutation is needed.
    float majorAxisLength = max(abs(pixelDelta.x), abs(pixelDelta.y));

    if (majorAxisLength < 1.0e-4f)
        return result;

    //Keep the entire clipped ray inside the fixed loop budget.  Most short rays retain a
    //one-pixel stride; only long rays become coarser.
    float pixelStride = max(SSR_DDA_PIXEL_STRIDE, majorAxisLength / (float)SSR_DDA_MAX_STEPS);
    float parameterStep = min(pixelStride / majorAxisLength, 1.0f);
    uint stepCount = min((uint)ceil(majorAxisLength / pixelStride), (uint)SSR_DDA_MAX_STEPS);
    float stepDepthThickness = max(1.0e-6f, ray.depthThickness * parameterStep);
    float invDeltaZ = abs(ray.deltaNdc.z) > 1.0e-6f ? rcp(ray.deltaNdc.z) : 0.0f;

    //scene-buffer pixel of the ray start; clamping the float position and truncating it equals clamping its floor, because
    //the view rectangle is integral.
    float2 startScenePixel = startPixel + View_ViewRectMin.xy;
    float2 scenePixelMin = float2(viewMin);
    float2 scenePixelMax = float2(viewMax);

    //The march is latency-bound: one dependent depth fetch per step. Steps are therefore fetched in batches of
    //SSR_DDA_BATCH independent loads (all in flight together) and then tested in order, so the first hit is exactly
    //the one the step-by-step loop finds; at most SSR_DDA_BATCH - 1 fetches past it are wasted.
    //Step k (from 0) sits at parameter min((k + 1) * parameterStep, 1), so the ray's source texel is never resampled.
    static const uint SSR_DDA_BATCH = 8u;

    [loop]
    for (uint batchStart = 0u; batchStart < stepCount; batchStart += SSR_DDA_BATCH)
    {
        float batchParameter[SSR_DDA_BATCH];
        float batchDepth[SSR_DDA_BATCH];
        float firstParameter = float(batchStart + 1u) * parameterStep;

        [unroll]
        for (uint fetch = 0u; fetch < SSR_DDA_BATCH; ++fetch)
        {
            batchParameter[fetch] = min(firstParameter + float(fetch) * parameterStep, 1.0f);
            float2 samplePixel = clamp(startScenePixel + pixelDelta * batchParameter[fetch], scenePixelMin, scenePixelMax);
            batchDepth[fetch] = TraceDepth.Load(int3(int2(samplePixel), 0));
        }

        //one bit per step whose depth lies inside the ray's thickness interval, (ray, ray + 2 * thickness).
        uint hitMask = 0u;

        [unroll]
        for (uint test = 0u; test < SSR_DDA_BATCH; ++test)
        {
            float rayDeviceZ = ray.startNdc.z + batchParameter[test] * ray.deltaNdc.z;
            bool crossesSurface = abs(batchDepth[test] - rayDeviceZ - stepDepthThickness) < stepDepthThickness;

            #if !defined(SSR_HIT_SKY)
                crossesSurface = crossesSurface && batchDepth[test] != 0.0f;
            #endif

            hitMask |= crossesSurface ? (1u << test) : 0u;
        }

        //the last fetch batch can extend past the clipped ray
        uint remainingSteps = stepCount - batchStart;
        if (remainingSteps < SSR_DDA_BATCH)
            hitMask &= (1u << remainingSteps) - 1u;

        [branch]
        if (hitMask != 0u)
        {
            //only the earliest hit is refined: rebuild its interval and read its depth again instead of carrying both
            //through every test.
            uint hitStep = batchStart + firstbitlow(hitMask);
            float intervalStart = float(hitStep) * parameterStep;
            float intervalEnd = min(float(hitStep + 1u) * parameterStep, 1.0f);
            float2 hitPixel = clamp(startScenePixel + pixelDelta * intervalEnd, scenePixelMin, scenePixelMax);
            float hitDepth = TraceDepth.Load(int3(int2(hitPixel), 0));
            float hitParameter = intervalEnd;

            if (hitDepth != 0.0f && invDeltaZ != 0.0f)
            {
                float solvedParameter = (hitDepth - ray.startNdc.z) * invDeltaZ;
                hitParameter = clamp(solvedParameter, intervalStart, intervalEnd);
            }

            result.hitNdc = ray.startNdc.xy + hitParameter * ray.deltaNdc.xy;
            result.deviceZ = ray.startNdc.z + hitParameter * ray.deltaNdc.z;
            result.skyHit = 0.0f;

            if (hitDepth == 0.0f)
            {
                result.deviceZ = 0.0f;
                result.skyHit = 1.0f;
            }

            result.confidence = 1.0f;

            return result;
        }
    }

    #if defined(SSR_HIT_SKY)
        //The DDA loop can terminate on a geometry miss at its end boundary.
        //if the ray reaches or passes DeviceZ == 0 in that final interval, return the exact far-plane NDC as a sky candidate.
        //the resolver validates the actual SceneDepth texel before accepting its SceneColor.
        if (ray.deltaNdc.z < 0.0f)
        {
            float farPlaneTime = ray.startNdc.z / -ray.deltaNdc.z;

            if (farPlaneTime >= 0.0f && farPlaneTime <= 1.0f)
            {
                result.hitNdc = ray.startNdc.xy + farPlaneTime * ray.deltaNdc.xy;
                result.deviceZ = 0.0f;
                result.skyHit = 1.0f;
                result.confidence = 1.0f;
                return result;
            }
        }
    #endif

    return result;
}

//||||||||||||||||||||||||||||||| SSR HISTORY / TEMPORAL BLENDING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SSR HISTORY / TEMPORAL BLENDING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SSR HISTORY / TEMPORAL BLENDING |||||||||||||||||||||||||||||||

int2 GetVelocityPixel(float2 hitNdc)
{
    float2 bufferUv = hitNdc * View_ScreenPositionScaleBias.xy + View_ScreenPositionScaleBias.wz;
    int2 pixel = (int2)(bufferUv * View_BufferSizeAndInvSize.xy);
    int2 viewMin = (int2)View_ViewRectMin.xy;
    int2 viewMax = (int2)(View_ViewRectMin.xy + View_ViewSizeAndInvSize.xy) - 1;
    return clamp(pixel, viewMin, viewMax);
}

float2 GetScreenMotion(float2 hitNdc, float hitDeviceZ)
{
    float2 encodedVelocity = GBufferVelocityTexture.Load(int3(GetVelocityPixel(hitNdc), 0)).xy;

    if (encodedVelocity.x != 0.0f)
        return clamp((encodedVelocity - 0.500008f) * 4.00018f, -2.0f, 2.0f);

    float4 previousClip = mul(float4(hitNdc, hitDeviceZ, 1.0f), View_ClipToPrevClip);
    float2 previousNdc = previousClip.xy * rcp(previousClip.w);
    return hitNdc - previousNdc;
}

float2 FoldNdcAtScreenEdges(float2 ndc)
{
    float2 folded;

    folded.x = (ndc.x > 1.0f) ? (2.0f - ndc.x) : (ndc.x < -1.0f) ? (-2.0f - ndc.x) : ndc.x;
    folded.y = (ndc.y > 1.0f) ? (2.0f - ndc.y) : (ndc.y < -1.0f) ? (-2.0f - ndc.y) : ndc.y;

    return clamp(folded, -1.0f, 1.0f);
}

float ComputePreviousScreenFade(float2 previousNdc)
{
    //abs(clamp(x, -1, 1) - x) == max(abs(x) - 1, 0).
    float2 outsideNdc = max(abs(previousNdc) - 1.0f, 0.0f);
    float2 edgePenalty = saturate(outsideNdc * 2.5f - 4.0f);
    return max(0.0f, 1.0f - dot(edgePenalty, edgePenalty));
}

float3 LoadPreviousSceneColor(float2 previousNdc, float previousPreExposureInverse)
{
    float2 foldedNdc = FoldNdcAtScreenEdges(previousNdc);
    float2 previousUv = foldedNdc * PrevScreenPositionScaleBias.xy + PrevScreenPositionScaleBias.zw;

    uint sceneColorWidth;
    uint sceneColorHeight;
    SceneColor.GetDimensions(sceneColorWidth, sceneColorHeight);

    int2 rectMin = (int2)PreviousViewRectangleContext.xy;
    int2 rectMax = (int2)(PreviousViewRectangleContext.xy + PreviousViewRectangleContext.zw) - 1;
    int2 pixel = (int2)(previousUv * float2(sceneColorWidth, sceneColorHeight));
    pixel = clamp(pixel, rectMin, rectMax);

    // The scene-color mip matching the trace footprint keeps the trace from aliasing while
    // the DDA ray and depth hit remain sharp. It also integrates some of the
    // game's stochastic transparency before temporal accumulation.
    float3 history = SceneColor.Load(int3(pixel >> gTraceMip, gTraceMip)).rgb;
    return min(history, 65504.0f) * previousPreExposureInverse;
}

//||||||||||||||||||||||||||||||| MAIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| MAIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| MAIN |||||||||||||||||||||||||||||||

float4 main(VertexToFragment vertex) : SV_Target0
{
	#if defined(GLOBAL_DISABLE_SSR)
		return float4(0, 0, 0, 0);
	#endif

    float preExposure = GetPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);
    float preExposureInverse = GetOneOverPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);
    float previousPreExposure = GetPreviousPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreviousPreExposure, View_PreviousOneOverPreExposure);
    float previousPreExposureInverse = GetPreviousOneOverPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreviousPreExposure, View_PreviousOneOverPreExposure);

    // The output viewport is downscaled; game depth/material/velocity remain full-sized.
    // ddx(uv) is one over the output width, so buffer width * ddx(uv) is the trace downscale factor.
    float traceScaleEstimate = View_BufferSizeAndInvSize.x * abs(ddx(vertex.UV.x));
    gTraceMip = (uint)clamp(round(log2(max(traceScaleEstimate, 1.0f))), 0.0f, 4.0f);
    int traceScale = 1 << gTraceMip;

    // Sample the center of the corresponding traceScale x traceScale source block.
    int2 pixelCoordinate = (int2)View_ViewRectMin.xy + int2(vertex.Position.xy) * traceScale + traceScale / 2;
    pixelCoordinate = clamp(pixelCoordinate, (int2)View_ViewRectMin.xy,
        (int2)(View_ViewRectMin.xy + View_ViewSizeAndInvSize.xy) - 1);
    float2 pixelPosition = float2(pixelCoordinate) + 0.5f;

    //decode the shading model first so unlit pixels avoid the rest of the pass.
    float4 gbufferB = GBufferBTexture.Load(int3(pixelCoordinate, 0));
    uint shadingModelId = DecodeShadingModelID(gbufferB.a);

    if (shadingModelId == SHADINGMODELID_UNLIT)
        return float4(0, 0, 0, 0);

    SurfaceData surface = DecodeSurface(pixelPosition, pixelCoordinate, gbufferB);
    float3 viewDirection = normalize(View_TranslatedWorldCameraOrigin - surface.translatedWorldPosition);
    float roughnessSquared = surface.roughness * surface.roughness;

    //RGB: historyColor
    //A: confidence
    float4 reflectionRay = float4(0, 0, 0, 0);

    // Always trace the geometric mirror ray; roughness only controls the
    // later A-trous footprint, never the traced direction.
    float3 traceDirection = reflect(-viewDirection, surface.normal);

    ScreenRay ray = BuildScreenRay(surface, traceDirection);
    TraceResult trace = TraceScreenSpaceDDA(ray);

    #if defined(SSR_HIT_SKY)
        //with an infinite reversed-Z projection, DeviceZ approaches zero without crossing it. 
        //a miss can still be the visible sky: project the reflection direction (a position with w = 0) to its screen-space point at infinity.
        if (trace.confidence <= 0.0f)
        {
            float4 directionClip = mul(float4(traceDirection, 0.0f), View_TranslatedWorldToClip);
            bool travelsDeeperIntoView = directionClip.w > 1.0e-6f;

            if (travelsDeeperIntoView)
            {
                float2 skyNdc = directionClip.xy / directionClip.w;
                bool skyDirectionIsOnScreen = all(abs(skyNdc) <= 1.0f);

                if (skyDirectionIsOnScreen)
                {
                    trace.hitNdc = skyNdc;
                    trace.deviceZ = 0.0f;
                    trace.skyHit = 1.0f;
                    trace.confidence = 1.0f;
                }
            }
        }
    #endif

    if (trace.confidence <= 0.0f)
        return reflectionRay;

    float2 hitNdc = trace.hitNdc;
    bool skyHit = trace.skyHit > 0.5f;
    float hitDistanceSquared = 0.0f;

    //The guided pyramid resolve uses this projected distance (full-resolution pixels) to set
    //its blur footprint. A small positive floor distinguishes a valid near
    //hit from a miss, whose alpha remains exactly zero.
    float2 rayDeltaPixels = (hitNdc - ray.startNdc.xy) *
        (View_ViewSizeAndInvSize.xy * 0.5f);
    float rayDistancePixels = max(length(rayDeltaPixels), 1.0f / 1024.0f);

    if (skyHit)
    {
        //Verify the full-resolution depth texel before using the corresponding SceneColor as sky.
        int2 skyPixel = GetVelocityPixel(hitNdc);
        float skyDepth = TraceDepth.Load(int3(skyPixel, 0));

        if (skyDepth != 0.0f)
            return reflectionRay;
    }
    else
    {
        float3 hitPositionNoOffset = ReconstructTranslatedWorldVector(hitNdc, trace.deviceZ, View_InvDeviceZToWorldZTransform, View_ScreenToTranslatedWorld);
        float3 hitDelta = surface.translatedWorldPositionNoOffset - hitPositionNoOffset;
        hitDistanceSquared = dot(hitDelta, hitDelta);
    }

    //SSR temporal blending.
    float2 motion = GetScreenMotion(hitNdc, trace.deviceZ);
    float2 previousNdc = hitNdc - motion;
    // Binary validity: never fade a valid hit by ray length or roughness.
    reflectionRay.a = all(isfinite(previousNdc)) && all(abs(previousNdc) <= 1.0f)
        ? trace.confidence : 0.0f;

    //defer the history lookup until confidence is known to contribute.
    if (reflectionRay.a <= 0.0f)
    {
        reflectionRay.a = 0.0f;
        return reflectionRay;
    }

    reflectionRay.rgb = LoadPreviousSceneColor(previousNdc, previousPreExposureInverse);

    if (reflectionRay.a <= 0.0f)
        return float4(0, 0, 0, 0);

    return float4(reflectionRay.rgb * preExposure, rayDistancePixels);
}
