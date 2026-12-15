//a final full-resolution history smooths the coverage changes left after the joint-bilateral upsample.
#include "ShaderIncludes.hlsl"
#include "LibraryPrePassVelocity.hlsl"

//|||||||||||||||||||||||||||||||||| TEMPORAL SETTINGS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| TEMPORAL SETTINGS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| TEMPORAL SETTINGS ||||||||||||||||||||||||||||||||||

//forward current lighting and restart the history counter.
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FUL_RES_TEMPORAL_DISABLE

//cap the effective frame count used to blend history. higher values smooth coverage shimmer but take longer to follow lighting changes.
// [CONFIG RANGE]: [1.0, 32.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_MAX_HISTORY 8.0

//minimum current-frame contribution after history settles. raise this for faster response, or set it to 0 to let the frame count set the blend.
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_MIN_ALPHA 0.125

//use the shared camera-velocity texture and fade history during fast motion. off reprojects directly with the camera matrix and skips the motion fade.
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_USE_MOTION_VECTORS

//full-resolution displacement in pixels at which the motion fade reaches fast-motion retention.
// [CONFIG RANGE]: [0.01, 128.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_MOTION_PIXELS 32.0

//fraction of the usual history blend retained at or above the fade distance. 0 fully fades history and 1 keeps the full blend.
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_FAST_MOTION_RETENTION 0.5

//fade each history tap against the expected previous-frame depth. off blends valid taps without comparing their depth.
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_USE_DEPTH_TOLERANCE

//minimum world-depth difference at which a history tap fades out, in Unreal units (typically cm).
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_DEPTH_ABSOLUTE_THRESHOLD 1.0

//scale the fade-out distance by the expected previous world depth. use whichever tolerance is larger.
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_DEPTH_RELATIVE_THRESHOLD 0.075

//keep historical lighting near the range of the current neighborhood. turn this and the motion and depth filters off for a time-only blend.
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_USE_HISTORY_CLIPPING

//expand the neighborhood range to let small changes in coverage accumulate across frames.
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_CLIP_EXPANSION 0.25

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||

//SSGI_FULL_RES_TEMPORAL_FUSED_UPSAMPLE is defined by the pass's own Compute.hlsl together with its JSON, never here:
//t0/t1 then hold the quarter-resolution a-trous output (RenderPass_94) and this pass performs the joint-bilateral
//upsample itself, so the full-resolution upsample target is neither written nor read back (SSGI_Upsample is a no-op).
//the upsampled value is rounded to half precision exactly like the old RGBA16F target, so results are unchanged.
Texture2D<float4> currentSHColor0 : register(t0, space0);
Texture2D<float4> currentSHColor1 : register(t1, space0);

#if defined(SSGI_FULL_RES_TEMPORAL_FUSED_UPSAMPLE)
    SamplerState View_SharedBilinearClampedSampler : register(s3, space0);
#endif
Texture2D<float4> previousSHColor0 : register(t16, space0);
Texture2D<float4> previousSHColor1 : register(t17, space0);
//history only needs full-precision device depth and accumulated frames (RG32_FLOAT)
Texture2D<float2> previousMetadata : register(t22, space0);
Texture2D<float4> currentDepthNormal : register(t23, space0);
Texture2D<float4> reprojectionVelocityTexture : register(t24, space0);
//last frame's view rectangle (RenderPass_84:ViewHistory, Previous); dynamic resolution may have rendered it at another size.
Texture2D<float4> previousViewHistory : register(t25, space0);

RWTexture2D<float4> outSHColor0 : register(u0, space0);
RWTexture2D<float4> outSHColor1 : register(u1, space0);
RWTexture2D<float2> outMetadata : register(u2, space0);

#if defined(SSGI_FULL_RES_TEMPORAL_USE_HISTORY_CLIPPING) && !defined(SSGI_FUL_RES_TEMPORAL_DISABLE)
    //[NO CONFIG]
    #define SSGI_FULL_RES_TEMPORAL_USE_CLIP_TILE
    groupshared float4 currentSHColor0ClipTile[100];
    groupshared float4 currentSHColor1ClipTile[100];
#endif

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| CURRENT FRAME INPUT ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CURRENT FRAME INPUT ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CURRENT FRAME INPUT ||||||||||||||||||||||||||||||||||

