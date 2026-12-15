//ComputeShaderPass_ReflectionEnvironment.hlsl

//|||||||||||||||||||||||||||||||||| CONFIGURATION - PROBE LEAK REDUCTION ||||||||||||||||||||||||||||||||||
//these two must stay ABOVE the ShaderIncludes.hlsl include: the probe library is compiled there.
//baked specular probe sampling weights each of the 8 surrounding baked probes by visibility to reduce light leaking through walls.
//disabling a test saves its per-probe cost but lets baked lighting leak more where probes sit behind geometry.

//skips the distance cubemap (Chebyshev) visibility test of every probe
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
// #define PROBE_LEAK_REDUCTION_DISABLE_DISTANCE_CUBEMAPS

//skips the occluder triangle ray test of every probe
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
// #define PROBE_LEAK_REDUCTION_DISABLE_OCCLUDER_TRIANGLES

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//NOTE TO SELF: this is for the SSGI render pass variant
// [NO CONFIG]
//#define RENDER_PASS_VARIANT_REFLECTION_ENVIRONMENT_SSGI

//||||||||||||||||||||||||||||||| CONFIGURATION - CAMERA LIGHT |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - CAMERA LIGHT |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - CAMERA LIGHT |||||||||||||||||||||||||||||||

//this is the default diffuse/irradiance global illumination the game does.
//they sample the regular baked GI irradiance volumes, and then also try to use the "cubemap reflections" resampling them for "irradiance" and combine the two together
//cool idea in theory... but doesn't really work that well in practice mostly because the cubemap reflection volumes they have scattered throughout the game world are really sparse
//not to mention in many areas this combination of the irradiance volume and the reflection probes leads to a loss of color and some accuracy, contrast is better though but ehh I think it's better to just sample the irradiance volume directly
//NOTE TO SELF: to improve on their original idea I think we should calculate an "influence distance" since technically the closer we get to a reflection probe the more accurate the irradiance is at that point (more so than the irradiance volume)
// #define ORIGINAL_BAKED_GI_AND_REFLECTION_SAMPLING`

//calculates a fresh direct lighting term for a "light source" that is placed right where the camera is (capcom style)
//this lighs up the diffuse/specular terms in ambient areas
// [CONFIG CATEGORY]: Lighting | Camera Ambient Light
#define CAMERA_AMBIENT_LIGHT

//how far out the camera light reaches (in (cm) units)
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 250000.0
// [CONFIG CATEGORY]: Lighting | Camera Ambient Light
#define CAMERA_AMBIENT_LIGHT_RANGE 250000.0

//how bright the camera light is (affects diffuse and specular)
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting | Camera Ambient Light
#define CAMERA_AMBIENT_LIGHT_BRIGHTNESS 1.0

//how bright the camera light specular contribution is (affects specular only)
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG CATEGORY]: Lighting | Camera Ambient Light
#define CAMERA_AMBIENT_LIGHT_SPECULAR_BOOST 0.75

//makes sure that ambient/specular occlusion is applied to the camera ambient lighting to retain shadowing details
// [CONFIG CATEGORY]: Lighting | Camera Ambient Light
#define CAMERA_AMBIENT_LIGHT_APPLY_AO

//||||||||||||||||||||||||||||||| CONFIGURATION - STORM AMBIENT DARKENING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - STORM AMBIENT DARKENING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - STORM AMBIENT DARKENING |||||||||||||||||||||||||||||||

//Storm clouds passing overhead block the baked ambient light (irradiance and cubemap/volume reflections) of the
//ground below them. SSR, screen-space GI, local lights and the camera ambient light are not affected.
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define ENABLE_STORM_AMBIENT_DARKENING

//How much ambient light a storm overhead blocks. 1 = fully blocked (everything under the storm sits in shadow apart
//from SSR and direct lights), 0.5 = half as bright, 0 = no change. Fades in and out with the storm's edges.
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.75
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define STORM_AMBIENT_DARKENING 0.75

//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (DIFFUSE / IRRADIANCE) |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (DIFFUSE / IRRADIANCE) |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (DIFFUSE / IRRADIANCE) |||||||||||||||||||||||||||||||

//(DEBUG) disables the final global illumination irradiance/diffuse shading term
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
// #define DISABLE_IRRADIANCE

//controls how strong the AO term is in ambient light (use in tandem with SSAO_BRIGHTNESS)
//NOTE: original game SSAO is much weaker than the SSGI AO, if your flipping back and fourth you'll need to readjust the values
//Higher Values: more contrast
//Lower Values: less contrast
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define SSAO_POWER 1.0

//controls how bright the AO term is in ambient light (use in tandem with SSAO_POWER)
//NOTE: original game SSAO is much weaker than the SSGI AO, if your flipping back and fourth you'll need to readjust the values
//Higher Values: brighter
//Lower Values: darker
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define SSAO_BRIGHTNESS 1.0

//control over how strong AO is for hair materials for SSAO
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define SSAO_HAIR_INTENSITY 0.5

//control over how strong AO is for cloth materials for SSAO
//NOTE: cait sith and moogle seemed to be made-up of cloth/default lit so this helps reduce the darkening effect of SSAO
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define SSAO_CLOTH_INTENSITY 0.5

//control over how strong AO is for eye materials for SSAO
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define SSAO_EYE_INTENSITY 1.0

//controls for a new SSGI solution, ground-truth visibility bitmask ambient occlusion
// - intended to replace the games original SSAO
// - also is used to add local bounce light
//this is among the best that exist (or that I can find), and the implementation also factors in bounce/indirect lighting
//NOTE: this can be quite expensive, so in an attempt to keep performance reasonable this is hardcoded to only be 1 sample per pixel
//while theroetically we can calculate multiple samples of the SSGI, it gets VERY expensive very fast
//so to keep costs low it is kept to 1 sample, and the animated noise pattern will blend results over time for better quality for FAR cheaper.
//the only negative, is that you will wind up with more noise in your image especially in low light areas unfortunately
//ideally also in the future this would be relegated to it's own special new render pass, where we can render at a much lower resolution
//and in addition do our own filtering/upsampling passes to not only clean up the noise but also make it MUCH more performant

//controls how strong SSGI is
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 3.0
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_BOOST 5.0

//calculate a fresh specular highlight from the dominant direction of light from the SSGI term.
//this helps with adding back missing specular highlights that are more plausible/accurate to the surrounding environment.
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_SH_DOMINANT_SPECULAR

//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (REFLECTION / RADIANCE) |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (REFLECTION / RADIANCE) |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (REFLECTION / RADIANCE) |||||||||||||||||||||||||||||||

//(DEBUG) disables the final global illumination radiance/reflection shading term
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
// #define DISABLE_RADIANCE

// [CONFIG CATEGORY]: Reflections | Baked Reflection Probes
// #define REFLECTIONS_DISABLE_CUBEMAP

// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
// #define REFLECTIONS_DISABLE_RADIANCE_VOLUME

//maximum amount of cubemap chromaticity allowed to replace the radiance-volume color
//0.0 keeps reflections fully radiance tinted; 1.0 permits the original cubemap chromaticity
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.75
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Reflections | Baked Reflection Probes
#define RADIANCE_CUBEMAP_MAX_SATURATION 0.5

//maximum roughness that still receives RADIANCE_CUBEMAP_MAX_SATURATION
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.1
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Reflections | Baked Reflection Probes
#define RADIANCE_CUBEMAP_MAX_SATURATION_ROUGHNESS 0.15

//minimum roughness at which the cubemap is fully tinted by the radiance-volume color
//roughness values between the two thresholds smoothly reduce cubemap chromaticity
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Reflections | Baked Reflection Probes
#define RADIANCE_CUBEMAP_FULL_RADIANCE_TINT_ROUGHNESS 0.4

//radianceVolume.a contains the SampleGI-derived specular-highlight mask
//highlighted pixels force the reflection chromaticity back to the radiance-volume color
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define RADIANCE_SPECULAR_HIGHLIGHT_FORCE_VOLUME_TINT

//strength of the radianceVolume.a chromaticity override
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define RADIANCE_SPECULAR_HIGHLIGHT_VOLUME_TINT_STRENGTH 1.0

//this is an artistic tweak that darkens only rough cubemap-based reflections (not SSR reflections)
//this is because a significant amount of specular/light leak comes from these imprecise reflection sources
//so to mitigate that we go in and use the direct light buffer (which already has all direct light shading) and effectively derive a "non direct light" mask
//using that mask we darken rough reflections that are not in direct light of anything
// [CONFIG CATEGORY]: Reflections | Baked Reflection Probes
#define SPECULAR_OCCLUSION_DIRECT_LIGHT_SHADOW

//how much do we darken the original cubemap reflections when they are not in direct light
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.99
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Reflections | Baked Reflection Probes
#define SPECULAR_OCCLUSION_DIRECT_LIGHT_SHADOW_FACTOR 0.99

