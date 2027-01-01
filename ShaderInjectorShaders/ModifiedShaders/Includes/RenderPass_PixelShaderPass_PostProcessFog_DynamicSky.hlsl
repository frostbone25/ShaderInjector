//PostProcessFog_DynamicSky.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"
#include "LibraryVolumetricCloudVisibility.hlsl"

//||||||||||||||||||||||||||||||| CONFIGURATION - SPACE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - SPACE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - SPACE |||||||||||||||||||||||||||||||

//how big the sun is in the sky, the default is about the size of the real sun
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define SUNDISK_RADIUS 0.004675

//how bright the sun in the sky is, higher values also give you stronger bloom and glare around it
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define SUNDISK_EXPOSURE 10000.0

//how bright the stars and night sky are
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define SKYBOX_SPACE_EXPOSURE 1.0

//how fast the stars move across the sky (0 = they stand still)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define SKYBOX_SPACE_HORIZONTAL_SPEED 0.00075

//|||||||||||||||||||||||||||||||||| CONFIGURATION - OUTER ATMOSTPHERE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - OUTER ATMOSTPHERE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - OUTER ATMOSTPHERE ||||||||||||||||||||||||||||||||||

#include "LibraryDynamicSkyOuterAtmosphere.hlsl"

//||||||||||||||||||||||||||||||| CONFIGURATION - 2D CLOUDS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - 2D CLOUDS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - 2D CLOUDS |||||||||||||||||||||||||||||||

#include "LibraryDynamicSkyAerialSettings.hlsl"
#include "LibraryDynamicSkyCloudLayers.hlsl"

//size of the big pattern that decides where in the sky the flat clouds show up
//HIGHER VALUES: smaller cloudy patches, and more of them
//LOWER VALUES: bigger and broader cloudy areas
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_WEATHER_SCALE 0.0025

//size of the pattern within the lower flat clouds (stratus)
//HIGHER VALUES: finer, busier detail
//LOWER VALUES: bigger, smoother shapes
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_STRATUS_SCALE 0.009

//size of the pattern within the upper flat clouds (altocumulus)
//HIGHER VALUES: smaller puffs, and more of them
//LOWER VALUES: bigger puffs
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_ALTOCUMULUS_SCALE 0.038

//how much of the sky gets filled by the flat clouds, 0 is none and 1 is pretty much everywhere
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_COVERAGE 0.58

//how soft the transition is from cloudy to clear sky
//HIGHER VALUES: soft gradual edges
//LOWER VALUES: sharp sudden edges
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_WEATHER_SOFTNESS 0.55

//where the lower flat clouds (stratus) start to show up in their noise pattern (use in tandem with CLOUD_2D_STRATUS_SHAPE_HIGH)
//HIGHER VALUES: thinner clouds, more gaps
//LOWER VALUES: fuller clouds, less gaps
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_STRATUS_SHAPE_LOW 0.34

//where the lower flat clouds (stratus) get to full thickness in their noise pattern (use in tandem with CLOUD_2D_STRATUS_SHAPE_LOW)
//HIGHER VALUES: softer, more see-through
//LOWER VALUES: more solid, but edges get hard if this is too close to the LOW value
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_STRATUS_SHAPE_HIGH 0.72

//where the upper flat clouds (altocumulus) start to show up in their noise pattern (use in tandem with CLOUD_2D_ALTOCUMULUS_SHAPE_HIGH)
//HIGHER VALUES: thinner clouds, more gaps
//LOWER VALUES: fuller clouds, less gaps
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_ALTOCUMULUS_SHAPE_LOW 0.0

//where the upper flat clouds (altocumulus) get to full thickness in their noise pattern (use in tandem with CLOUD_2D_ALTOCUMULUS_SHAPE_LOW)
//HIGHER VALUES: softer, more see-through
//LOWER VALUES: more solid, but edges get hard if this is too close to the LOW value
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_ALTOCUMULUS_SHAPE_HIGH 0.76

//how fast the big cloudy areas drift compared to the wind, 1 is the same speed as the wind and 0 means they stay in place
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_WEATHER_WIND_MULTIPLIER 0.3

//how fast the lower flat clouds (stratus) drift compared to the wind, 1 is the same speed as the wind
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_STRATUS_WIND_MULTIPLIER 0.75

//how fast the upper flat clouds (altocumulus) drift compared to the wind, 1 is the same speed as the wind
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_ALTOCUMULUS_WIND_MULTIPLIER 1.15

//how thick the lower flat clouds (stratus) look
//HIGHER VALUES: denser clouds that hide more of the sky
//LOWER VALUES: thin see-through clouds
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_STRATUS_OPTICAL_DEPTH 4.0

//how thick the upper flat clouds (altocumulus) look
//HIGHER VALUES: denser clouds that hide more of the sky
//LOWER VALUES: thin see-through clouds
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_ALTOCUMULUS_OPTICAL_DEPTH 4.0

//how bright the sun lights up the flat clouds during the day
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_LIGHT_DAY_STRENGTH 120000.0

//how bright the moon lights up the flat clouds at night
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_LIGHT_NIGHT_STRENGTH 1.0

//the shared sky sample already includes day/night intensity and the volumetric ambient strength; one keeps both layers consistent.

//extra multiplier for the sky light on the flat clouds, 1 keeps them matching with the 3D clouds
//HIGHER VALUES: brighter clouds
//LOWER VALUES: darker clouds
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_AMBIENT_STRENGTH 1.0

//|||||||||||||||||||||||||||||||||| CONFIGURATION - INNER ATMOSTPHERE (AERIAL PERSPECTIVE) ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - INNER ATMOSTPHERE (AERIAL PERSPECTIVE) ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - INNER ATMOSTPHERE (AERIAL PERSPECTIVE) ||||||||||||||||||||||||||||||||||

//air integration and filtering now run in their own subpasses; this header supplies the transport composite.
#include "LibraryDynamicSkyAerialTransport.hlsl"

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedBilinearWrappedSampler : register(s0);
SamplerState View_SharedBilinearClampedSampler : register(s1);

Texture2D<float4> FogContextEnvironmentTextureArray[]          : register(t0, space1);
Texture3D<float4> View_SpatiotemporalBlueNoiseVolumeTexture    : register(t0, space0);
Texture2D<float4> SceneTexturesStruct_SceneDepthTexture        : register(t1);
Texture2D<float4> FogStruct_FarIntegratedScatteringTexture     : register(t2);
Texture3D<float4> FogStruct_IntegratedScatteringVolumeATexture : register(t3);
Texture3D<float4> FogStruct_IntegratedScatteringVolumeBTexture : register(t4);

//injector-owned DDS textures configured on this Render Pass.
Texture2D<float4> Custom_SkyMultiScatteringLUT : register(t5, space0);
Texture2D<float4> Custom_SkyTransmittanceLUT   : register(t6, space0);
//reuse the unused procedural-noise slot and the free t9 slot, staying inside the original fog root signature.
Texture2DArray<float4> Custom_AerialScattering : register(t7, space0);
Texture2DArray<float4> Custom_AerialTransmittance : register(t9, space0);
Texture2DArray<float4> Custom_AerialRainSlices : register(t18, space0); //quarter-resolution aerial history (layer 5 = rain slices)
Texture2D<float4> Custom_Clouds2D              : register(t8, space0);
Texture3D<float4> Custom_FastNoise             : register(t10, space0);
Texture2D<float4> Custom_NightSkybox           : register(t11, space0);
Texture2D<float4> Custom_Moon                  : register(t12, space0);

