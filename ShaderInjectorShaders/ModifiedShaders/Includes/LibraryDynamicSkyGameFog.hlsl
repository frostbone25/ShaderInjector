#ifndef LIBRARY_DYNAMIC_SKY_GAME_FOG
//[NO CONFIG]
#define LIBRARY_DYNAMIC_SKY_GAME_FOG

struct DynamicSkyGameFog
{
    float3 scattering;
    float3 transmittance;
};

//The far fog uses pre-exposed sky radiance when available and authored colors otherwise.
//The near fog keeps the game's integrated lighting, with an optional reduction at night.
struct DynamicSkyFogLighting
{
    bool valid;
    float3 lightDirection;
    float3 lightRadiance;
    float3 ambientRadiance;
    float lightVisibility;     //cloud visibility of the sun/moon for the far fog (light shafts), 1 = unshadowed
    float densityScale;        //far fog density multiplier along this ray (storms), 1 = authored
    float stormOvercast;       //how much storm this ray passes through (0..1, outdoors only)
    float nightHazeReduction;  //maximum fraction of near fog light to remove along this ray
};

DynamicSkyFogLighting CreateAuthoredDynamicSkyFogLighting()
{
    DynamicSkyFogLighting lighting;
    lighting.valid = false;
    lighting.lightDirection = float3(0.0, 0.0, 1.0);
    lighting.lightRadiance = 0.0;
    lighting.ambientRadiance = 0.0;
    lighting.lightVisibility = 1.0;
    lighting.densityScale = 1.0;
    lighting.stormOvercast = 0.0;
    lighting.nightHazeReduction = 0.0;
    return lighting;
}

//the game's fog phase (normalized Cornette-Shanks-like lobe): brightest looking toward the light, dimmest looking away.
//directionToLight points at the sun/moon, like View_DirectionalLightDirection. the game's formula peaks at a cosine of -1
//(it expects the direction the light travels), so the cosine is negated.
float GetDynamicSkyFogPhase(float3 directionToLight, float3 worldViewDirection)
{
    float phaseCosine = clamp(-dot(directionToLight, worldViewDirection), -1.0, 1.0);
    return (phaseCosine * phaseCosine + 1.0) * 0.0397887 * pow(phaseCosine + 1.25, -1.5);
}

DynamicSkyGameFog CreateClearDynamicSkyGameFog()
{
    DynamicSkyGameFog fog;
    fog.scattering = 0.0;
    fog.transmittance = 1.0;
    return fog;
}

float GetDynamicSkyFogAverageHeightDensity(float3 heightDensity, float startHeightCm, float endHeightCm)
{
    if (heightDensity.x <= 0.0)
        return 0.0;

    float startExponent = (heightDensity.z - startHeightCm) * heightDensity.y;
    float endExponent = (heightDensity.z - endHeightCm) * heightDensity.y;
    float exponentDifference = abs(endExponent - startExponent);

    //use the denser endpoint so the integral stays finite along rays descending into fog.
    float endpointDensity = exp2(clamp(max(startExponent, endExponent), -80.0, 80.0));

    if (exponentDifference <= 0.01)
        return heightDensity.x * 0.69314718 * endpointDensity;

    return heightDensity.x * endpointDensity * (1.0 - exp2(-exponentDifference)) / exponentDifference;
}