//this is mostly artistic, but this adds an additional highlight for character eyes that comes from the camera to give them an extra specular kick
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define SPECULAR_EYE_HIGHLIGHT

//how intense the specular highlight is for character eyes
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define SPECULAR_EYE_HIGHLIGHT_BOOST 1.0

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointWrappedSampler     : register(s0);
SamplerState View_SharedPointClampedSampler     : register(s1);
SamplerState View_SharedBilinearWrappedSampler  : register(s2);
SamplerState View_SharedBilinearClampedSampler  : register(s3);
SamplerState View_SharedTrilinearClampedSampler : register(s4);

TextureCube<float4> View_EnvironmentLightFallbackTexture : register(t0); //BC6_UFLOAT (has mips) 256x256

Texture2D<float4> View_PreIntegratedGF          : register(t1);  //R16G16_UNORM (no mips)
Texture2D<float4> View_ThinFilmTableTexture     : register(t2);  //B8G8R8A8_TYPELESS (has mips) 32x32
Texture2D<float4> GBufferATexture               : register(t3);  //R10G10B10A2_UNORM (no mips)
Texture2D<float4> GBufferBTexture               : register(t4);  //B8G8R8A8_TYPELESS (no mips)
Texture2D<float4> GBufferCTexture               : register(t5);  //B8G8R8A8_TYPELESS (no mips)
Texture2D<float4> GBufferDTexture               : register(t6);  //B8G8R8A8_TYPELESS (no mips)
Texture2D<float4> GBufferETexture               : register(t7);  //B8G8R8A8_TYPELESS (no mips)
Texture2D<float4> SceneDepthTexture             : register(t8);  //D32S8_TYPELESS (no mips)
Texture2D<float4> ScreenSpaceReflectionsTexture : register(t9);  //R16G16B16A16_FLOAT (no mips)
Texture2D<float4> AmbientOcclusionTexture       : register(t10); //R8_UNORM (no mips)
Texture2D<float4> AmbiguousLightATexture        : register(t11); //B8G8R8A8_TYPELESS (no mips)
Texture2D<float4> AmbiguousLightBTexture        : register(t12); //B8G8R8A8_TYPELESS (no mips)
Texture2D<float4> EnvironmentIrradianceATexture : register(t13); //R16G16B16A16_FLOAT (no mips)
Texture2D<float4> EnvironmentIrradianceBTexture : register(t14); //R16G16B16A16_FLOAT (no mips)

RWTexture2D<float4> OutTextureColor : register(u0); //R16G16B16A16_FLOAT (no mips)

StructuredBuffer<FPrecomputedLightEnvironmentProbeBoundsInfo> PrecomputedLightProbeBoundsInfoSRVs[]    : register(t0, space20);
StructuredBuffer<FPrecomputedLightEnvironmentProbe>           PrecomputedLightProbeSRVs[]              : register(t0, space5);
StructuredBuffer<FPrecomputedLightEnvironmentProbeBound>      PrecomputedLightProbeBoundsSRVs[]        : register(t0, space7);
StructuredBuffer<int>                                         PrecomputedLightProbeBoundsIndicesSRVs[] : register(t0, space8);
TextureCubeArray<float4>                                      DistanceCubeArray[]                      : register(t0, space10);
Buffer<float>                                                 OccluderTrianglesSRVs[]                  : register(t0, space11);
Buffer<uint>                                                  OccluderIndicesSRVs[]                    : register(t0, space12);
TextureCube<float4>                                           ReflectionCubemaps[]                     : register(t0, space1); //BC6_UFLOAT (has mips) 256x256

#if defined(RENDER_PASS_VARIANT_REFLECTION_ENVIRONMENT_SSGI)
    Texture2D<float4> SSGISHColor0 : register(t15, space0);
    Texture2D<float4> SSGISHColor1 : register(t16, space0);
    Texture2D<float4> SSGISHOcclusion : register(t18, space0);
#endif

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//NOTE TO SELF: these global cbuffers are pretty unique for basically all shaders, so these need to remain locally defined
cbuffer _Globals : register(b0) 
{
	float AOObjectMaxDistance : packoffset(c0.x);
	float AOStepScale : packoffset(c0.y);
	float AOStepExponentScale : packoffset(c0.z);
	float AOMaxViewDistance : packoffset(c0.w);
	float DistanceFadeScale : packoffset(c1.x);
	float AOGlobalMaxOcclusionDistance : packoffset(c1.y);
	int2 TileListGroupSize : packoffset(c1.z);
	int CurrentLevelDownsampleFactor : packoffset(c2.x);
	float2 AOBufferSize : packoffset(c2.y);
	int DownsampleFactorToBaseLevel : packoffset(c2.w);
	float2 BaseLevelTexelSize : packoffset(c3.x);
	float BentNormalNormalizeFactor : packoffset(c3.z);
	float2 AOBufferBilinearUVMax : packoffset(c4.x);
	int2 ScreenGridConeVisibilitySize : packoffset(c4.z);
	float2 JitterOffset : packoffset(c5.x);
	int bSceneLightingChannelsValid : packoffset(c5.z);
	int4 StaticShadowDepthTileSize : packoffset(c6.x);
	int4 StaticShadowDepthTileRange : packoffset(c7.x);
	float4 HZBCoordinateContext : packoffset(c8.x);
	float4 DistantViewEnvironmentContext : packoffset(c9.x);
	int NumPrecomputedLightEnvironments : packoffset(c10.x);
	float4 DebugContext : packoffset(c11.x);
};

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_PLE_SCENE_INFO_BINDING b2, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_PLE_SCENE_INFO

//FIX: have to include the cbuffers manually here, can't include it 
#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| SPACE CONVERSIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SPACE CONVERSIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SPACE CONVERSIONS ||||||||||||||||||||||||||||||||||

float3 SampleSceneRadiance(float2 PixelXY, float preExposureInverse)
{
    uint2 BufferPixel = ScreenPixelToBufferPixel(PixelXY, View_ViewRectMin);
    return OutTextureColor[BufferPixel].rgb * preExposureInverse;
}

//||||||||||||||||||||||||||||||| OCCLUSION / SPECULAR OCCLUSION |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| OCCLUSION / SPECULAR OCCLUSION |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| OCCLUSION / SPECULAR OCCLUSION |||||||||||||||||||||||||||||||

float ComputeSpecularOcclusion(float ao, float materialAO, float NoV, float roughness, uint shadingModel)
{
    float adjustedAO = (shadingModel == SHADINGMODELID_EYE) ? ao * ao : materialAO;
    float lo = min(ao, adjustedAO);
    float x = 1.0 - lo + adjustedAO * ao;
    float x5 = x * x * x * x * x;
    float y = 1.0 - x5;
    float bentAO = y * y * y * y * (y * (adjustedAO * ao - lo)) + lo;
    float exponent = exp2(-1.0 - 16.0 * roughness);
    return saturate(exp2(log2(bentAO + max(1.0e-5, abs(NoV))) * exponent) - 1.0 + bentAO);
}

//||||||||||||||||||||||||||||||| MATERIAL SHADING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| MATERIAL SHADING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| MATERIAL SHADING |||||||||||||||||||||||||||||||

float3 BuildEyeNormal(GBufferData m)
{
    if (m.ShadingModelID != SHADINGMODELID_EYE)
        return m.WorldNormal;

    float3 base = SafeNormalize(lerp(m.WorldNormal, m.SecondaryNormalOrTangent, 1.49));
    float3 packedAxis = SafeNormalize(m.CustomData.xyz * 2.0 - 1.0);
    float3 tangent = SafeNormalize(cross(base, packedAxis));
    uint packed = (uint)(m.CustomData.a * 255.0 + 0.5);
    float2 oct = (float2(max(1u, packed & 15u), max(1u, (packed >> 4u) & 15u)) - 8.0) / 7.0;
    float3 local = SafeNormalize(float3(oct, sqrt(max(0.0, 1.0 - dot(oct, oct)))));
    float3 decoded = local.x * packedAxis + local.y * tangent + local.z * base;
    return SafeNormalize(lerp(decoded, m.WorldNormal, m.EyeMetallic));
}

void ApproximateFresnelEnergy(float roughness, float NoV, float3 f0, out float3 specularResponse, out float diffuseResponse)
{
    roughness = saturate(roughness);
    NoV = clamp(NoV, 1.0e-4f, 1.0f);
    f0 = saturate(f0);

    float2 gf = View_PreIntegratedGF.SampleLevel(View_SharedBilinearClampedSampler, float2(NoV, roughness), 0.0f).rg;

    //NEW: retro reflection based on roughness to emulate oren-nayar BRDF
    float diffuseRetroReflection = 0.5f * roughness * (1.0f - NoV);

    diffuseResponse = saturate(rcp(1.0f + 0.5f * roughness) + diffuseRetroReflection);
    specularResponse = saturate(f0 * gf.x + gf.y);
}

