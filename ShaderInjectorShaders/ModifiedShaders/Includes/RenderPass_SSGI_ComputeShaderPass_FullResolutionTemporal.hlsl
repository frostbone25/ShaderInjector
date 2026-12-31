//a final full-resolution history smooths the coverage changes left after the joint-bilateral upsample.
//with SSGI_UPSAMPLE_HALF_RESOLUTION the upsample delivers one pixel of every 2x2 block, a different one each frame. that pixel
//blends in with full weight; the others get a depth and normal aware interpolation of their neighbours with a small weight,
//which fills new areas at once and hardly blurs what the exact values build up.
#include "ShaderIncludes.hlsl"
#include "LibraryPrePassVelocity.hlsl"

//|||||||||||||||||||||||||||||||||| TEMPORAL SETTINGS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| TEMPORAL SETTINGS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| TEMPORAL SETTINGS ||||||||||||||||||||||||||||||||||

//forward current lighting and restart the history counter.

//skips the last cleanup pass of the bounce light at full resolution
//ON: faster, but small details shimmer more
//OFF: cleanup is on (recommended)
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FUL_RES_TEMPORAL_DISABLE

//cap the effective frame count used to blend history. higher values smooth coverage shimmer but take longer to follow lighting changes.

//how many past frames get averaged together in the last cleanup pass
//HIGHER VALUES: less shimmer, but slower to follow light changes
//LOWER VALUES: reacts faster, but more shimmer
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [1.0, 32.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_MAX_HISTORY 8.0

//minimum current-frame contribution after history settles. raise this for faster response, or set it to 0 to let the frame count set the blend.

//minimum amount of the newest frame that goes into the average (0.125 = 12.5%)
//HIGHER VALUES: reacts faster, but more shimmer
//LOWER VALUES: smoother, but slower to change
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_MIN_ALPHA 0.125

//use the shared camera-velocity texture and fade history during fast motion. off reprojects directly with the camera matrix and skips the motion fade.

//ON: follows the motion of the image, and fades old light during fast movement
//OFF: only follows the camera position, and never fades old light
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_USE_MOTION_VECTORS

//full-resolution displacement in pixels at which the motion fade reaches fast-motion retention.

//(SSGI_FULL_RES_TEMPORAL_USE_MOTION_VECTORS ONLY)
//how fast things have to move (pixels per frame) for old light to be faded down to SSGI_FULL_RES_TEMPORAL_FAST_MOTION_RETENTION
//HIGHER VALUES: smoother in motion, but can smear
//LOWER VALUES: cleaner in motion, but more shimmer
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.01, 128.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_MOTION_PIXELS 32.0

//fraction of the usual history blend retained at or above the fade distance. 0 fully fades history and 1 keeps the full blend.

//(SSGI_FULL_RES_TEMPORAL_USE_MOTION_VECTORS ONLY)
//how much old light we still keep during fast movement, 0 is none and 1 is all of it
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_FAST_MOTION_RETENTION 0.5

//fade each history tap against the expected previous-frame depth. off blends valid taps without comparing their depth.

//checks that old light actually belongs to the same object before using it
//OFF: less shimmer, but light can smear behind moving objects
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_USE_DEPTH_TOLERANCE

//minimum world-depth difference at which a history tap fades out, in Unreal units (typically cm).

//(SSGI_FULL_RES_TEMPORAL_USE_DEPTH_TOLERANCE ONLY)
//how much the distance of a pixel can change and still keep its old light, in cm units
//HIGHER VALUES: less shimmer, but more smearing
//LOWER VALUES: less smearing, but more shimmer
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_DEPTH_ABSOLUTE_THRESHOLD 1.0

//scale the fade-out distance by the expected previous world depth. use whichever tolerance is larger.

//(SSGI_FULL_RES_TEMPORAL_USE_DEPTH_TOLERANCE ONLY)
//same as the absolute threshold, but this one grows with distance (0.075 = 7.5% of the distance)
//HIGHER VALUES: less shimmer, but more smearing
//LOWER VALUES: less smearing, but more shimmer
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_DEPTH_RELATIVE_THRESHOLD 0.075

//keep historical lighting near the range of the current neighborhood. turn this and the motion and depth filters off for a time-only blend.

//keeps old light close to what the newest frame shows, this prevents ghosting and trails (recommend leaving this on)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_USE_HISTORY_CLIPPING

//expand the neighborhood range to let small changes in coverage accumulate across frames.

//(SSGI_FULL_RES_TEMPORAL_USE_HISTORY_CLIPPING ONLY)
//how different old light can be from the newest frame
//HIGHER VALUES: smoother, but trails can appear
//LOWER VALUES: less trails, but more shimmer
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 4. Full Resolution Temporal
#define SSGI_FULL_RES_TEMPORAL_CLIP_EXPANSION 0.25

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||

Texture2D<float4> currentSHColor0 : register(t0, space0);
Texture2D<float4> currentSHColor1 : register(t1, space0);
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

#if defined(SSGI_FULL_RES_TEMPORAL_USE_HISTORY_CLIPPING) && !defined(SSGI_FUL_RES_TEMPORAL_DISABLE) && !defined(SSGI_UPSAMPLE_HALF_RESOLUTION)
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

#if defined(SSGI_UPSAMPLE_HALF_RESOLUTION)
//weight of an interpolated value next to an exact one, per axis. lower is sharper, higher fills in new areas more evenly.
static const float SSGI_UPSAMPLE_INTERPOLATED_WEIGHT = 0.125f;

//mean weight a pixel receives per frame; scales the frame counts so that SSGI_FULL_RES_TEMPORAL_MAX_HISTORY keeps its meaning.
static const float SSGI_UPSAMPLE_MEAN_WEIGHT = 0.25f * (1.0f + SSGI_UPSAMPLE_INTERPOLATED_WEIGHT) * (1.0f + SSGI_UPSAMPLE_INTERPOLATED_WEIGHT);

struct UpsampledLighting
{
    float4 Color0;
    float4 Color1;
    float4 Minimum0; //range of the four texels, for the history clamp
    float4 Maximum0;
    float4 Minimum1;
    float4 Maximum1;
    float  SampleWeight; //1 for an exact value, less for an interpolated one, 0 when all four texels are invalid
};

UpsampledLighting InterpolateUpsampledTexels(int2 outputPixel, float4 geometry, int2 rectangleMin, int2 rectangleMax)
{
    int2 jitter = SSGIUpsampleJitter(View_StateFrameIndex);
    int2 offset = outputPixel - rectangleMin - jitter;
    int2 baseTexel = offset >> 1;
    int2 lastTexel = (rectangleMax - rectangleMin) / SSGI_UPSAMPLE_SCALE;
    bool2 interpolated = (offset & 1) != 0;
    float2 fraction = 0.5f * float2(interpolated);

    float4 colors0[4];
    float4 colors1[4];
    float4 guides[4];

    //issue all twelve independent reads together.
    [unroll]
    for (int load = 0; load < 4; ++load)
    {
        int2 texel = clamp(baseTexel + int2(load & 1, load >> 1), int2(0, 0), lastTexel);
        colors0[load] = currentSHColor0.Load(int3(texel, 0));
        colors1[load] = currentSHColor1.Load(int3(texel, 0));
        guides[load] = currentDepthNormal.Load(int3(min(rectangleMin + texel * SSGI_UPSAMPLE_SCALE + jitter, rectangleMax), 0));
    }

    UpsampledLighting result;
    result.Color0 = 0.0f;
    result.Color1 = 0.0f;
    result.Minimum0 = 65504.0f;
    result.Maximum0 = -65504.0f;
    result.Minimum1 = 65504.0f;
    result.Maximum1 = -65504.0f;

    float worldDepth = DeviceDepthToWorldDepth(geometry.a, View_InvDeviceZToWorldZTransform);
    float depthTolerance = 2.0f + 0.02f * worldDepth;
    float totalWeight = 0.0f;
    float coverage = 0.0f;

    [unroll]
    for (int tap = 0; tap < 4; ++tap)
    {
        if (!all(isfinite(colors0[tap])) || !all(isfinite(colors1[tap])))
            continue;

        float2 axisWeight = lerp(1.0f - fraction, fraction, float2(tap & 1, tap >> 1));
        float spatialWeight = axisWeight.x * axisWeight.y;
        float depthDifference = abs(DeviceDepthToWorldDepth(guides[tap].a, View_InvDeviceZToWorldZTransform) - worldDepth);
        float normalWeight = pow(saturate(dot(geometry.xyz, guides[tap].xyz)), 16.0f);

        //the weights of the upsample itself; the floor leaves plain bilinear filtering where no texel matches.
        float weight = spatialWeight * (normalWeight * rcp(depthDifference + 1.0e-4f) + 1.0e-6f);
        result.Color0 += colors0[tap] * weight;
        result.Color1 += colors1[tap] * weight;
        totalWeight += weight;
        coverage += (depthDifference <= depthTolerance) ? spatialWeight * normalWeight : 0.0f;

        result.Minimum0 = min(result.Minimum0, colors0[tap]);
        result.Maximum0 = max(result.Maximum0, colors0[tap]);
        result.Minimum1 = min(result.Minimum1, colors1[tap]);
        result.Maximum1 = max(result.Maximum1, colors1[tap]);
    }

    float inverseWeight = totalWeight > 0.0f ? rcp(totalWeight) : 0.0f;
    result.Color0 *= inverseWeight;
    result.Color1 *= inverseWeight;

    //an interpolation across an edge counts for less, so the history of exact values wins there.
    float sampleWeight = (interpolated.x ? SSGI_UPSAMPLE_INTERPOLATED_WEIGHT : 1.0f) * (interpolated.y ? SSGI_UPSAMPLE_INTERPOLATED_WEIGHT : 1.0f);
    result.SampleWeight = totalWeight > 0.0f ? sampleWeight * max(coverage, 0.0625f) : 0.0f;
    return result;
}

#if defined(SSGI_FULL_RES_TEMPORAL_USE_HISTORY_CLIPPING)
void ClipHistory(UpsampledLighting upsampled, inout float4 historyColor0, inout float4 historyColor1)
{
    float4 allowanceColor0 = max(upsampled.Maximum0 - upsampled.Minimum0, max(abs(upsampled.Minimum0), abs(upsampled.Maximum0))) * SSGI_FULL_RES_TEMPORAL_CLIP_EXPANSION + 0.005f;
    float4 allowanceColor1 = max(upsampled.Maximum1 - upsampled.Minimum1, max(abs(upsampled.Minimum1), abs(upsampled.Maximum1))) * SSGI_FULL_RES_TEMPORAL_CLIP_EXPANSION + 0.005f;
    historyColor0 = clamp(historyColor0, upsampled.Minimum0 - allowanceColor0, upsampled.Maximum0 + allowanceColor0);
    historyColor1 = clamp(historyColor1, upsampled.Minimum1 - allowanceColor1, upsampled.Maximum1 + allowanceColor1);
}
#endif

#elif defined(SSGI_FULL_RES_TEMPORAL_USE_HISTORY_CLIPPING)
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
                currentSHColor0ClipTile[tileIndex] = currentSHColor0.Load(int3(samplePixel, 0));
                currentSHColor1ClipTile[tileIndex] = currentSHColor1.Load(int3(samplePixel, 0));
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
    #if !defined(SSGI_UPSAMPLE_HALF_RESOLUTION)
    outputColor0 = currentSHColor0.Load(int3(outputPixel, 0));
    outputColor1 = currentSHColor1.Load(int3(outputPixel, 0));
    bool currentIsValid = all(isfinite(outputColor0)) && all(isfinite(outputColor1));

    if (!currentIsValid)
    {
        outputColor0 = 0.0f;
        outputColor1 = 0.0f;
        outputMetadata = 0.0f;
        return;
    }
    #endif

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

    #if defined(SSGI_UPSAMPLE_HALF_RESOLUTION)
        UpsampledLighting upsampled = InterpolateUpsampledTexels(outputPixel, currentGeometry, rectangleMin, rectangleMax);
        float sampleWeight = upsampled.SampleWeight;

        if (sampleWeight <= 0.0f)
        {
            outputMetadata = 0.0f;
            return;
        }

        outputColor0 = upsampled.Color0;
        outputColor1 = upsampled.Color1;
        outputMetadata = float2(currentGeometry.a, 1.0f + sampleWeight); //one plus the accumulated weight; below one reads as no history
    #else
        outputMetadata = float2(currentGeometry.a, 1.0f);
    #endif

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
        #if defined(SSGI_UPSAMPLE_HALF_RESOLUTION)
            ClipHistory(upsampled, historyColor0, historyColor1);
        #else
            ClipHistory(outputPixel, rectangleMin, rectangleMax, outputColor0, outputColor1, historyColor0, historyColor1);
        #endif
    #endif

    float maximumHistory = max(SSGI_FULL_RES_TEMPORAL_MAX_HISTORY, 1.0f);
    #if defined(SSGI_UPSAMPLE_HALF_RESOLUTION)
        float cappedHistoryLength = min(max(historyLength - 1.0f, 0.0f), (maximumHistory - 1.0f) * SSGI_UPSAMPLE_MEAN_WEIGHT);
        float currentAlpha = max(sampleWeight / (cappedHistoryLength + sampleWeight),
            saturate(SSGI_FULL_RES_TEMPORAL_MIN_ALPHA * sampleWeight / SSGI_UPSAMPLE_MEAN_WEIGHT));
    #else
        float sampleWeight = 0.0f;
        float cappedHistoryLength = min(historyLength, maximumHistory - 1.0f);
        float currentAlpha = max(rcp(cappedHistoryLength + 1.0f), saturate(SSGI_FULL_RES_TEMPORAL_MIN_ALPHA));
    #endif

    //fade the final color blend directly and discount the age carried forward with that history.
    float historyBlend = (1.0f - currentAlpha) * historyConfidence;
    float accumulatedFrames = 1.0f + sampleWeight + cappedHistoryLength * historyConfidence;

    outputColor0 = lerp(outputColor0, historyColor0, historyBlend);
    outputColor1 = lerp(outputColor1, historyColor1, historyBlend);
    outputMetadata.y = accumulatedFrames;
}
