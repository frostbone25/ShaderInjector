#ifndef LIBRARY_DYNAMIC_SKY_AERIAL_PERSPECTIVE
//[NO CONFIG]
#define LIBRARY_DYNAMIC_SKY_AERIAL_PERSPECTIVE

#include "LibraryDynamicSkyOuterAtmosphere.hlsl"
#include "LibraryVolumetricClouds.hlsl"

struct AerialPerspectiveCloudLayer
{
    float3 scattering;
    float transmittance;
    float distanceKm;
};

struct AerialPerspectiveContext
{
    float3 atmosphereOriginMm;
    float3 cameraPositionKm;
    float3 worldViewDirection;
    float3 sunDirection;
    float3 moonDirection;
    float maximumRayDistanceKm;
    float2 raymarchJitter;
    bool integrateAtmosphere;
    bool enableCloudShadows;
    VolumetricCloudContext cloudContext;
};

struct AerialPerspectiveResult
{
    float3 airTransmittance;
    float cloudTransmittance;
    float3 cloudScattering;
    float3 unshadowedAirScattering;
    float3 shadowedAirScattering;
};

AerialPerspectiveCloudLayer CreateAerialPerspectiveCloudLayer(float4 scatteringAndTransmittance, float distanceKm)
{
    AerialPerspectiveCloudLayer cloudLayer;
    cloudLayer.scattering = scatteringAndTransmittance.rgb;
    cloudLayer.transmittance = saturate(scatteringAndTransmittance.a);
    cloudLayer.distanceKm = distanceKm;

    return cloudLayer;
}

bool GetAerialPerspectiveRayInterval(float3 originMm, float3 direction, float maximumDistanceKm, out float entryDistanceKm, out float exitDistanceKm)
{
    entryDistanceKm = 0.0;
    exitDistanceKm = 0.0;
    float projectedOrigin = dot(originMm, direction);
    float squaredOrigin = dot(originMm, originMm);
    float atmosphereDiscriminant = projectedOrigin * projectedOrigin - squaredOrigin + ATMOSPHERE_RADIUS_MM * ATMOSPHERE_RADIUS_MM;

    if (atmosphereDiscriminant < 0.0 || maximumDistanceKm <= 0.0)
        return false;

    float atmosphereRoot = sqrt(atmosphereDiscriminant);
    float entryDistanceMm = max(-projectedOrigin - atmosphereRoot, 0.0);
    float exitDistanceMm = min(-projectedOrigin + atmosphereRoot, maximumDistanceKm * 1.0e-3);
    float groundDiscriminant = projectedOrigin * projectedOrigin - squaredOrigin + ATMOSPHERE_GROUND_RADIUS_MM * ATMOSPHERE_GROUND_RADIUS_MM;

    //scene depth ends the ray first when appropriate; planet and atmosphere boundaries still delimit valid air.
    if (groundDiscriminant >= 0.0)
    {
        float groundDistanceMm = -projectedOrigin - sqrt(groundDiscriminant);

        if (groundDistanceMm > 0.0 || projectedOrigin < 0.0)
            exitDistanceMm = min(exitDistanceMm, max(groundDistanceMm, 0.0));
    }

    entryDistanceKm = entryDistanceMm * 1000.0;
    exitDistanceKm = max(exitDistanceMm, entryDistanceMm) * 1000.0;

    return exitDistanceKm > entryDistanceKm;
}

void GetAerialPerspectiveSegmentWeights(float3 extinction, float lengthMm, out float3 transmittance, out float3 sourceWeight)
{
    float3 opticalDepth = extinction * lengthMm;
    transmittance = exp(-opticalDepth);
    sourceWeight = (1.0 - transmittance) / max(extinction, 1.0e-8);

    //short scene rays need the analytic zero-extinction limit, rather than cancellation in 1-exp(-opticalDepth).
    [unroll]
    for (int channelIndex = 0; channelIndex < 3; channelIndex++)
    {
        if (opticalDepth[channelIndex] < 1.0e-3)
            sourceWeight[channelIndex] = lengthMm * (1.0 - 0.5 * opticalDepth[channelIndex] + opticalDepth[channelIndex] * opticalDepth[channelIndex] / 6.0);
    }
}

