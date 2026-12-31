#include "ShaderIncludes.hlsl"
#include "LibraryDynamicSkyAerialTransport.hlsl"
#include "LibraryDynamicSkyCloudLayers.hlsl"
#include "LibraryVolumetricCloudDepth.hlsl"

Texture2DArray<float4> CurrentAerialScattering : register(t0, space0);
Texture2DArray<float4> CurrentAerialTransmittance : register(t1, space0);
Texture2DArray<float4> PreviousAerialScattering : register(t2, space0);
Texture2DArray<float4> PreviousAerialTransmittance : register(t3, space0);
RWTexture2DArray<float4> OutputAerialScattering : register(u0, space0);
RWTexture2DArray<float4> OutputAerialTransmittance : register(u1, space0);

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b0, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

bool IsAerialTemporalDepthCompatible(float referenceDepthKm, float sampleDepthKm)
{
    if ((referenceDepthKm == 0.0) != (sampleDepthKm == 0.0))
        return false;

    float depthToleranceKm = AERIAL_PERSPECTIVE_HISTORY_DEPTH_ABSOLUTE_TOLERANCE_KM + AERIAL_PERSPECTIVE_HISTORY_DEPTH_RELATIVE_TOLERANCE * referenceDepthKm;

    return abs(referenceDepthKm - sampleDepthKm) <= depthToleranceKm;
}

bool GetAerialPreviousViewUV(float2 viewUV, uint2 currentSize, float sceneViewDepthKm, bool checkPrefixParallax, out float2 previousViewUV, out float expectedPreviousDepthKm)
{
    previousViewUV = float2(0.0, 0.0);
    expectedPreviousDepthKm = 0.0;

    if (View_CameraCut > 0.5 || View_FrameNumber <= 0 || length(View_WorldCameraOrigin - View_PrevWorldCameraOrigin) * 1.0e-5 > AERIAL_PERSPECTIVE_HISTORY_MAX_CAMERA_MOVEMENT_KM)
        return false;

    float3 worldViewDirection = SafeNormalize(mul(float4(ViewUVToNDC(viewUV), 1.0, 0.0), View_ScreenToTranslatedWorld).xyz);
    float anchorDistanceKm = 0.0;

    if (sceneViewDepthKm > 0.0)
    {
        anchorDistanceKm = CloudViewDepthToRayDistanceKm(sceneViewDepthKm, worldViewDirection, View_TranslatedWorldToView);
    }
    else
    {
        float3 atmosphereOriginMm;
        float ignoredDistanceMm;
        float entryDistanceKm;
        float exitDistanceKm;
        GetDynamicSkyOuterAtmosphereRay(View_WorldCameraOrigin.z, worldViewDirection.xzy, atmosphereOriginMm, ignoredDistanceMm);
        GetAerialPerspectiveRayInterval(atmosphereOriginMm, worldViewDirection.xzy, 1000000.0, entryDistanceKm, exitDistanceKm);

        //a finite anchor gives the nearby shadowed air camera parallax without treating the sky's zero depth as a surface.
        anchorDistanceKm = max(min(0.5 * (entryDistanceKm + exitDistanceKm), 20.0), 0.001);
    }

    float3 previousTranslatedAnchorCm = (View_WorldCameraOrigin + View_PrevPreViewTranslation) + worldViewDirection * (anchorDistanceKm * 1.0e5);
    float4 previousClip = mul(float4(previousTranslatedAnchorCm, 1.0), View_PrevTranslatedWorldToClip);

    if (!all(isfinite(previousClip)) || previousClip.w <= 1.0e-4)
        return false;

    previousViewUV = NDCToViewUV(previousClip.xy / previousClip.w);

    if (sceneViewDepthKm > 0.0)
        expectedPreviousDepthKm = abs(mul(float4(previousTranslatedAnchorCm, 1.0), View_PrevTranslatedWorldToView).z) * 1.0e-5;

    //the shaft visibility has no cloud-shell boundaries, so it keeps its history while the camera moves.
    if (!checkPrefixParallax)
        return all(previousViewUV >= 0.0) && all(previousViewUV <= 1.0);

    float maximumCloudDistanceKm = VOLUMETRIC_CLOUD_HORIZON_TRACE_DISTANCE_KM;

    if (sceneViewDepthKm > 0.0)
        maximumCloudDistanceKm = min(maximumCloudDistanceKm, anchorDistanceKm);

    float distancesKm[3] = { maximumCloudDistanceKm, maximumCloudDistanceKm, maximumCloudDistanceKm };
    float3 cameraPositionKm = View_WorldCameraOrigin * 1.0e-5;

#if defined(ENABLE_CLOUDS_2D)
    float intersectionDistanceKm;

    if (IntersectCloud2DShell(cameraPositionKm, worldViewDirection, CLOUD_2D_STRATUS_ALTITUDE_KM, maximumCloudDistanceKm, intersectionDistanceKm))
        distancesKm[0] = intersectionDistanceKm;

    if (IntersectCloud2DShell(cameraPositionKm, worldViewDirection, CLOUD_2D_ALTOCUMULUS_ALTITUDE_KM, maximumCloudDistanceKm, intersectionDistanceKm))
        distancesKm[1] = intersectionDistanceKm;
#endif

#if defined(ENABLE_VOLUMETRIC_CLOUDS)
    VolumetricCloudContext cloudContext = CreateVolumetricCloudContext(cameraPositionKm, View_GameTime, RUNTIME_ATMOSPHERE_BOTTOM_RADIUS_KM, RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-5);
    float cloudEntryDistanceKm;
    float cloudExitDistanceKm;

    if (IntersectCloudLayer(cameraPositionKm, worldViewDirection, maximumCloudDistanceKm, cloudEntryDistanceKm, cloudExitDistanceKm, cloudContext))
        distancesKm[2] = 0.5 * (cloudEntryDistanceKm + cloudExitDistanceKm);
#endif

    //one history UV keeps all cumulative prefixes coherent; reject it when translation would misregister a cloud boundary.
    //rotation alone projects every point along the ray to the same old UV and therefore keeps the accumulated history.
    [unroll]
    for (int layerIndex = 0; layerIndex < 3; layerIndex++)
    {
        float3 previousBoundaryCm = (View_WorldCameraOrigin + View_PrevPreViewTranslation) + worldViewDirection * (distancesKm[layerIndex] * 1.0e5);
        float4 previousBoundaryClip = mul(float4(previousBoundaryCm, 1.0), View_PrevTranslatedWorldToClip);

        if (previousBoundaryClip.w > 1.0e-4)
        {
            float2 boundaryUV = NDCToViewUV(previousBoundaryClip.xy / previousBoundaryClip.w);

            if (length((boundaryUV - previousViewUV) * float2(currentSize)) > AERIAL_PERSPECTIVE_HISTORY_MAX_PREFIX_PARALLAX_PIXELS)
                return false;
        }
    }

    return all(previousViewUV >= 0.0) && all(previousViewUV <= 1.0);
}