//the fixed 128x128 world-space sky lookups are produced before this replacement draw.
Texture2D<float4> Custom_OuterAtmosphereColor         : register(t13, space0);
Texture2D<float4> Custom_OuterAtmosphereTransmittance : register(t14, space0);

//full-resolution reconstruction of the temporally upsampled volumetric cloud pass.
Texture2D<float4> Custom_VolumetricCloudLayer : register(t15, space0);

//baked cloud noise volumes, used only by the partial trace in front of geometry inside the cloud layer.
Texture3D<float4> Custom_CloudShapeNoise  : register(t16, space0);
Texture3D<float4> Custom_CloudDetailNoise : register(t17, space0);

//Ray-march steps for terrain that reaches into the cloud layer (traced at full resolution).

//how many steps are used where mountains or tall scenery poke into the clouds
//HIGHER VALUES: smoother blend between cloud and mountain
//LOWER VALUES: faster, but can look rough
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 32
// [CONFIG RANGE]: [4, 128]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define VOLUMETRIC_CLOUD_PARTIAL_TRACE_STEPS 32

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b0, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_FOG_STRUCT_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_FOG_STRUCT

//FIX: have to include the cbuffers manually here, can't include it 
#include "Library_FF7Rebirth_ConstantBuffers.hlsl"
#include "LibraryDynamicSkyGameFog.hlsl"

//|||||||||||||||||||||||||||||||||| RAIN PARTICLES ||||||||||||||||||||||||||||||||||
//world-anchored rain streaks. each depth layer is a 3D grid of cells (finer near the camera) holding at most one drop.
//the grid scrolls down at the fall speed and is sheared downwind, so drops fall, slant and show correct parallax; a
//3D DDA visits only the cells the view ray crosses, before the scene surface. drops are thin vertical segments: the
//ray's closest approach gives an anti-aliased coverage (sub-pixel streaks fade instead of shimmering).

//[NO CONFIG]
#define RAIN_PARTICLE_MAX_CELLS 24

float TraceRainParticleLayer(float3 rayDirection, float3 cameraPositionM, float beginM, float endM, float cellSizeM, uint layerSeed,
                             float dropChance, float pixelAngle, float fallOffsetM)
{
    if (endM <= beginM || dropChance <= 0.0)
        return 0.0;

    float cellHeightM = cellSizeM * 4.0;
    float streakLengthM = min(max(RAIN_PARTICLE_LENGTH_M, 0.01), cellHeightM * 0.8);
    float2 windAxis = dot(VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND, VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND) > 1.0e-12 ? normalize(VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND) : float2(1.0, 0.0);
    float2 slant = windAxis * VOLUMETRIC_CLOUD_RAIN_SLANT;

    //sheared, scrolling grid space; wrapped by exact power-of-two periods so world-scale positions keep millimetre precision
    //(cell hashes repeat with the same period, so the wrap is seamless).
    float horizontalPeriodM = cellSizeM * 1024.0;
    float verticalPeriodM = cellHeightM * 256.0;
    float3 origin;
    origin.xy = cameraPositionM.xy + slant * cameraPositionM.z;
    origin.xy -= floor(origin.xy / horizontalPeriodM) * horizontalPeriodM;
    origin.z = cameraPositionM.z + fallOffsetM;
    origin.z -= floor(origin.z / verticalPeriodM) * verticalPeriodM;
    float3 direction = float3(rayDirection.xy + slant * rayDirection.z, rayDirection.z);
    float horizontalLengthSq = dot(direction.xy, direction.xy);

    if (horizontalLengthSq < 1.0e-6)
        return 0.0;

    float3 cellSize = float3(cellSizeM, cellSizeM, cellHeightM);
    int3 cell = (int3)floor((origin + direction * beginM) / cellSize);
    int3 cellStep = int3(direction.x >= 0.0 ? 1 : -1, direction.y >= 0.0 ? 1 : -1, direction.z >= 0.0 ? 1 : -1);
    float3 safeDirection = float3(abs(direction.x) > 1.0e-6 ? direction.x : 1.0e-6, abs(direction.y) > 1.0e-6 ? direction.y : 1.0e-6, abs(direction.z) > 1.0e-6 ? direction.z : 1.0e-6);
    float3 nextBoundary = (float3(cell) + float3(cellStep > 0)) * cellSize;
    float3 boundaryDistance = (nextBoundary - origin) / safeDirection;
    float3 boundaryStep = cellSize / abs(safeDirection);
    float radiusM = RAIN_PARTICLE_WIDTH_MM * 0.0005;
    float transmittance = 1.0;

    [loop]
    for (int cellIndex = 0; cellIndex < RAIN_PARTICLE_MAX_CELLS; cellIndex++)
    {
        uint3 cellKey = uint3(uint(cell.x) & 1023u, uint(cell.y) & 1023u, uint(cell.z) & 255u);
        uint cellHash = JenkinsHash(cellKey ^ uint3(layerSeed, layerSeed * 0x2545F491u, layerSeed * 0x9E3779B9u));
        float4 cellRandom = float4(cellHash & 0xFFu, (cellHash >> 8u) & 0xFFu, (cellHash >> 16u) & 0xFFu, cellHash >> 24u) * (1.0 / 255.0);

        if (cellRandom.x < dropChance)
        {
            //the drop: a vertical segment inside its cell, away from the cell walls.
            float2 dropPosition = (float2(cell.xy) + 0.15 + 0.7 * cellRandom.yz) * cellSizeM;
            float dropBottom = (float(cell.z) + cellRandom.w * (1.0 - streakLengthM / cellHeightM)) * cellHeightM;
            float closestDistanceM = dot(dropPosition - origin.xy, direction.xy) / horizontalLengthSq;

            if (closestDistanceM > beginM && closestDistanceM < endM)
            {
                float missM = length(origin.xy + direction.xy * closestDistanceM - dropPosition);
                float footprintM = max(radiusM, closestDistanceM * pixelAngle);
                float alongStreak = (origin.z + direction.z * closestDistanceM - dropBottom) / streakLengthM;

                //bright head at the bottom, fading tail above it.
                float streakShape = saturate(alongStreak * 12.0) * saturate(1.0 - alongStreak);
                float coverage = saturate(1.0 - missM / footprintM) * (radiusM / footprintM) * streakShape;
                transmittance *= 1.0 - saturate(coverage);
            }
        }

        //step into the next cell along the ray.
        float nextDistance = min(boundaryDistance.x, min(boundaryDistance.y, boundaryDistance.z));

        if (nextDistance > endM)
            break;

        if (boundaryDistance.x <= boundaryDistance.y && boundaryDistance.x <= boundaryDistance.z)
        {
            cell.x += cellStep.x;
            boundaryDistance.x += boundaryStep.x;
        }
        else if (boundaryDistance.y <= boundaryDistance.z)
        {
            cell.y += cellStep.y;
            boundaryDistance.y += boundaryStep.y;
        }
        else
        {
            cell.z += cellStep.z;
            boundaryDistance.z += boundaryStep.z;
        }
    }

    return 1.0 - transmittance;
}