void GetAerialPerspectiveLightSource(
    Texture2D<float4> transmittanceTexture,
    Texture2D<float4> multipleScatteringTexture,
    SamplerState lookupSampler,
    AerialPerspectiveContext context,
    float3 atmospherePositionMm,
    float3 worldPositionKm,
    float3 lightDirection,
    float lightIntensity,
    float3 rayleighScattering,
    float mieScattering,
    float cloudShadowSamplePhase,
    out float3 unshadowedSource,
    out float3 shadowedSource)
{
    float3 atmosphereLightDirection = lightDirection.xzy;
    float viewLightCosine = dot(context.worldViewDirection, lightDirection);
    float rayleighPhase = GetRayleighPhase(-viewLightCosine) * GetRayleighPolarizationTransmission(viewLightCosine, ATMOSPHERE_POLARIZATION_FACTOR);
    float miePhase = GetMiePhase(ATMOSPHERE_MIE_G, viewLightCosine);
    float3 lightTransmittance = GetTransmittanceLookup(transmittanceTexture, lookupSampler, atmospherePositionMm, atmosphereLightDirection);
    float3 multipleScattering = GetMultipleScatteringLookup(multipleScatteringTexture, lookupSampler, atmospherePositionMm, atmosphereLightDirection);

    if (RayIntersectSphere(atmospherePositionMm, atmosphereLightDirection, ATMOSPHERE_GROUND_RADIUS_MM) > 0.0)
        lightTransmittance = float3(0.0, 0.0, 0.0);

    float cloudVisibility = 1.0;

#if defined(ENABLE_VOLUMETRIC_CLOUDS)
    if (context.enableCloudShadows && any(lightTransmittance > 0.0))
        cloudVisibility = SampleCloudSunTransmittance(worldPositionKm, lightDirection, AERIAL_PERSPECTIVE_CLOUD_SHADOW_SAMPLES, cloudShadowSamplePhase, context.cloudContext);
#endif

    //clouds shadow direct sunlight/moonlight; the precomputed indirect atmosphere source remains an unshadowed approximation.
    float3 directSource = (rayleighScattering * rayleighPhase + mieScattering * miePhase) * lightTransmittance;
    float3 indirectSource = (rayleighScattering + mieScattering) * multipleScattering;
    unshadowedSource = (directSource + indirectSource) * lightIntensity;
    shadowedSource = (directSource * cloudVisibility + indirectSource) * lightIntensity;
}

void IntegrateAerialPerspectiveSegment(
    Texture2D<float4> transmittanceTexture,
    Texture2D<float4> multipleScatteringTexture,
    SamplerState lookupSampler,
    AerialPerspectiveContext context,
    float beginDistanceKm,
    float endDistanceKm,
    float viewSamplePhase,
    float cloudShadowSamplePhase,
    inout AerialPerspectiveResult result)
{
    //only the evaluation point moves; the full segment length still contributes extinction and scattering.
    float sampleDistanceKm = lerp(beginDistanceKm, endDistanceKm, viewSamplePhase);
    float3 worldPositionKm = context.cameraPositionKm + context.worldViewDirection * sampleDistanceKm;
    float3 atmospherePositionMm = context.atmosphereOriginMm + context.worldViewDirection.xzy * (sampleDistanceKm * 1.0e-3);
    float3 rayleighScattering;
    float mieScattering;
    float3 extinction;
    GetAtmostphereScatteringValues(atmospherePositionMm, rayleighScattering, mieScattering, extinction);

#if !defined(ENABLE_AERIAL_GAME_FOG_CONTEXTS)
    //scale the procedural fallback without changing the planetary lighting lookup.
    float densityMultiplier = max(AERIAL_FOG_DENSITY_MULTIPLIER, 0.0);
    rayleighScattering *= densityMultiplier;
    mieScattering *= densityMultiplier;
    extinction *= densityMultiplier;
#endif

    float3 sunSource;
    float3 shadowedSunSource;
    float3 moonSource;
    float3 shadowedMoonSource;
    GetAerialPerspectiveLightSource(transmittanceTexture, multipleScatteringTexture, lookupSampler, context, atmospherePositionMm, worldPositionKm, context.sunDirection, RUNTIME_ATMOSPHERE_DAY_INTENSITY, rayleighScattering, mieScattering, cloudShadowSamplePhase, sunSource, shadowedSunSource);
    GetAerialPerspectiveLightSource(transmittanceTexture, multipleScatteringTexture, lookupSampler, context, atmospherePositionMm, worldPositionKm, context.moonDirection, RUNTIME_ATMOSPHERE_NIGHT_INTENSITY, rayleighScattering, mieScattering, cloudShadowSamplePhase, moonSource, shadowedMoonSource);
    float3 segmentTransmittance;
    float3 sourceWeight;
    GetAerialPerspectiveSegmentWeights(extinction, (endDistanceKm - beginDistanceKm) * 1.0e-3, segmentTransmittance, sourceWeight);
    result.unshadowedAirScattering += result.airTransmittance * (sunSource + moonSource) * sourceWeight;
    result.shadowedAirScattering += result.airTransmittance * result.cloudTransmittance * (shadowedSunSource + shadowedMoonSource) * sourceWeight;
    result.airTransmittance *= segmentTransmittance;
}