#if defined(SSGI_FULL_RES_TEMPORAL_FUSED_UPSAMPLE)
    //[NO CONFIG]
    #define SSGI_FUSED_UPSAMPLE_NORMAL_POWER 16.0f
    //[NO CONFIG]
    #define SSGI_FUSED_UPSAMPLE_DEPTH_EPSILON 1.0e-4f
    //[NO CONFIG]
    #define SSGI_FUSED_UPSAMPLE_MIN_WEIGHT 1.0e-6f

    //set once per thread in main.
    static uint2 FusedUpsampleSourceSize = uint2(1u, 1u);
    static uint FusedUpsampleHighGeometryMip = 0u;
    static uint FusedUpsampleLowGeometryMip = 0u;

    void InitializeFusedUpsample(uint2 outputSize)
    {
        uint sourceWidth;
        uint sourceHeight;
        currentSHColor0.GetDimensions(sourceWidth, sourceHeight);

        uint depthWidth;
        uint depthHeight;
        uint mipCount;
        currentDepthNormal.GetDimensions(0u, depthWidth, depthHeight, mipCount);

        FusedUpsampleSourceSize = max(uint2(sourceWidth, sourceHeight), uint2(1u, 1u));
        uint2 depthSize = max(uint2(depthWidth, depthHeight), uint2(1u, 1u));
        uint validMipCount = max(mipCount, 1u);
        FusedUpsampleHighGeometryMip = FindClosestMip(depthSize, validMipCount, max(outputSize, uint2(1u, 1u)));
        FusedUpsampleLowGeometryMip = FindClosestMip(depthSize, validMipCount, FusedUpsampleSourceSize);
        FusedUpsampleLowGeometryMip = max(FusedUpsampleLowGeometryMip, min(FusedUpsampleHighGeometryMip + 1u, validMipCount - 1u));
    }

    float4 FusedUpsampleGeometry(float2 uv, uint mipLevel)
    {
        float4 packed = currentDepthNormal.SampleLevel(View_SharedBilinearClampedSampler, uv, (float)mipLevel);
        return float4(packed.rgb, DeviceDepthToWorldDepth(packed.a, View_InvDeviceZToWorldZTransform));
    }

    SSGISHData FusedUpsampleSH(float2 uv)
    {
        return SSGISHUnpack(
            currentSHColor0.SampleLevel(View_SharedBilinearClampedSampler, uv, 0.0f),
            currentSHColor1.SampleLevel(View_SharedBilinearClampedSampler, uv, 0.0f));
    }

    //the depth-normal aware 9-tap upsample of RenderPass_SSGI_ComputeShaderPass_Upsample.hlsl, operation for operation,
    //returning what its RGBA16F target would have stored for this pixel.
    void LoadCurrentColor(int2 pixel, uint2 outputSize, out float4 color0, out float4 color1)
    {
        float2 destinationSize = (float2)max(outputSize, uint2(1u, 1u));
        float2 sourceSize = (float2)FusedUpsampleSourceSize;
        float2 uv = ((float2)pixel + 0.5f) / destinationSize;
        float2 sourceTexelSize = rcp(sourceSize);
        ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);

        if (!IsInsideViewUV(ViewRectangleSceneUVToViewUV(currentView, uv)))
        {
            color0 = 0.0f;
            color1 = 0.0f;
            return;
        }

        float4 highGeometry = FusedUpsampleGeometry(uv, FusedUpsampleHighGeometryMip);

        float2 uv0 = ClampSceneUVToViewRectangle(currentView, uv + float2(-sourceTexelSize.x, -sourceTexelSize.y), FusedUpsampleSourceSize);
        float2 uv1 = ClampSceneUVToViewRectangle(currentView, uv + float2( 0.0,               -sourceTexelSize.y), FusedUpsampleSourceSize);
        float2 uv2 = ClampSceneUVToViewRectangle(currentView, uv + float2( sourceTexelSize.x, -sourceTexelSize.y), FusedUpsampleSourceSize);
        float2 uv3 = ClampSceneUVToViewRectangle(currentView, uv + float2(-sourceTexelSize.x,                0.0), FusedUpsampleSourceSize);
        float2 uv5 = ClampSceneUVToViewRectangle(currentView, uv + float2( sourceTexelSize.x,                0.0), FusedUpsampleSourceSize);
        float2 uv6 = ClampSceneUVToViewRectangle(currentView, uv + float2(-sourceTexelSize.x,  sourceTexelSize.y), FusedUpsampleSourceSize);
        float2 uv7 = ClampSceneUVToViewRectangle(currentView, uv + float2( 0.0,                sourceTexelSize.y), FusedUpsampleSourceSize);
        float2 uv8 = ClampSceneUVToViewRectangle(currentView, uv + float2( sourceTexelSize.x,  sourceTexelSize.y), FusedUpsampleSourceSize);

        float4 lowGeometry0 = FusedUpsampleGeometry(uv0, FusedUpsampleLowGeometryMip);
        float4 lowGeometry1 = FusedUpsampleGeometry(uv1, FusedUpsampleLowGeometryMip);
        float4 lowGeometry2 = FusedUpsampleGeometry(uv2, FusedUpsampleLowGeometryMip);
        float4 lowGeometry3 = FusedUpsampleGeometry(uv3, FusedUpsampleLowGeometryMip);
        float4 lowGeometry4 = FusedUpsampleGeometry(uv , FusedUpsampleLowGeometryMip);
        float4 lowGeometry5 = FusedUpsampleGeometry(uv5, FusedUpsampleLowGeometryMip);
        float4 lowGeometry6 = FusedUpsampleGeometry(uv6, FusedUpsampleLowGeometryMip);
        float4 lowGeometry7 = FusedUpsampleGeometry(uv7, FusedUpsampleLowGeometryMip);
        float4 lowGeometry8 = FusedUpsampleGeometry(uv8, FusedUpsampleLowGeometryMip);

        float depthWeight0 =       rcp(abs(highGeometry.a - lowGeometry0.a) + SSGI_FUSED_UPSAMPLE_DEPTH_EPSILON);
        float depthWeight1 = 2.0 * rcp(abs(highGeometry.a - lowGeometry1.a) + SSGI_FUSED_UPSAMPLE_DEPTH_EPSILON);
        float depthWeight2 =       rcp(abs(highGeometry.a - lowGeometry2.a) + SSGI_FUSED_UPSAMPLE_DEPTH_EPSILON);
        float depthWeight3 = 2.0 * rcp(abs(highGeometry.a - lowGeometry3.a) + SSGI_FUSED_UPSAMPLE_DEPTH_EPSILON);
        float depthWeight4 = 4.0 * rcp(abs(highGeometry.a - lowGeometry4.a) + SSGI_FUSED_UPSAMPLE_DEPTH_EPSILON);
        float depthWeight5 = 2.0 * rcp(abs(highGeometry.a - lowGeometry5.a) + SSGI_FUSED_UPSAMPLE_DEPTH_EPSILON);
        float depthWeight6 =       rcp(abs(highGeometry.a - lowGeometry6.a) + SSGI_FUSED_UPSAMPLE_DEPTH_EPSILON);
        float depthWeight7 = 2.0 * rcp(abs(highGeometry.a - lowGeometry7.a) + SSGI_FUSED_UPSAMPLE_DEPTH_EPSILON);
        float depthWeight8 =       rcp(abs(highGeometry.a - lowGeometry8.a) + SSGI_FUSED_UPSAMPLE_DEPTH_EPSILON);

        float normalWeight0 = pow(saturate(dot(highGeometry.rgb, lowGeometry0.rgb)), SSGI_FUSED_UPSAMPLE_NORMAL_POWER);
        float normalWeight1 = pow(saturate(dot(highGeometry.rgb, lowGeometry1.rgb)), SSGI_FUSED_UPSAMPLE_NORMAL_POWER);
        float normalWeight2 = pow(saturate(dot(highGeometry.rgb, lowGeometry2.rgb)), SSGI_FUSED_UPSAMPLE_NORMAL_POWER);
        float normalWeight3 = pow(saturate(dot(highGeometry.rgb, lowGeometry3.rgb)), SSGI_FUSED_UPSAMPLE_NORMAL_POWER);
        float normalWeight4 = pow(saturate(dot(highGeometry.rgb, lowGeometry4.rgb)), SSGI_FUSED_UPSAMPLE_NORMAL_POWER);
        float normalWeight5 = pow(saturate(dot(highGeometry.rgb, lowGeometry5.rgb)), SSGI_FUSED_UPSAMPLE_NORMAL_POWER);
        float normalWeight6 = pow(saturate(dot(highGeometry.rgb, lowGeometry6.rgb)), SSGI_FUSED_UPSAMPLE_NORMAL_POWER);
        float normalWeight7 = pow(saturate(dot(highGeometry.rgb, lowGeometry7.rgb)), SSGI_FUSED_UPSAMPLE_NORMAL_POWER);
        float normalWeight8 = pow(saturate(dot(highGeometry.rgb, lowGeometry8.rgb)), SSGI_FUSED_UPSAMPLE_NORMAL_POWER);

        SSGISHData sample0 = FusedUpsampleSH(uv0);
        SSGISHData sample1 = FusedUpsampleSH(uv1);
        SSGISHData sample2 = FusedUpsampleSH(uv2);
        SSGISHData sample3 = FusedUpsampleSH(uv3);
        SSGISHData sample4 = FusedUpsampleSH(uv);
        SSGISHData sample5 = FusedUpsampleSH(uv5);
        SSGISHData sample6 = FusedUpsampleSH(uv6);
        SSGISHData sample7 = FusedUpsampleSH(uv7);
        SSGISHData sample8 = FusedUpsampleSH(uv8);

        float w0 = depthWeight0 * normalWeight0;
        float w1 = depthWeight1 * normalWeight1;
        float w2 = depthWeight2 * normalWeight2;
        float w3 = depthWeight3 * normalWeight3;
        float w4 = depthWeight4 * normalWeight4;
        float w5 = depthWeight5 * normalWeight5;
        float w6 = depthWeight6 * normalWeight6;
        float w7 = depthWeight7 * normalWeight7;
        float w8 = depthWeight8 * normalWeight8;

        SSGISHData sum = (SSGISHData)0;
        sum = SSGISHWeightedAdd(sum, 1.0f, sample0, w0);
        sum = SSGISHWeightedAdd(sum, 1.0f, sample1, w1);
        sum = SSGISHWeightedAdd(sum, 1.0f, sample2, w2);
        sum = SSGISHWeightedAdd(sum, 1.0f, sample3, w3);
        sum = SSGISHWeightedAdd(sum, 1.0f, sample4, w4);
        sum = SSGISHWeightedAdd(sum, 1.0f, sample5, w5);
        sum = SSGISHWeightedAdd(sum, 1.0f, sample6, w6);
        sum = SSGISHWeightedAdd(sum, 1.0f, sample7, w7);
        sum = SSGISHWeightedAdd(sum, 1.0f, sample8, w8);

        float totalWeight = w0 + w1 + w2 + w3 + w4 + w5 + w6 + w7 + w8;

        SSGISHScale(sum, rcp(max(totalWeight, SSGI_FUSED_UPSAMPLE_MIN_WEIGHT)));
        SSGISHPack(sum, color0, color1);

        //what the RGBA16F upsample target held.
        color0 = f16tof32(f32tof16(color0));
        color1 = f16tof32(f32tof16(color1));
    }