//rain streak coverage (0..1) along a view ray, up to the scene surface.
float TraceRainParticles(float3 rayDirection, float3 cameraPositionM, float sceneDistanceM, float rainIntensity, float gameTimeSeconds, float pixelAngle)
{
    float maximumDistanceM = min(sceneDistanceM, max(RAIN_PARTICLE_DISTANCE_M, 1.0));
    float dropChance = saturate(RAIN_PARTICLE_DENSITY) * saturate(rainIntensity);
    float fallOffsetM = gameTimeSeconds * RAIN_PARTICLE_SPEED_M_PER_S;
    float transmittance = 1.0;

    //close, middle and far layers; coarser cells hold fewer drops per volume, so their streaks are weighted up.
    transmittance *= 1.0 - TraceRainParticleLayer(rayDirection, cameraPositionM, 0.3, min(maximumDistanceM, RAIN_PARTICLE_DISTANCE_M * 0.12), 0.5, 0x1u, dropChance, pixelAngle, fallOffsetM);

    if (RAIN_PARTICLE_LAYERS >= 2)
        transmittance *= 1.0 - saturate(2.0 * TraceRainParticleLayer(rayDirection, cameraPositionM, RAIN_PARTICLE_DISTANCE_M * 0.12, min(maximumDistanceM, RAIN_PARTICLE_DISTANCE_M * 0.4), 2.0, 0x2u, dropChance, pixelAngle, fallOffsetM * 0.93));

    if (RAIN_PARTICLE_LAYERS >= 3)
        transmittance *= 1.0 - saturate(4.0 * TraceRainParticleLayer(rayDirection, cameraPositionM, RAIN_PARTICLE_DISTANCE_M * 0.4, maximumDistanceM, 8.0, 0x3u, dropChance, pixelAngle, fallOffsetM * 0.87));

    return 1.0 - transmittance;
}

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

struct FApplyFogPSInput
{
    float2 UV       : TEXCOORD0;
    float3 ViewRay  : TEXCOORD1;
    float4 Position : SV_Position;
};

struct FApplyFogPSOutput
{
    float4 FogColor       : SV_Target0;
    float4 Transmittance  : SV_Target1;
};

//||||||||||||||||||||||||||||||| TIME OF DAY HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| TIME OF DAY HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| TIME OF DAY HELPERS |||||||||||||||||||||||||||||||

VolumetricCloudContext GetDynamicSkyCloudContext()
{
    return CreateVolumetricCloudContext(View_WorldCameraOrigin * 1.0e-5, View_GameTime, RUNTIME_ATMOSPHERE_BOTTOM_RADIUS_KM, RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-5);
}

float3 GetSunDirection()
{
    //#if defined(GLOBAL_MODE_TIME_OF_DAY)
    return GetSunlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);
    //#else
    //return View_DirectionalLightDirection;
    //#endif
}

float3 GetMoonDirection()
{
    //#if defined(GLOBAL_MODE_TIME_OF_DAY)
    return GetMoonlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);
    //#else
    //return -View_DirectionalLightDirection;
    //#endif
}

float3 GetSunChromaticity(float3 vector_sunDirection)
{
    float3 transmittanceColor = GetTransmittanceLookup(Custom_SkyTransmittanceLUT, View_SharedBilinearClampedSampler, float3(0, 0.0005, 0), vector_sunDirection);

    //float3 lightColor = max(View_DirectionalLightColor.rgb, 0.0);
    //return lightColor / max(LuminanceRec709(lightColor), 1.0e-6);

    return transmittanceColor;
}

//||||||||||||||||||||||||||||||| RANDOM |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| RANDOM |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| RANDOM |||||||||||||||||||||||||||||||

//this changes the noise pattern every frame, which with Temporal Anti-Aliasing (or DLSS or anything related) you want to do
//that way samples change every frame and results get blended together over time for a better final appearance (recommend leaving this on)
//OFF: the noise stands still, and stays visible
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define RANDOM_ANIMATE_NOISE

//128x128x64 R8G8B8A8
float4 GetNoise(float2 pixelPosition, uint rayIndex)
{
#if defined(RANDOM_ANIMATE_NOISE)
    return SampleCloudBlueNoise(Custom_FastNoise, pixelPosition, View_FrameNumber, rayIndex, true);
#else
    return SampleCloudBlueNoise(Custom_FastNoise, pixelPosition, View_FrameNumber, rayIndex, false);
#endif
}

float4 GetRandom(float2 pixelPosition, uint rayIndex)
{
	#if defined(RANDOM_BLUE_NOISE)
		return GetBlueNoise(pixelPosition, rayIndex);
	#elif defined(RANDOM_WHITE_NOISE)
		#if defined(RANDOM_ANIMATE_NOISE)
			int frameIndex = View_FrameNumber;
		#else
			int frameIndex = 0;
		#endif

		uint raySeed = rayIndex * 0x9e3779b9u;

		return float4(
				GenerateHashedRandomFloat(uint4(pixelPosition, frameIndex, 0x68bc21ebu ^ raySeed)),
				GenerateHashedRandomFloat(uint4(pixelPosition, frameIndex, 0x02e5be93u ^ raySeed)),
				GenerateHashedRandomFloat(uint4(pixelPosition, frameIndex, 0x03e56253u ^ raySeed)),
				GenerateHashedRandomFloat(uint4(pixelPosition, frameIndex, 0x01aabe43u ^ raySeed)));
	#else
		return float4(1, 1, 1, 1);
	#endif
}

//||||||||||||||||||||||||||||||| PROCEDURAL VOLUMETRIC CLOUDS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| PROCEDURAL VOLUMETRIC CLOUDS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| PROCEDURAL VOLUMETRIC CLOUDS |||||||||||||||||||||||||||||||

float3 CloudWorldPositionToSkyPositionMm(float3 worldPositionKm)
{
    float altitudeKm = max(worldPositionKm.z - RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-5, 0.0);
    return float3(0.0, ATMOSPHERE_GROUND_RADIUS_MM + altitudeKm * 1.0e-3, 0.0);
}

//|||||||||||||||||||||||||||||||||| CLOUDS 2D ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CLOUDS 2D ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CLOUDS 2D ||||||||||||||||||||||||||||||||||

float Cloud2DWeatherReveal(float2 worldPositionKm)
{
    float2 oppositeWindKm = -VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND * View_GameTime;
    float2 weatherUV = (worldPositionKm + oppositeWindKm * CLOUD_2D_WEATHER_WIND_MULTIPLIER) * CLOUD_2D_WEATHER_SCALE;
    float weather = Custom_Clouds2D.SampleLevel(View_SharedBilinearWrappedSampler, weatherUV, 0.0).b;
    float weatherThreshold = 1.0 - saturate(CLOUD_2D_COVERAGE);

    return smoothstep(weatherThreshold - CLOUD_2D_WEATHER_SOFTNESS, weatherThreshold + CLOUD_2D_WEATHER_SOFTNESS, weather);
}

