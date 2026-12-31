//PostProcessFog.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//||||||||||||||||||||||||||||||| CONFIGURATION - FOG |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - FOG |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - FOG |||||||||||||||||||||||||||||||

//gets rid of the game's fog and light shafts close to the player/camera
//OFF: keeps them
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Game Skybox and Fog
// #define DISABLE_NEAR_FOG

//controls the density/thickness of fog closer to the player/camera (1 = original, 2 = twice as strong)
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Game Skybox and Fog
#define FOG_DENSITY_NEAR_FIELD_MULTIPLIER 1.0

//gets rid of the game's fog far away in the distance
//OFF: keeps it
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Game Skybox and Fog
// #define DISABLE_FAR_FOG

//controls the density/thickness of fog farther from the player/camera (1 = original, 2 = twice as thick)
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Game Skybox and Fog
#define FOG_DENSITY_FAR_FIELD_MULTIPLIER 1.0

//DISABLES/TURNS OFF fog on top of the skybox, so the game's sky shows exactly as it is with no fog tinting or hiding it.
//everything else in the world (terrain, buildings, characters) keeps its fog.
//NOTE 1: areas that have no skybox of their own keep their fog, otherwise the background there would turn black.
//NOTE 2: this is for the original game sky and fog, it does nothing while the Dynamic Sky is enabled (that replaces both).

//gets rid of the fog on top of the skybox, so you see the game's sky clearly
//terrain, buildings and characters still keep their fog
//OFF: original look
//NOTE: areas that have no sky of their own keep their fog (otherwise the background would turn black), and this does nothing while the dynamic sky is on
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Game Skybox and Fog
// #define DISABLE_SKYBOX_FOG

//Horizon fog: a separate fog layer between the near fog and the far fog, with the color of the skybox behind it (from its blurry mips).
//Height is measured from the camera, so the horizon line stays covered from high viewpoints too.
//Fog contexts without sunlight (interiors) get none, the ones without a skybox use the color of the game's far fog.
//The Dynamic Sky replacement does not read these.

//adds really thick fog far away at the horizon, so the ground and anything on it softly blends into the skybox
//it takes its color from the sky behind it (a blurry version of it), and leaves everything close to you alone
//OFF: original look
//NOTE: this only shows up outdoors, and does nothing while the dynamic sky is on
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Game Skybox and Fog
// #define ENABLE_HORIZON_FOG

//(ENABLE_HORIZON_FOG ONLY)
//how far away from the camera the horizon fog starts, in kilometers (anything closer than this gets none of it)
//HIGHER VALUES: only things really far away get foggy
//LOWER VALUES: the fog comes closer to you
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.5
//[CONFIG RANGE]: [0, 20]
// [CONFIG CATEGORY]: Game Skybox and Fog
#define HORIZON_FOG_START_KM 0.5

//(ENABLE_HORIZON_FOG ONLY)
//how gradually the horizon fog builds up after it starts, in kilometers (it's pretty much at full thickness after this distance)
//HIGHER VALUES: slower, softer build up
//LOWER VALUES: starts more suddenly, like a wall of fog
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.5
//[CONFIG RANGE]: [0.01, 20]
// [CONFIG CATEGORY]: Game Skybox and Fog
#define HORIZON_FOG_FADE_KM 1.5

//(ENABLE_HORIZON_FOG ONLY)
//how thick the horizon fog is once it's fully built up
//HIGHER VALUES: things in the distance disappear sooner, and the fog reaches further up into the sky
//LOWER VALUES: you can see further into it
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 2.0
//[CONFIG RANGE]: [0, 20]
// [CONFIG CATEGORY]: Game Skybox and Fog
#define HORIZON_FOG_DENSITY_PER_KM 2.0

//(ENABLE_HORIZON_FOG ONLY)
//how high up the horizon fog goes before it thins out, in kilometers (measured from the height of the camera)
//HIGHER VALUES: covers mountains and more of the sky
//LOWER VALUES: stays as a thin band right at the horizon
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.15
//[CONFIG RANGE]: [0.01, 5]
// [CONFIG CATEGORY]: Game Skybox and Fog
#define HORIZON_FOG_HEIGHT_KM 0.15

//(ENABLE_HORIZON_FOG ONLY)
//the most that the horizon fog can cover up (1 = completely hides what's behind it, 0.5 = half, 0 = nothing)
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
//[CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Game Skybox and Fog
#define HORIZON_FOG_MAX_OPACITY 1.0

