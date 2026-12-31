#ifndef LIBRARY_DYNAMIC_SKY_AERIAL_TRANSPORT
//[NO CONFIG]
#define LIBRARY_DYNAMIC_SKY_AERIAL_TRANSPORT

#include "LibraryDynamicSkyAerialSettings.hlsl"
#include "LibraryDynamicSkyAerialPerspective.hlsl"

struct AerialPerspectivePrefixes
{
    float3 scattering[4];
    float3 transmittance[4];
    float3 unshadowedScattering;
};

AerialPerspectivePrefixes CreateNeutralAerialPerspectivePrefixes()
{
    AerialPerspectivePrefixes prefixes;
    prefixes.unshadowedScattering = float3(0.0, 0.0, 0.0);

    [unroll]
    for (int prefixIndex = 0; prefixIndex < 4; prefixIndex++)
    {
        prefixes.scattering[prefixIndex] = float3(0.0, 0.0, 0.0);
        prefixes.transmittance[prefixIndex] = float3(1.0, 1.0, 1.0);
    }

    return prefixes;
}

AerialPerspectivePrefixes IntegrateDynamicSkyAerialPrefixes(
    Texture2D<float4> transmittanceTexture,
    Texture2D<float4> multipleScatteringTexture,
    SamplerState lookupSampler,
    AerialPerspectiveContext context,
    float cloudDistancesKm[3])
{
    AerialPerspectivePrefixes prefixes = CreateNeutralAerialPerspectivePrefixes();
    uint layerOrder[3] = { 0u, 1u, 2u };

    [unroll]
    for (int sortPass = 0; sortPass < 3; sortPass++)
    {
        [unroll]
        for (int layerIndex = 0; layerIndex < 2; layerIndex++)
        {
            if (cloudDistancesKm[layerOrder[layerIndex]] > cloudDistancesKm[layerOrder[layerIndex + 1]])
            {
                uint temporaryIndex = layerOrder[layerIndex];
                layerOrder[layerIndex] = layerOrder[layerIndex + 1];
                layerOrder[layerIndex + 1] = temporaryIndex;
            }
        }
    }

    float entryDistanceKm;
    float exitDistanceKm;

    if (!context.integrateAtmosphere || !GetAerialPerspectiveRayInterval(context.atmosphereOriginMm, context.worldViewDirection.xzy, context.maximumRayDistanceKm, entryDistanceKm, exitDistanceKm))
        return prefixes;

    AerialPerspectiveResult integral;
    integral.airTransmittance = float3(1.0, 1.0, 1.0);
    integral.cloudTransmittance = 1.0;
    integral.cloudScattering = float3(0.0, 0.0, 0.0);
    integral.unshadowedAirScattering = float3(0.0, 0.0, 0.0);
    integral.shadowedAirScattering = float3(0.0, 0.0, 0.0);
    float previousDistanceKm = entryDistanceKm;
    int sampleIndex = 0;

    //steps per region follow the square root of its length instead of the length itself. a sky ray is hundreds of km
    //long, so length shares left the air under and inside the cloud layer (where cloud shadows fall) one step or two.
    float regionWeightSum = 0.0;

    [unroll]
    for (int weightIndex = 0; weightIndex < 4; weightIndex++)
    {
        float weightBeginKm = weightIndex == 0 ? entryDistanceKm : clamp(cloudDistancesKm[layerOrder[weightIndex - 1]], entryDistanceKm, exitDistanceKm);
        float weightEndKm = weightIndex == 3 ? exitDistanceKm : clamp(cloudDistancesKm[layerOrder[weightIndex]], entryDistanceKm, exitDistanceKm);
        regionWeightSum += sqrt(max(weightEndKm - weightBeginKm, 0.0));
    }

    regionWeightSum = max(regionWeightSum, 1.0e-6);

    [loop]
    for (int regionIndex = 0; regionIndex < 4; regionIndex++)
    {
        uint prefixIndex = 3u;
        float regionEndKm = exitDistanceKm;

        if (regionIndex < 3)
        {
            prefixIndex = layerOrder[regionIndex];
            regionEndKm = clamp(cloudDistancesKm[prefixIndex], entryDistanceKm, exitDistanceKm);
        }

        float regionLengthKm = max(regionEndKm - previousDistanceKm, 0.0);

        if (regionLengthKm > 0.0)
        {
            int regionSteps = max(1, (int)round((float)AERIAL_PERSPECTIVE_STEPS * sqrt(regionLengthKm) / regionWeightSum));

            [loop]
            for (int stepIndex = 0; stepIndex < regionSteps; stepIndex++)
            {
                float beginFraction = (float)stepIndex / (float)regionSteps;
                float endFraction = (float)(stepIndex + 1) / (float)regionSteps;
                float beginDistanceKm = previousDistanceKm + regionLengthKm * beginFraction * beginFraction;
                float endDistanceKm = previousDistanceKm + regionLengthKm * endFraction * endFraction;
                float viewSamplePhase = lerp(0.5, frac(context.raymarchJitter.x + (float)sampleIndex * 0.61803398875), saturate(AERIAL_PERSPECTIVE_JITTER_STRENGTH));
                float shadowSamplePhase = lerp(0.5, frac(context.raymarchJitter.y + (float)sampleIndex * 0.75487766625), saturate(AERIAL_PERSPECTIVE_CLOUD_SHADOW_JITTER_STRENGTH));

                //the source and extinction are identical to the original marcher; only view-cloud composition is deferred.
                IntegrateAerialPerspectiveSegment(transmittanceTexture, multipleScatteringTexture, lookupSampler, context, beginDistanceKm, endDistanceKm, viewSamplePhase, shadowSamplePhase, integral);
                sampleIndex++;
            }
        }

        prefixes.scattering[prefixIndex] = integral.shadowedAirScattering;
        prefixes.transmittance[prefixIndex] = integral.airTransmittance;
        previousDistanceKm = regionEndKm;
    }

    prefixes.unshadowedScattering = integral.unshadowedAirScattering;

    return prefixes;
}