AerialPerspectiveResult IntegrateDynamicSkyAerialPerspective(
    Texture2D<float4> transmittanceTexture,
    Texture2D<float4> multipleScatteringTexture,
    SamplerState lookupSampler,
    AerialPerspectiveContext context,
    AerialPerspectiveCloudLayer cloudLayers[3])
{
    AerialPerspectiveResult result;
    result.airTransmittance = float3(1.0, 1.0, 1.0);
    result.cloudTransmittance = 1.0;
    result.cloudScattering = float3(0.0, 0.0, 0.0);
    result.unshadowedAirScattering = float3(0.0, 0.0, 0.0);
    result.shadowedAirScattering = float3(0.0, 0.0, 0.0);

    //sort the two thin layers and representative volume-cloud depth so camera altitude never decides composition order.
    [unroll]
    for (int sortPass = 0; sortPass < 3; sortPass++)
    {
        [unroll]
        for (int layerIndex = 0; layerIndex < 2; layerIndex++)
        {
            if (cloudLayers[layerIndex].distanceKm > cloudLayers[layerIndex + 1].distanceKm)
            {
                AerialPerspectiveCloudLayer temporaryLayer = cloudLayers[layerIndex];
                cloudLayers[layerIndex] = cloudLayers[layerIndex + 1];
                cloudLayers[layerIndex + 1] = temporaryLayer;
            }
        }
    }

    float entryDistanceKm = 0.0;
    float exitDistanceKm = 0.0;
    bool intersectsAir = false;

    if (context.integrateAtmosphere)
        intersectsAir = GetAerialPerspectiveRayInterval(context.atmosphereOriginMm, context.worldViewDirection.xzy, context.maximumRayDistanceKm, entryDistanceKm, exitDistanceKm);

    int sampleIndex = 0;
    float previousDistanceKm = entryDistanceKm;
    float completeLengthKm = max(exitDistanceKm - entryDistanceKm, 1.0e-6);

    [loop]
    for (int regionIndex = 0; regionIndex < 4; regionIndex++)
    {
        float regionEndKm = exitDistanceKm;

        if (regionIndex < 3)
            regionEndKm = clamp(cloudLayers[regionIndex].distanceKm, entryDistanceKm, exitDistanceKm);

        float regionLengthKm = max(regionEndKm - previousDistanceKm, 0.0);

        if (intersectsAir && regionLengthKm > 0.0)
        {
            int regionSteps = max(1, (int)ceil((float)AERIAL_PERSPECTIVE_STEPS * regionLengthKm / completeLengthKm));

            [loop]
            for (int stepIndex = 0; stepIndex < regionSteps; stepIndex++)
            {
                //quadratic spacing resolves the nearby dense air while covering every segment through its actual endpoint.
                float beginFraction = (float)stepIndex / (float)regionSteps;
                float endFraction = (float)(stepIndex + 1) / (float)regionSteps;
                float beginDistanceKm = previousDistanceKm + regionLengthKm * beginFraction * beginFraction;
                float endDistanceKm = previousDistanceKm + regionLengthKm * endFraction * endFraction;
                //rotate independent blue-noise phases across the strata, including across cloud-layer boundaries.
                float viewSamplePhase = lerp(0.5, frac(context.raymarchJitter.x + (float)sampleIndex * 0.61803398875), saturate(AERIAL_PERSPECTIVE_JITTER_STRENGTH));
                float cloudShadowSamplePhase = lerp(0.5, frac(context.raymarchJitter.y + (float)sampleIndex * 0.75487766625), saturate(AERIAL_PERSPECTIVE_CLOUD_SHADOW_JITTER_STRENGTH));
                IntegrateAerialPerspectiveSegment(transmittanceTexture, multipleScatteringTexture, lookupSampler, context, beginDistanceKm, endDistanceKm, viewSamplePhase, cloudShadowSamplePhase, result);
                sampleIndex++;
            }
        }

        if (regionIndex < 3)
        {
            result.cloudScattering += result.airTransmittance * result.cloudTransmittance * cloudLayers[regionIndex].scattering;
            result.cloudTransmittance *= cloudLayers[regionIndex].transmittance;
        }

        previousDistanceKm = regionEndKm;
    }

    return result;
}

#endif