//light-shaft visibility (layer 4): reprojected for sky and geometry alike, since both feed the game fog. the samples
//are jittered every frame, so the history is what turns them into clean shafts.
//directional layers (the rain slices) do not depend on the scene depth: they reproject like sky and every neighbour is
//compatible, which keeps them smooth across silhouettes.
float4 ResolveAerialAuxiliaryHistory(int2 currentPixel, uint2 currentSize, float currentSceneDepthKm, uint layer, bool directional)
{
    float4 currentShaft = CurrentAerialScattering.Load(int4(currentPixel, layer, 0));

    if (directional)
        currentSceneDepthKm = 0.0;

    uint historyWidth;
    uint historyHeight;
    uint historyLayers;
    PreviousAerialScattering.GetDimensions(historyWidth, historyHeight, historyLayers);
    float2 viewUV = (float2(currentPixel) + 0.5) / float2(currentSize);
    float2 previousViewUV;
    float expectedPreviousDepthKm;

    if (historyLayers <= layer || any(uint2(historyWidth, historyHeight) != currentSize) ||
        !GetAerialPreviousViewUV(viewUV, currentSize, currentSceneDepthKm, false, previousViewUV, expectedPreviousDepthKm))
    {
        return currentShaft;
    }

    float2 historyPosition = previousViewUV * float2(currentSize) - 0.5;
    int2 historyCorner = int2(floor(historyPosition));
    float2 historyFraction = frac(historyPosition);
    float4 historyShaft = float4(0.0, 0.0, 0.0, 0.0);
    float historyConfidence = 0.0;

    [unroll]
    for (int verticalOffset = 0; verticalOffset < 2; verticalOffset++)
    {
        [unroll]
        for (int horizontalOffset = 0; horizontalOffset < 2; horizontalOffset++)
        {
            int2 historyPixel = historyCorner + int2(horizontalOffset, verticalOffset);

            if (any(historyPixel < 0) || any(historyPixel >= int2(currentSize)))
                continue;

            float frameTag = PreviousAerialTransmittance.Load(int4(historyPixel, 0, 0)).a;
            float previousGameTime = PreviousAerialTransmittance.Load(int4(historyPixel, 1, 0)).a;
            float previousSceneDepthKm = PreviousAerialTransmittance.Load(int4(historyPixel, 2, 0)).a;
            float elapsedSeconds = View_GameTime - previousGameTime;

            if (frameTag != float(View_FrameNumber) || !isfinite(elapsedSeconds) || elapsedSeconds < 0.0 || elapsedSeconds > AERIAL_PERSPECTIVE_HISTORY_MAX_FRAME_SECONDS || (!directional && !IsAerialTemporalDepthCompatible(expectedPreviousDepthKm, previousSceneDepthKm)))
                continue;

            float4 sampledShaft = PreviousAerialScattering.Load(int4(historyPixel, layer, 0));

            if (!all(isfinite(sampledShaft)))
                continue;

            float sampleWeight = lerp(1.0 - historyFraction.x, historyFraction.x, float(horizontalOffset)) * lerp(1.0 - historyFraction.y, historyFraction.y, float(verticalOffset));
            historyShaft += sampledShaft * sampleWeight;
            historyConfidence += sampleWeight;
        }
    }

    if (historyConfidence <= 1.0e-6)
        return currentShaft;

    float4 neighborhoodMinimum = currentShaft;
    float4 neighborhoodMaximum = currentShaft;

    [unroll]
    for (int neighborIndex = 0; neighborIndex < 9; neighborIndex++)
    {
        int2 neighborPixel = clamp(currentPixel + int2(neighborIndex % 3 - 1, neighborIndex / 3 - 1), int2(0, 0), int2(currentSize) - 1);

        if (!directional && !IsAerialTemporalDepthCompatible(currentSceneDepthKm, CurrentAerialTransmittance.Load(int4(neighborPixel, 2, 0)).a))
            continue;

        float4 neighborShaft = CurrentAerialScattering.Load(int4(neighborPixel, layer, 0));
        neighborhoodMinimum = min(neighborhoodMinimum, neighborShaft);
        neighborhoodMaximum = max(neighborhoodMaximum, neighborShaft);
    }

    float4 clippedShaft = clamp(historyShaft / historyConfidence, neighborhoodMinimum, neighborhoodMaximum);
    return lerp(currentShaft, clippedShaft, AERIAL_PERSPECTIVE_HISTORY_WEIGHT * saturate(historyConfidence));
}

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadID : SV_DispatchThreadID)
{
    uint currentWidth;
    uint currentHeight;
    uint currentLayers;
    CurrentAerialScattering.GetDimensions(currentWidth, currentHeight, currentLayers);
    uint2 currentSize = uint2(currentWidth, currentHeight);

    if (any(dispatchThreadID.xy >= currentSize))
        return;

    int2 currentPixel = int2(dispatchThreadID.xy);
    float currentSceneDepthKm = CurrentAerialTransmittance.Load(int4(currentPixel, 2, 0)).a;
    uint outputWidth;
    uint outputHeight;
    uint outputLayers;
    OutputAerialScattering.GetDimensions(outputWidth, outputHeight, outputLayers);

    if (outputLayers > AERIAL_LIGHT_SHAFT_LAYER)
        OutputAerialScattering[uint3(currentPixel, AERIAL_LIGHT_SHAFT_LAYER)] = ResolveAerialAuxiliaryHistory(currentPixel, currentSize, currentSceneDepthKm, AERIAL_LIGHT_SHAFT_LAYER, false);

    if (outputLayers > AERIAL_RAIN_SLICE_LAYER)
        OutputAerialScattering[uint3(currentPixel, AERIAL_RAIN_SLICE_LAYER)] = ResolveAerialAuxiliaryHistory(currentPixel, currentSize, currentSceneDepthKm, AERIAL_RAIN_SLICE_LAYER, true);
    float currentTopology = CurrentAerialScattering.Load(int4(currentPixel, 3, 0)).a;
    float4 currentScattering[4];
    float4 currentTransmittance[4];
    float4 historyScattering[4];
    float3 historyTransmittance[4];

    [unroll]
    for (int prefixIndex = 0; prefixIndex < 4; prefixIndex++)
    {
        currentScattering[prefixIndex] = CurrentAerialScattering.Load(int4(currentPixel, prefixIndex, 0));
        currentTransmittance[prefixIndex] = CurrentAerialTransmittance.Load(int4(currentPixel, prefixIndex, 0));
        historyScattering[prefixIndex] = float4(0.0, 0.0, 0.0, 0.0);
        historyTransmittance[prefixIndex] = float3(0.0, 0.0, 0.0);
    }

#if defined(ENABLE_INNER_ATMOSTPHERE) && defined(ENABLE_AERIAL_GAME_FOG_CONTEXTS)
    //with game fog contexts only sky texels are ever read downstream: the upsample rejects any texel with geometry
    //coverage, and both the history taps and the neighbourhood clamp below only mix texels of the same depth class
    //(sky with sky). Geometry texels therefore pass their current values and metadata straight through (the next
    //frame's history checks still see a valid frame tag, time and depth) and skip reprojection and clamping.
    if (currentSceneDepthKm > 0.0)
    {
        [unroll]
        for (int passIndex = 0; passIndex < 4; passIndex++)
        {
            float4 passScattering = currentScattering[passIndex];

            if (passIndex == 3)
                passScattering.a = currentTopology;

            OutputAerialScattering[uint3(currentPixel, passIndex)] = passScattering;
            OutputAerialTransmittance[uint3(currentPixel, passIndex)] = float4(saturate(currentTransmittance[passIndex].rgb), currentTransmittance[passIndex].a);
        }
        return;
    }
#endif

    uint historyWidth;
    uint historyHeight;
    uint historyLayers;
    PreviousAerialScattering.GetDimensions(historyWidth, historyHeight, historyLayers);
    float2 previousViewUV;
    float expectedPreviousDepthKm;
    float historyConfidence = 0.0;
    float2 viewUV = (float2(currentPixel) + 0.5) / float2(currentSize);

    if (all(uint2(historyWidth, historyHeight) == currentSize) && historyLayers >= 4u && GetAerialPreviousViewUV(viewUV, currentSize, currentSceneDepthKm, true, previousViewUV, expectedPreviousDepthKm))
    {
        float2 historyPosition = previousViewUV * float2(currentSize) - 0.5;
        int2 historyCorner = int2(floor(historyPosition));
        float2 historyFraction = frac(historyPosition);

        [unroll]
        for (int verticalOffset = 0; verticalOffset < 2; verticalOffset++)
        {
            [unroll]
            for (int horizontalOffset = 0; horizontalOffset < 2; horizontalOffset++)
            {
                int2 historyPixel = historyCorner + int2(horizontalOffset, verticalOffset);

                if (any(historyPixel < 0) || any(historyPixel >= int2(currentSize)))
                    continue;

                float frameTag = PreviousAerialTransmittance.Load(int4(historyPixel, 0, 0)).a;
                float previousGameTime = PreviousAerialTransmittance.Load(int4(historyPixel, 1, 0)).a;
                float previousSceneDepthKm = PreviousAerialTransmittance.Load(int4(historyPixel, 2, 0)).a;
                float previousTopology = PreviousAerialScattering.Load(int4(historyPixel, 3, 0)).a;
                float elapsedSeconds = View_GameTime - previousGameTime;

                //zero bootstrap, missed frames, cuts, disocclusion and cloud-shell order changes all restart from the current trace.
                if (frameTag != float(View_FrameNumber) || !isfinite(elapsedSeconds) || elapsedSeconds < 0.0 || elapsedSeconds > AERIAL_PERSPECTIVE_HISTORY_MAX_FRAME_SECONDS || previousTopology != currentTopology || !IsAerialTemporalDepthCompatible(expectedPreviousDepthKm, previousSceneDepthKm))
                    continue;

                float horizontalWeight = lerp(1.0 - historyFraction.x, historyFraction.x, float(horizontalOffset));
                float verticalWeight = lerp(1.0 - historyFraction.y, historyFraction.y, float(verticalOffset));
                float sampleWeight = horizontalWeight * verticalWeight;
                bool finiteHistory = true;
                float4 sampledScattering[4];
                float3 sampledTransmittance[4];

                [unroll]
                for (int prefixIndex = 0; prefixIndex < 4; prefixIndex++)
                {
                    sampledScattering[prefixIndex] = PreviousAerialScattering.Load(int4(historyPixel, prefixIndex, 0));
                    sampledTransmittance[prefixIndex] = PreviousAerialTransmittance.Load(int4(historyPixel, prefixIndex, 0)).rgb;
                    finiteHistory = finiteHistory && all(isfinite(sampledScattering[prefixIndex])) && all(isfinite(sampledTransmittance[prefixIndex]));
                }

                if (!finiteHistory)
                    continue;

                [unroll]
                for (int prefixIndex = 0; prefixIndex < 4; prefixIndex++)
                {
                    historyScattering[prefixIndex] += sampledScattering[prefixIndex] * sampleWeight;
                    historyTransmittance[prefixIndex] += sampledTransmittance[prefixIndex] * sampleWeight;
                }

                historyConfidence += sampleWeight;
            }
        }
    }

    //depth class of each 3x3 neighbour, loaded once for all four prefixes.
    int2 neighborPixels[9];
    bool neighborCompatible[9];

    [unroll]
    for (int neighborIndex = 0; neighborIndex < 9; neighborIndex++)
    {
        neighborPixels[neighborIndex] = clamp(currentPixel + int2(neighborIndex % 3 - 1, neighborIndex / 3 - 1), int2(0, 0), int2(currentSize) - 1);
        neighborCompatible[neighborIndex] = historyConfidence > 1.0e-6 &&
            IsAerialTemporalDepthCompatible(currentSceneDepthKm, CurrentAerialTransmittance.Load(int4(neighborPixels[neighborIndex], 2, 0)).a);
    }

    [unroll]
    for (int prefixIndex = 0; prefixIndex < 4; prefixIndex++)
    {
        float4 filteredScattering = currentScattering[prefixIndex];
        float3 filteredTransmittance = currentTransmittance[prefixIndex].rgb;

        if (historyConfidence > 1.0e-6)
        {
            float4 neighborhoodMinimumScattering = filteredScattering;
            float4 neighborhoodMaximumScattering = filteredScattering;
            float3 neighborhoodMinimumTransmittance = filteredTransmittance;
            float3 neighborhoodMaximumTransmittance = filteredTransmittance;

            [unroll]
            for (int neighborIndex = 0; neighborIndex < 9; neighborIndex++)
            {
                if (!neighborCompatible[neighborIndex])
                    continue;

                float4 neighborScattering = CurrentAerialScattering.Load(int4(neighborPixels[neighborIndex], prefixIndex, 0));
                float3 neighborTransmittance = CurrentAerialTransmittance.Load(int4(neighborPixels[neighborIndex], prefixIndex, 0)).rgb;
                neighborhoodMinimumScattering = min(neighborhoodMinimumScattering, neighborScattering);
                neighborhoodMaximumScattering = max(neighborhoodMaximumScattering, neighborScattering);
                neighborhoodMinimumTransmittance = min(neighborhoodMinimumTransmittance, neighborTransmittance);
                neighborhoodMaximumTransmittance = max(neighborhoodMaximumTransmittance, neighborTransmittance);
            }

            float4 clippedScattering = clamp(historyScattering[prefixIndex] / historyConfidence, neighborhoodMinimumScattering, neighborhoodMaximumScattering);
            float3 clippedTransmittance = clamp(historyTransmittance[prefixIndex] / historyConfidence, neighborhoodMinimumTransmittance, neighborhoodMaximumTransmittance);
            float historyWeight = AERIAL_PERSPECTIVE_HISTORY_WEIGHT * saturate(historyConfidence);
            filteredScattering = lerp(filteredScattering, clippedScattering, historyWeight);
            filteredTransmittance = lerp(filteredTransmittance, clippedTransmittance, historyWeight);
        }

        if (prefixIndex == 3)
            filteredScattering.a = currentTopology;

        //metadata is always the current frame's guide, never temporally blended or interpreted as transmittance.
        OutputAerialScattering[uint3(currentPixel, prefixIndex)] = filteredScattering;
        OutputAerialTransmittance[uint3(currentPixel, prefixIndex)] = float4(saturate(filteredTransmittance), currentTransmittance[prefixIndex].a);
    }
}