AerialPerspectiveResult CompositeDynamicSkyAerialPrefixes(AerialPerspectivePrefixes prefixes, AerialPerspectiveCloudLayer cloudLayers[3])
{
    uint layerOrder[3] = { 0u, 1u, 2u };

    [unroll]
    for (int sortPass = 0; sortPass < 3; sortPass++)
    {
        [unroll]
        for (int layerIndex = 0; layerIndex < 2; layerIndex++)
        {
            if (cloudLayers[layerOrder[layerIndex]].distanceKm > cloudLayers[layerOrder[layerIndex + 1]].distanceKm)
            {
                uint temporaryIndex = layerOrder[layerIndex];
                layerOrder[layerIndex] = layerOrder[layerIndex + 1];
                layerOrder[layerIndex + 1] = temporaryIndex;
            }
        }
    }

    AerialPerspectiveResult result;
    result.airTransmittance = saturate(prefixes.transmittance[3]);
    result.cloudTransmittance = 1.0;
    result.cloudScattering = float3(0.0, 0.0, 0.0);
    result.unshadowedAirScattering = max(prefixes.unshadowedScattering, 0.0);
    result.shadowedAirScattering = float3(0.0, 0.0, 0.0);
    float3 previousScattering = float3(0.0, 0.0, 0.0);
    float3 previousTransmittance = float3(1.0, 1.0, 1.0);

    [unroll]
    for (int regionIndex = 0; regionIndex < 4; regionIndex++)
    {
        uint prefixIndex = 3u;

        if (regionIndex < 3)
            prefixIndex = layerOrder[regionIndex];

        //shared temporal weights preserve the prefixes; these bounds also contain tiny reconstruction/half-float errors.
        float3 cumulativeScattering = clamp(prefixes.scattering[prefixIndex], previousScattering, max(prefixes.scattering[3], previousScattering));
        float3 cumulativeTransmittance = clamp(prefixes.transmittance[prefixIndex], result.airTransmittance, previousTransmittance);
        result.shadowedAirScattering += result.cloudTransmittance * (cumulativeScattering - previousScattering);

        if (regionIndex < 3)
        {
            result.cloudScattering += cumulativeTransmittance * result.cloudTransmittance * cloudLayers[prefixIndex].scattering;
            result.cloudTransmittance *= cloudLayers[prefixIndex].transmittance;
        }

        previousScattering = cumulativeScattering;
        previousTransmittance = cumulativeTransmittance;
    }

    return result;
}

//|||||||||||||||||||||||||||||||||| LIGHT SHAFTS ||||||||||||||||||||||||||||||||||
//the fraction of the sun's single scattering along a view ray that the clouds leave unshadowed, weighted the way an
//exponential ground haze scatters it: in-scattering from [a, b] is exp(-tau(a)) - exp(-tau(b)), so samples placed at
//equal steps of that quantity carry equal weight and the visibility is their plain average.

//haze optical depth from the camera to a distance along the ray; density is baseDensity * exp(-distance * slope).
float GetAerialShaftOpticalDepth(float distanceKm, float baseDensity, float slope)
{
    float exponent = distanceKm * slope;
    float shape = abs(exponent) > 1.0e-4 ? (1.0 - exp(-exponent)) / exponent : 1.0 - 0.5 * exponent;
    return baseDensity * distanceKm * shape;
}