float4 CalculateCloud2D(
    float3 vector_cameraPositionKM,
    float3 vector_viewDirection,
    float3 vector_lightDirection,
    float3 color_light,
    float3 color_ambient,
    float maximumRayDistanceKm,
    float altitudeAboveGroundKm,
    float textureScale,
    float windMultiplier,
    float3 shapeChannel,
    float shapeLow,
    float shapeHigh,
    float layerOpticalDepth)
{
    float4 scatteringAndTransmittance = float4(0.0f, 0.0f, 0.0f, 1.0f);

    float distanceKm;

    if (!IntersectCloud2DShell(vector_cameraPositionKM, vector_viewDirection, altitudeAboveGroundKm, maximumRayDistanceKm, distanceKm))
        return scatteringAndTransmittance;

    float3 samplePositionKm = vector_cameraPositionKM + vector_viewDirection * distanceKm;
    float2 oppositeWindKm = -VOLUMETRIC_CLOUD_WIND_KM_PER_SECOND * View_GameTime;
    float2 shapeUV = (samplePositionKm.xy + oppositeWindKm * windMultiplier) * textureScale;
    float3 textureClouds2D = Custom_Clouds2D.SampleLevel(View_SharedBilinearWrappedSampler, shapeUV, 0.0).rgb;
    float shape = smoothstep(shapeLow, shapeHigh, dot(textureClouds2D, shapeChannel));
    float weatherReveal = Cloud2DWeatherReveal(samplePositionKm.xy);
    float density = saturate(shape * weatherReveal);

    if (density <= 1.0e-4)
        return scatteringAndTransmittance;

    float opticalDepth = density * layerOpticalDepth;

    scatteringAndTransmittance.a = CloudBeerTransmittance(opticalDepth);

    float3 skySamplePositionMm = CloudWorldPositionToSkyPositionMm(samplePositionKm);
    float selfShadow = CloudBeerTransmittance(0.35 * opticalDepth);
    float singleScatteringPhase = CloudTwoLobePhase(dot(vector_viewDirection, vector_lightDirection));
    float3 singleScattering = singleScatteringPhase * selfShadow * color_light;
    float3 multipleScattering = color_ambient;
    scatteringAndTransmittance.rgb = (singleScattering + multipleScattering) * (1.0 - scatteringAndTransmittance.a);

    return scatteringAndTransmittance;
}

void CalculateClouds2D(
    float3 vector_cameraPositionKM,
    float3 vector_viewDirection, 
    float3 vector_lightDirection, 
    float3 color_light,
    float3 color_ambient,
    float maximumRayDistanceKm,
    out AerialPerspectiveCloudLayer cloudLayerA,
    out AerialPerspectiveCloudLayer cloudLayerB)
{

    float lightIntensity = CLOUD_2D_LIGHT_DAY_STRENGTH;

    if(!IsDaylight(View_DirectionalLightColor))
    {
        lightIntensity = CLOUD_2D_LIGHT_NIGHT_STRENGTH;
    }

    float4 layerA = CalculateCloud2D(
        vector_cameraPositionKM,
        vector_viewDirection,
        vector_lightDirection,
        color_light * lightIntensity,
        color_ambient * CLOUD_2D_AMBIENT_STRENGTH,
        maximumRayDistanceKm,
        CLOUD_2D_STRATUS_ALTITUDE_KM,
        CLOUD_2D_STRATUS_SCALE,
        CLOUD_2D_STRATUS_WIND_MULTIPLIER,
        float3(0.0, 1.0, 0.0),
        CLOUD_2D_STRATUS_SHAPE_LOW,
        CLOUD_2D_STRATUS_SHAPE_HIGH,
        CLOUD_2D_STRATUS_OPTICAL_DEPTH);

    float4 layerB = CalculateCloud2D(
        vector_cameraPositionKM,
        vector_viewDirection,
        vector_lightDirection,
        color_light * lightIntensity,
        color_ambient * CLOUD_2D_AMBIENT_STRENGTH,
        maximumRayDistanceKm,
        CLOUD_2D_ALTOCUMULUS_ALTITUDE_KM,
        CLOUD_2D_ALTOCUMULUS_SCALE,
        CLOUD_2D_ALTOCUMULUS_WIND_MULTIPLIER,
        float3(1.0, 0.0, 0.0),
        CLOUD_2D_ALTOCUMULUS_SHAPE_LOW,
        CLOUD_2D_ALTOCUMULUS_SHAPE_HIGH,
        CLOUD_2D_ALTOCUMULUS_OPTICAL_DEPTH);

    //keep the two thin layers separate so their actual intersections participate in front-to-back air/cloud composition.
    float distanceA = maximumRayDistanceKm;
    float distanceB = maximumRayDistanceKm;

    if (!IntersectCloud2DShell(vector_cameraPositionKM, vector_viewDirection, CLOUD_2D_STRATUS_ALTITUDE_KM, maximumRayDistanceKm, distanceA))
        distanceA = maximumRayDistanceKm;

    if (!IntersectCloud2DShell(vector_cameraPositionKM, vector_viewDirection, CLOUD_2D_ALTOCUMULUS_ALTITUDE_KM, maximumRayDistanceKm, distanceB))
        distanceB = maximumRayDistanceKm;

    cloudLayerA = CreateAerialPerspectiveCloudLayer(layerA, distanceA);
    cloudLayerB = CreateAerialPerspectiveCloudLayer(layerB, distanceB);
}

//|||||||||||||||||||||||||||||||||| INNER ATMOSTPHERE (AERIAL PERSPECTIVE) ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| INNER ATMOSTPHERE (AERIAL PERSPECTIVE) ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| INNER ATMOSTPHERE (AERIAL PERSPECTIVE) ||||||||||||||||||||||||||||||||||

//Reduce the glow of near fog over outdoor scenery at night without changing fog opacity.
//Zero keeps the original lighting. Dense mist and warm lights retain more of their glow.
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_NIGHT_HAZE_REDUCTION 0.0

//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