void EvaluateMaterialLobes(
    GBufferData m,
	float3 baseWeight, 
	float NoV,
	out float3 specularLobe, 
	out float3 diffuseLobe)
{
    specularLobe = 0.0;
    diffuseLobe = 0.0;
    float medium = saturate(m.WetnessOrIOR * (View_WetnessIntensity > 0.0 ? 1.0 : 0.0) + (View_FogContextMediumIOR > 1.0 ? 1.0 : 0.0));

    if (m.ShadingModelID == SHADINGMODELID_DEFAULT_LIT || m.ShadingModelID == SHADINGMODELID_SUBSURFACE_PROFILE)
    {
        float3 thinFilm = View_ThinFilmTableTexture.SampleLevel(View_SharedBilinearClampedSampler, float2(NoV, m.CustomData.x), 0.0).rgb - 0.5;
        float film = saturate(m.CustomData.x * 128.0) * 2.5 * saturate(m.CustomData.y);
        float3 spec;
        float diffuse;
        ApproximateFresnelEnergy(m.Roughness, NoV, m.F0, spec, diffuse);
        specularLobe = saturate(spec + thinFilm * m.F0 * film);
        diffuseLobe = diffuse * baseWeight;
    }
    else if (m.ShadingModelID == SHADINGMODELID_PREINTEGRATED_SKIN)
    {
        float f0 = 0.0465206 - 0.0401335 * medium;
        float3 spec;
        float diffuse;
        m.Roughness = m.GBufferB.b * 0.93655;
        ApproximateFresnelEnergy(m.Roughness, NoV, f0.xxx, spec, diffuse);
        
        float transmission = 1.0 + NoV * (m.CustomData.x - 1.0);
        specularLobe = spec.x * transmission;
        diffuseLobe = diffuse * baseWeight;
    }
    else if (m.ShadingModelID == SHADINGMODELID_EYE)
    {
        float f0 = 0.0387252 - 0.0348016 * medium;
        float blend = saturate((saturate(1.0 - saturate(m.EyeAO) * 2.0) - 0.65) * 2.85714);
        float x = saturate(1.0 - blend);
        float lo = min(m.EyeRoughness, x);
        float z = 1.0 + x * m.EyeRoughness - lo;
        float z5 = z * z * z * z * z;
        float coatVisibility = lerp((1.0 - z5) * (1.0 - z5) * (1.0 - z5) * (1.0 - z5) * ((1.0 - z5) * (x * m.EyeRoughness - lo)) + lo, 1.0, m.EyeMetallic);
        float3 spec;
        float diffuse;
        ApproximateFresnelEnergy(m.Roughness, NoV, f0.xxx, spec, diffuse);
        specularLobe = spec.x;
        diffuseLobe = diffuse * baseWeight * coatVisibility;
    }
    else if (m.ShadingModelID == SHADINGMODELID_HAIR)
    {
        float f0 = 0.0465206 - 0.0401335 * medium;
        float3 spec;
        float diffuse;
        m.Roughness = 0.48;
        ApproximateFresnelEnergy(m.Roughness, NoV, f0.xxx, spec, diffuse);
        specularLobe = spec.x * 0.785398 + baseWeight * (0.15 * diffuse * 0.785398);
        diffuseLobe = baseWeight * (0.85 * diffuse * 0.785398);
    }
    else if (m.ShadingModelID == SHADINGMODELID_CLOTH)
    {
        //NOTE TO SELF: with all of our shading adjustments in other shaders combined
        //this leads to a problem with the cloth shading where now it appears too dark and almost "wet"
        //so to fix this... just have to unfortunately do away with the original game cloth shading in ambient area and do our own semi-inspired one

        /*
        float f0 = 0.0672154 - 0.0528935 * medium;
        float2 gf = View_PreIntegratedGF.SampleLevel(View_SharedBilinearClampedSampler, float2(NoV, m.Roughness), 0.0).rg;
        float a = gf.x * (0.5 + NoV * 0.315) * f0;
        float b = gf.y * (0.5 + NoV * 0.1) * min(f0 * 50.0, 1.0);
        specularLobe = saturate(a + b);
        float diffuse = saturate(1.0 - dot(specularLobe, 1.0 / 3.0));
        diffuseLobe = baseWeight * m.CustomData.x * diffuse;
        specularLobe += baseWeight * (1.0 - m.CustomData.x) * diffuse;
        //*/

        float f0 = 0.0672154 - 0.0528935 * medium;
        float2 gf = View_PreIntegratedGF.SampleLevel(View_SharedBilinearClampedSampler, float2(NoV, m.Roughness), 0.0).rg;
        float sheen = saturate(gf.x * (0.5 + NoV * 0.315) * f0 + gf.y * (0.5 + NoV * 0.1) * min(f0 * 50.0, 1.0));
        specularLobe = sheen;
        diffuseLobe = baseWeight * (1.0 - sheen);
        diffuseLobe /= MATH_PI;

        /*
        float3 spec;
        float diffuse;
        ApproximateFresnelEnergy(m.Roughness, NoV, m.F0, spec, diffuse);
        specularLobe += baseWeight * (1.0 - m.CustomData.x) * diffuse;
        //specularLobe += (m.Roughness * (1.0 - NoV));

        diffuseLobe = baseWeight;
        diffuseLobe /= MATH_PI;
        //diffuseLobe *= baseWeight * 1.0f + (m.Roughness * (1.0 - NoV)) * MATH_PI;
        //*/
    }
}

//||||||||||||||||||||||||||||||| SPECULAR HIGHLIGHT |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SPECULAR HIGHLIGHT |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SPECULAR HIGHLIGHT |||||||||||||||||||||||||||||||

float DistributionGGX(float NoH, float roughness)
{
    float alpha  = roughness * roughness;
    float alpha2 = alpha * alpha;
    float denominator = NoH * NoH * (alpha2 - 1.0f) + 1.0f;

    return alpha2 / max(MATH_PI * denominator * denominator, 1e-6f);
}

float GeometrySchlickGGX(float NoX, float roughness)
{
    float k = roughness + 1.0f;
    k = (k * k) * 0.125f;

    return NoX / max(NoX * (1.0f - k) + k, 1e-6f);
}

float3 CalculateSpecularHighlight(float3 normal, float3 directionToCamera, float roughness)
{
	//NOTE TO SELF: we ignore F0 and fresnel, as this is handled in a later pass when we combine specular
	//we only want a sharp highlight that scales with surface roughness
	//because in theory, the "radiance" should be just a cubemap

    float3 N = normal;
    float3 V = directionToCamera;
    float3 L = directionToCamera;

    float NoL = saturate(dot(N, L));
    float NoV = saturate(dot(N, V));

    //if (NoL <= 0.0f || NoV <= 0.0f)
        //return 0.0f;

    float3 H = normalize(V + L);

    float NoH = saturate(dot(N, H));
    float VoH = saturate(dot(V, H));

    float D = DistributionGGX(NoH, roughness);
    float G = GeometrySchlickGGX(NoV, roughness) * GeometrySchlickGGX(NoL, roughness);

    float3 specularBRDF = (D * G) / max(4.0f * NoV * NoL, 1e-6f);

    //return specularBRDF * NoL;
	return specularBRDF * NoL * MATH_PI;
}