//smoothly blends between two skies when you go from one area to another
//OFF: goes back to the noisy/dithered transition of the original game
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Game Skybox and Fog
#define SKYBOX_BLEND_HDRI_CONTEXTS

//smoothly blends the fog in the distance when you go from one area to another
//OFF: goes back to the noisy/dithered transition of the original game
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Game Skybox and Fog
#define FAR_FOG_BLEND_CONTEXTS

//how gradual the blend is between the sky and fog of two areas
//HIGHER VALUES: longer, softer transition
//LOWER VALUES: quicker transition
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float (0 or greater; larger values make overlap crossfades wider)
//[CONFIG DEFAULT]: 0.01
// [CONFIG CATEGORY]: Game Skybox and Fog
#define BLENDING_SOFTNESS 0.01

//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||

//this changes the noise pattern every frame, which with Temporal Anti-Aliasing (or DLSS or anything related) you want to do
//that way samples change every frame and results get blended together over time for a better final appearance (recommend leaving this on)
//OFF: the noise stands still, and stays visible
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Game Skybox and Fog
#define RANDOM_ANIMATE_NOISE

//pure random noise pattern (looks the noisiest)
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Game Skybox and Fog
// #define RANDOM_WHITE_NOISE

//random noise pattern that has better distribution than white noise, so it looks finer and smoother
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Game Skybox and Fog
#define RANDOM_BLUE_NOISE

//more deterministic (less random) noise pattern, works really well with TAA but you can sometimes see the pattern
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Game Skybox and Fog
// #define RANDOM_INTERLEAVED_GRADIENT_NOISE

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedBilinearWrappedSampler : register(s0);
SamplerState View_SharedBilinearClampedSampler : register(s1);

Texture3D<float4> View_SpatiotemporalBlueNoiseVolumeTexture : register(t0, space0);
Texture3D<float4> FogStruct_IntegratedScatteringVolumeATexture : register(t3);
Texture3D<float4> FogStruct_IntegratedScatteringVolumeBTexture : register(t4);

Texture2D<float4> SceneTexturesStruct_SceneDepthTexture : register(t1);
Texture2D<float4> FogStruct_FarIntegratedScatteringTexture : register(t2);
Texture2D<float4> FogContextEnvironmentTextureArray[] : register(t0, space1);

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

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

struct PixelShaderInput
{
    float2 UV       : TEXCOORD0;
    float3 ViewRay  : TEXCOORD1;
    float4 SVPosition : SV_Position;
};

struct PixelShaderOutput
{
    float4 FogColor       : SV_Target0;
    float4 Transmittance  : SV_Target1;
};

struct FogColor
{
    float3 Scattering;
    float3 Transmittance;
};

//||||||||||||||||||||||||||||||| FUNCTIONS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FUNCTIONS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FUNCTIONS |||||||||||||||||||||||||||||||

FogColor GetFogColor()
{
    FogColor fogColor;
    fogColor.Scattering = float3(0, 0, 0);
    fogColor.Transmittance = float3(1, 1, 1);
    return fogColor;
}

float SignedEqualAreaDecode(float encoded)
{
    float x = encoded * 2.0 - 1.0;
    float signX = (float)((int)(x > 0.0) - (int)(x < 0.0));
    return signX * (1.0 - sqrt(1.0 - abs(x)));
}

//||||||||||||||||||||||||||||||| SKYBOX |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SKYBOX |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SKYBOX |||||||||||||||||||||||||||||||

float LimitSkyDistance(int context, float viewDirectionZ, float defaultDistance)
{
    if (context == -1)
        return defaultDistance;

    float2 distanceContext = FogStruct_DistanceTextureContext[context].zw;

    if (viewDirectionZ < -1.0e-7)
        return min(distanceContext.y / viewDirectionZ, distanceContext.x);

    return distanceContext.x;
}

float3 SampleSkyEnvironment(int context, float3 viewDirection)
{
    if (context == -1)
        return 0.0;

    float4 textureContext = FogStruct_EnvironmentTextureContext[context];

    if (textureContext.x == 0.0)
        return 0.0;

    float2 uv = DirectionToEquirectangularUV(viewDirection);
    return textureContext.y * FogContextEnvironmentTextureArray[NonUniformResourceIndex(context)].SampleLevel(View_SharedBilinearWrappedSampler, uv, 0.0).rgb;
}