FApplyFogPSOutput main(FApplyFogPSInput input)
{
    FApplyFogPSOutput output;

    float2 vector_uvNormalized = input.UV;
    int2 vector_uvInt = GetScreenUVInt(vector_uvNormalized, View_BufferSizeAndInvSize);
    float sceneBufferDeviceDepth = SceneTexturesStruct_SceneDepthTexture.Load(int3(vector_uvInt, 0)).r;
    float sceneViewDepthCm = DeviceDepthToWorldDepth(sceneBufferDeviceDepth, View_InvDeviceZToWorldZTransform);
    float3 worldViewDirection = SafeNormalize(input.ViewRay);
    //the game's local fog still applies in scenes without a dynamic sky light, with its authored colors.
    if(!SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection))
    {
        DynamicSkyGameFog gameFog = EvaluateDynamicSkyGameFog(vector_uvInt, input.ViewRay, worldViewDirection, sceneBufferDeviceDepth, sceneViewDepthCm, CreateAuthoredDynamicSkyFogLighting());
        output.FogColor = float4(gameFog.scattering, 0.0f);
        output.Transmittance = float4(gameFog.transmittance, 1.0f);
        return output;
    }

    float preExposure = GetPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);
    float preExposureInverse = GetOneOverPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);

    float3 vector_sunDirection = GetSunDirection().xzy;
    float3 vector_moonDirection = GetMoonDirection().xzy;

    float3 sunChromaticity = GetSunChromaticity(vector_sunDirection);

    float3 vector_wrappedLightDirection = View_DirectionalLightDirection;
    float3 vector_wrappedLightColor = float3(0.0f, 0.0f, 0.0f);

    if(IsDaylight(View_DirectionalLightColor))
    {
        vector_wrappedLightColor = sunChromaticity;
    }
    else
    {
        //vector_wrappedLightColor = GetDynamicMoonlightColor(1.0f);
        vector_wrappedLightColor = float3(0.75f, 0.85f, 1.0f);
    }

    //the far fog contexts take their light from the dynamic sky (see ENABLE_AERIAL_GAME_FOG_DYNAMIC_LIGHTING): the cloud
    //light and the sky's average radiance, pre-exposed like the game's own fog scattering.
    DynamicSkyFogLighting gameFogLighting = CreateAuthoredDynamicSkyFogLighting();
#if defined(ENABLE_AERIAL_GAME_FOG_DYNAMIC_LIGHTING)
    {
        float lightStrength = IsDaylight(View_DirectionalLightColor) ? VOLUMETRIC_CLOUD_LIGHT_DAY_STRENGTH : VOLUMETRIC_CLOUD_LIGHT_NIGHT_STRENGTH;
        gameFogLighting.valid = true;
        gameFogLighting.lightDirection = vector_wrappedLightDirection;
        gameFogLighting.lightRadiance = vector_wrappedLightColor * lightStrength * AERIAL_GAME_FOG_SUN_STRENGTH * preExposure;
        gameFogLighting.ambientRadiance = SampleVolumetricCloudSkyRadiance(Custom_OuterAtmosphereColor, View_SharedBilinearClampedSampler) *
                                          AERIAL_GAME_FOG_AMBIENT_STRENGTH * preExposure;
    }
#endif

    //how outdoors this view ray is: interior fog contexts carry little of the game's sunlight, and every dynamic sky
    //effect (storm fog, rain, cloud shadows in the fog) fades out there.
    float skyExposure = GET_SKY_EXPOSURE(worldViewDirection);

    //storms only add denser clouds, fog and rain. they never dim the sky's own light: the visible sky, the fog and the rain
    //keep the same sky light as in fair weather.
#if defined(ENABLE_STORM_FOG) && defined(ENABLE_VOLUMETRIC_CLOUDS) && defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
    {
        //the fog thickens under storms (outdoors only, fading with the storm's edges): the area's own fog is multiplied
        //and the storm haze is added on top.
        float stormOvercastDistanceKm = sceneBufferDeviceDepth != 0.0 ? sceneViewDepthCm * 1.0e-5 : 1.0e6;
        float stormOvercast = GetStormOvercast(View_WorldCameraOrigin * 1.0e-5, worldViewDirection, stormOvercastDistanceKm, View_GameTime) * skyExposure;
        gameFogLighting.densityScale = lerp(1.0, max(STORM_FOG_DENSITY_MULTIPLIER, 0.0), saturate(stormOvercast));
        gameFogLighting.stormOvercast = saturate(stormOvercast);
    }
#endif

    //the game fog is split where the ray enters the cloud layer: the part in front composites over the clouds, the
    //part behind them (seen from inside or above the clouds) under them.
    float cloudSplitDistanceKm = 1.0e9;

#if defined(ENABLE_VOLUMETRIC_CLOUDS)
    {
        float splitEntryKm;
        float splitExitKm;

        if (IntersectCloudLayer(View_WorldCameraOrigin * 1.0e-5, worldViewDirection, VOLUMETRIC_CLOUD_HORIZON_TRACE_DISTANCE_KM, splitEntryKm, splitExitKm, GetDynamicSkyCloudContext()))
            cloudSplitDistanceKm = splitEntryKm;
    }
#endif

#if defined(ENABLE_INNER_ATMOSTPHERE) && defined(ENABLE_AERIAL_LIGHT_SHAFTS) && defined(ENABLE_VOLUMETRIC_CLOUDS)
    {
        //cloud visibility of the sun along this view ray (far fog only), integrated at low resolution by the aerial pass.
        float2 shaftViewUV = NDCToViewUV(BufferUVToNDC(input.UV, View_ScreenPositionScaleBias));
        float shaftVisibility = Custom_AerialTransmittance.SampleLevel(View_SharedBilinearClampedSampler, float3(shaftViewUV, 0.0), 0.0).a;
        gameFogLighting.lightVisibility = pow(saturate(shaftVisibility), max(AERIAL_LIGHT_SHAFT_BOOST, 1.0));
    }
