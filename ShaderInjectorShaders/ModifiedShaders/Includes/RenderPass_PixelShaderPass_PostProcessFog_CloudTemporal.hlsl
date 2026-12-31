#include "ShaderIncludes.hlsl"
#include "LibraryDynamicSkyOuterAtmosphere.hlsl"
#include "LibraryVolumetricCloudDepth.hlsl"

//the trace is 1/8 resolution and this history is half resolution: each frame refreshes one of the sixteen history
//pixels under every trace pixel (see GetVolumetricCloudSubpixel). history stays scene-linear, so exposure changes need
//no rescaling. history is clamped only around fresh samples; held pixels keep their wind- and camera-reprojected
//history, which avoids holes and flicker from the sparse 1/8-resolution neighbourhood.

//History kept when a pixel gets a new cloud sample. Higher is smoother and less noisy, lower reacts faster.

//clouds get built up over several frames, this is how much of the old image is kept when a pixel gets new cloud data
//HIGHER VALUES: smoother, less noise
//LOWER VALUES: reacts faster to changes, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.88
// [CONFIG RANGE]: [0, 0.99]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Reconstruction
#define CLOUD_TEMPORAL_REFRESH_HOLD_WEIGHT 0.88

//History kept by pixels that were not sampled this frame (each pixel is sampled every 16 frames).

//how much of the old cloud image is kept on pixels that got nothing new this frame (every pixel only gets new data once every 16 frames)
//HIGHER VALUES: smoother and more stable
//LOWER VALUES: updates faster, but can flicker
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.985
// [CONFIG RANGE]: [0.5, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Reconstruction
#define CLOUD_TEMPORAL_HOLD_HISTORY_WEIGHT 0.985

//How tightly history is limited to nearby new samples. Lower removes ghosting faster but can flicker.

//how different the old cloud image can be from the new one before it gets corrected
//HIGHER VALUES: smoother, but clouds can leave trails
//LOWER VALUES: gets rid of trails faster, but can flicker
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.5
// [CONFIG RANGE]: [0.5, 5]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Reconstruction
#define CLOUD_TEMPORAL_VARIANCE_CLIP 1.5

//How much that limit also applies to unsampled pixels. Raise slightly if clouds leave trails; 0 avoids holes and flicker.

//does the same correction on pixels that got nothing new this frame, raise it a little if clouds leave trails (0 avoids holes and flicker)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Reconstruction
#define CLOUD_TEMPORAL_HOLD_CLAMP_STRENGTH 0.0

//How far (in pixels) each new sample spreads. Larger hides the sampling grid but softens detail.

//how far every new cloud sample gets spread out to its neighbors, in pixels
//HIGHER VALUES: hides the dot pattern, but softer detail
//LOWER VALUES: sharper, but you can start to see a grid
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.0
// [CONFIG RANGE]: [1, 4]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Reconstruction
#define CLOUD_TEMPORAL_REFRESH_RADIUS 2.0

//History kept while the camera moves.

//how much of the old cloud image is kept while the camera is moving
//HIGHER VALUES: smoother, but clouds can smear
//LOWER VALUES: cleaner in motion, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.96
// [CONFIG RANGE]: [0.5, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Reconstruction
#define CLOUD_TEMPORAL_PANNING_HOLD_WEIGHT 0.96

//Camera motion (pixels per frame) at which the panning history weight fully applies.

//how fast the camera has to move (pixels per frame) for CLOUD_TEMPORAL_PANNING_HOLD_WEIGHT to fully take over
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 3.0
// [CONFIG RANGE]: [0.5, 20]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Reconstruction
#define CLOUD_TEMPORAL_MOTION_PIXELS 3.0

//Blur used to rebuild the current frame from sparse samples. Higher is smoother, lower is sharper.

//blur that fills in the gaps between new cloud samples
//HIGHER VALUES: smoother
//LOWER VALUES: sharper, but can look grainy
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.55
// [CONFIG RANGE]: [0.2, 2]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Reconstruction
#define CLOUD_TEMPORAL_RECONSTRUCTION_SIGMA 0.55

//Blur used where no history exists yet (screen edges after fast turns); hides blockiness.

//blur that is used where there is no old cloud image yet (like the screen edges after a quick turn), higher values hide the blockiness better
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0.2, 3]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Reconstruction
#define CLOUD_TEMPORAL_FALLBACK_SIGMA 1.0