#else
    void LoadCurrentColor(int2 pixel, uint2 outputSize, out float4 color0, out float4 color1)
    {
        color0 = currentSHColor0.Load(int3(pixel, 0));
        color1 = currentSHColor1.Load(int3(pixel, 0));
    }
#endif

//|||||||||||||||||||||||||||||||||| GEOMETRY AND HISTORY ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| GEOMETRY AND HISTORY ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| GEOMETRY AND HISTORY ||||||||||||||||||||||||||||||||||

#if defined(SSGI_FULL_RES_TEMPORAL_USE_DEPTH_TOLERANCE)
float HistoryDepthWeight(float expectedWorldDepth, float candidateDeviceDepth, float depthTolerance)
{
    if (candidateDeviceDepth <= 0.0f || candidateDeviceDepth > 1.0f)
        return 0.0f;

    float candidateWorldDepth = DeviceDepthToWorldDepth(candidateDeviceDepth, View_InvDeviceZToWorldZTransform);

    if (!isfinite(candidateWorldDepth))
        return 0.0f;

    return 1.0f - smoothstep(0.0f, depthTolerance, abs(candidateWorldDepth - expectedWorldDepth));
}
#endif

bool GatherHistory(
    float2 previousSceneUV,
    float expectedDeviceDepth,
    uint2 outputSize,
    int2 rectangleMin,
    int2 rectangleMax,
    out float4 historyColor0,
    out float4 historyColor1,
    out float historyLength,
    out float historyCoverage)
{
    historyColor0 = 0.0f;
    historyColor1 = 0.0f;
    historyLength = 0.0f;
    historyCoverage = 0.0f;

    float2 previousPixelPosition = previousSceneUV * (float2)outputSize - 0.5f;

    if (any(previousPixelPosition < (float2)rectangleMin - 0.5f) || any(previousPixelPosition > (float2)rectangleMax + 0.5f))
        return false;

    int2 previousPixelBase = (int2)floor(previousPixelPosition);
    float2 previousFraction = frac(previousPixelPosition);

    #if defined(SSGI_FULL_RES_TEMPORAL_USE_DEPTH_TOLERANCE)
        float expectedWorldDepth = DeviceDepthToWorldDepth(expectedDeviceDepth, View_InvDeviceZToWorldZTransform);

        if (!isfinite(expectedWorldDepth))
            return false;

        //scale by the projected surface's depth so a distant candidate can't widen its own tolerance.
        float relativeTolerance = abs(expectedWorldDepth) * SSGI_FULL_RES_TEMPORAL_DEPTH_RELATIVE_THRESHOLD;
        float depthTolerance = max(max(SSGI_FULL_RES_TEMPORAL_DEPTH_ABSOLUTE_THRESHOLD, relativeTolerance), 1.0e-4f);
    #endif

    int2 historyTapPixels[4];
    float historyTapWeights[4];

    //keep the bilinear tap order while preparing clamped coordinates for safe early loads.
    [unroll]
    for (int verticalOffset = 0; verticalOffset < 2; ++verticalOffset)
    {
        [unroll]
        for (int horizontalOffset = 0; horizontalOffset < 2; ++horizontalOffset)
        {
            int tapIndex = verticalOffset * 2 + horizontalOffset;
            int2 requestedPixel = previousPixelBase + int2(horizontalOffset, verticalOffset);
            bool tapIsInsideRectangle = all(requestedPixel >= rectangleMin) && all(requestedPixel <= rectangleMax);
            historyTapPixels[tapIndex] = clamp(requestedPixel, rectangleMin, rectangleMax);
            float2 axisWeight = lerp(1.0f - previousFraction, previousFraction, float2(horizontalOffset, verticalOffset));
            historyTapWeights[tapIndex] = axisWeight.x * axisWeight.y;

            if (!tapIsInsideRectangle)
                historyTapWeights[tapIndex] = 0.0f;
        }
    }

    float2 candidateMetadataValues[4];
    float4 candidateColorValues0[4];
    float4 candidateColorValues1[4];

    //issue all twelve independent reads before checking any tap's validity.
    [unroll]
    for (int tapIndex = 0; tapIndex < 4; ++tapIndex)
    {
        int2 previousPixel = historyTapPixels[tapIndex];
        candidateMetadataValues[tapIndex] = previousMetadata.Load(int3(previousPixel, 0));
        candidateColorValues0[tapIndex] = previousSHColor0.Load(int3(previousPixel, 0));
        candidateColorValues1[tapIndex] = previousSHColor1.Load(int3(previousPixel, 0));
    }

    [unroll]
    for (int tapIndex = 0; tapIndex < 4; ++tapIndex)
    {
        float2 candidateMetadata = candidateMetadataValues[tapIndex];
        float4 candidateColor0 = candidateColorValues0[tapIndex];
        float4 candidateColor1 = candidateColorValues1[tapIndex];

        if (historyTapWeights[tapIndex] <= 0.0f)
            continue;

        if (!all(isfinite(candidateMetadata)) || candidateMetadata.y < 1.0f)
            continue;

        float candidateWeight = historyTapWeights[tapIndex];

        #if defined(SSGI_FULL_RES_TEMPORAL_USE_DEPTH_TOLERANCE)
            candidateWeight *= HistoryDepthWeight(expectedWorldDepth, candidateMetadata.x, depthTolerance);
        #endif

        if (candidateWeight <= 0.0f)
            continue;

        if (!all(isfinite(candidateColor0)) || !all(isfinite(candidateColor1)))
            continue;

        historyColor0 += candidateColor0 * candidateWeight;
        historyColor1 += candidateColor1 * candidateWeight;
        historyLength += candidateMetadata.y * candidateWeight;
        historyCoverage += candidateWeight;
    }

    if (historyCoverage <= 0.0f)
        return false;

    //normalize the color mix, then pass coverage to the final blend so weak matches stay weak.
    historyColor0 /= historyCoverage;
    historyColor1 /= historyCoverage;
    historyLength /= historyCoverage;

    return true;
}