#endif

    //Reversed depth is zero for sky pixels. Fade in over 4 to 24 metres along the view ray
    //and through twilight, with less reduction under shelter and in storms.
    if (AERIAL_NIGHT_HAZE_REDUCTION > 0.0f && sceneBufferDeviceDepth > 0.0f && vector_sunDirection.y < -0.03f)
    {
        float rayMeters = max(0.0f, sceneViewDepthCm) * length(input.ViewRay) * 0.01f;
        float pastPlayer = smoothstep(4.0f, 24.0f, rayMeters);
        float darkness = smoothstep(0.03f, 0.33f, -vector_sunDirection.y);
        float outdoors = saturate(skyExposure) * (1.0f - smoothstep(0.0f, 0.85f, gameFogLighting.stormOvercast));
        gameFogLighting.nightHazeReduction = saturate(AERIAL_NIGHT_HAZE_REDUCTION) * pastPlayer * darkness * outdoors;
    }

    DynamicSkyGameFog gameFogFront;
    DynamicSkyGameFog gameFog = EvaluateDynamicSkyGameFogSplit(vector_uvInt, input.ViewRay, worldViewDirection, sceneBufferDeviceDepth, sceneViewDepthCm, gameFogLighting,
                                                               cloudSplitDistanceKm * 1.0e5, gameFogFront);

    float sceneDistance = 0.0;

    if (sceneBufferDeviceDepth != 0.0)
        sceneDistance = sceneViewDepthCm * 1.0e-5;

    float3 vector_viewDirection = worldViewDirection.xzy;
    float sceneRayDistanceKm = CloudViewDepthToRayDistanceKm(sceneDistance, vector_viewDirection.xzy, View_TranslatedWorldToView);

    float phaseCosine = dot(vector_viewDirection, vector_sunDirection);

    float cloudMaximumRayDistanceKm = VOLUMETRIC_CLOUD_HORIZON_TRACE_DISTANCE_KM;

    if (sceneBufferDeviceDepth != 0.0)
        cloudMaximumRayDistanceKm = min(sceneRayDistanceKm, VOLUMETRIC_CLOUD_HORIZON_TRACE_DISTANCE_KM);

    float3 finalScattering = float3(0.0f, 0.0f, 0.0f);
    float3 finalTransmittance = float3(1.0f, 1.0f, 1.0f);

    float3 vector_cameraPositionKM = View_WorldCameraOrigin * 1.0e-5;
    float cameraAltitudeMm = max(RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-3, (View_WorldCameraOrigin.z - RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM) * 1.0e-8);
    float3 vector_skyPosition = float3(0.0, ATMOSPHERE_GROUND_RADIUS_MM + cameraAltitudeMm, 0.0);

    float atmosphereDistance = RayIntersectSphere(vector_skyPosition, vector_viewDirection, ATMOSPHERE_RADIUS_MM);
    float groundDistance = RayIntersectSphere(vector_skyPosition, vector_viewDirection, ATMOSPHERE_GROUND_RADIUS_MM);


    //|||||||||||||||||||||||||||||||||| SPACE ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| SPACE ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| SPACE ||||||||||||||||||||||||||||||||||
    //the first inital "layer" of simulating the sky is to start with space, our ground zero essentially
    //starting with the inital night skybox (milky way, stars, nebuluas, etc) extracted from the original game
    //and we also add in new and dynamic celestial objects like the moon, and importantly the sun disk

    if(sceneBufferDeviceDepth == 0.0f && groundDistance < 0.0f)
    {
        //space
        float nightLerpFactor = GetNightLerpTerm(View_DirectionalLightColor, View_DirectionalLightDirection);

        float2 vector_spaceSkyboxUV = DirectionToEquirectangularUV(vector_viewDirection.xzy);
        vector_spaceSkyboxUV.x = frac(vector_spaceSkyboxUV.x + View_GameTime * SKYBOX_SPACE_HORIZONTAL_SPEED);

        float3 spaceSkybox = Custom_NightSkybox.SampleLevel(View_SharedBilinearClampedSampler, vector_spaceSkyboxUV, 0).rgb * SKYBOX_SPACE_EXPOSURE;
        spaceSkybox = lerp(0.0f, spaceSkybox, nightLerpFactor);

        //moon
        float2 vector_moonQuadUV = float2(0, 0);
        bool moonQuadIntersection = RayIntersectQuad(vector_viewDirection, vector_moonDirection, 20.0f, float2(1.0f, 1.0f), vector_moonQuadUV);

        if(moonQuadIntersection)    
        {
            float4 moonTexture = Custom_Moon.SampleLevel(View_SharedBilinearClampedSampler, vector_moonQuadUV, 0);
            spaceSkybox *= 1.0f - moonTexture.a;
            spaceSkybox += moonTexture.rgb * moonTexture.a * TIME_OF_DAY_NIGHT_MOONLIGHT_EXPOSURE;
        }

        //sun disk
        float innerCos = cos(SUNDISK_RADIUS);
        float outerCos = cos(SUNDISK_RADIUS * 1.5);
        float sunDisk = smoothstep(outerCos, innerCos, phaseCosine);
        spaceSkybox += sunDisk * RUNTIME_ATMOSPHERE_DAY_INTENSITY * SUNDISK_EXPOSURE;

        //accumulate space
        finalScattering += spaceSkybox;
    }

    //|||||||||||||||||||||||||||||||||| OUTER ATMOSTPHERE ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| OUTER ATMOSTPHERE ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| OUTER ATMOSTPHERE ||||||||||||||||||||||||||||||||||
    //now we add in the second "layer" of simulating our sky, which is calculating the main outer "atmostphere" of earth
    //this is where we effectively get our dynamic day/sunset/sunrise skybox colors and light

    float3 bakedAtmosphereScattering = float3(0.0, 0.0, 0.0);
    bool hasBakedAtmosphere = false;

#if defined(ENABLE_OUTER_ATMOSTPHERE)
    if(sceneBufferDeviceDepth == 0.0f && atmosphereDistance > 0.0f)
    {
        //the camera's world ray selects a fixed world-space direction, so camera rotation never rotates the sky texture.
        float2 outerAtmosphereUV = EncodeDynamicSkyHemisphereUV(vector_viewDirection);
        float3 outerAtmosphereColor = Custom_OuterAtmosphereColor.SampleLevel(View_SharedBilinearClampedSampler, outerAtmosphereUV, 0).rgb;
        float3 outerAtmosphereTransmittance = Custom_OuterAtmosphereTransmittance.SampleLevel(View_SharedBilinearClampedSampler, outerAtmosphereUV, 0).rgb;

        //attenuate space first, then add the combined production sun and moon scattering before the cloud layers.
        bakedAtmosphereScattering = outerAtmosphereColor;
        hasBakedAtmosphere = true;
        finalScattering = finalScattering * outerAtmosphereTransmittance + outerAtmosphereColor;
        finalTransmittance = outerAtmosphereTransmittance;
    }
#endif
                
    //|||||||||||||||||||||||||||||||||| CLOUDS 2D ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| CLOUDS 2D ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| CLOUDS 2D ||||||||||||||||||||||||||||||||||
    //now we add in the third "layer" of simulating our sky, which is the very high altitude but thin clouds

    AerialPerspectiveCloudLayer cloudLayers[3];

    [unroll]
    for (int cloudLayerIndex = 0; cloudLayerIndex < 3; cloudLayerIndex++)
        cloudLayers[cloudLayerIndex] = CreateAerialPerspectiveCloudLayer(float4(0.0, 0.0, 0.0, 1.0), cloudMaximumRayDistanceKm);

#if defined(ENABLE_CLOUDS_2D) || defined(ENABLE_VOLUMETRIC_CLOUDS)
    //sample the average sky once; both thin cloud layers and any partial volumetric trace receive the same ambient radiance.
    float3 cloudAmbientColor = SampleVolumetricCloudSkylight(Custom_OuterAtmosphereColor, View_SharedBilinearClampedSampler);
#endif

    #if defined(ENABLE_CLOUDS_2D)
        CalculateClouds2D(
            vector_cameraPositionKM,
            vector_viewDirection.xzy, 
            vector_wrappedLightDirection, 
            vector_wrappedLightColor, //color_light
            cloudAmbientColor, //color_ambient
            cloudMaximumRayDistanceKm,
            cloudLayers[0],
            cloudLayers[1]);
    #endif

    //|||||||||||||||||||||||||||||||||| VOLUMETRIC CLOUDS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| VOLUMETRIC CLOUDS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| VOLUMETRIC CLOUDS ||||||||||||||||||||||||||||||||||

    float4 volumetricCloudsScatteringAndTransmittance = float4(0.0f, 0.0f, 0.0f, 1.0f);