Texture2D<float4> CurrentCloudLayer      : register(t0, space0);
Texture2D<float4> CloudTraceDepthTexture : register(t1, space0);
Texture2D<float4> PreviousCloudHistory   : register(t2, space0);

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b0, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

struct CloudTemporalPixelInput
{
    float4 position : SV_Position;
    float2 viewUV : TEXCOORD0;
};

struct CloudTemporalGuide
{
    float3 worldViewDirection;
    float cloudDistanceKm;
};

float LoadCloudTemporalSceneDepthKm(float2 viewUV, uint2 depthSize)
{
    //share the conservative view-local guide with the renderer so stochastic foreground coverage does not invalidate background history.
    uint2 depthPixel = SceneUVToTexturePixel(viewUV, depthSize);
    float deviceDepth = CloudTraceDepthTexture.Load(int3(depthPixel, 0)).r;

    if (deviceDepth == 0.0)
        return 0.0;

    return DeviceDepthToWorldDepth(deviceDepth, View_InvDeviceZToWorldZTransform) * 1.0e-5;
}

CloudTemporalGuide GetCloudTemporalGuide(float2 viewUV)
{
    CloudTemporalGuide cloudGuide;
    cloudGuide.worldViewDirection = SafeNormalize(mul(float4(ViewUVToNDC(viewUV), 1.0, 0.0), View_ScreenToTranslatedWorld).xyz);
    cloudGuide.cloudDistanceKm = 0.0;

    uint depthWidth;
    uint depthHeight;
    CloudTraceDepthTexture.GetDimensions(depthWidth, depthHeight);
    float sceneDepthKm = LoadCloudTemporalSceneDepthKm(viewUV, uint2(depthWidth, depthHeight));

#if defined(ENABLE_VOLUMETRIC_CLOUDS)
    if (!SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection))
        return cloudGuide;

    float3 cameraPositionKm = View_WorldCameraOrigin * 1.0e-5;
    VolumetricCloudContext cloudContext = CreateVolumetricCloudContext(cameraPositionKm, View_GameTime, RUNTIME_ATMOSPHERE_BOTTOM_RADIUS_KM, RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-5);
    float entryDistanceKm;
    float exitDistanceKm;

    //same rule as the trace: geometry entirely in front of the cloud layer does not shorten the ray, so pixels behind
    //foreground objects keep a valid anchor and history; geometry inside the layer clips the interval.
    if (!IntersectCloudLayer(cameraPositionKm, cloudGuide.worldViewDirection, VOLUMETRIC_CLOUD_HORIZON_TRACE_DISTANCE_KM, entryDistanceKm, exitDistanceKm, cloudContext))
        return cloudGuide;

    if (sceneDepthKm > 0.0)
    {
        float sceneRayDistanceKm = CloudViewDepthToRayDistanceKm(sceneDepthKm, cloudGuide.worldViewDirection, View_TranslatedWorldToView);

        if (sceneRayDistanceKm > entryDistanceKm)
            exitDistanceKm = min(exitDistanceKm, sceneRayDistanceKm);
    }

    //a cloud-layer anchor supplies finite parallax even when the scene depth is the sky's zero sentinel.
    //the near third of the interval sits closer to where visible cloud mass is than the midpoint of a long horizon ray.
    cloudGuide.cloudDistanceKm = lerp(entryDistanceKm, exitDistanceKm, 0.33);
#endif

    return cloudGuide;
}