#if defined(SSGI_FULL_RES_TEMPORAL_USE_HISTORY_CLIPPING)
void ClipHistory(int2 outputPixel, int2 rectangleMin, int2 rectangleMax, float4 centerColor0, float4 centerColor1, inout float4 historyColor0, inout float4 historyColor1)
{
    float4 minimumColor0 = centerColor0;
    float4 maximumColor0 = minimumColor0;
    float4 minimumColor1 = centerColor1;
    float4 maximumColor1 = minimumColor1;

    //the current pixel already initialized the range, so only gather its eight neighbors
    [unroll]
    for (int verticalOffset = -1; verticalOffset <= 1; ++verticalOffset)
    {
        [unroll]
        for (int horizontalOffset = -1; horizontalOffset <= 1; ++horizontalOffset)
        {
            int2 candidatePixel = clamp(outputPixel + int2(horizontalOffset, verticalOffset), rectangleMin, rectangleMax);

            if (horizontalOffset == 0 && verticalOffset == 0)
                continue;

            #if defined(SSGI_FULL_RES_TEMPORAL_USE_CLIP_TILE)
                int2 groupOutputOrigin = outputPixel & ~7;
                uint2 tileCoordinate = (uint2)(candidatePixel - groupOutputOrigin + 1);
                uint tileIndex = tileCoordinate.y * 10u + tileCoordinate.x;
                float4 candidateColor0 = currentSHColor0ClipTile[tileIndex];
                float4 candidateColor1 = currentSHColor1ClipTile[tileIndex];
            #else
                float4 candidateColor0 = currentSHColor0.Load(int3(candidatePixel, 0));
                float4 candidateColor1 = currentSHColor1.Load(int3(candidatePixel, 0));
            #endif

            if (!all(isfinite(candidateColor0)) || !all(isfinite(candidateColor1)))
                continue;

            minimumColor0 = min(minimumColor0, candidateColor0);
            maximumColor0 = max(maximumColor0, candidateColor0);
            minimumColor1 = min(minimumColor1, candidateColor1);
            maximumColor1 = max(maximumColor1, candidateColor1);
        }
    }

    float4 allowanceColor0 = max(maximumColor0 - minimumColor0, max(abs(minimumColor0), abs(maximumColor0))) * SSGI_FULL_RES_TEMPORAL_CLIP_EXPANSION + 0.005f;
    float4 allowanceColor1 = max(maximumColor1 - minimumColor1, max(abs(minimumColor1), abs(maximumColor1))) * SSGI_FULL_RES_TEMPORAL_CLIP_EXPANSION + 0.005f;
    historyColor0 = clamp(historyColor0, minimumColor0 - allowanceColor0, maximumColor0 + allowanceColor0);
    historyColor1 = clamp(historyColor1, minimumColor1 - allowanceColor1, maximumColor1 + allowanceColor1);
}