#if defined(ENABLE_VOLUMETRIC_CLOUDS)
    float cloudSceneViewDepthKm = 0.0;

    if (sceneBufferDeviceDepth != 0.0)
        cloudSceneViewDepthKm = sceneDistance;

    VolumetricCloudContext cloudContext = GetDynamicSkyCloudContext();
    VolumetricCloudVisibility cloudVisibility = GetVolumetricCloudVisibility(vector_cameraPositionKM, vector_viewDirection.xzy, cloudSceneViewDepthKm, View_TranslatedWorldToView, cloudContext);

    if (cloudVisibility.cloudVisible)
    {
        if (cloudVisibility.requiresPartialTrace)
        {
            //only surfaces inside the cloud layer need a fresh front-segment integral; foreground silhouettes remain a cheap neutral layer.
            float3 cloudLightColor = vector_wrappedLightColor;

            if (IsDaylight(View_DirectionalLightColor))
            {
                cloudLightColor *= VOLUMETRIC_CLOUD_LIGHT_DAY_STRENGTH;
            }
            else
            {
                cloudLightColor *= VOLUMETRIC_CLOUD_LIGHT_NIGHT_STRENGTH;
            }

            float3 cloudSkyRadiance = SampleVolumetricCloudSkyRadiance(Custom_OuterAtmosphereColor, View_SharedBilinearClampedSampler);
            VolumetricCloudLighting cloudLighting = CreateVolumetricCloudLighting(vector_wrappedLightDirection, cloudLightColor, cloudSkyRadiance);

            volumetricCloudsScatteringAndTransmittance = ComputeVolumetricClouds(
                vector_cameraPositionKM,
                vector_viewDirection.xzy,
                cloudLighting,
                cloudVisibility.maximumRayDistanceKm,
                GetNoise(input.Position.xy, 1u),
                VOLUMETRIC_CLOUD_PARTIAL_TRACE_STEPS,
                cloudContext,
                Custom_CloudShapeNoise,
                Custom_CloudDetailNoise,
                View_SharedBilinearWrappedSampler);
        }
        else
        {
            //the full-resolution depth gate restores the silhouette after tracing and filtering clouds behind its padded border.
            float2 volumetricCloudViewUV = NDCToViewUV(BufferUVToNDC(input.UV, View_ScreenPositionScaleBias));
            volumetricCloudsScatteringAndTransmittance = Custom_VolumetricCloudLayer.SampleLevel(View_SharedBilinearClampedSampler, volumetricCloudViewUV, 0);
        }
    }

#endif

    //|||||||||||||||||||||||||||||||||| INNER ATMOSTPHERE (AERIAL PERSPECTIVE) ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| INNER ATMOSTPHERE (AERIAL PERSPECTIVE) ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| INNER ATMOSTPHERE (AERIAL PERSPECTIVE) ||||||||||||||||||||||||||||||||||

    float volumetricCloudDistanceKm = cloudMaximumRayDistanceKm;

#if defined(ENABLE_VOLUMETRIC_CLOUDS)
    float cloudEntryDistanceKm;
    float cloudExitDistanceKm;

    //the filtered RGBA cloud layer contains no opacity-weighted depth; use its clipped interval midpoint as a representative layer.
    if (IntersectCloudLayer(vector_cameraPositionKM, vector_viewDirection.xzy, cloudMaximumRayDistanceKm, cloudEntryDistanceKm, cloudExitDistanceKm, cloudContext))
        volumetricCloudDistanceKm = 0.5 * (cloudEntryDistanceKm + cloudExitDistanceKm);
#endif

    cloudLayers[2] = CreateAerialPerspectiveCloudLayer(volumetricCloudsScatteringAndTransmittance, volumetricCloudDistanceKm);
    float2 aerialViewUV = NDCToViewUV(BufferUVToNDC(input.UV, View_ScreenPositionScaleBias));
    AerialPerspectivePrefixes aerialPrefixes = CreateNeutralAerialPerspectivePrefixes();

#if defined(ENABLE_INNER_ATMOSTPHERE) && defined(ENABLE_AERIAL_GAME_FOG_CONTEXTS)
    //only the baked sky uses the clear-air prefixes. local fog is composed below.
    if (hasBakedAtmosphere)
#endif
        aerialPrefixes = SampleDynamicSkyAerialPrefixes(Custom_AerialScattering, Custom_AerialTransmittance, View_SharedBilinearClampedSampler, aerialViewUV);

    //clouds still shade at their existing resolution; prefix differences supply the air in front of and between their layers.
    AerialPerspectiveResult aerialResult = CompositeDynamicSkyAerialPrefixes(aerialPrefixes, cloudLayers);

    if (hasBakedAtmosphere)
    {
        //the outer lookup already contains the complete clear atmosphere; replace only its visibility, never add the same air twice.
        //normalizing paired shadowed/clear integrals preserves the existing bake despite its different quadrature sample positions.
        float3 atmosphereVisibility = float3(aerialResult.cloudTransmittance, aerialResult.cloudTransmittance, aerialResult.cloudTransmittance);

        #if defined(ENABLE_INNER_ATMOSTPHERE)
        {
            [unroll]
            for (int channelIndex = 0; channelIndex < 3; channelIndex++)
            {
                if (aerialResult.unshadowedAirScattering[channelIndex] > 1.0e-6)
                    atmosphereVisibility[channelIndex] = saturate(aerialResult.shadowedAirScattering[channelIndex] / aerialResult.unshadowedAirScattering[channelIndex]);
            }
        }

        #endif

        float3 transmittedSpaceScattering = max(finalScattering - bakedAtmosphereScattering, 0.0);
        finalScattering = aerialResult.cloudScattering + bakedAtmosphereScattering * atmosphereVisibility + transmittedSpaceScattering * aerialResult.cloudTransmittance;
        //finalTransmittance *= aerialResult.cloudTransmittance;
    }
    else
    {
        //finite scene rays use the actual camera-to-surface air pair: observed light is in-scattering plus transmitted background.
        finalScattering = aerialResult.cloudScattering + aerialResult.shadowedAirScattering + aerialResult.airTransmittance * aerialResult.cloudTransmittance * finalScattering;
        finalTransmittance *= aerialResult.airTransmittance;
    }

    float3 nightTint = IsDaylight(View_DirectionalLightColor) ? float3(1.0, 1.0, 1.0) : float3(0.5, 0.7, 1.0);
    finalScattering *= nightTint;

    //|||||||||||||||||||||||||||||||||| FINAL ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| FINAL ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| FINAL ||||||||||||||||||||||||||||||||||
    //depth order along the ray: game fog and rain in front of the cloud layer, the clouds, then the fog and rain behind
    //them and finally the sky or surface. from the ground the back parts are nearly empty; from inside or above the
    //clouds they hold most of the haze and rain, which the clouds now cover.

    //cloud light, and everything behind the clouds (sky, clear air) which already carries the cloud attenuation.
    float3 cloudLight = aerialResult.cloudScattering * nightTint * preExposure;
    float cloudTransmittance = aerialResult.cloudTransmittance;
    float3 behindCloudLight = max(finalScattering - aerialResult.cloudScattering * nightTint, 0.0) * preExposure;

    //rain: optical depth in front of and behind the cloud layer, from the direction-only slices at this pixel's depth.
    float rainSunVisibility = 1.0;
    float rainFrontOpticalDepth = 0.0;
    float rainBackOpticalDepth = 0.0;
    float3 rainRadiance = float3(0.0, 0.0, 0.0);