//the sky in a direction, blurred over roughly 10 degrees with the mip chain of the skybox. below the horizon it repeats the sky right above it.
float3 SampleSkyEnvironmentBlurred(int context, float3 viewDirection)
{
    uint width, height, mipCount;
    FogContextEnvironmentTextureArray[NonUniformResourceIndex(context)].GetDimensions(0, width, height, mipCount);

    //the mip that is 64 texels wide (5.6 degrees each).
    float mip = clamp(round(log2(width / 64.0)), 0.0, mipCount - 1.0);
    float2 mipSize = max(floor(float2(width, height) * exp2(-mip)), 1.0);

    //cubic b-spline with 4 bilinear samples, plain bilinear shows the big texels.
    float2 position = DirectionToEquirectangularUV(viewDirection) * mipSize - 0.5;
    float2 f = frac(position);
    float2 texel = position - f;
    float2 f2 = f * f;
    float2 f3 = f2 * f;
    float2 weight0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0;
    float2 weight1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
    float2 weight3 = f3 / 6.0;
    float2 lowWeight = weight0 + weight1;
    float2 highWeight = 1.0 - lowWeight;
    float2 lowUV = (texel - 0.5 + weight1 / lowWeight) / mipSize;
    float2 highUV = (texel + 1.5 + weight3 / highWeight) / mipSize;

    //skyboxes are often filled with a flat color below the horizon, so stop at the center of the last row above it.
    float lastRowV = max(floor(mipSize.y * 0.5) - 0.5, 0.5) / mipSize.y;
    lowUV.y = min(lowUV.y, lastRowV);
    highUV.y = min(highUV.y, lastRowV);

    float3 low = lowWeight.x * FogContextEnvironmentTextureArray[NonUniformResourceIndex(context)].SampleLevel(View_SharedBilinearWrappedSampler, float2(lowUV.x, lowUV.y), mip).rgb;
    low += highWeight.x * FogContextEnvironmentTextureArray[NonUniformResourceIndex(context)].SampleLevel(View_SharedBilinearWrappedSampler, float2(highUV.x, lowUV.y), mip).rgb;
    float3 high = lowWeight.x * FogContextEnvironmentTextureArray[NonUniformResourceIndex(context)].SampleLevel(View_SharedBilinearWrappedSampler, float2(lowUV.x, highUV.y), mip).rgb;
    high += highWeight.x * FogContextEnvironmentTextureArray[NonUniformResourceIndex(context)].SampleLevel(View_SharedBilinearWrappedSampler, float2(highUV.x, highUV.y), mip).rgb;

    return FogStruct_EnvironmentTextureContext[context].y * (lowWeight.y * low + highWeight.y * high);
}

//1 when this fog context has a skybox to show, 0 when it has none (SampleSkyEnvironment returns black for those).
float GetSkyEnvironmentCoverage(int context)
{
    if (context == -1)
        return 0.0;

    return FogStruct_EnvironmentTextureContext[context].x != 0.0 ? 1.0 : 0.0;
}

//Shared camera-position weights for smooth sky and far-fog context blending.
//The original selector only admits spheres containing the camera. Its ray-distance
//weight is approximated here without a view direction so the entire sky shares one mix.
float4 GetFogContextWeights()
{
    if (View_NumberOfFogContext <= 0)
        return 0.0;

    //This matches SelectPostProcessFogContext: a single context is always context 0.
    if (View_NumberOfFogContext == 1)
        return float4(1.0, 0.0, 0.0, 0.0);

    float4 weights = 0.0;
    float weightSum = 0.0;
    float blendSoftness = max(BLENDING_SOFTNESS, 0.0);
    float blendScale = 1.0 + blendSoftness;

    [unroll]
    for (int context = 0; context < 4; ++context)
    {
        if (context < View_NumberOfFogContext)
        {
            float4 sphere = View_FogContextRegionContext[context];
            float3 cameraToCenter = sphere.xyz - View_WorldCameraOrigin;
            float radiusSquared = sphere.w * sphere.w;
            float cameraDistanceSquared = dot(cameraToCenter, cameraToCenter);

            //The strict comparison matches the original cameraInside < 0 test.
            if (cameraDistanceSquared < radiusSquared && radiusSquared > 0.0)
            {
                //This is a smooth, direction-independent approximation of the
                //selector's distance-to-sphere-boundary weight. Multiplying by
                //the radius preserves the original world-space size weighting.
                float normalizedInterior = saturate(1.0 - cameraDistanceSquared / radiusSquared);
                float softenedInterior = normalizedInterior * blendScale / (1.0 + blendSoftness * normalizedInterior);
                weights[context] = sphere.w * softenedInterior;
                weightSum += weights[context];
            }
        }
    }

    //A zero sum matches the original -1 fallback when no sphere contains the camera.
    return weightSum > 0.0 ? weights / weightSum : 0.0;
}