bool GatherCloudTemporalHistory(uint2 historySize, CloudTemporalGuide cloudGuide, out float4 cloudHistory, out float historyConfidence, out float2 previousViewUV)
{
    cloudHistory = float4(0.0, 0.0, 0.0, 0.0);
    historyConfidence = 0.0;
    previousViewUV = float2(0.0, 0.0);

    if (View_CameraCut > 0.5 || View_FrameNumber <= 0 || cloudGuide.cloudDistanceKm <= 0.0)
        return false;

    uint previousWidth;
    uint previousHeight;
    PreviousCloudHistory.GetDimensions(previousWidth, previousHeight);

    //resizing creates fresh history allocations; a mismatched or bootstrap texture cannot be reprojected.
    if (any(uint2(previousWidth, previousHeight) != historySize))
        return false;

    //translate the finite cloud anchor into the previous view's origin before applying its projection matrix.
    float3 previousTranslatedAnchorCm = (View_WorldCameraOrigin + View_PrevPreViewTranslation) + cloudGuide.worldViewDirection * (cloudGuide.cloudDistanceKm * 1.0e5);

    //the cloud field translates rigidly with the wind: last frame, this cloud point sat upwind by wind * frame time.
    float frameSeconds = clamp(View_GameTime - View_PrevFrameGameTime, 0.0, 0.25);
    previousTranslatedAnchorCm.xy -= VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND * (frameSeconds * 1.0e5);
    float4 previousClip = mul(float4(previousTranslatedAnchorCm, 1.0), View_PrevTranslatedWorldToClip);

    if (!all(isfinite(previousClip)) || previousClip.w <= 1.0e-4)
        return false;

    previousViewUV = NDCToViewUV(previousClip.xy / previousClip.w);

    if (any(previousViewUV < 0.0) || any(previousViewUV > 1.0))
        return false;

    //Catmull-Rom over 4x4 history texels keeps history sharp while it is reprojected every frame (bilinear would blur
    //it a little more each frame of motion); clamping to the inner 2x2 prevents ringing.
    float2 historyPosition = previousViewUV * float2(historySize) - 0.5;
    int2 historyCorner = int2(floor(historyPosition));
    float2 fraction = historyPosition - (float2)historyCorner;
    float2 weights[4] =
    {
        fraction * (-0.5 + fraction * (1.0 - 0.5 * fraction)),
        1.0 + fraction * fraction * (-2.5 + 1.5 * fraction),
        fraction * (0.5 + fraction * (2.0 - 1.5 * fraction)),
        fraction * fraction * (-0.5 + 0.5 * fraction)
    };
    int2 maximumPixel = int2(historySize) - 1;
    float4 innerMinimum = 1.0e20;
    float4 innerMaximum = -1.0e20;

    [unroll]
    for (int row = 0; row < 4; row++)
    {
        [unroll]
        for (int column = 0; column < 4; column++)
        {
            int2 historyPixel = clamp(historyCorner + int2(column - 1, row - 1), int2(0, 0), maximumPixel);
            float4 previousCloud = PreviousCloudHistory.Load(int3(historyPixel, 0));
            cloudHistory += previousCloud * (weights[column].x * weights[row].y);

            if (row >= 1 && row <= 2 && column >= 1 && column <= 2)
            {
                innerMinimum = min(innerMinimum, previousCloud);
                innerMaximum = max(innerMaximum, previousCloud);
            }
        }
    }

    cloudHistory = clamp(cloudHistory, innerMinimum, innerMaximum);
    historyConfidence = 1.0;

    return true;
}

float4 LoadCurrentCloud(int2 tracePixel, int2 traceSize)
{
    float4 cloud = CurrentCloudLayer.Load(int3(clamp(tracePixel, int2(0, 0), traceSize - 1), 0));
    return all(isfinite(cloud)) ? cloud : float4(0.0, 0.0, 0.0, 1.0);
}