float GetAerialShaftDistance(float opticalDepth, float baseDensity, float slope)
{
    if (abs(slope) < 1.0e-5)
        return opticalDepth / baseDensity;

    float remaining = 1.0 - opticalDepth * slope / baseDensity;
    return remaining > 1.0e-7 ? -log(remaining) / slope : 1.0e9;
}

float IntegrateAerialShaftSegment(AerialPerspectiveContext context, float3 lightDirection, float beginKm, float endKm, int sampleCount,
                                  float baseDensity, float slope, float2 jitter)
{
    if (endKm <= beginKm)
        return 1.0;

    float beginTransmittance = exp(-GetAerialShaftOpticalDepth(beginKm, baseDensity, slope));
    float endTransmittance = exp(-GetAerialShaftOpticalDepth(endKm, baseDensity, slope));
    float visibility = 0.0;

    [loop]
    for (int sampleIndex = 0; sampleIndex < sampleCount; sampleIndex++)
    {
        float scatterFraction = ((float)sampleIndex + jitter.x) / (float)sampleCount;
        float transmittance = max(lerp(beginTransmittance, endTransmittance, scatterFraction), 1.0e-30);
        float distanceKm = clamp(GetAerialShaftDistance(-log(transmittance), baseDensity, slope), beginKm, endKm);
        float3 samplePositionKm = context.cameraPositionKm + context.worldViewDirection * distanceKm;
        float shadowPhase = frac(jitter.y + (float)sampleIndex * 0.61803398875);
        visibility += SampleCloudSunTransmittance(samplePositionKm, lightDirection, AERIAL_LIGHT_SHAFT_SHADOW_STEPS, shadowPhase, context.cloudContext);
    }

    return visibility / (float)sampleCount;
}

//x = cloud visibility of the far fog segment (beyond the game's near-field froxel fog); y is unused (always 1): the
//near-field fog is the game's original, untouched.
float2 IntegrateAerialLightShaftVisibility(AerialPerspectiveContext context, float3 lightDirection, float rayDistanceKm, float nearFogDistanceKm, float groundHeightKm)
{
    float2 visibility = float2(1.0, 1.0);

#if defined(ENABLE_VOLUMETRIC_CLOUDS) && defined(ENABLE_AERIAL_LIGHT_SHAFTS)
    if (!context.enableCloudShadows || rayDistanceKm <= 0.0)
        return visibility;

    float cameraHeightKm = max(context.cameraPositionKm.z - groundHeightKm, 0.0);
    float hazeHeightKm = max(AERIAL_LIGHT_SHAFT_HAZE_HEIGHT_KM, 0.01);
    float baseDensity = exp(-cameraHeightKm / hazeHeightKm) / max(AERIAL_LIGHT_SHAFT_HAZE_DISTANCE_KM, 0.01);
    float slope = context.worldViewDirection.z / hazeHeightKm;
    float nearEndKm = clamp(nearFogDistanceKm, 0.0, rayDistanceKm);

    visibility.x = IntegrateAerialShaftSegment(context, lightDirection, nearEndKm, rayDistanceKm, AERIAL_LIGHT_SHAFT_SAMPLES, baseDensity, slope, context.raymarchJitter);
#endif

    return visibility;
}

//|||||||||||||||||||||||||||||||||| RAIN CURTAINS ||||||||||||||||||||||||||||||||||
//rain hangs as a dense haze from the base of storm clouds down to the ground. the optical depth is stored at four
//fixed distances along the view direction (the slice knots below), so it does not depend on the scene depth of the
//low-resolution pixel: it stays smooth across silhouettes and every full-resolution pixel reads it at its own depth.

float4 GetAerialRainSliceKnotsKm()
{
    float maximumKm = max(VOLUMETRIC_CLOUD_RAIN_MAX_DISTANCE_KM, 1.0);
    return float4(maximumKm / 160.0, maximumKm / 40.0, maximumKm / 10.0, maximumKm);
}

//rain optical depth from the camera to a distance, from the four cumulative slices (piecewise linear between knots).
float EvaluateAerialRainOpticalDepth(float4 slices, float distanceKm)
{
    float4 knotsKm = GetAerialRainSliceKnotsKm();

    if (distanceKm <= knotsKm.x)
        return slices.x * max(distanceKm, 0.0) / knotsKm.x;

    if (distanceKm <= knotsKm.y)
        return lerp(slices.x, slices.y, (distanceKm - knotsKm.x) / (knotsKm.y - knotsKm.x));

    if (distanceKm <= knotsKm.z)
        return lerp(slices.y, slices.z, (distanceKm - knotsKm.y) / (knotsKm.z - knotsKm.y));

    return lerp(slices.z, slices.w, saturate((distanceKm - knotsKm.z) / (knotsKm.w - knotsKm.z)));
}