//||||||||||||||||||||||||||||||| VOLUMETRIC FOG |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| VOLUMETRIC FOG |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| VOLUMETRIC FOG |||||||||||||||||||||||||||||||

float3 ComputeVolumeCoordinate(float3 translatedWorldPosition, float3 jitter)
{
    float clipX = dot(float4(translatedWorldPosition, 1.0), float4(View_WorldToClip[0].x, View_WorldToClip[1].x, View_WorldToClip[2].x, View_WorldToClip[3].x));
    float clipY = dot(float4(translatedWorldPosition, 1.0), float4(View_WorldToClip[0].y, View_WorldToClip[1].y, View_WorldToClip[2].y, View_WorldToClip[3].y));
    float clipW = dot(float4(translatedWorldPosition, 1.0), float4(View_WorldToClip[0].w, View_WorldToClip[1].w, View_WorldToClip[2].w, View_WorldToClip[3].w));

    float2 uv = float2(clipX / clipW * 0.5 + 0.5, 0.5 - clipY / clipW * 0.5);
    float gridZ = log2(View_VolumetricFogGridZParameter.x * clipW + View_VolumetricFogGridZParameter.y) * View_VolumetricFogGridZParameter.z;
    gridZ = max(0.0, min(gridZ, View_VolumetricFogGridSize.z - 1.0) + 0.5);

    return float3(uv + jitter.xy * View_VolumetricFogGridSizeReciprocal.xy, (gridZ + jitter.z) * View_VolumetricFogGridSizeReciprocal.z);
}

float2 ClampFarFogUV(float2 volumeUV)
{
    float2 uv = View_VolumetricFogGridCoordinateSolver.xy * volumeUV;

    return min(max(uv, View_VolumetricFogGridCoordinateMinimum.xy), View_VolumetricFogGridCoordinateMaximum.xy);
}

float3 ClampIntegratedFogUVW(float3 volumeUVW)
{
    float3 uvw = View_VolumetricFogGridCoordinateSolver * volumeUVW;
    return min(max(uvw, View_VolumetricFogGridCoordinateMinimum), View_VolumetricFogGridCoordinateMaximum);
}

//light reaching the game's far fog in this context, before the fog's own albedo.
float3 GetFarFogIncidentLight(int context, float3 rayDirection, float3 volumeCoordinate)
{
    float lightIntensity = View_FogContextLightContext[context].x;

    float3 incidentLight = 0.0;

    if (FogStruct_FarIntegratedScatteringTextureContext.x > 0.0)
    {
        float2 farUV = ClampFarFogUV(volumeCoordinate.xy);
        incidentLight = View_OneOverPreExposure * FogStruct_FarIntegratedScatteringTexture.SampleLevel(View_SharedBilinearClampedSampler, farUV, 0.0).rgb;
    }

    float phaseCosine = dot(-View_FogContextDirectionalLightDirection.xyz, -rayDirection);
    float phase = (phaseCosine * phaseCosine + 1.0) * 0.0397887 * exp2(-1.5 * log2(max(0.0, phaseCosine + 1.25)));
    incidentLight += View_FogContextDirectionalLightColor.rgb * lightIntensity * phase;

    return incidentLight;
}