float4 main(CloudTemporalPixelInput input) : SV_Target0
{
    uint traceWidth;
    uint traceHeight;
    CurrentCloudLayer.GetDimensions(traceWidth, traceHeight);
    int2 traceSize = int2(traceWidth, traceHeight);
    uint2 historySize = (uint2)round(input.position.xy / max(input.viewUV, 1.0e-6));

    //this frame's trace samples sit at sub-pixel offsets; express this pixel in that jittered sample grid.
    float2 sampleGrid = input.viewUV * float2(traceSize) - 0.5 - GetVolumetricCloudSubpixelOffset(View_FrameNumber);
    int2 gridCorner = int2(floor(sampleGrid));
    float2 gridFraction = sampleGrid - (float2)gridCorner;

    //reconstruct the current frame with a gaussian over the 3x3 nearest trace samples: smoother than a bilinear lookup
    //of the sparse samples, and the same loads provide the neighbourhood statistics for history clipping.
    int2 centerSample = int2(round(sampleGrid));
    float4 currentSum = 0.0;
    float currentWeight = 0.0;
    float4 fallbackSum = 0.0;
    float fallbackWeight = 0.0;
    float4 momentSum = 0.0;
    float4 squaredMomentSum = 0.0;
    float4 neighborhoodMinimum = 1.0e20;
    float4 neighborhoodMaximum = -1.0e20;
    const float gaussianScale = -0.5 / (CLOUD_TEMPORAL_RECONSTRUCTION_SIGMA * CLOUD_TEMPORAL_RECONSTRUCTION_SIGMA);
    const float fallbackScale = -0.5 / (CLOUD_TEMPORAL_FALLBACK_SIGMA * CLOUD_TEMPORAL_FALLBACK_SIGMA);

    [unroll]
    for (int verticalOffset = -1; verticalOffset <= 1; verticalOffset++)
    {
        [unroll]
        for (int horizontalOffset = -1; horizontalOffset <= 1; horizontalOffset++)
        {
            int2 samplePixel = centerSample + int2(horizontalOffset, verticalOffset);
            float4 neighborCloud = LoadCurrentCloud(samplePixel, traceSize);
            float2 sampleOffset = (float2)samplePixel - sampleGrid;
            float sampleDistanceSquared = dot(sampleOffset, sampleOffset);
            float sampleWeight = exp(sampleDistanceSquared * gaussianScale);
            float fallbackSampleWeight = exp(sampleDistanceSquared * fallbackScale);

            currentSum += neighborCloud * sampleWeight;
            currentWeight += sampleWeight;
            fallbackSum += neighborCloud * fallbackSampleWeight;
            fallbackWeight += fallbackSampleWeight;
            momentSum += neighborCloud;
            squaredMomentSum += neighborCloud * neighborCloud;
            neighborhoodMinimum = min(neighborhoodMinimum, neighborCloud);
            neighborhoodMaximum = max(neighborhoodMaximum, neighborCloud);
        }
    }

    float4 currentCloud = currentSum / max(currentWeight, 1.0e-6);

    //tent falloff around the nearest fresh trace sample (distance in history pixels): pixels close to this frame's
    //samples take more of the current reconstruction, without the hard on/off that shows the refresh grid.
    float2 sampleDistance = min(gridFraction, 1.0 - gridFraction) * (float)VOLUMETRIC_CLOUD_TRACE_SUBPIXELS;
    float freshness = saturate(1.0 - sampleDistance.x / CLOUD_TEMPORAL_REFRESH_RADIUS) * saturate(1.0 - sampleDistance.y / CLOUD_TEMPORAL_REFRESH_RADIUS);

    CloudTemporalGuide cloudGuide = GetCloudTemporalGuide(input.viewUV);
    float4 cloudHistory;
    float historyConfidence;
    float2 previousViewUV;

    if (!GatherCloudTemporalHistory(historySize, cloudGuide, cloudHistory, historyConfidence, previousViewUV))
    {
        float4 fallbackCloud = fallbackSum / max(fallbackWeight, 1.0e-6);
        return float4(max(fallbackCloud.rgb, 0.0), saturate(fallbackCloud.a));
    }

    float4 neighborhoodMean = momentSum / 9.0;
    float4 neighborhoodDeviation = sqrt(max(squaredMomentSum / 9.0 - neighborhoodMean * neighborhoodMean, 0.0));
    float4 clipMinimum = max(neighborhoodMean - CLOUD_TEMPORAL_VARIANCE_CLIP * neighborhoodDeviation, neighborhoodMinimum);
    float4 clipMaximum = min(neighborhoodMean + CLOUD_TEMPORAL_VARIANCE_CLIP * neighborhoodDeviation, neighborhoodMaximum);
    float clampStrength = lerp(CLOUD_TEMPORAL_HOLD_CLAMP_STRENGTH, 1.0, freshness);
    cloudHistory = lerp(cloudHistory, clamp(cloudHistory, clipMinimum, clipMaximum), clampStrength);

    //held pixels follow the current reconstruction while the view moves, instead of clinging to stale history.
    float reprojectionPixels = length((previousViewUV - input.viewUV) * float2(historySize));
    float holdWeight = lerp(CLOUD_TEMPORAL_HOLD_HISTORY_WEIGHT, CLOUD_TEMPORAL_PANNING_HOLD_WEIGHT, saturate(reprojectionPixels / CLOUD_TEMPORAL_MOTION_PIXELS));

    float historyWeight = lerp(holdWeight, CLOUD_TEMPORAL_REFRESH_HOLD_WEIGHT, freshness) * saturate(historyConfidence);
    float4 filteredCloud = lerp(currentCloud, cloudHistory, historyWeight);

    return float4(max(filteredCloud.rgb, 0.0), saturate(filteredCloud.a));
}
