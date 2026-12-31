//LibraryNormalMapShadows.hlsl

#include "LibrarySpaceConversions.hlsl"

#include "Library_FF7Rebirth_GBuffer.hlsl"

//include guard
#ifndef LIBRARY_NORMAL_MAP_SHADOWS
//[NO CONFIG]
#define LIBRARY_NORMAL_MAP_SHADOWS

//||||||||||||||||||||||||||||||| HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| HELPERS |||||||||||||||||||||||||||||||

void ClipNormalMapShadowRayAgainstPlane(float startDistance, float endDistance, inout float exitT)
{
    if (endDistance < 0.0f)
    {
        float denominator = startDistance - endDistance;

        if (denominator > 1e-6f)
            exitT = min(exitT, startDistance / denominator);
    }
}

float CalculateNormalMapShadowDepthWeight(
    float receiverDepth,
    float sampleDepth,
    float sampleT,
    float rayLength,
    float frontDepthTolerance,
    float backDepthTolerance,
    float depthToleranceRayScale)
{
    //The ENB deferred formulation recommends rejecting normals belonging to
    //objects in front of or behind the receiver. The farther a sample lies along
    //the short microsurface trace, the more real depth slope must be tolerated.
    float traceTolerance = rayLength * sampleT * max(depthToleranceRayScale, 0.0f);
    float frontTolerance = max(frontDepthTolerance + traceTolerance, 1e-4f);
    float backTolerance = max(backDepthTolerance + traceTolerance, 1e-4f);

    float receiverMinusSample = receiverDepth - sampleDepth;
    float frontWeight = saturate(1.0f - max(receiverMinusSample, 0.0f) / frontTolerance);
    float backWeight = saturate(1.0f - max(-receiverMinusSample, 0.0f) / backTolerance);
    return frontWeight * backWeight;
}

//||||||||||||||||||||||||||||||| NORMAL MAP SHADOWS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| NORMAL MAP SHADOWS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| NORMAL MAP SHADOWS |||||||||||||||||||||||||||||||