FogColor EvaluateFarFog(int context, float3 rayVector, float3 rayDirection, float rayLength, float farFogStartDistance, float3 volumeCoordinate)
{
    FogColor result = GetFogColor();

    if (context == -1)
        return result;

    float4 heightAlbedo = View_FogContextHeightBasedContextAlbedo[context];
    heightAlbedo.a = min(heightAlbedo.a, 0.99);

    float4 heightDensity = View_FogContextHeightBasedContextDensity[context];
    float3 transmitAlbedo = View_FogContextTransmitContextAlbedo[context].rgb;
    float transmitDensity = View_FogContextTransmitContextDensity[context].x;
    float3 incidentLight = GetFarFogIncidentLight(context, rayDirection, volumeCoordinate);

    float nearFraction = farFogStartDistance / rayLength;
    float nearEndZ = nearFraction * rayVector.z;
    float farSegmentZ = (1.0 - nearFraction) * rayVector.z;
    float farSegmentLength = rayLength - farFogStartDistance;

    float heightIntegral = 0.0;

    if (heightDensity.x != 0.0)
    {
        float startExponent = (nearEndZ - heightDensity.z + View_WorldCameraOrigin.z) * heightDensity.y;
        float segmentExponent = farSegmentZ * heightDensity.y;
        float startDensity = exp2(-startExponent);

        if (abs(segmentExponent) > 0.01)
            heightIntegral = heightDensity.x * (startDensity - exp2(-segmentExponent - startExponent)) / segmentExponent;
        else
            heightIntegral = heightDensity.x * 0.693147 * startDensity;
    }

    float heightExtinction = heightIntegral * (1.0 - heightAlbedo.a);
    heightExtinction *= FOG_DENSITY_FAR_FIELD_MULTIPLIER;

    float3 transmitExtinction = (1.0 - transmitAlbedo) * transmitDensity;
    result.Transmittance = saturate(exp2(-farSegmentLength * (heightExtinction + transmitExtinction)));

    float3 transmitOnly = saturate(exp2(-farSegmentLength * transmitExtinction));
    float heightOnly = saturate(exp2(-farSegmentLength * heightExtinction));
    result.Scattering = heightAlbedo.a * heightAlbedo.rgb * incidentLight * transmitOnly * (1.0 - heightOnly);

    return result;
}

//||||||||||||||||||||||||||||||| HORIZON FOG |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| HORIZON FOG |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| HORIZON FOG |||||||||||||||||||||||||||||||

#if defined(ENABLE_HORIZON_FOG)

//e^(-falloff * x) integrated from 0 to distance.
float IntegrateExponentialFalloff(float falloff, float distance)
{
    float exponent = falloff * distance;

    //the exact form loses its precision close to a falloff of 0 (rays along the horizon).
    if (exponent < 1.0e-3)
        return distance * (1.0 - 0.5 * exponent);

    return (1.0 - exp(-exponent)) / falloff;
}

//how much of what is behind it the horizon fog hides along a ray.
//the density builds up with distance past the start, 1 - e^(-buildUp * x), and thins out with height above the camera.
//below the camera it stays at full density. the product of both has an exact integral, so there is no banding or noise.
float GetHorizonFogOpacity(float rayDirectionZ, float rayLengthKm)
{
    float startKm = max(HORIZON_FOG_START_KM, 0.0);
    float distanceKm = rayLengthKm - startKm;

    if (distanceKm <= 0.0)
        return 0.0;

    float heightFalloff = max(rayDirectionZ, 0.0) / max(HORIZON_FOG_HEIGHT_KM, 1.0e-3);
    float buildUp = 3.0 / max(HORIZON_FOG_FADE_KM, 1.0e-3); //95% of the full density at the end of the fade
    float densityIntegral = IntegrateExponentialFalloff(heightFalloff, distanceKm) - IntegrateExponentialFalloff(heightFalloff + buildUp, distanceKm);
    float opticalDepth = max(HORIZON_FOG_DENSITY_PER_KM, 0.0) * exp(-heightFalloff * startKm) * max(densityIntegral, 0.0);

    return saturate(HORIZON_FOG_MAX_OPACITY) * (1.0 - exp(-opticalDepth));
}

//the sky behind the horizon fog: the blurred skybox seen through the game's far fog, like the skybox pixels are.
//geometry gets the color of the sky right behind it, so both end up the same.
float3 GetHorizonFogSkyColor(int context, float3 viewRay, float farFogStartDistance, float3 volumeCoordinate)
{
    float3 skyRay = float3(viewRay.xy, max(viewRay.z, 0.0));
    float3 skyDirection = SafeNormalize(skyRay);
    float3 skyColor = SampleSkyEnvironmentBlurred(context, skyDirection);

    #if !defined(DISABLE_FAR_FOG) && !defined(DISABLE_SKYBOX_FOG)
        skyRay *= LimitSkyDistance(context, skyDirection.z, 0.0);
        float skyRayLength = length(skyRay);

        if (skyRayLength > farFogStartDistance)
        {
            FogColor skyFog = EvaluateFarFog(context, skyRay, skyDirection, skyRayLength, farFogStartDistance, volumeCoordinate);
            skyColor = skyFog.Scattering + skyFog.Transmittance * skyColor;
        }
    #endif

    return skyColor;
}