#endif

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||

void ProcessTemporalPixel(int2 outputPixel, uint2 outputSize, inout float4 outputColor0, inout float4 outputColor1, inout float2 outputMetadata);

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadID : SV_DispatchThreadID)
{
    uint outputWidth;
    uint outputHeight;
    outSHColor0.GetDimensions(outputWidth, outputHeight);

    uint2 outputSize = uint2(outputWidth, outputHeight);
    int2 outputPixel = (int2)dispatchThreadID.xy;

    #if defined(SSGI_FULL_RES_TEMPORAL_FUSED_UPSAMPLE)
        InitializeFusedUpsample(outputSize);
    #endif

    #if defined(SSGI_FULL_RES_TEMPORAL_USE_CLIP_TILE)
        //load the view-clamped 10x10 neighborhood before any lane can leave for a bounds or validity check.
        ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
        int2 rectangleMin = ViewRectangleTexelMin(currentView, outputSize);
        int2 rectangleMax = ViewRectangleTexelMax(currentView, outputSize);
        uint2 groupOutputOrigin = dispatchThreadID.xy & ~7u;
        uint laneIndex = (dispatchThreadID.y & 7u) * 8u + (dispatchThreadID.x & 7u);

        [unroll]
        for (uint tileLoad = 0u; tileLoad < 2u; ++tileLoad)
        {
            uint tileIndex = laneIndex + tileLoad * 64u;

            if (tileIndex < 100u)
            {
                uint2 tileCoordinate = uint2(tileIndex % 10u, tileIndex / 10u);
                int2 samplePixel = (int2)groupOutputOrigin + (int2)tileCoordinate - 1;
                samplePixel = clamp(samplePixel, rectangleMin, rectangleMax);
                float4 tileColor0;
                float4 tileColor1;
                LoadCurrentColor(samplePixel, outputSize, tileColor0, tileColor1);
                currentSHColor0ClipTile[tileIndex] = tileColor0;
                currentSHColor1ClipTile[tileIndex] = tileColor1;
            }
        }

        GroupMemoryBarrierWithGroupSync();
    #endif

    if (any(dispatchThreadID.xy >= outputSize))
        return;

    float4 outputColor0 = 0.0f;
    float4 outputColor1 = 0.0f;
    float2 outputMetadata = 0.0f;
    ProcessTemporalPixel(outputPixel, outputSize, outputColor0, outputColor1, outputMetadata);
    outSHColor0[outputPixel] = outputColor0;
    outSHColor1[outputPixel] = outputColor1;
    outMetadata[outputPixel] = outputMetadata;
}