//Deferred adaptation of Boris Vorontsov's Normal Mapping Shadows technique.
//The world-space light segment supplies the screen-space sampling direction;
//G-buffer normal slopes are accumulated without requiring a height texture.
float NormalMapShadows(
    Texture2D<float4> GBufferATexture,
    Texture2D<float4> SceneDepthTexture,
    int2 receiverPixel,
    float receiverDeviceDepth,
    float3 vector_worldPosition,
    float3 vector_worldNormal,
    float3 vector_worldLightDirection,
    int sampleCount,
    float rayLength,
    float shadowHardness,
    float frontDepthTolerance,
    float backDepthTolerance,
    float depthToleranceRayScale,
    float4 View_BufferSizeAndInvSize,
    float4 View_InvDeviceZToWorldZTransform,
    float4 View_ScreenPositionScaleBias,
    float4x4 View_WorldToClip)
{
    if (receiverDeviceDepth <= 0.0f || sampleCount <= 0 || rayLength <= 0.0f || shadowHardness <= 0.0f)
        return 1.0f;

    float3 lightDirection = normalize(vector_worldLightDirection);
    float3 receiverNormal = normalize(vector_worldNormal);
    float receiverLighting = saturate(dot(lightDirection, receiverNormal));

    //Back-facing pixels cannot receive direct light and therefore cannot receive
    //a meaningful normal-map shadow from this light.
    if (receiverLighting <= 1e-4f)
        return 1.0f;

    //The reference traces with the tangent-space XY components of the light.
    //The equivalent deferred/world-space operation is projection onto the local
    //receiver plane; the normal component must not move the normal-map trace.
    float3 surfaceLightDirection = lightDirection - receiverNormal * receiverLighting;
    float effectiveRayLength = rayLength * length(surfaceLightDirection);
    if (effectiveRayLength <= 1e-4f)
        return 1.0f;

    float3 rayEnd = vector_worldPosition + surfaceLightDirection * rayLength;
    float4 clipStart = mul(float4(vector_worldPosition, 1.0f), View_WorldToClip);
    float4 clipEnd = mul(float4(rayEnd, 1.0f), View_WorldToClip);

    if (clipStart.w <= 1e-5f)
        return 1.0f;

    float rayExitT = 1.0f;
    ClipNormalMapShadowRayAgainstPlane(clipStart.w - 1e-5f, clipEnd.w - 1e-5f, rayExitT);
    ClipNormalMapShadowRayAgainstPlane(clipStart.x + clipStart.w, clipEnd.x + clipEnd.w, rayExitT);
    ClipNormalMapShadowRayAgainstPlane(clipStart.w - clipStart.x, clipEnd.w - clipEnd.x, rayExitT);
    ClipNormalMapShadowRayAgainstPlane(clipStart.y + clipStart.w, clipEnd.y + clipEnd.w, rayExitT);
    ClipNormalMapShadowRayAgainstPlane(clipStart.w - clipStart.y, clipEnd.w - clipEnd.y, rayExitT);

    if (rayExitT <= 1e-4f)
        return 1.0f;

    clipEnd = lerp(clipStart, clipEnd, saturate(rayExitT));

    float2 ndcStart = clipStart.xy * rcp(clipStart.w);
    float2 ndcEnd = clipEnd.xy * rcp(clipEnd.w);
    float2 uvStart = mad(ndcStart, View_ScreenPositionScaleBias.xy, View_ScreenPositionScaleBias.wz);
    float2 uvEnd = mad(ndcEnd, View_ScreenPositionScaleBias.xy, View_ScreenPositionScaleBias.wz);

    int2 bufferSize = max(int2(View_BufferSizeAndInvSize.xy), int2(1, 1));
    float2 pixelStart = uvStart * float2(bufferSize);
    float2 pixelEnd = uvEnd * float2(bufferSize);
    float2 pixelDelta = pixelEnd - pixelStart;
    float majorAxisLength = max(abs(pixelDelta.x), abs(pixelDelta.y));

    //At subpixel projected lengths there is no neighboring G-buffer normal from
    //which to infer microsurface slope. This also fades the effect with distance.
    if (majorAxisLength < 1.0f)
        return 1.0f;

    //Deterministic dominant-axis DDA. Short rays advance by approximately one
    //whole pixel per sample; long rays increase the integer-pixel stride so the
    //configured world-space endpoint is still covered within the sample budget.
    int ddaSampleCount = min(sampleCount, max(1, (int)floor(majorAxisLength)));
    float invDdaSampleCount = rcp((float)ddaSampleCount);
    float2 ddaPixelStep = pixelDelta * invDdaSampleCount;

    float receiverDepth = DeviceDepthToWorldDepth(receiverDeviceDepth, View_InvDeviceZToWorldZTransform);
    float slope = -receiverLighting;
    float maximumSlope = 0.0f;
    float accumulatedShadow = 0.0f;
    int2 previousPixel = receiverPixel;

    [loop]
    for (int sampleIndex = 0; sampleIndex < ddaSampleCount; ++sampleIndex)
    {
        float sampleT = (float(sampleIndex) + 0.5f) * invDdaSampleCount;
        float2 ddaPixelPosition = mad(float(sampleIndex) + 0.5f, ddaPixelStep, pixelStart);
        int2 samplePixel = int2(floor(ddaPixelPosition));

        if (any(samplePixel < int2(0, 0)) || any(samplePixel >= bufferSize))
            continue;

        if (all(samplePixel == previousPixel))
            continue;

        previousPixel = samplePixel;

        float sampleDeviceDepth = SceneDepthTexture.Load(int3(samplePixel, 0)).r;
        
        if (sampleDeviceDepth <= 0.0f)
            continue;

        float sampleDepth = DeviceDepthToWorldDepth(sampleDeviceDepth, View_InvDeviceZToWorldZTransform);
        float depthWeight = CalculateNormalMapShadowDepthWeight(
            receiverDepth,
            sampleDepth,
            sampleT,
            effectiveRayLength,
            frontDepthTolerance,
            backDepthTolerance,
            depthToleranceRayScale);

        if (depthWeight <= 0.0f)
            continue;

        float3 sampledNormal = DecodeGBufferNormal(GBufferATexture.Load(int3(samplePixel, 0)).rgb);
        float sampledLighting = dot(lightDirection, sampledNormal);

        //Normals facing away from the light increase the integrated virtual
        //height slope. Depth weighting prevents unrelated geometry from adding
        //or subtracting slope in this deferred implementation.
        slope += -sampledLighting * depthWeight;

        if (slope > maximumSlope)
        {
            accumulatedShadow += 1.0f + invDdaSampleCount - sampleT;
            maximumSlope = slope;
        }
    }

    return saturate(1.0f - accumulatedShadow * invDdaSampleCount * shadowHardness);
}

#endif //LIBRARY_NORMAL_MAP_SHADOWS