DynamicSkyGameFog EvaluateDynamicSkyFarFog(int fogContext, float3 worldViewDirection, float rayLengthCm, float3 fogVolumeUVW, float densityMultiplier, DynamicSkyFogLighting lighting)
{
    DynamicSkyGameFog fog = CreateClearDynamicSkyGameFog();
    float rayProjection = max(dot(worldViewDirection, View_ViewForward), 1.0e-4);
    float farStartDistanceCm = max(GetAerialFarFogStartDepthCm(View_VolumetricFogMaxDistance) / rayProjection, 0.0);
    float farSegmentLengthCm = rayLengthCm - farStartDistanceCm;

    if (fogContext < 0 || farSegmentLengthCm <= 0.0)
        return fog;

    float4 heightAlbedo = View_FogContextHeightBasedContextAlbedo[fogContext];
    heightAlbedo.a = clamp(heightAlbedo.a, 0.0, 0.99);
    float3 heightDensity = View_FogContextHeightBasedContextDensity[fogContext].xyz;
    float3 transmitAlbedo = saturate(View_FogContextTransmitContextAlbedo[fogContext].rgb);
    float transmitDensity = max(View_FogContextTransmitContextDensity[fogContext].x, 0.0);
    float startHeightCm = View_WorldCameraOrigin.z + farStartDistanceCm * worldViewDirection.z;
    float endHeightCm = View_WorldCameraOrigin.z + rayLengthCm * worldViewDirection.z;

    //how much of the authored color survives: 1 everywhere unless the dynamic sky lights this fog.
    float authoredColorWeight = 1.0;

    //how much of the dynamic sky reaches this context (the game's own sunlight scale for it): interiors keep the game's
    //authored fog lighting and see no outdoor cloud shadows.
    float contextSkyExposure = GetSkyExposureFromContextIntensity(View_FogContextLightContext[fogContext].x);

#if defined(ENABLE_AERIAL_GAME_FOG_DYNAMIC_LIGHTING)
    if (lighting.valid)
        authoredColorWeight = lerp(1.0, saturate(AERIAL_GAME_FOG_ORIGINAL_COLOR_BLEND), contextSkyExposure);
#endif

    float lightVisibility = lerp(1.0, lighting.lightVisibility, contextSkyExposure);

    //the transmit term's per-channel albedo tints the extinction; dynamic lighting keeps only its strength (luminance).
    transmitAlbedo = lerp(LuminanceRec709(transmitAlbedo).xxx, transmitAlbedo, authoredColorWeight);

    //the game stores both density terms in base-2 optical depth per centimeter.
    float heightOpticalDepth = GetDynamicSkyFogAverageHeightDensity(heightDensity, startHeightCm, endHeightCm) * (1.0 - heightAlbedo.a) * farSegmentLengthCm * densityMultiplier;
    float3 transmitOpticalDepth = (1.0 - transmitAlbedo) * transmitDensity * farSegmentLengthCm * densityMultiplier;
    float3 transmitOnly = exp2(-transmitOpticalDepth);
    float heightOnly = exp2(-heightOpticalDepth);
    fog.transmittance = transmitOnly * heightOnly;

    if (heightOpticalDepth > 0.0 && heightAlbedo.a > 0.0)
    {
        float3 incidentLight = 0.0;

        if (authoredColorWeight > 0.0)
        {
            //the fog contexts store the direction their light travels, away from the sun.
            float phase = GetDynamicSkyFogPhase(-View_FogContextDirectionalLightDirection.xyz, worldViewDirection);
            incidentLight = View_PreExposure * View_FogContextDirectionalLightColor.rgb * View_FogContextLightContext[fogContext].x * phase * lightVisibility;

            if (FogStruct_FarIntegratedScatteringTextureContext.x > 0.0)
                incidentLight += FogStruct_FarIntegratedScatteringTexture.SampleLevel(View_SharedBilinearClampedSampler, fogVolumeUVW.xy, 0.0).rgb;

            incidentLight *= authoredColorWeight;
        }

        if (authoredColorWeight < 1.0)
        {
            //the same sun/moon and sky light as the clouds, so the haze changes color with the time of day.
            //clouds shadow only the direct light: shadowed stretches of the ray go dark, which draws the light shafts.
            float3 dynamicLight = lighting.lightRadiance * GetDynamicSkyFogPhase(lighting.lightDirection, worldViewDirection) * lightVisibility + lighting.ambientRadiance;
            incidentLight += dynamicLight * (1.0 - authoredColorWeight);
        }

        float3 albedoTint = lerp(float3(1.0, 1.0, 1.0), heightAlbedo.rgb, authoredColorWeight);
        fog.scattering = heightAlbedo.a * albedoTint * incidentLight * transmitOnly * (1.0 - heightOnly);
    }

    return fog;
}

float3 GetDynamicSkyFogVolumeUVW(float3 viewRay, float sceneViewDepthCm, float3 noise)
{
    //use the game's froxel projection and clamp so local fog stays attached to the scene.
    float3 worldPosition = sceneViewDepthCm * viewRay - View_PreViewTranslation;
    float4 clipPosition = mul(float4(worldPosition, 1.0), View_WorldToClip);
    float2 volumeUV = clipPosition.xy / max(clipPosition.w, 1.0e-4) * float2(0.5, -0.5) + 0.5;
    float gridDepth = log2(max(View_VolumetricFogGridZParameter.x * clipPosition.w + View_VolumetricFogGridZParameter.y, 1.0e-6)) * View_VolumetricFogGridZParameter.z;
    gridDepth = max(0.0, min(gridDepth, View_VolumetricFogGridSize.z - 1.0) + 0.5);

    float3 signedNoise = noise * 2.0 - 1.0;
    float3 jitter = sign(signedNoise) * (1.0 - sqrt(saturate(1.0 - abs(signedNoise))));
    float3 volumeUVW = float3(volumeUV, gridDepth * View_VolumetricFogGridSizeReciprocal.z) + jitter * View_VolumetricFogGridSizeReciprocal;
    return clamp(View_VolumetricFogGridCoordinateSolver * volumeUVW, View_VolumetricFogGridCoordinateMinimum, View_VolumetricFogGridCoordinateMaximum);
}