//returns the cumulative rain optical depth at the four knots; rainSunVisibility is the sun/moon visibility of the rain
//(how much of it is outside cloud shadow), weighted by where the rain scatters toward the camera.
float4 IntegrateAerialRain(AerialPerspectiveContext context, float3 lightDirection, float groundHeightKm, out float rainSunVisibility)
{
    float4 slices = float4(0.0, 0.0, 0.0, 0.0);
    rainSunVisibility = 1.0;

#if defined(ENABLE_VOLUMETRIC_CLOUDS) && defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
    if (VOLUMETRIC_CLOUD_RAIN_DENSITY_PER_KM <= 0.0 || VOLUMETRIC_CLOUD_STORM_COVERAGE <= 0.0)
        return slices;

    float baseAltitudeKm = groundHeightKm + VOLUMETRIC_CLOUD_LAYER_BASE_KM;

    //nothing to integrate when the whole ray stays above the cloud base.
    if (context.cameraPositionKm.z >= baseAltitudeKm && context.worldViewDirection.z >= -1.0e-4)
        return slices;

    float4 knotsKm = GetAerialRainSliceKnotsKm();
    int samplesPerSlice = max(VOLUMETRIC_CLOUD_RAIN_SAMPLES / 4, 1);
    float opticalDepth = 0.0;
    float visibilitySum = 0.0;
    float weightSum = 0.0;
    float sliceBeginKm = 0.0;

    [unroll]
    for (int sliceIndex = 0; sliceIndex < 4; sliceIndex++)
    {
        float sliceEndKm = knotsKm[sliceIndex];
        float stepKm = (sliceEndKm - sliceBeginKm) / (float)samplesPerSlice;

        [loop]
        for (int sampleIndex = 0; sampleIndex < samplesPerSlice; sampleIndex++)
        {
            float distanceKm = sliceBeginKm + ((float)sampleIndex + context.raymarchJitter.y) * stepKm;
            float3 samplePositionKm = context.cameraPositionKm + context.worldViewDirection * distanceKm;
            float heightBelowBaseKm = baseAltitudeKm - CloudAltitudeKm(samplePositionKm, context.cloudContext);

            if (heightBelowBaseKm <= 0.0 || samplePositionKm.z < groundHeightKm)
                continue;

            //curtains start just under the base (virga fades in over the first 250 m of fall).
            float rainIntensity = GetCloudRain(samplePositionKm.xy, heightBelowBaseKm, context.cloudContext.gameTimeSeconds) * saturate(heightBelowBaseKm / 0.25);

            if (rainIntensity <= 0.0)
                continue;

            float extinctionPerKm = rainIntensity * VOLUMETRIC_CLOUD_RAIN_DENSITY_PER_KM;
            float sampleWeight = exp(-opticalDepth) * (1.0 - exp(-extinctionPerKm * stepKm));
            visibilitySum += sampleWeight * SampleCloudSunTransmittance(samplePositionKm, lightDirection, 2, context.raymarchJitter.x, context.cloudContext);
            weightSum += sampleWeight;
            opticalDepth += extinctionPerKm * stepKm;
        }

        slices[sliceIndex] = opticalDepth;
        sliceBeginKm = sliceEndKm;
    }

    rainSunVisibility = weightSum > 1.0e-6 ? visibilitySum / weightSum : 1.0;
#endif

    return slices;
}

AerialPerspectivePrefixes SampleDynamicSkyAerialPrefixes(Texture2DArray<float4> scatteringTexture, Texture2DArray<float4> transmittanceTexture, SamplerState lookupSampler, float2 viewUV)
{
    AerialPerspectivePrefixes prefixes;
    float4 scatteringSamples[4];

    [unroll]
    for (int prefixIndex = 0; prefixIndex < 4; prefixIndex++)
    {
        scatteringSamples[prefixIndex] = scatteringTexture.SampleLevel(lookupSampler, float3(viewUV, prefixIndex), 0.0);
        prefixes.scattering[prefixIndex] = scatteringSamples[prefixIndex].rgb / AERIAL_PERSPECTIVE_SCATTERING_STORAGE_SCALE;
        prefixes.transmittance[prefixIndex] = transmittanceTexture.SampleLevel(lookupSampler, float3(viewUV, prefixIndex), 0.0).rgb;
    }

    prefixes.unshadowedScattering = float3(scatteringSamples[0].a, scatteringSamples[1].a, scatteringSamples[2].a) / AERIAL_PERSPECTIVE_SCATTERING_STORAGE_SCALE;

    return prefixes;
}

#endif