//the color the game's far fog reaches at full density, for fog contexts without a skybox.
//its absorption stops at the start distance, the same for every pixel, otherwise distant geometry would keep its outline.
float3 GetHorizonFogFarFogColor(int context, float3 rayDirection, float farFogStartDistance, float3 volumeCoordinate)
{
    float4 heightAlbedo = View_FogContextHeightBasedContextAlbedo[context];
    float3 transmitExtinction = (1.0 - View_FogContextTransmitContextAlbedo[context].rgb) * View_FogContextTransmitContextDensity[context].x;
    float absorptionDistance = max(HORIZON_FOG_START_KM * 1.0e5 - farFogStartDistance, 0.0);
    float3 transmitOnly = saturate(exp2(-absorptionDistance * transmitExtinction));

    return min(heightAlbedo.a, 0.99) * heightAlbedo.rgb * GetFarFogIncidentLight(context, rayDirection, volumeCoordinate) * transmitOnly;
}

FogColor EvaluateHorizonFog(int context, float3 viewRay, float3 viewDirection, float farFogStartDistance, float3 volumeCoordinate, float opacity)
{
    FogColor result = GetFogColor();

    if (context == -1)
        return result;

    bool hasSky = GetSkyEnvironmentCoverage(context) > 0.0;

    //no skybox and no height fog, so there is no color to use.
    if (!hasSky && View_FogContextHeightBasedContextDensity[context].x == 0.0)
        return result;

    //only outdoors, interiors get no sunlight.
    opacity *= GetSkyExposureFromContextIntensity(View_FogContextLightContext[context].x);

    if (opacity <= 0.0)
        return result;

    if (hasSky)
        result.Scattering = GetHorizonFogSkyColor(context, viewRay, farFogStartDistance, volumeCoordinate) * opacity;
    else
        result.Scattering = GetHorizonFogFarFogColor(context, viewDirection, farFogStartDistance, volumeCoordinate) * opacity;

    result.Transmittance = 1.0 - opacity;

    return result;
}

#endif

//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