//storm haze: an exponential ground haze with its own density, lit by the same dynamic sun (through the cloud
//shadows) and sky light as the far fog. covers [beginCm, endCm] along the ray.
DynamicSkyGameFog EvaluateStormHaze(float3 worldViewDirection, float beginCm, float endCm, DynamicSkyFogLighting lighting)
{
    DynamicSkyGameFog haze = CreateClearDynamicSkyGameFog();

#if defined(ENABLE_STORM_FOG) && defined(ENABLE_VOLUMETRIC_CLOUDS) && defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
    float densityPerKm = max(STORM_FOG_DENSITY_PER_KM, 0.0) * saturate(lighting.stormOvercast);

    if (!lighting.valid || densityPerKm <= 0.0 || endCm <= beginCm)
        return haze;

    //optical depth of density * exp(-height / H) between the two distances (straight ray).
    float hazeHeightKm = max(STORM_FOG_HEIGHT_KM, 0.05);
    float cameraHeightKm = max(View_WorldCameraOrigin.z - RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM, 0.0) * 1.0e-5;
    float slope = worldViewDirection.z / hazeHeightKm;
    float beginKm = beginCm * 1.0e-5;
    float endKm = endCm * 1.0e-5;
    float baseDensity = densityPerKm * exp(-cameraHeightKm / hazeHeightKm);
    float opticalDepth;

    if (abs(slope) > 1.0e-5)
        opticalDepth = baseDensity * (exp(-beginKm * slope) - exp(-endKm * slope)) / slope;
    else
        opticalDepth = baseDensity * (endKm - beginKm);

    opticalDepth = max(opticalDepth, 0.0);
    float transmittance = exp(-opticalDepth);
    float3 incidentLight = lighting.lightRadiance * GetDynamicSkyFogPhase(lighting.lightDirection, worldViewDirection) * lighting.lightVisibility + lighting.ambientRadiance;
    haze.scattering = incidentLight * (1.0 - transmittance);
    haze.transmittance = transmittance;
#endif

    return haze;
}