#if defined(ENABLE_INNER_ATMOSTPHERE) && defined(ENABLE_VOLUMETRIC_CLOUDS) && defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
    {
        float2 rainViewUV = NDCToViewUV(BufferUVToNDC(input.UV, View_ScreenPositionScaleBias));
        rainSunVisibility = saturate(Custom_AerialTransmittance.SampleLevel(View_SharedBilinearClampedSampler, float3(rainViewUV, 2.0), 0.0).a);
        uint rainSliceWidth;
        uint rainSliceHeight;
        uint rainSliceLayers;
        Custom_AerialRainSlices.GetDimensions(rainSliceWidth, rainSliceHeight, rainSliceLayers);

        if (rainSliceLayers > AERIAL_RAIN_SLICE_LAYER && skyExposure > 0.0 && SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection))
        {
            //the slices only depend on the view direction, so plain bilinear filtering is exact enough and the depth
            //(this pixel's own, at full resolution) never aliases against the low-resolution grid.
            float4 rainSlices = max(Custom_AerialRainSlices.SampleLevel(View_SharedBilinearClampedSampler, float3(rainViewUV, AERIAL_RAIN_SLICE_LAYER), 0.0), 0.0);
            float rainDistanceKm = sceneBufferDeviceDepth != 0.0 ? sceneRayDistanceKm : 1.0e6;
            float rainTotalOpticalDepth = EvaluateAerialRainOpticalDepth(rainSlices, rainDistanceKm) * skyExposure;
            rainFrontOpticalDepth = EvaluateAerialRainOpticalDepth(rainSlices, min(rainDistanceKm, cloudSplitDistanceKm)) * skyExposure;
            rainBackOpticalDepth = max(rainTotalOpticalDepth - rainFrontOpticalDepth, 0.0);

            float rainLightStrength = IsDaylight(View_DirectionalLightColor) ? VOLUMETRIC_CLOUD_LIGHT_DAY_STRENGTH : VOLUMETRIC_CLOUD_LIGHT_NIGHT_STRENGTH;
            float3 rainSkyLight = SampleVolumetricCloudSkyRadiance(Custom_OuterAtmosphereColor, View_SharedBilinearClampedSampler);
            float3 rainSunLight = vector_wrappedLightColor * rainLightStrength * GetDynamicSkyFogPhase(vector_wrappedLightDirection, worldViewDirection) * rainSunVisibility;
            rainRadiance = (rainSkyLight + rainSunLight) * VOLUMETRIC_CLOUD_RAIN_BRIGHTNESS * preExposure;
        }
    }
#endif

    float rainFrontTransmittance = exp(-rainFrontOpticalDepth);
    float rainBackTransmittance = exp(-rainBackOpticalDepth);

    //game fog behind the clouds = the full fog with its front part removed (single scattering composes exactly).
    float3 fogBackTransmittance = float3(1.0, 1.0, 1.0);
    float3 fogBackScattering = float3(0.0, 0.0, 0.0);

    [unroll]
    for (int channelIndex = 0; channelIndex < 3; channelIndex++)
    {
        if (gameFogFront.transmittance[channelIndex] > 1.0e-4)
        {
            fogBackTransmittance[channelIndex] = saturate(gameFog.transmittance[channelIndex] / gameFogFront.transmittance[channelIndex]);
            fogBackScattering[channelIndex] = max(gameFog.scattering[channelIndex] - gameFogFront.scattering[channelIndex], 0.0) / gameFogFront.transmittance[channelIndex];
        }
    }

    float3 behindClouds = fogBackScattering + fogBackTransmittance * (1.0 - rainBackTransmittance) * rainRadiance;
    float3 composedLight = gameFogFront.scattering + gameFogFront.transmittance * (cloudLight + cloudTransmittance * behindClouds + fogBackTransmittance * rainBackTransmittance * behindCloudLight);
    float3 composedTransmittance = gameFogFront.transmittance * fogBackTransmittance * rainBackTransmittance * finalTransmittance;

    //surfaces behind the clouds (seen from inside or above them) are covered by the clouds. the sky's own background
    //keeps its previous treatment (its visibility is already folded into the baked sky above).
    if (!hasBakedAtmosphere)
        composedTransmittance *= cloudTransmittance;

    composedLight = (1.0 - rainFrontTransmittance) * rainRadiance + rainFrontTransmittance * composedLight;
    composedTransmittance *= rainFrontTransmittance;

    output.FogColor = float4(composedLight, 0.0);
    output.Transmittance = float4(composedTransmittance, 1.0);

#if defined(ENABLE_INNER_ATMOSTPHERE) && defined(ENABLE_VOLUMETRIC_CLOUDS) && defined(ENABLE_VOLUMETRIC_CLOUD_STORMS) && defined(ENABLE_RAIN_PARTICLES)
    {
        //falling rain streaks around the camera while it stands under a storm's rain (outdoors).
        float3 rainCameraPositionKm = View_WorldCameraOrigin * 1.0e-5;
        float rainHeightBelowBaseKm = RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-5 + VOLUMETRIC_CLOUD_LAYER_BASE_KM - rainCameraPositionKm.z;
        float cameraRain = 0.0;

        if (rainHeightBelowBaseKm > 0.0 && skyExposure > 0.0 && SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection))
            cameraRain = GetCloudRain(rainCameraPositionKm.xy, rainHeightBelowBaseKm, View_GameTime) * skyExposure;

        if (cameraRain > 0.0 && RAIN_PARTICLE_DENSITY > 0.0)
        {
            float rainSceneDistanceM = sceneBufferDeviceDepth != 0.0 ? sceneRayDistanceKm * 1000.0 : 1.0e9;
            float rainPixelAngle = 2.0 / max(View_ViewToClip[1][1] * View_ViewSizeAndInvSize.y, 1.0e-4);
            float streakCoverage = TraceRainParticles(worldViewDirection, View_WorldCameraOrigin * 0.01, rainSceneDistanceM, cameraRain, View_GameTime, rainPixelAngle);

            if (streakCoverage > 0.0)
            {
                float streakLightStrength = IsDaylight(View_DirectionalLightColor) ? VOLUMETRIC_CLOUD_LIGHT_DAY_STRENGTH : VOLUMETRIC_CLOUD_LIGHT_NIGHT_STRENGTH;
                float3 streakSkyLight = SampleVolumetricCloudSkyRadiance(Custom_OuterAtmosphereColor, View_SharedBilinearClampedSampler);
                float3 streakSunLight = vector_wrappedLightColor * streakLightStrength * GetDynamicSkyFogPhase(vector_wrappedLightDirection, worldViewDirection) * rainSunVisibility;
                float3 streakRadiance = (streakSkyLight + streakSunLight) * RAIN_PARTICLE_BRIGHTNESS * VOLUMETRIC_CLOUD_RAIN_BRIGHTNESS * preExposure;
                float streakOpacity = streakCoverage * saturate(RAIN_PARTICLE_OPACITY);
                output.FogColor.rgb = streakCoverage * streakRadiance + (1.0 - streakOpacity) * output.FogColor.rgb;
                output.Transmittance.rgb *= 1.0 - streakOpacity;
            }
        }
    }
#endif

#if defined(DEBUG_DYNAMIC_SKY_EXPOSURE)
    output.FogColor = float4(lerp(float3(0.5, 0.02, 0.02), float3(0.02, 0.5, 0.02), skyExposure), 0.0);
    output.Transmittance = float4(0.35, 0.35, 0.35, 1.0);
#endif

    return output;
}