PixelShaderOutput main(PixelShaderInput input)
{
    PixelShaderOutput output;

    float2 vector_uvNormalized = input.UV;
	int2 vector_uvInt = GetScreenUVInt(vector_uvNormalized, View_BufferSizeAndInvSize);

	//|||||||||||||||||||||||||||||||||| RANDOM ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| RANDOM ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| RANDOM ||||||||||||||||||||||||||||||||||

	#if defined(RANDOM_WHITE_NOISE)
		#if defined(RANDOM_ANIMATE_NOISE)
			float3 random = float3(
				GenerateHashedRandomFloat(int4(vector_uvInt, View_StateFrameIndex, 214135)), 
				GenerateHashedRandomFloat(int4(vector_uvInt, View_StateFrameIndex, 127331)),
				GenerateHashedRandomFloat(int4(vector_uvInt, View_StateFrameIndex, 426113)));
		#else
			float3 random = float3(
				GenerateHashedRandomFloat(int3(vector_uvInt, 214135)), 
				GenerateHashedRandomFloat(int3(vector_uvInt, 127331)),
				GenerateHashedRandomFloat(int3(vector_uvInt, 426113)));
		#endif
	#elif defined(RANDOM_BLUE_NOISE)
		#if defined(RANDOM_ANIMATE_NOISE)
			float3 random = SpatiotemporalBlueNoise(View_SpatiotemporalBlueNoiseVolumeTexture, vector_uvInt, View_StateFrameIndex).rgb;
		#else
			float3 random = SpatiotemporalBlueNoise(View_SpatiotemporalBlueNoiseVolumeTexture, vector_uvInt).rgb;
		#endif
	#elif defined(RANDOM_INTERLEAVED_GRADIENT_NOISE)
		#if defined(RANDOM_ANIMATE_NOISE)
			float3 random = float3(
				InterleavedGradientNoise(vector_uvInt, View_StateFrameIndex),
				InterleavedGradientNoise(vector_uvInt, View_StateFrameIndex + 1),
				InterleavedGradientNoise(vector_uvInt, View_StateFrameIndex + 2));
		#else
			float3 random = float3(
				InterleavedGradientNoise(vector_uvInt, 0),
				InterleavedGradientNoise(vector_uvInt, 1),
				InterleavedGradientNoise(vector_uvInt, 2));
		#endif
	#else
		float3 random = float3(1.0f, 1.0f, 1.0f);
	#endif

	//|||||||||||||||||||||||||||||||||| SHARED VECTORS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SHARED VECTORS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SHARED VECTORS ||||||||||||||||||||||||||||||||||

    float sceneBufferDeviceDepth = SceneTexturesStruct_SceneDepthTexture.SampleLevel(View_SharedBilinearClampedSampler, vector_uvNormalized, 0.0f).r;
    float sceneDistance = DeviceDepthToWorldDepth(sceneBufferDeviceDepth, View_InvDeviceZToWorldZTransform);
    float3 viewDirection = SafeNormalize(input.ViewRay);

	//|||||||||||||||||||||||||||||||||| SKYBOX ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SKYBOX ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SKYBOX ||||||||||||||||||||||||||||||||||

    float3 skyEnvironment = 0.0;
    float skyCoverage = 0.0; //how much of this pixel is skybox, stays 0 on geometry

    if (sceneBufferDeviceDepth == 0.0)
    {
        #if defined(SKYBOX_BLEND_HDRI_CONTEXTS)
            float4 skyWeights = GetFogContextWeights();
            float blendedSkyDistance = 0.0;

            [unroll]
            for (int context = 0; context < 4; ++context)
            {
                if (skyWeights[context] > 0.0)
                {
                    skyEnvironment += skyWeights[context] * SampleSkyEnvironment(context, viewDirection);

                    #if defined(DISABLE_SKYBOX_FOG)
                        skyCoverage += skyWeights[context] * GetSkyEnvironmentCoverage(context);
                    #endif

                    blendedSkyDistance += skyWeights[context] * LimitSkyDistance(context, viewDirection.z, sceneDistance);
                }
            }

            if (dot(skyWeights, float4(1.0, 1.0, 1.0, 1.0)) > 0.0)
                sceneDistance = blendedSkyDistance;
        #else
            int skyContext = SelectPostProcessFogContext(View_WorldCameraOrigin, View_NumberOfFogContext, View_FogContextRegionContext, viewDirection, random.x);
            sceneDistance = LimitSkyDistance(skyContext, viewDirection.z, sceneDistance);
            skyEnvironment = SampleSkyEnvironment(skyContext, viewDirection);

            #if defined(DISABLE_SKYBOX_FOG)
                skyCoverage = GetSkyEnvironmentCoverage(skyContext);
            #endif
        #endif
    }

    sceneDistance = max(1.0e-4, sceneDistance);
    float3 rayVector = sceneDistance * input.ViewRay;
    float3 translatedWorldPosition = rayVector - View_PreViewTranslation;
    float3 volumeJitter = float3(SignedEqualAreaDecode(random.x), SignedEqualAreaDecode(random.y), SignedEqualAreaDecode(random.z));
    float3 volumeCoordinate = ComputeVolumeCoordinate(translatedWorldPosition, volumeJitter);
    float rayLength = length(rayVector);
    float projectedLength = max(1.0e-4, dot(rayVector, View_ViewForward));

	//|||||||||||||||||||||||||||||||||| FAR FOG ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| FAR FOG ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| FAR FOG ||||||||||||||||||||||||||||||||||

    FogColor farFog = GetFogColor();
    float farFogStartDistance = max(0.0, (rayLength / projectedLength) * View_VolumetricFogMaxDistance);

    #if !defined(DISABLE_FAR_FOG)
        if (rayLength >= farFogStartDistance)
        {
            float3 rayDirection = SafeNormalize(rayVector);

            #if defined(FAR_FOG_BLEND_CONTEXTS)
                float4 farFogWeights = GetFogContextWeights();
                float farFogWeightSum = dot(farFogWeights, float4(1.0, 1.0, 1.0, 1.0));

                if (farFogWeightSum > 0.0)
                {
                    farFog.Scattering = 0.0;
                    farFog.Transmittance = 0.0;

                    [unroll]
                    for (int context = 0; context < 4; ++context)
                    {
                        if (farFogWeights[context] > 0.0)
                        {
                            FogColor contextFog = EvaluateFarFog(context, rayVector, rayDirection, rayLength, farFogStartDistance, volumeCoordinate);
                            farFog.Scattering += farFogWeights[context] * contextFog.Scattering;
                            farFog.Transmittance += farFogWeights[context] * contextFog.Transmittance;
                        }
                    }
                }
            #else
                int farContext = SelectPostProcessFogContext(View_WorldCameraOrigin, View_NumberOfFogContext, View_FogContextRegionContext, rayDirection, random.x);
                farFog = EvaluateFarFog(farContext, rayVector, rayDirection, rayLength, farFogStartDistance, volumeCoordinate);
            #endif
        }
    #endif

	//|||||||||||||||||||||||||||||||||| HORIZON FOG ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| HORIZON FOG ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| HORIZON FOG ||||||||||||||||||||||||||||||||||

    #if defined(ENABLE_HORIZON_FOG)
        FogColor horizonFog = GetFogColor();

        //the sky counts as endlessly far away (1000 km), not the distance the game gives it, so it is always behind the fog.
        float horizonFogRayLengthKm = sceneBufferDeviceDepth == 0.0 ? 1000.0 : rayLength * 1.0e-5;
        float horizonFogOpacity = GetHorizonFogOpacity(viewDirection.z, horizonFogRayLengthKm);

        if (horizonFogOpacity > 0.0)
        {
            #if defined(FAR_FOG_BLEND_CONTEXTS)
                float4 horizonFogWeights = GetFogContextWeights();

                if (dot(horizonFogWeights, float4(1.0, 1.0, 1.0, 1.0)) > 0.0)
                {
                    horizonFog.Scattering = 0.0;
                    horizonFog.Transmittance = 0.0;

                    [unroll]
                    for (int context = 0; context < 4; ++context)
                    {
                        if (horizonFogWeights[context] > 0.0)
                        {
                            FogColor contextFog = EvaluateHorizonFog(context, input.ViewRay, viewDirection, farFogStartDistance, volumeCoordinate, horizonFogOpacity);
                            horizonFog.Scattering += horizonFogWeights[context] * contextFog.Scattering;
                            horizonFog.Transmittance += horizonFogWeights[context] * contextFog.Transmittance;
                        }
                    }
                }
            #else
                int horizonFogContext = SelectPostProcessFogContext(View_WorldCameraOrigin, View_NumberOfFogContext, View_FogContextRegionContext, viewDirection, random.x);
                horizonFog = EvaluateHorizonFog(horizonFogContext, input.ViewRay, viewDirection, farFogStartDistance, volumeCoordinate, horizonFogOpacity);
            #endif
        }
    #endif

	//|||||||||||||||||||||||||||||||||| NEAR FOG ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| NEAR FOG ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| NEAR FOG ||||||||||||||||||||||||||||||||||

    FogColor nearFog = GetFogColor();

    #if !defined(DISABLE_NEAR_FOG)
        if (FogStruct_IntegratedScatteringVolumeTextureContext.x > 0.0)
        {
            float3 uvw = ClampIntegratedFogUVW(volumeCoordinate);
            nearFog.Scattering = View_OneOverPreExposure * FogStruct_IntegratedScatteringVolumeATexture.SampleLevel(View_SharedBilinearClampedSampler, uvw, 0.0).rgb * FOG_DENSITY_NEAR_FIELD_MULTIPLIER;
            nearFog.Transmittance = FogStruct_IntegratedScatteringVolumeBTexture.SampleLevel(View_SharedBilinearClampedSampler, uvw, 0.0).rgb; //NOTE TO SELF: with increased fog density, this needs to also scale accordingly
        }
    #endif

	//|||||||||||||||||||||||||||||||||| COMBINE ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| COMBINE ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| COMBINE ||||||||||||||||||||||||||||||||||

    float3 combinedScattering = nearFog.Transmittance * farFog.Scattering + nearFog.Scattering;
    float3 combinedTransmittance = nearFog.Transmittance * farFog.Transmittance;

    #if defined(DISABLE_SKYBOX_FOG)
        combinedScattering *= 1.0 - skyCoverage;
        combinedTransmittance = lerp(combinedTransmittance, 1.0, skyCoverage);
    #endif

    #if defined(ENABLE_HORIZON_FOG)
        //goes behind the near fog (keeps its light shafts) and in front of the far fog and the sky.
        //DISABLE_SKYBOX_FOG does not remove it, otherwise the ground would fade out in front of a clear sky.
        //the near fog then fades with it on geometry too, so that ends up like the clear sky next to it.
        float frontCoverage = skyCoverage;

        #if defined(DISABLE_SKYBOX_FOG)
            frontCoverage = max(skyCoverage, 1.0 - horizonFog.Transmittance.x);
        #endif

        float3 frontScattering = nearFog.Scattering * (1.0 - frontCoverage);
        float3 frontTransmittance = lerp(nearFog.Transmittance, 1.0, frontCoverage);
        combinedScattering = frontScattering + frontTransmittance * horizonFog.Scattering + horizonFog.Transmittance * (combinedScattering - frontScattering);
        combinedTransmittance *= horizonFog.Transmittance;
    #endif

    float3 fogAndSky = combinedScattering + combinedTransmittance * skyEnvironment;

    output.FogColor = float4(View_PreExposure * fogAndSky, 0.0);
    output.Transmittance = float4(combinedTransmittance, 1.0);

    return output;
}