float CalculateDirectionalSpecularHighlight(
    float3 normal,
    float3 directionToCamera,
    float3 directionToLight,
    float roughness)
{
    //F0 and Fresnel remain intentionally absent here. As with the existing
    //camera highlight, the replacement pass applies its material specularLobe
    //to the complete accumulated specular radiance below.
    float3 N = SafeNormalize(normal);
    float3 V = SafeNormalize(directionToCamera);
    float3 L = SafeNormalize(directionToLight);

    float NoL = saturate(dot(N, L));
    float NoV = saturate(dot(N, V));

    if (NoL <= 0.0f || NoV <= 0.0f)
        return 0.0f;

    float3 H = SafeNormalize(V + L);
    float NoH = saturate(dot(N, H));

    //Avoid the zero-alpha singular case while retaining a very sharp response
    //for mirror-like materials.
    float safeRoughness = max(saturate(roughness), 0.03f);
    float D = DistributionGGX(NoH, safeRoughness);
    float G =
        GeometrySchlickGGX(NoV, safeRoughness) *
        GeometrySchlickGGX(NoL, safeRoughness);

    float specularBRDF = (D * G) / max(4.0f * NoV * NoL, 1.0e-6f);
    return specularBRDF * NoL * MATH_PI;
}

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadId : SV_DispatchThreadID)
{
    bool pixelInView = all(dispatchThreadId.xy < (uint2)View_ViewSizeAndInvSize.xy);

    if (!pixelInView)
        return;

    float2 viewPixelPosition = (float2)dispatchThreadId.xy + 0.5;
    float2 vector_svPosition = viewPixelPosition + View_ViewRectMin.xy;
    uint2 vector_uvInt = (uint2)vector_svPosition;
    float2 vector_uvNormalized = vector_uvInt * View_ViewSizeAndInvSize.zw;
    //injector render-pass textures follow the scene-buffer layout (like the game's scene textures), so they are sampled
    //at the pixel center's scene UV. a view UV only matches them at 100% screen percentage.
    float2 vector_sceneUV = vector_svPosition * View_BufferSizeAndInvSize.zw;
    int3 vector_uvInt_lod0 = int3(vector_uvInt, 0);

    float preExposure = GetPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);
    float preExposureInverse = GetOneOverPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);

    float3 finalSpecular = float3(0, 0, 0);
    float3 finalDiffuse = float3(0, 0, 0);

    //|||||||||||||||||||||||||||||||||| GET GBUFFERS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| GET GBUFFERS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| GET GBUFFERS ||||||||||||||||||||||||||||||||||

    GBufferData gbufferData = SampleGBuffers(
        vector_uvInt,
        GBufferATexture,
        GBufferBTexture,
        GBufferCTexture,
        GBufferDTexture,
        GBufferETexture,
        SceneDepthTexture,
        AmbientOcclusionTexture,
        View_WetnessIntensity,
        View_FogContextMediumIOR);

    if (gbufferData.DeviceDepth <= 0.0f)
    {
        OutTextureColor[vector_uvInt] = float4(0.0f, 0.0f, 0.0f, 0.0f);
        return;
    }

    //|||||||||||||||||||||||||||||||||| FULL RESOLUTION GT-VBAO ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| FULL RESOLUTION GT-VBAO ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| FULL RESOLUTION GT-VBAO ||||||||||||||||||||||||||||||||||
    //GTVBAO_TRACE_IN_REFLECTION_ENVIRONMENT comes from LibraryGTVBGI.hlsl: GT_VBAO and GTVBAO_FULL_RES are both on.
    //the game's SSAO pass is back to the original game SSAO in that mode, so trace GT-VBAO here for every full resolution
    //pixel and replace the screen AO with it. everything below (SSAO_POWER/BRIGHTNESS, per-material intensities, specular
    //occlusion, multi-bounce, debug views) then consumes it exactly like the AO texture from the half resolution path.
    //this path has no denoiser of its own; the animated noise is resolved by the game's TAA.

    #if defined(GTVBAO_TRACE_IN_REFLECTION_ENVIRONMENT) && !defined(GLOBAL_DISABLE_SSAO)
    {
        float gtCenterZ = DeviceDepthToWorldDepth(gbufferData.DeviceDepth, View_InvDeviceZToWorldZTransform);
        float3 gtViewNormal = mul(gbufferData.WorldNormal, (float3x3)View_TranslatedWorldToView);
        uint gtFrame = (uint)max(View_StateFrameIndex, 0);
        float3 gtRandom = GTVBGIRandomNoTexture(int2(dispatchThreadId.xy), gtFrame);

        gbufferData.ScreenAO = ComputeGTVBGIVisibility(
            SceneDepthTexture,
            viewPixelPosition,
            View_ViewSizeAndInvSize.xy,
            int2(View_ViewRectMin.xy),
            gtCenterZ,
            gbufferData.DeviceDepth,
            gtViewNormal,
            gtRandom,
            View_ClipToView,
            View_InvDeviceZToWorldZTransform,
            GetGTVBAOSettings(1.0f));
    }
    #endif

    //|||||||||||||||||||||||||||||||||| GET VECTORS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| GET VECTORS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| GET VECTORS ||||||||||||||||||||||||||||||||||

    float3 vector_worldPosition = CalculateWorldPosition(vector_svPosition, gbufferData.DeviceDepth, View_BufferSizeAndInvSize, View_ScreenPositionScaleBias, View_ClipToWorld);

    #if defined(ENABLE_STORM_WET_SURFACES)
        //storm rain directly overhead makes the surface wet: glossier and more reflective (shared with every
        //lighting/reflection pass; the metallic offset also rebuilds the material's diffuse and F0).
        float stormWetness = GET_STORM_SURFACE_WETNESS(vector_worldPosition, gbufferData.WorldNormal);
        gbufferData.Roughness = ApplyStormWetRoughness(gbufferData.Roughness, stormWetness);
        ApplyStormWetMetallic(gbufferData, stormWetness, STORM_WET_METALLIC_OFFSET);
    #endif

    float3 vector_viewDirection = SafeNormalize(View_WorldCameraOrigin - vector_worldPosition);
    float3 vector_reflectionDirection = CalculateReflectionDirection(gbufferData.WorldNormal, vector_viewDirection, gbufferData.Roughness);
    float3 vector_eyeNormal = BuildEyeNormal(gbufferData);

    float NdotV = max(1.0e-4, abs(dot(gbufferData.WorldNormal, vector_viewDirection)));

    float roughMip = max(0.0, min((7.0 - saturate(gbufferData.Roughness) * 3.0) * saturate(gbufferData.Roughness), 4.0));

    float3 baseWeight = (
		gbufferData.ShadingModelID == SHADINGMODELID_PREINTEGRATED_SKIN || 
		gbufferData.ShadingModelID == SHADINGMODELID_SUBSURFACE_PROFILE || 
		gbufferData.ShadingModelID == SHADINGMODELID_EYE) ? (1.0 - gbufferData.Metallic).xxx : gbufferData.DiffuseColor;
    
    float3 brdfSpecular;
	float3 brdfDiffuse;
    EvaluateMaterialLobes(gbufferData, baseWeight, NdotV, brdfSpecular, brdfDiffuse);

    #if defined(GLOBAL_DEBUG_DIFFUSE_ONLY)
        brdfSpecular = float3(0, 0, 0);
    #endif

    #if defined(GLOBAL_DEBUG_SPECULAR_ONLY)
        brdfDiffuse = float3(0, 0, 0);
    #endif

    //|||||||||||||||||||||||||||||||||| GET SCREEN SPACE REFLECTIONS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| GET SCREEN SPACE REFLECTIONS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| GET SCREEN SPACE REFLECTIONS ||||||||||||||||||||||||||||||||||

	#if defined(GLOBAL_DISABLE_SSR)
		float4 screenSpaceReflections = float4(0, 0, 0, 0);
	#else
		float4 screenSpaceReflections = ScreenSpaceReflectionsTexture.Load(vector_uvInt_lod0);
		//screenSpaceReflections.rgb *= preExposure;
        screenSpaceReflections.rgb *= preExposureInverse;

        #if defined(SSR_SOFT_COVERAGE_ALPHA)
            // The filtered 1.0.0.5 SSR buffer now stores continuous coverage.
            // The legacy multiplier would turn every nonzero tap back into a
            // hard 1.0 after saturation and erase its soft edge.
            screenSpaceReflections.a = saturate(screenSpaceReflections.a);
        #else
            screenSpaceReflections.a *= GLOBAL_SSR_CONTRIBUTION_MULTIPLIER;
        #endif

        //make sure no SSR on eyes
        if (gbufferData.ShadingModelID == SHADINGMODELID_EYE)
            screenSpaceReflections.a = 0.0f; 
	#endif

    //|||||||||||||||||||||||||||||||||| GET BAKED GLOBAL ILLUMINATION ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| GET BAKED GLOBAL ILLUMINATION ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| GET BAKED GLOBAL ILLUMINATION ||||||||||||||||||||||||||||||||||

    #if defined(REFLECTIONS_DISABLE_RADIANCE_VOLUME)
        float4 radianceVolume = float4(0.0f, 0.0f, 0.0f, 0.0f);
    #else
        float4 radianceVolume = EnvironmentIrradianceATexture.Load(vector_uvInt_lod0);
        radianceVolume.rgb *= preExposureInverse;
    #endif

    float4 irradianceVolume = EnvironmentIrradianceBTexture.Load(vector_uvInt_lod0);
    irradianceVolume.rgb *= preExposureInverse;

    //|||||||||||||||||||||||||||||||||| OCCLUSION ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| OCCLUSION ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| OCCLUSION ||||||||||||||||||||||||||||||||||

    float accumulatedAmbientOcclusion = 1.0f;
    float materialAmbientOcclusion = 1.0f;

    accumulatedAmbientOcclusion *= saturate(pow(gbufferData.ScreenAO, SSAO_POWER) * SSAO_BRIGHTNESS);

    if (gbufferData.ShadingModelID == SHADINGMODELID_EYE)
        accumulatedAmbientOcclusion = lerp(1.0f, accumulatedAmbientOcclusion, SSAO_EYE_INTENSITY);

    //quick fix for some users complaining about thick hairy characters like cait sith/red/moogle where they appear grey
    if (gbufferData.ShadingModelID == SHADINGMODELID_HAIR)
        accumulatedAmbientOcclusion = lerp(1.0f, accumulatedAmbientOcclusion, SSAO_HAIR_INTENSITY);

    //quick fix for some users complaining about thick hairy characters like cait sith/red/moogle where they appear grey
    if (gbufferData.ShadingModelID == SHADINGMODELID_CLOTH)
        accumulatedAmbientOcclusion = lerp(1.0f, accumulatedAmbientOcclusion, SSAO_CLOTH_INTENSITY);

	//apply material AO
    if (gbufferData.ShadingModelID == SHADINGMODELID_EYE)
        //materialAmbientOcclusion *= 1.0f - gbufferData.GBufferC.a; 
        materialAmbientOcclusion = 1.0f; 
    else
        materialAmbientOcclusion *= gbufferData.GBufferC.a;

    accumulatedAmbientOcclusion *= materialAmbientOcclusion;

    //NOTE TO SELF: this is intended to be used with bent normals... but the game doesn't have nor use bent normals for any kind of object shading (except maybe for hair?)
    //but with that said, this can still be used as a pretty solid form of specular occlusion even with regular normals.
	//it factors in roughness and view direction to modulate the occlusion term and its physically plausible... so lets use it!
    float specularOcclusion = GetSpecularOcclusionFromBentAO(vector_viewDirection, gbufferData.WorldNormal, gbufferData.WorldNormal, accumulatedAmbientOcclusion, gbufferData.Roughness);

    //SSR reflections are the most accurate that we have access too, because of that they should recieve essentially no specular occlusion
    //the most problematic reflections are the rougher cubemap/irradiance ones, because they are the most imprecise and blobby
    //the consequence of that lack of precision/quality leads to alot of "glowing" apperances and light/specular leaking
    //so to help mitigate that we will try to use all the tools we can to mitigate those leaks and problems by apply specular occlusion ONLY to the rough reflections
    //again the SSR is the most accurate, so it should remain untouched
    //specularOcclusion = lerp(specularOcclusion, 1.0f, screenSpaceReflections.a);
    specularOcclusion = lerp(specularOcclusion, 1.0f, saturate(screenSpaceReflections.a) * gbufferData.GBufferC.a);

    //|||||||||||||||||||||||||||||||||| GET REFLECTION CUBEMAPS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| GET REFLECTION CUBEMAPS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| GET REFLECTION CUBEMAPS ||||||||||||||||||||||||||||||||||

    ProbeSelection probeSelection = FindProbeBound(
        vector_worldPosition,
        NumPrecomputedLightEnvironments,
        PLESceneInfo_PLEPositions,
        PrecomputedLightProbeBoundsInfoSRVs,
        PrecomputedLightProbeBoundsIndicesSRVs,
        false);

    int batchEnvironment;
    int batchBound;
    [allow_uav_condition]
    [loop]
    for (;;)
    {
        batchEnvironment = WaveReadLaneFirst(probeSelection.Environment);
        batchBound = WaveReadLaneFirst(probeSelection.Bound);

        if (probeSelection.Environment == batchEnvironment && probeSelection.Bound == batchBound)
            break;
    }

    #if defined(ORIGINAL_BAKED_GI_AND_REFLECTION_SAMPLING)
        float axisBlend = (gbufferData.ShadingModelID == SHADINGMODELID_DEFAULT_LIT) ? gbufferData.GBufferD.b : 0.0;

        EnvironmentSamples environment = SampleProbeEnvironment(
            probeSelection,
            PrecomputedLightProbeBoundsSRVs,
            PrecomputedLightProbeSRVs,
            DistanceCubeArray,
            OccluderTrianglesSRVs,
            OccluderIndicesSRVs,
            ReflectionCubemaps,
            View_EnvironmentLightFallbackTexture,
            View_SharedPointWrappedSampler,
            View_SharedBilinearClampedSampler,
            View_SharedTrilinearClampedSampler,
            View_SharedBilinearWrappedSampler,
            PLESceneInfo_NumProbeBounds,
            PLESceneInfo_ReflectionOffsets,
            PLESceneInfo_ReflectionProperties,
            View_EnvironmentLightFallbackContext,
            vector_reflectionDirection,
            vector_eyeNormal,
            roughMip,
            axisBlend);
    #else
        EnvironmentSamples environment = SampleProbeEnvironmentSimplified(
            probeSelection,
            PrecomputedLightProbeBoundsSRVs,
            PrecomputedLightProbeSRVs,
            DistanceCubeArray,
            OccluderTrianglesSRVs,
            OccluderIndicesSRVs,
            ReflectionCubemaps,
            View_EnvironmentLightFallbackTexture,
            View_SharedTrilinearClampedSampler,
            View_SharedBilinearWrappedSampler,
            PLESceneInfo_NumProbeBounds,
            PLESceneInfo_ReflectionOffsets,
            PLESceneInfo_ReflectionProperties,
            View_EnvironmentLightFallbackContext,
            vector_reflectionDirection,
            roughMip);
    #endif

    #if defined(REFLECTIONS_DISABLE_CUBEMAP)
        environment.CubemapReflection = 0.0f;
    #endif

    //|||||||||||||||||||||||||||||||||| BAKED GLOBAL ILLUMINATION / REFLECTION CUBEMAPS BLENDING ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| BAKED GLOBAL ILLUMINATION / REFLECTION CUBEMAPS BLENDING ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| BAKED GLOBAL ILLUMINATION / REFLECTION CUBEMAPS BLENDING ||||||||||||||||||||||||||||||||||

    //NOTE: this is artistic... and not physically really that plausible, however I am very limited in what I can do in regards to specular occlusion
    //so an idea here is to actually leverage the existing OutTextureColor which by this point in the renderer effectively only contains the direct light information
    //now since this shader is primarly intended for handling the non-direct light portions of the image, we can do some tricker STUFF
    //for instance anything that is not within direct light... is likely dark/ambient so we will use this information to reduce the specular contribution
    //remake funny enough does a similar thing with their lightmaps in the first game... so we are kinda leveraging that same idea here
    #if defined(SPECULAR_OCCLUSION_DIRECT_LIGHT_SHADOW)
        float3 directLightContribution = SampleSceneRadiance(viewPixelPosition, preExposureInverse);
        float directLightContributionLuminance = saturate(LuminanceRec709(directLightContribution));
        //float directLightContributionLuminance = saturate(LuminanceRec709(directLightContribution) * View_OneOverPreExposure);
        //float directLightContributionLuminance = saturate(pow(LuminanceRec709(directLightContribution) * View_PreExposure, 1.0f / 2.2f));
        float directLightSpecularOcclusion = lerp(1.0f, min(directLightContributionLuminance, 1.0f), SPECULAR_OCCLUSION_DIRECT_LIGHT_SHADOW_FACTOR);
        //float directLightSpecularOcclusion = lerp(1.0f, directLightContributionLuminance, SPECULAR_OCCLUSION_DIRECT_LIGHT_SHADOW_FACTOR);

        //NOTE: only apply this to the reflection probes, radiance volume and SSR should remain at full intensity as it's the most accurate
        environment.CubemapReflection *= directLightSpecularOcclusion; 
        environment.CubemapReflectionRough *= directLightSpecularOcclusion; 
    #endif

    //radianceVolume.a is now the SampleGI specular-highlight mask, not a
    //radiance-volume validity flag. The paired irradiance volume retains validity.
    if (irradianceVolume.a != 0.0)
    {
        #if defined(ORIGINAL_BAKED_GI_AND_REFLECTION_SAMPLING)
            //============================= RADIANCE (REFLECTION) =============================
            float radianceVolumeLuminance = LuminanceRec709(radianceVolume.rgb);
            float radianceVolumeLuminanceInverse = radianceVolumeLuminance > 0.0 ? rcp(radianceVolumeLuminance) : 0.0;

            float cubemapReflectionLuminance = LuminanceRec709(environment.CubemapReflection);
            float cubemapReflectionLuminanceInverse = cubemapReflectionLuminance > 0.0 ? rcp(cubemapReflectionLuminance) : 0.0;

            float cubemapReflectionRoughLuminance = LuminanceRec709(environment.CubemapReflectionRough);
            float cubemapReflectionRoughLuminanceInverse = cubemapReflectionRoughLuminance > 0.0 ? rcp(cubemapReflectionRoughLuminance) : 0.0;

            float cubemapIrradianceRoughLuminance = LuminanceRec709(environment.CubemapIrradianceRough);
            float cubemapIrradianceRoughLuminanceInverse = cubemapIrradianceRoughLuminance > 0.0 ? rcp(cubemapIrradianceRoughLuminance) : 0.0;

            float cubemapRadianceAndRadianceVolume = cubemapReflectionRoughLuminanceInverse * radianceVolumeLuminance;
            float cubemapRadianceAndRadianceVolumeInvert = cubemapRadianceAndRadianceVolume - 1.0;
            float radianceReject = saturate((cubemapRadianceAndRadianceVolumeInvert * cubemapRadianceAndRadianceVolumeInvert) / (cubemapRadianceAndRadianceVolumeInvert * cubemapRadianceAndRadianceVolumeInvert + 0.25));
            float3 radianceTarget = cubemapReflectionLuminance * radianceVolume.rgb * radianceVolumeLuminanceInverse;

            environment.CubemapReflection = lerp(environment.CubemapReflection, radianceTarget, radianceReject) * cubemapRadianceAndRadianceVolume;

            //============================= IRRADIANCE (DIFFUSE) =============================
            float irradianceVolumeLuminance = LuminanceRec709(irradianceVolume.rgb);
            float irradianceVolumeLuminanceInverse = irradianceVolumeLuminance > 0.0 ? rcp(irradianceVolumeLuminance) : 0.0;

            float cubemapIrradianceLuminance = LuminanceRec709(environment.CubemapIrradiance);
            float cubemapIrradianceAndIrradianceVolume = cubemapIrradianceRoughLuminanceInverse * irradianceVolumeLuminance;
            float cubemapIrradianceAndIrradianceVolumeInvert = cubemapIrradianceAndIrradianceVolume - 1.0;
            float irradianceReject = saturate((cubemapIrradianceAndIrradianceVolumeInvert * cubemapIrradianceAndIrradianceVolumeInvert) / (cubemapIrradianceAndIrradianceVolumeInvert * cubemapIrradianceAndIrradianceVolumeInvert + 0.25));
            float3 irradianceTarget = cubemapIrradianceLuminance * irradianceVolume.rgb * irradianceVolumeLuminanceInverse;

            environment.CubemapIrradiance = lerp(environment.CubemapIrradiance, irradianceTarget, irradianceReject) * cubemapIrradianceAndIrradianceVolume;
        #else
            //============================= RADIANCE (REFLECTION) =============================
            float radianceVolumeLuminance = LuminanceRec709(radianceVolume.rgb);
            float radianceVolumeLuminanceInverse = radianceVolumeLuminance > 0.0 ? rcp(radianceVolumeLuminance) : 0.0;

            float cubemapReflectionLuminance = LuminanceRec709(environment.CubemapReflection);
            float cubemapReflectionLuminanceInverse = cubemapReflectionLuminance > 0.0 ? rcp(cubemapReflectionLuminance) : 0.0;

            float cubemapRadianceAndRadianceVolume = cubemapReflectionLuminanceInverse * radianceVolumeLuminance;
            float cubemapRadianceAndRadianceVolumeInvert = cubemapRadianceAndRadianceVolume - 1.0;
            float radianceReject = saturate((cubemapRadianceAndRadianceVolumeInvert * cubemapRadianceAndRadianceVolumeInvert) / (cubemapRadianceAndRadianceVolumeInvert * cubemapRadianceAndRadianceVolumeInvert + 0.25));
            float3 radianceTarget = cubemapReflectionLuminance * radianceVolume.rgb * radianceVolumeLuminanceInverse;
 
            //save only the original cubemap chromaticity. 
            //the original blend below remains responsible for the reflection luminance.
            float3 radianceChromaticity = radianceVolumeLuminance > MATH_FLT_EPSILON ? radianceVolume.rgb * radianceVolumeLuminanceInverse : 0.0f;
            float3 cubemapChromaticity = cubemapReflectionLuminance > MATH_FLT_EPSILON ? environment.CubemapReflection * cubemapReflectionLuminanceInverse : radianceChromaticity;

            float radianceToCubemapBlend = gbufferData.Roughness;

            //knock the range down from [0..1] to [0..0.5]
            radianceToCubemapBlend -= 0.35f;
            radianceToCubemapBlend *= 3.5f;
            radianceToCubemapBlend = saturate(radianceToCubemapBlend);

            environment.CubemapReflection = lerp(radianceTarget * cubemapRadianceAndRadianceVolume, radianceVolume.rgb, radianceToCubemapBlend);

            //keep the exact luminance produced by the RGB blend. 
            //only chromaticity is controlled below, so cubemap color cannot independently raise reflection energy.
            float blendedReflectionLuminance = max(LuminanceRec709(environment.CubemapReflection), 0.0f);
            float3 blendedReflectionChromaticity = blendedReflectionLuminance > MATH_FLT_EPSILON ? environment.CubemapReflection * rcp(blendedReflectionLuminance) : radianceChromaticity;

            //if the radiance volume is black or invalid, preserve the existing blend's normalized color as the safest radiance-tint fallback.
            if (radianceVolumeLuminance <= MATH_FLT_EPSILON)
                radianceChromaticity = blendedReflectionChromaticity;

            float maximumSaturationRoughness = min(RADIANCE_CUBEMAP_MAX_SATURATION_ROUGHNESS, RADIANCE_CUBEMAP_FULL_RADIANCE_TINT_ROUGHNESS);
            float fullRadianceTintRoughness = max(RADIANCE_CUBEMAP_MAX_SATURATION_ROUGHNESS, RADIANCE_CUBEMAP_FULL_RADIANCE_TINT_ROUGHNESS);
            float roughnessTintRange = max(fullRadianceTintRoughness - maximumSaturationRoughness, MATH_FLT_EPSILON);
            float radianceTintProgress = saturate((saturate(gbufferData.Roughness) - maximumSaturationRoughness) * rcp(roughnessTintRange));
            radianceTintProgress = radianceTintProgress * radianceTintProgress * (3.0f - 2.0f * radianceTintProgress);

            float cubemapSaturation = saturate(RADIANCE_CUBEMAP_MAX_SATURATION) * (1.0f - radianceTintProgress);
            float3 controlledChromaticity = lerp(radianceChromaticity, cubemapChromaticity, cubemapSaturation);

            #if defined(RADIANCE_SPECULAR_HIGHLIGHT_FORCE_VOLUME_TINT)
                //SampleGI stores its derived specular-highlight mask in radianceVolume.a.
                //At full mask strength, no cubemap chromaticity survives.
                float specularHighlightTint = saturate(radianceVolume.a * RADIANCE_SPECULAR_HIGHLIGHT_VOLUME_TINT_STRENGTH);
                controlledChromaticity = lerp(controlledChromaticity, radianceChromaticity, specularHighlightTint);
            #endif

            environment.CubemapReflection = controlledChromaticity * blendedReflectionLuminance;

            //============================= IRRADIANCE (DIFFUSE) =============================
            environment.CubemapIrradiance = irradianceVolume.rgb;

            //note: failed experiments at using irradiance volume and trying to pump colors/contrast
            //we need to factor in the exposure level also and at the most just do a "crush blacks" at the bottom of the current exposure level for the GI to get stronger shadows
            //environment.CubemapIrradiance = irradianceVolume.rgb;
            //environment.CubemapIrradiance = irradianceVolume.rgb * ratioB; //pumps contrast but might be too much
            //environment.CubemapIrradiance = irradianceVolume.rgb * (irradianceVolumeLuminance * irradianceVolumeLuminance) * cubemapIrradianceRoughLuminanceInverse * cubemapIrradianceRoughLuminanceInverse * 4;
        #endif
    }

    float environmentModifier = ((gbufferData.PackedFlags & 16u) != 0u) ? View_LightModifierEnvironmentLight : 1.0;
    float3 globalIlluminationRadiance = environmentModifier * environment.CubemapReflection;
    float3 globalIlluminationIrradiance = environmentModifier * environment.CubemapIrradiance;

    //|||||||||||||||||||||||||||||||||| TIME OF DAY ADJUSTMENTS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| TIME OF DAY ADJUSTMENTS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| TIME OF DAY ADJUSTMENTS ||||||||||||||||||||||||||||||||||

    //EXPERIMENTAL
    #if defined(GLOBAL_MODE_TIME_OF_DAY)
        float nightTerm = GetNightLerpTerm(View_DirectionalLightColor, View_DirectionalLightDirection);

        float3 globalIlluminationRadianceLuminance = LuminanceRec709(globalIlluminationRadiance);
        float3 globalIlluminationIrradianceLuminance = LuminanceRec709(globalIlluminationIrradiance);
        float3 globalIlluminationRadianceChromaticity = globalIlluminationRadiance / max(globalIlluminationRadianceLuminance, 1.0e-6);
        float3 globalIlluminationIrradianceChromaticity = globalIlluminationIrradiance / max(globalIlluminationIrradianceLuminance, 1.0e-6);
        //float3 globalIlluminationRadianceNight = TIME_OF_DAY_NIGHT_AMBIENT_EXPOSURE;
        //float3 globalIlluminationIrradianceNight = TIME_OF_DAY_NIGHT_AMBIENT_EXPOSURE;
        //float3 globalIlluminationRadianceNight = TIME_OF_DAY_NIGHT_AMBIENT_EXPOSURE * globalIlluminationRadianceChromaticity;
        //float3 globalIlluminationIrradianceNight = TIME_OF_DAY_NIGHT_AMBIENT_EXPOSURE * globalIlluminationIrradianceChromaticity;
        float3 globalIlluminationRadianceNight = TIME_OF_DAY_NIGHT_AMBIENT_EXPOSURE * float3(0.5f, 0.75f, 1.0f) * globalIlluminationRadianceChromaticity;
        float3 globalIlluminationIrradianceNight = TIME_OF_DAY_NIGHT_AMBIENT_EXPOSURE * float3(0.5f, 0.75f, 1.0f) * globalIlluminationIrradianceChromaticity;

        //NOTE: unfortunately (even with experimental attempts at getting skylight/world space AO) most of the data we want is baked here
        //world space "occlusion" and all is within the luminance data, but so is the bounce light and other unwanted terms
        //with that said, this does work ok
        globalIlluminationRadianceNight *= saturate(globalIlluminationRadianceLuminance);
        globalIlluminationIrradianceNight *= saturate(globalIlluminationIrradianceLuminance);

        globalIlluminationRadiance = lerp(globalIlluminationRadiance, globalIlluminationRadianceNight, nightTerm);
        globalIlluminationIrradiance = lerp(globalIlluminationIrradiance, globalIlluminationIrradianceNight, nightTerm);
        //globalIlluminationRadiance = exp2(lerp(log2(globalIlluminationRadiance), log2(globalIlluminationRadianceNight), nightTerm));
        //globalIlluminationIrradiance = exp2(lerp(log2(globalIlluminationIrradiance), log2(globalIlluminationIrradiance), nightTerm));

        float3 vector_sunDirection = GetSunlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);
        float3 vector_moonDirection = GetMoonlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);

        if(!IsDaylight(View_DirectionalLightColor))
        {
            //float moonDot = dot(vector_moonDirection, TIME_OF_DAY_ZENITH_DIRECTION);
            //float moonColorLerpFactor = saturate(moonDot * 2.5);
            //float3 moonColor = GetDynamicMoonlightColor(moonColorLerpFactor);
            //lightScale *= moonColor * TIME_OF_DAY_NIGHT_MOONLIGHT_EXPOSURE * saturate(moonDot * 2.5f);
        }
        else
        {
            float sunDot = dot(vector_sunDirection, TIME_OF_DAY_ZENITH_DIRECTION);
            float sunColorLerpFactor = saturate(sunDot * 2.0f);

            //NOTE TO SELF: I've debated about this but I believe that to get a proper/accurate sunlight color it is best to stick to the original directional light color intensity
            //the biggest reason for this is that many of the post process volumes during daylight were authored with this intensity in mind
            //and manually overriding it with our own arbitrairly set exposure can potentially leave some areas looking off
            float3 lightScale = LuminanceRec709(View_DirectionalLightColor);
            lightScale *= GetDynamicSunlightColor(sunColorLerpFactor) * TIME_OF_DAY_SUNLIGHT_EXPOSURE_BOOST;
            lightScale *= saturate(sunDot * 25.0f);

            //globalIlluminationIrradiance += saturate(dot(gbufferData.WorldNormal, -View_DirectionalLightDirection) * 0.5f + 0.5f) * lightScale * 0.35f;
        }

        globalIlluminationRadiance *= lerp(1.0f, saturate(dot(View_DirectionalLightDirection, float3(0, 0, 1)) * 2.0f), 0.25f);
        globalIlluminationIrradiance *= lerp(1.0f, saturate(dot(View_DirectionalLightDirection, float3(0, 0, 1)) * 2.0f), 0.25f);
    #endif

    //NOTE TO SELF: toying around with the idea of dynamic time of day lighting, retaining baked GI chromaticity

    //|||||||||||||||||||||||||||||||||| STORM AMBIENT DARKENING ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| STORM AMBIENT DARKENING ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| STORM AMBIENT DARKENING ||||||||||||||||||||||||||||||||||

    //the camera ambient light takes its color from the baked irradiance; it keeps the undarkened value.
    float3 cameraLightIrradiance = globalIlluminationIrradiance;

    #if defined(ENABLE_STORM_AMBIENT_DARKENING) && defined(ENABLE_VOLUMETRIC_CLOUDS) && defined(ENABLE_VOLUMETRIC_CLOUD_STORMS)
    {
        //a storm overhead blocks the sky light baked into the probes and volumes (outdoors only: interior contexts keep
        //their ambient). applied before SSR is blended in, so SSR still replaces what it covers at full strength.
        float stormOverhead = GetStormOverheadAtSurface(vector_worldPosition, View_GameTime);

        if (stormOverhead > 0.0 && SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection))
        {
            stormOverhead *= GET_SKY_EXPOSURE(SafeNormalize(vector_worldPosition - View_WorldCameraOrigin));
            float stormAmbientScale = 1.0 - saturate(STORM_AMBIENT_DARKENING) * stormOverhead;
            globalIlluminationRadiance *= stormAmbientScale;
            globalIlluminationIrradiance *= stormAmbientScale;
        }
    }
    #endif

	#if !defined(GLOBAL_DISABLE_SSR)
		globalIlluminationRadiance = exp2(lerp(
            log2(max(globalIlluminationRadiance, 1.0e-9)), 
            log2(max(screenSpaceReflections.rgb, 1.0e-9)), 
            saturate(screenSpaceReflections.a)));
	#endif

    finalSpecular += globalIlluminationRadiance;
    finalDiffuse += globalIlluminationIrradiance;

    //|||||||||||||||||||||||||||||||||| AMBIGUOUS LIGHT ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| AMBIGUOUS LIGHT ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| AMBIGUOUS LIGHT ||||||||||||||||||||||||||||||||||

    float3 ambiguousLightA = preExposure * AmbiguousLightATexture.Load(vector_uvInt_lod0).rgb;
    float3 ambiguousLightB = preExposure * AmbiguousLightBTexture.Load(vector_uvInt_lod0).rgb;

    finalSpecular += ambiguousLightA;
    finalDiffuse += ambiguousLightB;

    //|||||||||||||||||||||||||||||||||| EYE SPECULAR HIGHLIGHT ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| EYE SPECULAR HIGHLIGHT ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| EYE SPECULAR HIGHLIGHT ||||||||||||||||||||||||||||||||||

    #if defined(SPECULAR_EYE_HIGHLIGHT)
        //eyes can look a little dead, so just an artistic touch is to do a specular highlight that always lives in the eye
        if (gbufferData.ShadingModelID == SHADINGMODELID_EYE)
            finalSpecular += CalculateSpecularHighlight(gbufferData.WorldNormal, vector_viewDirection, gbufferData.Roughness) * finalSpecular * SPECULAR_EYE_HIGHLIGHT_BOOST;
    #endif

    //|||||||||||||||||||||||||||||||||| SAMPLE SSGI ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| SAMPLE SSGI ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| SAMPLE SSGI ||||||||||||||||||||||||||||||||||

	#if defined(RENDER_PASS_VARIANT_REFLECTION_ENVIRONMENT_SSGI)
        float3 screenSpaceGlobalIllumination = float3(0, 0, 0);

        SSGISHData screenSpaceGlobalIlluminationSH = SSGISHUnpack(
            SSGISHColor0.SampleLevel(View_SharedBilinearClampedSampler, vector_sceneUV, 0.0f),
            SSGISHColor1.SampleLevel(View_SharedBilinearClampedSampler, vector_sceneUV, 0.0f));

        //evaluate the filtered world-space lobe only at the final receiving surface. 
        //signed coefficients are never clamped in intermediate passes; physical output constraints are applied here.
        screenSpaceGlobalIllumination = max(SSGISHEvaluateColor(screenSpaceGlobalIlluminationSH, gbufferData.WorldNormal), 0.0f) * preExposureInverse;

        //debug single color
        //screenSpaceGlobalIllumination = SSGISHColor0.SampleLevel(View_SharedBilinearClampedSampler, vector_uvNormalized, 0.0f).rgb * preExposureInverse;

        screenSpaceGlobalIllumination *= SSGI_BOOST;

        //because the SSGI is done at 1/4th res for performance sake, and also we use spherical harmonics in order to get the best quality after filtering/upsampling
        //spherical harmonics actually affords us the opprotunity to do a fun trick to get extra specular/reflections out of the shading that we are doing
        //we can derrive the dominant direction of "bounce light" from the SSGI and use that to calculate a fresh specular highlight
        //this gives us a very nice kick and boost in quality for the specular term
        #if defined(SSGI_SH_DOMINANT_SPECULAR)
	        float3 ssgiDominantDirection = gbufferData.WorldNormal;
            float3 ssgiL1LuminanceAxis = float3(LuminanceRec709(screenSpaceGlobalIlluminationSH.L1X), LuminanceRec709(screenSpaceGlobalIlluminationSH.L1Y), LuminanceRec709(screenSpaceGlobalIlluminationSH.L1Z));
            float ssgiL1AxisLength = length(ssgiL1LuminanceAxis);

            if (ssgiL1AxisLength > 1.0e-6f)
                ssgiDominantDirection = ssgiL1LuminanceAxis / ssgiL1AxisLength;

            float ssgiDirectionalHighlight = CalculateDirectionalSpecularHighlight(
                gbufferData.WorldNormal,
                vector_viewDirection,
                ssgiDominantDirection,
                gbufferData.Roughness);
        #endif
	#endif

    //NOTE TO SELF: apply SSGI AFTER applying AO!
	//the AO needs to natrually bring down the original GI term
	//that way we can simply add in the SSGI ontop and it will fill in the shadows correctly.
    //if you apply SSGI before then the AO will arbitrarily darken the SSGI contribution incorrectly
    //bounce light is additive, and its also already factoring in occlusion!
    finalDiffuse *= GTAOMultiBounce(accumulatedAmbientOcclusion, gbufferData.BaseColor);

	#if defined(RENDER_PASS_VARIANT_REFLECTION_ENVIRONMENT_SSGI)
        //NOTE TO SELF: just to squeeze a bit of extra "shape" to the bounce light I think it's wise here to apply the material AO
        //which is smaller scale than the main SSAO terms anyway
        screenSpaceGlobalIllumination *= materialAmbientOcclusion;

		finalDiffuse += max(0.0002, screenSpaceGlobalIllumination);

        #if defined(SSGI_SH_DOMINANT_SPECULAR)
            finalSpecular += screenSpaceGlobalIllumination * ssgiDirectionalHighlight;
        #endif
	#endif

    finalSpecular *= GTAOMultiBounce(specularOcclusion, gbufferData.BaseColor);

    //|||||||||||||||||||||||||||||||||| CAMERA AMBIENT LIGHT ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| CAMERA AMBIENT LIGHT ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| CAMERA AMBIENT LIGHT ||||||||||||||||||||||||||||||||||

    #if defined(CAMERA_AMBIENT_LIGHT)
        float distanceToCamera = distance(View_WorldCameraOrigin, vector_worldPosition);
        float falloff = rcp(distanceToCamera);
        falloff *= falloff; //inverse square
        float cameraAmbientLight = falloff;

        float cameraAmbientLightNdotL = saturate(dot(gbufferData.WorldNormal, vector_viewDirection));
        float cameraAmbientLightRange = CAMERA_AMBIENT_LIGHT_RANGE;
        float cameraAmbientLightIntensity = CAMERA_AMBIENT_LIGHT_BRIGHTNESS;
        float3 cameraAmbientLightColor = float3(1.0f, 1.0f, 1.0f);

        cameraAmbientLightIntensity *= Uncharted4_MicroShadowing(materialAmbientOcclusion, cameraAmbientLightNdotL, 1.0f); //MICRO_SHADOWS_STRENGTH

        #if defined(GLOBAL_MODE_TIME_OF_DAY)
            cameraAmbientLightRange *= lerp(1.0f, TIME_OF_DAY_NIGHT_AMBIENT_CAMERA_LIGHT_RANGE_MULTIPLIER, nightTerm);
            cameraAmbientLightIntensity *= lerp(1.0f, TIME_OF_DAY_NIGHT_AMBIENT_CAMERA_LIGHT_EXPOSURE_MULTIPLIER, nightTerm);
            cameraAmbientLightColor *= lerp(float3(1.0f, 1.0f, 1.0f), TIME_OF_DAY_NIGHT_AMBIENT_CAMERA_LIGHT_TINT, nightTerm);
            cameraAmbientLightColor *= lerp(cameraLightIrradiance, globalIlluminationIrradianceChromaticity, nightTerm);
        #else
            cameraAmbientLightColor *= cameraLightIrradiance;
        #endif

        cameraAmbientLight = clamp(cameraAmbientLight * cameraAmbientLightRange, 0.0f, 1.0f) * cameraAmbientLightIntensity;
        cameraAmbientLight *= cameraAmbientLightNdotL;
        cameraAmbientLight *= Vignette(vector_uvNormalized, 0.1f, 0.45);

        #if defined(CAMERA_AMBIENT_LIGHT_APPLY_AO)
            finalDiffuse += cameraAmbientLightColor * cameraAmbientLight * GTAOMultiBounce(accumulatedAmbientOcclusion, gbufferData.BaseColor);
            finalSpecular += cameraAmbientLightColor * cameraAmbientLight * CalculateSpecularHighlight(gbufferData.WorldNormal, vector_viewDirection, gbufferData.Roughness) * GTAOMultiBounce(specularOcclusion, gbufferData.BaseColor) * CAMERA_AMBIENT_LIGHT_SPECULAR_BOOST;
        #else
            finalDiffuse += cameraAmbientLightColor * cameraAmbientLight;
            finalSpecular += cameraAmbientLightColor * cameraAmbientLight * CalculateSpecularHighlight(gbufferData.WorldNormal, vector_viewDirection, gbufferData.Roughness) * CAMERA_AMBIENT_LIGHT_SPECULAR_BOOST;
        #endif
    #endif

    //|||||||||||||||||||||||||||||||||| FINAL COLOR ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| FINAL COLOR ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| FINAL COLOR ||||||||||||||||||||||||||||||||||

	//apply specular/diffuse BRDFs
    finalSpecular *= brdfSpecular;
    finalDiffuse *= brdfDiffuse;

    #if defined(DISABLE_IRRADIANCE)
        finalDiffuse = 0.0f;
    #endif

    #if defined(DISABLE_RADIANCE)
        finalSpecular = 0.0f;
    #endif

	float4 finalColor = preExposure * float4(finalSpecular + finalDiffuse, LuminanceRec709(finalDiffuse));

    //prevents NAN firefly madness
    finalColor = max(0.0002, finalColor);

    OutTextureColor[vector_uvInt] += finalColor;
	//OutTextureColor[vector_uvInt] = finalColor;

    //NOTE: Idea: for night time exposure we need to effectivley "undo" exposure adjustments done by post process volumes in the game world
    //this will keep everything locked, and correctly balanced for night time, allowing local light sources to be as bright as they should be
    //OutTextureColor[vector_uvInt] *= preExposure;
    //OutTextureColor[vector_uvInt] += finalColor * preExposure;
    //OutTextureColor[vector_uvInt] *= 0.001f;

    //artistic adjusmtent
    //this is also an attempt at giving users a potential solution for being able to configure image brightness if they are in HDR since there is no post process HDR variant (at the time of writing)
    OutTextureColor[vector_uvInt] *= GLOBAL_SHADING_BRIGHTNESS;

    //|||||||||||||||||||||||||||||||||| DEBUG ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| DEBUG ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| DEBUG ||||||||||||||||||||||||||||||||||

    #if defined(GLOBAL_DEBUG_GBUFFER_A_RGB)
        OutTextureColor[vector_uvInt] = float4(gbufferData.GBufferA.rgb, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_A_A)
        OutTextureColor[vector_uvInt] = float4(gbufferData.GBufferA.aaa, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_B_RGB)
        OutTextureColor[vector_uvInt] = float4(gbufferData.GBufferB.rgb, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_B_A)
        OutTextureColor[vector_uvInt] = float4(gbufferData.GBufferB.aaa, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_C_RGB)
        OutTextureColor[vector_uvInt] = float4(gbufferData.GBufferC.rgb, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_C_A)
        OutTextureColor[vector_uvInt] = float4(gbufferData.GBufferC.aaa, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_D_RGB)
        OutTextureColor[vector_uvInt] = float4(gbufferData.GBufferD.rgb, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_D_A)
        OutTextureColor[vector_uvInt] = float4(gbufferData.GBufferD.aaa, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_E_RGB)
        OutTextureColor[vector_uvInt] = float4(gbufferData.GBufferE.rgb, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_E_A)
        OutTextureColor[vector_uvInt] = float4(gbufferData.GBufferE.aaa, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_DEVICE_DEPTH)
        OutTextureColor[vector_uvInt] = float4(gbufferData.DeviceDepth.xxx, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_SCREEN_AO)
        OutTextureColor[vector_uvInt] = float4(gbufferData.ScreenAO.xxx, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_SHADING_MODEL_ID)
        OutTextureColor[vector_uvInt] = float4(gbufferData.ShadingModelID.xxx, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_WORLD_NORMAL)
        OutTextureColor[vector_uvInt] = float4(gbufferData.WorldNormal.rgb, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_METALLIC)
        OutTextureColor[vector_uvInt] = float4(gbufferData.Metallic.xxx, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_ROUGHNESS)
        OutTextureColor[vector_uvInt] = float4(gbufferData.Roughness.xxx, 1.0f);
    #endif

    #if defined(RENDER_PASS_VARIANT_REFLECTION_ENVIRONMENT_SSGI) && defined(GLOBAL_DEBUG_GBUFFER_SSGI)
        finalDiffuse = max(0.0002, screenSpaceGlobalIllumination);
        finalSpecular = 0.0f;
        OutTextureColor[vector_uvInt] = preExposure * float4(finalDiffuse, LuminanceRec709(finalDiffuse));
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_SSR)
        finalDiffuse = 0.0f;
        finalSpecular = max(0.0002, screenSpaceReflections.rgb * screenSpaceReflections.a);
        OutTextureColor[vector_uvInt] = preExposure * float4(finalSpecular, 0.0f);
    #endif
}