void ProcessTemporalPixel(int2 outputPixel, uint2 outputSize, inout float4 outputColor0, inout float4 outputColor1, inout float2 outputMetadata)
{
    #if defined(SSGI_FULL_RES_TEMPORAL_FUSED_UPSAMPLE) && defined(SSGI_FULL_RES_TEMPORAL_USE_CLIP_TILE)
    {
        //the clip tile already holds this pixel's upsampled value when it lies inside the view rectangle.
        ViewRectangle tileView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
        int2 tileRectangleMin = ViewRectangleTexelMin(tileView, outputSize);
        int2 tileRectangleMax = ViewRectangleTexelMax(tileView, outputSize);

        if (all(outputPixel >= tileRectangleMin) && all(outputPixel <= tileRectangleMax))
        {
            uint2 centerTile = (uint2)(outputPixel - (outputPixel & ~7) + 1);
            outputColor0 = currentSHColor0ClipTile[centerTile.y * 10u + centerTile.x];
            outputColor1 = currentSHColor1ClipTile[centerTile.y * 10u + centerTile.x];
        }
        else
        {
            LoadCurrentColor(outputPixel, outputSize, outputColor0, outputColor1);
        }
    }
    #else
        LoadCurrentColor(outputPixel, outputSize, outputColor0, outputColor1);
    #endif
    bool currentIsValid = all(isfinite(outputColor0)) && all(isfinite(outputColor1));

    if (!currentIsValid)
    {
        outputColor0 = 0.0f;
        outputColor1 = 0.0f;
        outputMetadata = 0.0f;
        return;
    }

    //the output follows the scene-buffer layout; dynamic resolution renders only the view rectangle inside it.
    ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
    int2 rectangleMin = ViewRectangleTexelMin(currentView, outputSize);
    int2 rectangleMax = ViewRectangleTexelMax(currentView, outputSize);

    if (any(outputPixel < rectangleMin) || any(outputPixel > rectangleMax))
    {
        outputMetadata = 0.0f;
        return;
    }

    float4 currentGeometry = currentDepthNormal.Load(int3(outputPixel, 0));

    if (!all(isfinite(currentGeometry)) || currentGeometry.a <= 0.0f || currentGeometry.a > 1.0f || dot(currentGeometry.xyz, currentGeometry.xyz) < 0.5f)
    {
        outputMetadata = 0.0f;
        return;
    }

    outputMetadata = float2(currentGeometry.a, 1.0f);

    #if defined(SSGI_FUL_RES_TEMPORAL_DISABLE)
        return;
    #endif

    uint historyWidth;
    uint historyHeight;
    previousMetadata.GetDimensions(historyWidth, historyHeight);

    //the injector provides zero history on first use and resize; the counter also rejects unwritten history pixels.
    if (View_CameraCut >= 0.5f || any(uint2(historyWidth, historyHeight) != outputSize))
    {
        return;
    }

    //the history holds last frame's view rectangle, which dynamic resolution can change every frame.
    ViewRectangle previousView = LoadViewRectangle(previousViewHistory, currentView);
    int2 previousRectangleMin = ViewRectangleTexelMin(previousView, outputSize);
    int2 previousRectangleMax = ViewRectangleTexelMax(previousView, outputSize);
    float2 currentViewUV = ViewRectangleTexturePositionToViewUV(currentView, (float2)outputPixel + 0.5f, outputSize);

    float2 previousSceneUV;
    float expectedDeviceDepth;
    float historyConfidence = 1.0f;

    #if defined(SSGI_FULL_RES_TEMPORAL_USE_MOTION_VECTORS)
        float2 currentSceneUV = ((float2)outputPixel + 0.5f) / (float2)outputSize;
        float3 velocity = LoadPrePassVelocity(reprojectionVelocityTexture, currentSceneUV, outputSize).xyz;

        //the depth component is zero when the prepass couldn't project the pixel. its alpha belongs to a separate depth test.
        if (!all(isfinite(velocity)) || velocity.z <= 0.0f || velocity.z > 1.0f)
        {
            return;
        }

        previousSceneUV = currentSceneUV - velocity.xy;
        expectedDeviceDepth = velocity.z;

        //measure motion in view space: the scene-UV velocity also contains any change of view rectangle.
        float motionPixels = ViewRectangleMotionTexels(currentView, currentViewUV, ViewRectangleSceneUVToViewUV(previousView, previousSceneUV), outputSize);
        float motionFactor = smoothstep(0.0f, max(SSGI_FULL_RES_TEMPORAL_MOTION_PIXELS, 1.0e-4f), motionPixels);
        historyConfidence = lerp(1.0f, saturate(SSGI_FULL_RES_TEMPORAL_FAST_MOTION_RETENTION), motionFactor);
    #else
        //project in view-local coordinates, then return to last frame's scene-buffer rectangle for the history load.
        float2 previousViewUV;

        if (!SSGIReSTIRReprojectToPreviousView(currentViewUV, currentGeometry.a, View_ClipToPrevClip, previousViewUV, expectedDeviceDepth))
        {
            return;
        }

        previousSceneUV = ViewRectangleViewUVToSceneUV(previousView, previousViewUV);
    #endif

    if (!all(isfinite(previousSceneUV)) || any(previousSceneUV < 0.0f) || any(previousSceneUV > 1.0f) || historyConfidence <= 0.0f)
    {
        return;
    }

    float4 historyColor0;
    float4 historyColor1;
    float historyLength;
    float historyCoverage;

    if (!GatherHistory(previousSceneUV, expectedDeviceDepth, outputSize, previousRectangleMin, previousRectangleMax, historyColor0, historyColor1, historyLength, historyCoverage))
    {
        return;
    }

    #if defined(SSGI_FULL_RES_TEMPORAL_USE_DEPTH_TOLERANCE)
        historyConfidence *= saturate(historyCoverage);
    #endif

    float exposureRatio = View_PreExposure * View_PreviousOneOverPreExposure;

    if (!isfinite(exposureRatio) || exposureRatio <= 0.0f)
    {
        return;
    }

    //both targets store the resolved lighting coefficients in the current frame's exposure.
    historyColor0 *= exposureRatio;
    historyColor1 *= exposureRatio;

    #if defined(SSGI_FULL_RES_TEMPORAL_USE_HISTORY_CLIPPING)
        ClipHistory(outputPixel, rectangleMin, rectangleMax, outputColor0, outputColor1, historyColor0, historyColor1);
    #endif

    float maximumHistory = max(SSGI_FULL_RES_TEMPORAL_MAX_HISTORY, 1.0f);
    float cappedHistoryLength = min(historyLength, maximumHistory - 1.0f);
    float currentAlpha = max(rcp(cappedHistoryLength + 1.0f), saturate(SSGI_FULL_RES_TEMPORAL_MIN_ALPHA));

    //fade the final color blend directly and discount the age carried forward with that history.
    float historyBlend = (1.0f - currentAlpha) * historyConfidence;
    float accumulatedFrames = 1.0f + cappedHistoryLength * historyConfidence;

    outputColor0 = lerp(outputColor0, historyColor0, historyBlend);
    outputColor1 = lerp(outputColor1, historyColor1, historyBlend);
    outputMetadata.y = accumulatedFrames;
}