//frontFog is the same fog cut off at splitDistanceCm along the ray (the cloud layer), so the caller can put the part
//behind the clouds under them. the near-camera volume always counts as in front.
DynamicSkyGameFog EvaluateDynamicSkyGameFogSplit(int2 screenPixel, float3 viewRay, float3 worldViewDirection, float deviceDepth, float sceneViewDepthCm, DynamicSkyFogLighting lighting,
                                                 float splitDistanceCm, out DynamicSkyGameFog frontFog)
{
    DynamicSkyGameFog fog = CreateClearDynamicSkyGameFog();
    frontFog = fog;

    //the same noise, context selection and sky distance as the game's original post process fog.
    float3 noise = SpatiotemporalBlueNoise(View_SpatiotemporalBlueNoiseVolumeTexture, screenPixel, View_StateFrameIndex).rgb;
    int fogContext = SelectPostProcessFogContext(View_WorldCameraOrigin, View_NumberOfFogContext, View_FogContextRegionContext, worldViewDirection, noise.x);

    if (deviceDepth == 0.0)
    {
        //sky has no scene depth. use the game's per-context sky distance when available.
        if (!isfinite(sceneViewDepthCm) || sceneViewDepthCm <= 0.0)
            sceneViewDepthCm = max(View_VolumetricFogMaxDistance, 1.0e-4);

        if (fogContext >= 0)
        {
            float2 skyDistance = FogStruct_DistanceTextureContext[fogContext].zw;
            sceneViewDepthCm = skyDistance.x;

            if (worldViewDirection.z < -1.0e-7)
                sceneViewDepthCm = min(sceneViewDepthCm, skyDistance.y / worldViewDirection.z);
        }
    }

    sceneViewDepthCm = max(sceneViewDepthCm, 1.0e-4);
    float3 fogVolumeUVW = GetDynamicSkyFogVolumeUVW(viewRay, sceneViewDepthCm, noise);

    //|||||||||||||||||||||||||||||||||| FAR FOG (DYNAMIC SKY) ||||||||||||||||||||||||||||||||||

#if defined(ENABLE_INNER_ATMOSTPHERE) && defined(ENABLE_AERIAL_GAME_FOG_CONTEXTS)
    float globalDensity = max(AERIAL_FOG_DENSITY_MULTIPLIER, 0.0) * max(lighting.densityScale, 0.0);

    if (globalDensity > 0.0)
    {
        float fogRayLengthCm = length(viewRay) * sceneViewDepthCm;
        fog = EvaluateDynamicSkyFarFog(fogContext, worldViewDirection, fogRayLengthCm, fogVolumeUVW, globalDensity, lighting);
        frontFog = fog;

        if (splitDistanceCm < fogRayLengthCm)
            frontFog = EvaluateDynamicSkyFarFog(fogContext, worldViewDirection, max(splitDistanceCm, 0.0), fogVolumeUVW, globalDensity, lighting);
    }
#endif

    //storm haze over the same stretch as the far fog (independent of the area's fog contexts), mixed in front of it.
#if defined(ENABLE_INNER_ATMOSTPHERE) && defined(ENABLE_STORM_FOG)
    if (lighting.stormOvercast > 0.0)
    {
        float hazeRayLengthCm = length(viewRay) * sceneViewDepthCm;
        float hazeStartCm = max(GetAerialFarFogStartDepthCm(View_VolumetricFogMaxDistance) / max(dot(worldViewDirection, View_ViewForward), 1.0e-4), 0.0);
        DynamicSkyGameFog stormHaze = EvaluateStormHaze(worldViewDirection, hazeStartCm, hazeRayLengthCm, lighting);
        DynamicSkyGameFog frontStormHaze = EvaluateStormHaze(worldViewDirection, hazeStartCm, min(hazeRayLengthCm, max(splitDistanceCm, 0.0)), lighting);

        fog.scattering = stormHaze.scattering + stormHaze.transmittance * fog.scattering;
        fog.transmittance *= stormHaze.transmittance;
        frontFog.scattering = frontStormHaze.scattering + frontStormHaze.transmittance * frontFog.scattering;
        frontFog.transmittance *= frontStormHaze.transmittance;
    }
#endif

    //|||||||||||||||||||||||||||||||||| NEAR FOG (GAME ORIGINAL) ||||||||||||||||||||||||||||||||||
    //Sample the game's integrated lighting and transmittance at the same jittered volume coordinate.
#if !defined(DISABLE_AERIAL_NEAR_FOG)
    if (FogStruct_IntegratedScatteringVolumeTextureContext.x > 0.0)
    {
        float3 nearScattering = FogStruct_IntegratedScatteringVolumeATexture.SampleLevel(View_SharedBilinearClampedSampler, fogVolumeUVW, 0.0).rgb * AERIAL_NEAR_FOG_MULTIPLIER;
        float3 nearTransmittance = FogStruct_IntegratedScatteringVolumeBTexture.SampleLevel(View_SharedBilinearClampedSampler, fogVolumeUVW, 0.0).rgb;

        //Keep more of the glow in dense mist and around warm light sources. Both fog segments
        //use the same adjusted scattering, with the original transmittance.
        if (lighting.nightHazeReduction > 0.0f)
        {
            float warmth = saturate((nearScattering.r - nearScattering.b) /
                                    max(nearScattering.r + nearScattering.b, 1.0e-5f));
            float warmLight = smoothstep(0.04f, 0.44f, warmth);
            float clearAir = smoothstep(0.08f, 0.52f, nearTransmittance.g);
            float reduction = lighting.nightHazeReduction * lerp(0.35f, 1.0f, clearAir) * (1.0f - 0.88f * warmLight);
            nearScattering *= 1.0f - reduction;
        }

        fog.scattering = nearTransmittance * fog.scattering + nearScattering;
        fog.transmittance *= nearTransmittance;
        frontFog.scattering = nearTransmittance * frontFog.scattering + nearScattering;
        frontFog.transmittance *= nearTransmittance;
    }
#endif

    return fog;
}

DynamicSkyGameFog EvaluateDynamicSkyGameFog(int2 screenPixel, float3 viewRay, float3 worldViewDirection, float deviceDepth, float sceneViewDepthCm, DynamicSkyFogLighting lighting)
{
    DynamicSkyGameFog frontFog;
    return EvaluateDynamicSkyGameFogSplit(screenPixel, viewRay, worldViewDirection, deviceDepth, sceneViewDepthCm, lighting, 1.0e30, frontFog);
}

#endif
