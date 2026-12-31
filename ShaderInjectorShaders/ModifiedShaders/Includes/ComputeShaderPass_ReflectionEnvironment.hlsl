//ComputeShaderPass_ReflectionEnvironment.hlsl

//|||||||||||||||||||||||||||||||||| CONFIGURATION - PROBE LEAK REDUCTION ||||||||||||||||||||||||||||||||||
//these three must stay ABOVE the ShaderIncludes.hlsl include: the probe library is compiled there.
//baked specular probe sampling weights each of the 8 surrounding baked probes by visibility to reduce light leaking through walls.
//disabling a test saves its per-probe cost but lets baked lighting leak more where probes sit behind geometry.

//the game does two checks to stop ambient light from leaking through walls, this skips the first one (distance check)
//ON: tiny bit less work, but light can leak into places that should be dark
//OFF: original game light leak protection
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
// #define PROBE_LEAK_REDUCTION_DISABLE_DISTANCE_CUBEMAPS

//the game does two checks to stop ambient light from leaking through walls, this skips the second one (wall geometry check)
//ON: slightly faster, but light can leak into places that should be dark
//OFF: original game light leak protection
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
// #define PROBE_LEAK_REDUCTION_DISABLE_OCCLUDER_TRIANGLES

//neighboring pixels split the work of finding the ambient light around them, instead of each one doing all of it (faster, same image)
//turn this off if square blocks appear in the lighting or reflections (seen on some AMD cards with older versions)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define PROBE_SEARCH_SHARED_BETWEEN_PIXELS

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"
#include "LibrarySSRSharp.hlsl"

//NOTE TO SELF: this is for the SSGI render pass variant
// [NO CONFIG]
//#define RENDER_PASS_VARIANT_REFLECTION_ENVIRONMENT_SSGI

//NOTE TO SELF: this is for the game's rare "wet surfaces" build of ReflectionEnvironmentCS (variant B)
//game shader D92687F243F8E359, only seen in some scenes (the start of the game). it is the second target of the
//GameVersion1005_ReflectionEnvironment package, whose fingerprint JSON defines this macro for that target only
//(same mechanism as the PostProcessFinal variants), so render passes on this package get a per-variant compile too.
//that build adds a thin water film on top of the regular pass: GBufferE.rgb is the film normal and the low nibble of GBufferE.a the water amount.
//where there is water and View_WetnessIntensity > 0 it shades the film with its own sharp probe/SSR reflection, the directional light
//(cascaded + static shadows) and the clustered local lights, then dims everything underneath (including the direct lighting already
//in the target) by the film transmittance.
//it also binds a different register layout (ForwardLightData cbuffer, blue noise, forward light buffers, shadow maps),
//so ONLY that package target may define this.
// [NO CONFIG]
//#define REFLECTION_ENVIRONMENT_VARIANT_WET_SURFACES

//||||||||||||||||||||||||||||||| CONFIGURATION - CAMERA LIGHT |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - CAMERA LIGHT |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - CAMERA LIGHT |||||||||||||||||||||||||||||||

//this is the default diffuse/irradiance global illumination the game does.
//they sample the regular baked GI irradiance volumes, and then also try to use the "cubemap reflections" resampling them for "irradiance" and combine the two together
//cool idea in theory... but doesn't really work that well in practice mostly because the cubemap reflection volumes they have scattered throughout the game world are really sparse
//not to mention in many areas this combination of the irradiance volume and the reflection probes leads to a loss of color and some accuracy, contrast is better though but ehh I think it's better to just sample the irradiance volume directly
//NOTE TO SELF: to improve on their original idea I think we should calculate an "influence distance" since technically the closer we get to a reflection probe the more accurate the irradiance is at that point (more so than the irradiance volume)

//this is the default diffuse/irradiance global illumination the game does
//they sample the baked GI, and then also try to use the "cubemap reflections" and combine the two together
//cool idea in theory... but doesn't really work that well in practice, in many areas this leads to a loss of color and accuracy
//contrast is better though but ehh I think it's better to just sample the baked GI directly (which is what you get with this off)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
// #define ORIGINAL_BAKED_GI_AND_REFLECTION_SAMPLING

//calculates a fresh "light source" that is placed right where the camera is (capcom style)
//this lights up the diffuse/specular in ambient areas, so dark places are easier to see
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Camera Ambient Light
#define CAMERA_AMBIENT_LIGHT

//(CAMERA_AMBIENT_LIGHT ONLY)
//how far out the camera light reaches, in cm units (100 = 1 meter)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 250000.0
// [CONFIG CATEGORY]: Lighting | Camera Ambient Light
#define CAMERA_AMBIENT_LIGHT_RANGE 250000.0

//(CAMERA_AMBIENT_LIGHT ONLY)
//how bright the camera light is (affects diffuse and specular)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting | Camera Ambient Light
#define CAMERA_AMBIENT_LIGHT_BRIGHTNESS 1.0

//(CAMERA_AMBIENT_LIGHT ONLY)
//how bright the camera light specular contribution is (affects specular/shine only)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG CATEGORY]: Lighting | Camera Ambient Light
#define CAMERA_AMBIENT_LIGHT_SPECULAR_BOOST 0.75

//(CAMERA_AMBIENT_LIGHT ONLY)
//makes sure that ambient occlusion is applied to the camera light so we retain shadowing details (otherwise things can look flat)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Camera Ambient Light
#define CAMERA_AMBIENT_LIGHT_APPLY_AO

//||||||||||||||||||||||||||||||| CONFIGURATION - STORM AMBIENT DARKENING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - STORM AMBIENT DARKENING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - STORM AMBIENT DARKENING |||||||||||||||||||||||||||||||

//(STORMS_ENABLE ONLY)
//makes everything on the ground darker when a storm is overhead, by blocking the light that would normally come from the sky
//screen space reflections, bounce light, lamps and the camera light are not affected
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define ENABLE_STORM_AMBIENT_DARKENING

//(ENABLE_STORM_AMBIENT_DARKENING ONLY)
//how dark it gets under a storm, 0 is no change, 0.5 is half as bright, 1 is no light from the sky at all
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.75
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Storms
#define STORM_AMBIENT_DARKENING 0.75

//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (DIFFUSE / IRRADIANCE) |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (DIFFUSE / IRRADIANCE) |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (DIFFUSE / IRRADIANCE) |||||||||||||||||||||||||||||||

//[DEBUG] disables the final global illumination irradiance/diffuse shading term (the soft ambient light)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
// #define DISABLE_IRRADIANCE

//controls how strong the AO (ambient occlusion) is in ambient light, use in tandem with SSAO_BRIGHTNESS
//ambient occlusion is the soft shadowing in corners, creases, and where objects touch
//HIGHER VALUES: more contrast, darker
//LOWER VALUES: less contrast, lighter
//NOTE: original game SSAO is much weaker than GT_VBAO, if you're flipping back and forth you'll need to readjust the values
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define SSAO_POWER 1.0

//controls how bright the AO (ambient occlusion) is in ambient light, use in tandem with SSAO_POWER
//HIGHER VALUES: brighter
//LOWER VALUES: darker
//NOTE: original game SSAO is much weaker than GT_VBAO, if you're flipping back and forth you'll need to readjust the values
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define SSAO_BRIGHTNESS 1.0

//control over how strong AO is on hair (0 = none, 1 = full)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define SSAO_HAIR_INTENSITY 0.5

//control over how strong AO is on eyes (0 = none, 1 = full)
//
//PERFORMANCE IMPACT: None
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
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 3.0
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_BOOST 5.0

//calculate a fresh specular highlight from the dominant direction of light from the SSGI
//this helps with adding back missing specular highlights that are more plausible/accurate to the surrounding environment
//OFF: bounce light only affects matte surfaces
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_SH_DOMINANT_SPECULAR

//(SSGI_SH_DOMINANT_SPECULAR ONLY)
//control for how strong the SSGI specular is on skin (0 = none, 1 = full), too high and skin can look oily
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_SH_DOMINANT_SPECULAR_CHARACTER_INTENSITY 0.0

//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (REFLECTION / RADIANCE) |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (REFLECTION / RADIANCE) |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (REFLECTION / RADIANCE) |||||||||||||||||||||||||||||||

//[DEBUG] disables the final global illumination radiance/reflection shading term (all of the reflections from baked lighting)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
// #define DISABLE_RADIANCE

//[DEBUG] disables the cubemap reflections (images that are stored ahead of time), so you only see the other reflections
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Baked Reflection Probes
// #define REFLECTIONS_DISABLE_CUBEMAP

//[DEBUG] disables the soft reflections that come from the baked ambient light
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
// #define REFLECTIONS_DISABLE_RADIANCE_VOLUME

//how much of its own color a cubemap reflection can keep on smooth surfaces
//HIGHER VALUES: keeps the original colors of the cubemap
//LOWER VALUES: reflections take on the color of the ambient light in the area, fits better but is less colorful
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.75
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Reflections | Baked Reflection Probes
#define RADIANCE_CUBEMAP_MAX_SATURATION 0.5

//surfaces smoother than this keep the reflection color that is set with RADIANCE_CUBEMAP_MAX_SATURATION (0 is a mirror, 1 is completely rough)
//HIGHER VALUES: more surfaces keep the original cubemap color
//LOWER VALUES: only the smoothest surfaces keep it
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.1
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Reflections | Baked Reflection Probes
#define RADIANCE_CUBEMAP_MAX_SATURATION_ROUGHNESS 0.15

//surfaces rougher than this get reflections that are fully tinted by the ambient light in the area (anything in between changes gradually)
//HIGHER VALUES: the change happens over more surfaces
//LOWER VALUES: more surfaces are fully tinted, slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Reflections | Baked Reflection Probes
#define RADIANCE_CUBEMAP_FULL_RADIANCE_TINT_ROUGHNESS 0.4

//gives specular highlights the color of the ambient light in the area, instead of the color of the cubemap reflection
//OFF: highlights can end up with a color that doesn't really fit the place you're in
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define RADIANCE_SPECULAR_HIGHLIGHT_FORCE_VOLUME_TINT

//(RADIANCE_SPECULAR_HIGHLIGHT_FORCE_VOLUME_TINT ONLY)
//how much the specular highlights take on the color of the ambient light, 0 is not at all and 1 is fully
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define RADIANCE_SPECULAR_HIGHLIGHT_VOLUME_TINT_STRENGTH 1.0

//this is an artistic tweak that darkens only rough cubemap-based reflections (not SSR reflections)
//this is because a significant amount of specular/light leak comes from these imprecise reflection sources
//so to mitigate that we go in and use the direct light buffer (which already has all direct light shading) and effectively derive a "non direct light" mask
//using that mask we darken rough reflections that are not in direct light of anything

//this is an artistic tweak that darkens only rough cubemap reflections (not SSR reflections) that are not in direct light of anything
//this is because a significant amount of specular/light leak comes from these imprecise reflections, and it makes things in shadow glow for no reason
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Baked Reflection Probes
#define SPECULAR_OCCLUSION_DIRECT_LIGHT_SHADOW

//(SPECULAR_OCCLUSION_DIRECT_LIGHT_SHADOW ONLY)
//how much do we darken the original cubemap reflections when they are not in direct light, 0 is not at all and 1 is fully
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.99
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Reflections | Baked Reflection Probes
#define SPECULAR_OCCLUSION_DIRECT_LIGHT_SHADOW_FACTOR 0.99

//this is mostly artistic, but this adds an additional highlight for character eyes that comes from the camera to give them an extra specular kick
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define SPECULAR_EYE_HIGHLIGHT

//(SPECULAR_EYE_HIGHLIGHT ONLY)
//how intense the specular highlight is for character eyes
//
//PERFORMANCE IMPACT: None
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

#if defined(REFLECTION_ENVIRONMENT_VARIANT_WET_SURFACES)
    //wet surfaces variant (B) binding table: the forward light data and blue noise push everything after t1 up
    TextureCube<float4> View_EnvironmentLightFallbackTexture      : register(t0);  //BC6_UFLOAT (has mips) 256x256
    Texture2D<float4>   View_PreIntegratedGF                      : register(t1);  //R16G16_UNORM (no mips)
    Texture3D<float4>   View_SpatiotemporalBlueNoiseVolumeTexture : register(t2);  //128x128x8
    Texture2D<float4>   View_ThinFilmTableTexture                 : register(t3);  //B8G8R8A8_TYPELESS (has mips) 32x32

    Buffer<int>    ForwardLightData_DirectionalLightStaticShadowDepthTileIndices : register(t4);
    Buffer<float2> ForwardLightData_DirectionalLightStaticShadowDepthRanges      : register(t5);
    Buffer<uint>   ForwardLightData_DirectionalLightStaticShadowLoadedTileData   : register(t6);
    Buffer<uint>   ForwardLightData_DirectionalLightStaticShadowDepthTileData    : register(t7);
    Buffer<float4> ForwardLightData_ForwardLocalLightBuffer                      : register(t8);
    Buffer<uint>   ForwardLightData_NumCulledLightsGrid                          : register(t9);
    Buffer<uint>   ForwardLightData_CulledLightDataGrid                          : register(t10);

    Texture2D<float4> GBufferATexture               : register(t11); //R10G10B10A2_UNORM (no mips)
    Texture2D<float4> GBufferBTexture               : register(t12); //B8G8R8A8_TYPELESS (no mips)
    Texture2D<float4> GBufferCTexture               : register(t13); //B8G8R8A8_TYPELESS (no mips)
    Texture2D<float4> GBufferDTexture               : register(t14); //B8G8R8A8_TYPELESS (no mips)
    Texture2D<float4> GBufferETexture               : register(t15); //B8G8R8A8_TYPELESS (no mips)
    Texture2D<float4> SceneDepthTexture             : register(t16); //D32S8_TYPELESS (no mips)
    Texture2D<float4> ScreenSpaceReflectionsTexture : register(t17); //R16G16B16A16_FLOAT (no mips)
    Texture2D<float4> AmbientOcclusionTexture       : register(t18); //R8_UNORM (no mips)
    Texture2D<float4> AmbiguousLightATexture        : register(t19); //B8G8R8A8_TYPELESS (no mips)
    Texture2D<float4> AmbiguousLightBTexture        : register(t20); //B8G8R8A8_TYPELESS (no mips)
    Texture2D<float4> EnvironmentIrradianceATexture : register(t21); //R16G16B16A16_FLOAT (no mips)
    Texture2D<float4> EnvironmentIrradianceBTexture : register(t22); //R16G16B16A16_FLOAT (no mips)

    Texture2D<float4> ShadowMaps[] : register(t0, space21); //directional cascades and local light shadow maps
#else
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
#endif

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
    //the SSGI render pass (RenderPasses/SSGI_Replacement) serves every variant of this package with one set of input registers,
    //so they sit past the last game SRV of both layouts (regular t0-t14, wet surfaces t0-t22) inside the game's t0-t63 table.
    //keep these in sync with the pass JSON inputs.
    Texture2D<float4> SSGISHColor0 : register(t23, space0);
    Texture2D<float4> SSGISHColor1 : register(t24, space0);
    Texture2D<float4> SSGISHOcclusion : register(t25, space0);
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

#if defined(REFLECTION_ENVIRONMENT_VARIANT_WET_SURFACES)
    //ForwardLightData takes b2 in the wet surfaces variant
    //[NO CONFIG]
    #define FF7REBIRTH_CBUFFER_PLE_SCENE_INFO_BINDING b3, space0
#else
    //[NO CONFIG]
    #define FF7REBIRTH_CBUFFER_PLE_SCENE_INFO_BINDING b2, space0
#endif

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_PLE_SCENE_INFO

//FIX: have to include the cbuffers manually here, can't include it 
#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

#if defined(REFLECTION_ENVIRONMENT_VARIANT_WET_SURFACES)
    //unreal's forward light data, layout taken from the variant's reflection (592 bytes)
    cbuffer ForwardLightData : register(b2, space0)
    {
        uint ForwardLightData_NumLocalLights : packoffset(c0.x);
        uint ForwardLightData_NumReflectionCaptures : packoffset(c0.y);
        uint ForwardLightData_HasDirectionalLight : packoffset(c0.z);
        uint ForwardLightData_NumGridCells : packoffset(c0.w);
        int3 ForwardLightData_CulledGridSize : packoffset(c1.x);
        uint ForwardLightData_MaxCulledLightsPerCell : packoffset(c1.w);
        uint ForwardLightData_LightGridPixelSizeShift : packoffset(c2.x);
        float3 ForwardLightData_LightGridZParams : packoffset(c3.x);
        float3 ForwardLightData_DirectionalLightColor : packoffset(c4.x);
        float3 ForwardLightData_DirectionalLightDirection : packoffset(c5.x);
        float3 ForwardLightData_DirectionalLightTangent : packoffset(c6.x);
        uint ForwardLightData_DirectionalLightLightContextBitField : packoffset(c6.w);
        float2 ForwardLightData_DirectionalLightDistanceFadeMAD : packoffset(c7.x);
        uint ForwardLightData_NumDirectionalLightCascades : packoffset(c7.z);
        float4 ForwardLightData_CascadeEndDepths : packoffset(c8.x);
        row_major float4x4 ForwardLightData_DirectionalLightWorldToShadowMatrix[4] : packoffset(c9.x);
        float4 ForwardLightData_DirectionalLightShadowmapMinMax[4] : packoffset(c25.x);
        float4 ForwardLightData_DirectionalLightShadowmapAtlasBufferSize : packoffset(c29.x);
        float ForwardLightData_DirectionalLightDepthBias : packoffset(c30.x);
        uint ForwardLightData_DirectionalLightUseStaticShadowing : packoffset(c30.y);
        uint ForwardLightData_SimpleLightsEndIndex : packoffset(c30.z);
        uint ForwardLightData_ClusteredDeferredSupportedEndIndex : packoffset(c30.w);
        int4 ForwardLightData_DirectionalLightStaticShadowDepthTileSize : packoffset(c31.x);
        int4 ForwardLightData_DirectionalLightStaticShadowDepthTileRange : packoffset(c32.x);
        row_major float4x4 ForwardLightData_DirectionalLightWorldToStaticShadow : packoffset(c33.x);
    };
#endif

//|||||||||||||||||||||||||||||||||| SPACE CONVERSIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SPACE CONVERSIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SPACE CONVERSIONS ||||||||||||||||||||||||||||||||||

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

        //float f0 = 0.0672154 - 0.0528935 * medium;
        //float2 gf = View_PreIntegratedGF.SampleLevel(View_SharedBilinearClampedSampler, float2(NoV, m.Roughness), 0.0).rg;
        //float sheen = saturate(gf.x * (0.5 + NoV * 0.315) * f0 + gf.y * (0.5 + NoV * 0.1) * min(f0 * 50.0, 1.0));
        //specularLobe = sheen;
        //diffuseLobe = baseWeight * (1.0 - sheen);
        //diffuseLobe /= MATH_PI;

        ///*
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

#if defined(REFLECTION_ENVIRONMENT_VARIANT_WET_SURFACES)

//||||||||||||||||||||||||||||||| WET SURFACES VARIANT: WATER FILM |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| WET SURFACES VARIANT: WATER FILM |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| WET SURFACES VARIANT: WATER FILM |||||||||||||||||||||||||||||||
//ported from the game's wet surfaces ReflectionEnvironmentCS (variant B). the constants are the game's own.
//the shadow and light helpers follow the same unreal forward data as PixelShaderPass_OceanA.hlsl.

//dielectric F0 of the water film (about IOR 1.33)
static const float WET_FILM_F0 = 0.0203731842f;

//the film's fixed GGX alpha (roughness 0.04) and alpha squared
static const float WET_FILM_ALPHA = 0.0016f;
static const float WET_FILM_ALPHA2 = 2.56e-6f;

static const uint WET_FILM_LOCAL_LIGHT_SIMPLE_PATH_BIT = 0x00004000u;
static const uint WET_FILM_LOCAL_LIGHT_SHADOW_BIT = 0x00020000u;

//analytic fit of the GGX directional albedo at the film's fixed roughness
float WetFilmDirectionalAlbedo(float NoX)
{
    return max(1.0e-6f, 1.0f - saturate((0.04f * NoX + 0.0266916f) / (NoX + 0.466495f) * exp2(-116.096405f * NoX)));
}

//multiple scattering energy compensation for the film's specular lobe
float WetFilmEnergyCompensation(float NoX)
{
    float albedo = WetFilmDirectionalAlbedo(NoX);
    return 1.0f + WET_FILM_F0 * (1.0f - albedo) / albedo;
}

//schlick at the film F0, tinted by the same thin film interference table the base material uses (GBufferD.xy)
float3 WetFilmFresnel(float VoH, float4 customData)
{
    float3 thinFilm = View_ThinFilmTableTexture.SampleLevel(View_SharedBilinearClampedSampler, float2(VoH, customData.x), 0.0f).rgb - 0.5f;
    float film = saturate(customData.x * 128.0f) * 2.5f * saturate(customData.y);
    return saturate(WET_FILM_F0 + (1.0f - WET_FILM_F0) * Pow5(1.0f - VoH) + thinFilm * (WET_FILM_F0 * film));
}

float WetFilmDistribution(float NoH, float alpha2)
{
    float denominator = NoH * NoH * (alpha2 - 1.0f) + 1.0f;
    return alpha2 * MATH_PI_INV / (denominator * denominator);
}

//smith joint approximation at the film alpha
float WetFilmVisibility(float NoL, float absNoV)
{
    float joint = 2.0f * NoL * absNoV;
    return 0.5f / ((absNoV + NoL - joint) * WET_FILM_ALPHA + joint);
}

//---------------------------------------- shadows

float WetFilmSignedUnit(float value)
{
    return (float)((int)(value > 0.0f) - (int)(value < 0.0f));
}

float2 WetFilmSafeNormalize2(float2 value)
{
    float lengthSquared = dot(value, value);
    return lengthSquared < 1.0e-24f ? 0.0f : value * rsqrt(lengthSquared);
}

//ddx_fine/ddy_fine rebuilt from quad lane reads. the game's shader uses real derivatives (cs_6_6), but the injector
//compiles compute shaders with the profile from ShaderInjector.ini (currently cs_6_0), where derivatives in a compute
//shader fail validation. quad reads are SM 6.0 and give the same 2x2 lane quad differences the hardware derivatives do.
float3 WetFilmQuadDdxFine(float3 value)
{
    float3 neighbor = QuadReadAcrossX(value);
    return (WaveGetLaneIndex() & 1u) ? value - neighbor : neighbor - value;
}

float3 WetFilmQuadDdyFine(float3 value)
{
    float3 neighbor = QuadReadAcrossY(value);
    return (WaveGetLaneIndex() & 2u) ? value - neighbor : neighbor - value;
}

//(shadow U, shadow V, receiver depth) as a screen space plane: orients the stochastic PCF footprint
float3 WetFilmShadowReceiverPlaneNormal(float2 shadowUv, float receiverDepth)
{
    float3 shadowPlane = float3(shadowUv, receiverDepth);
    float3 receiverPlaneNormal = cross(WetFilmQuadDdxFine(shadowPlane), WetFilmQuadDdyFine(shadowPlane));

    //a quad neighbor outside this branch (no wet film, other cascade path) reads back undefined data:
    //fall back to an unoriented footprint rather than let it reach the shadow as NaN.
    return all(isfinite(receiverPlaneNormal)) ? receiverPlaneNormal : 0.0f;
}

float4 WetFilmCompareShadowDepths(float4 shadowDepths, float receiverDepth)
{
    return saturate((shadowDepths - receiverDepth + 1.0f / 65535.0f) * 65535.0f + 1.0f);
}

//unreal's gathered 3x3 PCF: four GatherRed footprints, edge texels weighted by the sub texel position
float WetFilmFilterGatheredShadow3x3(float2 texelFraction, float4 upperLeft, float4 upperRight, float4 lowerLeft, float4 lowerRight)
{
    float4 rows;
    rows.x = upperLeft.w * (1.0f - texelFraction.x) + upperLeft.z + upperRight.w + upperRight.z * texelFraction.x;
    rows.y = upperLeft.x * (1.0f - texelFraction.x) + upperLeft.y + upperRight.x + upperRight.y * texelFraction.x;
    rows.z = lowerLeft.w * (1.0f - texelFraction.x) + lowerLeft.z + lowerRight.w + lowerRight.z * texelFraction.x;
    rows.w = lowerLeft.x * (1.0f - texelFraction.x) + lowerLeft.y + lowerRight.x + lowerRight.y * texelFraction.x;
    return dot(rows, float4(1.0f - texelFraction.y, 1.0f, 1.0f, texelFraction.y)) * (1.0f / 9.0f);
}

//shared gathered PCF for the cascades and the local light shadow maps.
//cascades treat depths above 0.99 as unwritten (lit); local light maps do not.
float WetFilmGatheredShadow(int shadowMapIndex, float2 shadowUv, float receiverDepth, float2 shadowSize, float2 shadowInvSize, float4 blueNoise, bool skipUnwritten)
{
    float3 receiverPlaneNormal = WetFilmShadowReceiverPlaneNormal(shadowUv, receiverDepth);
    float2 filterDirection = WetFilmSafeNormalize2(-receiverPlaneNormal.xy);

    float centeredNoiseY = blueNoise.y - 0.5f;
    float shiftedNoiseX = blueNoise.x + 0.5f;
    float2 jitteredTexel = shadowUv * shadowSize + float2(
        filterDirection.y * centeredNoiseY + filterDirection.x * shiftedNoiseX,
        filterDirection.x * centeredNoiseY + filterDirection.y * shiftedNoiseX);

    float2 continuousTexel = jitteredTexel - 0.5f;
    float2 baseTexel = trunc(continuousTexel);
    float2 texelFraction = continuousTexel - baseTexel;
    float2 gatherUv = baseTexel * shadowInvSize;

    Texture2D<float4> shadowMap = ShadowMaps[NonUniformResourceIndex(shadowMapIndex)];
    float4 depthsUL = shadowMap.GatherRed(View_SharedPointClampedSampler, gatherUv, int2(0, 0));
    float4 depthsUR = shadowMap.GatherRed(View_SharedPointClampedSampler, gatherUv, int2(2, 0));
    float4 depthsLL = shadowMap.GatherRed(View_SharedPointClampedSampler, gatherUv, int2(0, 2));
    float4 depthsLR = shadowMap.GatherRed(View_SharedPointClampedSampler, gatherUv, int2(2, 2));

    float4 upperLeft = WetFilmCompareShadowDepths(depthsUL, receiverDepth);
    float4 upperRight = WetFilmCompareShadowDepths(depthsUR, receiverDepth);
    float4 lowerLeft = WetFilmCompareShadowDepths(depthsLL, receiverDepth);
    float4 lowerRight = WetFilmCompareShadowDepths(depthsLR, receiverDepth);

    if (skipUnwritten)
    {
        upperLeft = select(depthsUL > 0.99f, 1.0f, upperLeft);
        upperRight = select(depthsUR > 0.99f, 1.0f, upperRight);
        lowerLeft = select(depthsLL > 0.99f, 1.0f, lowerLeft);
        lowerRight = select(depthsLR > 0.99f, 1.0f, lowerRight);
    }

    return WetFilmFilterGatheredShadow3x3(texelFraction, upperLeft, upperRight, lowerLeft, lowerRight);
}

//tiled 16 bit static shadow map of the directional light
float WetFilmStaticDirectionalShadow(float3 worldPosition, float4 blueNoise)
{
    if (ForwardLightData_DirectionalLightUseStaticShadowing == 0u)
        return 1.0f;

    float4 shadowPosition = mul(float4(worldPosition, 1.0f), ForwardLightData_DirectionalLightWorldToStaticShadow);
    float2 shadowUv = shadowPosition.xy / shadowPosition.w;
    float receiverDepth = shadowPosition.z;

    int2 baseTile = int2((int)floor(shadowUv.x), (int)-floor(shadowUv.y));
    int4 tileRange = ForwardLightData_DirectionalLightStaticShadowDepthTileRange;

    if (!(all(baseTile >= tileRange.xy) && all(baseTile < tileRange.zw)))
        return 1.0f;

    float3 receiverPlaneNormal = WetFilmShadowReceiverPlaneNormal(shadowUv, receiverDepth);
    float inverseJacobian = rcp(max(abs(receiverPlaneNormal.z), length(receiverPlaneNormal) * 0.1f));
    float planeOrientation = WetFilmSignedUnit(receiverPlaneNormal.z);
    float2 filterDirection = WetFilmSafeNormalize2(-receiverPlaneNormal.xy);

    float centeredNoiseY = blueNoise.y - 0.5f;
    float2 stochasticOffset = float2(
        (filterDirection.y * centeredNoiseY + filterDirection.x * blueNoise.x) * 2.0f + filterDirection.x * 0.5f,
        (filterDirection.y * blueNoise.x + filterDirection.x * centeredNoiseY) * 2.0f + filterDirection.y * 0.5f);

    float2 subTilePosition = stochasticOffset + frac(shadowUv) * 256.0f;
    float2 subTileCenterDelta = floor(subTilePosition) + 0.5f - subTilePosition;
    float2 receiverDepthPerSubTexel = receiverPlaneNormal.xy * (256.0f * inverseJacobian * planeOrientation);
    float receiverPlaneOffset = dot(subTileCenterDelta, receiverDepthPerSubTexel);

    float2 samplePosition = shadowUv + stochasticOffset * (1.0f / 256.0f);
    int2 sampleTile = int2((int)floor(samplePosition.x), (int)-floor(samplePosition.y));
    float2 sampleFraction = frac(samplePosition);

    uint tileGridWidth = (uint)(tileRange.z - tileRange.x);
    uint linearTileIndex = ((uint)sampleTile.y - (uint)tileRange.y) * tileGridWidth + ((uint)sampleTile.x - (uint)tileRange.x);

    uint loadedWord = ForwardLightData_DirectionalLightStaticShadowLoadedTileData.Load(linearTileIndex >> 5);

    if ((loadedWord & (1u << (linearTileIndex & 31u))) == 0u)
        return 1.0f;

    int physicalTileIndex = ForwardLightData_DirectionalLightStaticShadowDepthTileIndices.Load(linearTileIndex);

    if (physicalTileIndex < 0)
        return 1.0f;

    uint texelX = (uint)floor(sampleFraction.x * 256.0f);
    uint texelY = (uint)floor(sampleFraction.y * 256.0f);
    uint packedTexelAddress = ((uint)physicalTileIndex << 16) + (texelY << 8) + texelX;
    uint packedDepthPair = ForwardLightData_DirectionalLightStaticShadowDepthTileData.Load(packedTexelAddress >> 1);
    uint encodedDepth = ((packedTexelAddress & 1u) == 0u ? packedDepthPair : (packedDepthPair >> 16)) & 65535u;
    float normalizedDepth = (float)encodedDepth * (1.0f / 65535.0f);

    if (normalizedDepth == 1.0f)
        return 1.0f;

    float2 depthRange = ForwardLightData_DirectionalLightStaticShadowDepthRanges.Load(physicalTileIndex);
    float decodedShadowDepth = depthRange.x + depthRange.y * normalizedDepth;
    float receiverPlaneCorrection = min(abs(receiverPlaneOffset), rcp(depthRange.y) * 10.0f) * WetFilmSignedUnit(receiverPlaneOffset);

    return saturate((decodedShadowDepth - receiverDepth + 1.0f / 65535.0f + receiverPlaneCorrection) * 65535.0f + 1.0f);
}

//cascaded shadow if the pixel is inside a cascade, the static shadow map otherwise
float WetFilmDirectionalShadow(float3 worldPosition, float sceneDepth, float4 blueNoise)
{
    uint cascadeCount = min(ForwardLightData_NumDirectionalLightCascades, 4u);
    uint cascadeIndex = cascadeCount;

    [loop]
    for (uint candidate = 0u; candidate < cascadeCount; ++candidate)
    {
        if (sceneDepth < ForwardLightData_CascadeEndDepths[candidate])
        {
            cascadeIndex = candidate;
            break;
        }
    }

    if (cascadeIndex < cascadeCount)
    {
        float4 shadowPosition = mul(float4(worldPosition, 1.0f), ForwardLightData_DirectionalLightWorldToShadowMatrix[cascadeIndex]);
        float2 shadowUv = shadowPosition.xy / shadowPosition.w;
        float4 uvBounds = ForwardLightData_DirectionalLightShadowmapMinMax[cascadeIndex];

        if (all(shadowUv >= uvBounds.xy) && all(shadowUv <= uvBounds.zw))
        {
            float4 atlasSize = ForwardLightData_DirectionalLightShadowmapAtlasBufferSize;
            return WetFilmGatheredShadow((int)cascadeIndex, shadowUv, shadowPosition.z, atlasSize.xy, atlasSize.zw, blueNoise, true);
        }
    }

    return WetFilmStaticDirectionalShadow(worldPosition, blueNoise);
}

//picks the fog/light context whose region the camera ray crosses, stochastically by crossing length.
//-1 means no context multiplier.
int WetFilmSelectLightContext(float3 cameraRayDirection, float randomValue)
{
    uint contextCount = (uint)View_NumberOfFogContext;
    int fallbackContext = contextCount != 1u ? -1 : 0;

    if (contextCount <= 1u)
        return fallbackContext;

    float weights[4] = { 0.0f, 0.0f, 0.0f, 0.0f };

    [unroll]
    for (uint contextIndex = 0u; contextIndex < 4u; ++contextIndex)
    {
        if (contextIndex >= contextCount)
            continue;

        float4 sphere = View_FogContextRegionContext[contextIndex];
        float3 cameraToCenter = sphere.xyz - View_WorldCameraOrigin;
        float projectedCenter = dot(cameraToCenter, cameraRayDirection);
        float sphereEquation = dot(cameraToCenter, cameraToCenter) - sphere.w * sphere.w;
        float discriminant = projectedCenter * projectedCenter - sphereEquation;

        if (sphereEquation < 0.0f && discriminant >= 0.0f)
        {
            float root = sqrt(discriminant);
            weights[contextIndex] = min(abs(projectedCenter + root), abs(projectedCenter - root));
        }
    }

    float target = randomValue * 0.9999f * (weights[0] + weights[1] + weights[2] + weights[3]);
    float cumulativeWeight = 0.0f;

    [unroll]
    for (uint selection = 0u; selection < 4u; ++selection)
    {
        cumulativeWeight += weights[selection];

        if (cumulativeWeight > target)
            return (int)selection;
    }

    return fallbackContext;
}

//---------------------------------------- lights

float3 WetFilmDirectionalLight(float3 worldPosition, float sceneDepth, float3 waterNormal, float3 V, float4 customData, uint packedFlags, float4 blueNoise)
{
    if (ForwardLightData_HasDirectionalLight == 0u)
        return 0.0f;

    float shadow = WetFilmDirectionalShadow(worldPosition, sceneDepth, blueNoise);

    float lightWeight = ((packedFlags & 32u) != 0u) ? View_LightModifierDirectionalLight : 1.0f;
    int lightContext = WetFilmSelectLightContext(-V, blueNoise.x);

    if (lightContext != -1)
        lightWeight *= View_FogContextLightContext[lightContext].x;

    if (lightWeight <= 0.0f)
        return 0.0f;

    //shadows fade out with distance
    float distanceFade = saturate(sceneDepth * ForwardLightData_DirectionalLightDistanceFadeMAD.x + ForwardLightData_DirectionalLightDistanceFadeMAD.y);
    shadow = shadow + (1.0f - shadow) * distanceFade * distanceFade;

    if (shadow <= 0.0f)
        return 0.0f;

    float3 L = ForwardLightData_DirectionalLightDirection;
    float NoLRaw = dot(waterNormal, L);
    float NoL = max(0.0f, NoLRaw);
    float NoV = dot(waterNormal, V);
    float VoL = dot(V, L);
    float inverseHalfLength = rsqrt(max(1.0e-5f, 2.0f * VoL + 2.0f));
    float NoH = saturate((NoV + NoLRaw) * inverseHalfLength);
    float VoH = max(1.0e-5f, min((VoL + 1.0f) * inverseHalfLength, 1.0f));
    float absNoV = max(1.0e-5f, abs(NoV));

    float specular = WetFilmDistribution(NoH, WET_FILM_ALPHA2) * NoL * WetFilmVisibility(NoL, absNoV);
    float horizonClamp = min(shadow, Square(saturate(NoL * 1000.0f)));

    return lightWeight * ForwardLightData_DirectionalLightColor * specular * WetFilmFresnel(VoH, customData) * horizonClamp * WetFilmEnergyCompensation(NoL);
}

float WetFilmLocalLightShadow(uint baseIndex, float3 worldPosition, float4 blueNoise)
{
    float4 uvBounds = ForwardLightData_ForwardLocalLightBuffer.Load(baseIndex + 6u);
    int shadowMapIndex = asint(ForwardLightData_ForwardLocalLightBuffer.Load(baseIndex + 7u).x);
    float4x4 worldToShadow = float4x4(
        ForwardLightData_ForwardLocalLightBuffer.Load(baseIndex + 8u),
        ForwardLightData_ForwardLocalLightBuffer.Load(baseIndex + 9u),
        ForwardLightData_ForwardLocalLightBuffer.Load(baseIndex + 10u),
        ForwardLightData_ForwardLocalLightBuffer.Load(baseIndex + 11u));

    float4 shadowPosition = mul(float4(worldPosition, 1.0f), worldToShadow);
    float2 shadowUv = shadowPosition.xy / shadowPosition.w;

    if (!(all(shadowUv >= uvBounds.xy) && all(shadowUv <= uvBounds.zw)))
        return 1.0f;

    uint shadowWidth, shadowHeight, shadowMipCount;
    ShadowMaps[NonUniformResourceIndex(shadowMapIndex)].GetDimensions(0, shadowWidth, shadowHeight, shadowMipCount);
    float2 shadowSize = float2(shadowWidth, shadowHeight);

    return WetFilmGatheredShadow(shadowMapIndex, shadowUv, shadowPosition.z, shadowSize, rcp(shadowSize), blueNoise, false);
}

//one clustered local light on the water film
float3 WetFilmLocalLight(uint lightIndex, float3 worldPosition, float3 waterNormal, float3 V, float4 customData, float4 blueNoise)
{
    uint baseIndex = lightIndex * 12u;
    float4 positionAndInvRadius = ForwardLightData_ForwardLocalLightBuffer.Load(baseIndex + 0u);
    float3 color = ForwardLightData_ForwardLocalLightBuffer.Load(baseIndex + 1u).rgb;
    float4 directionAndFlags = ForwardLightData_ForwardLocalLightBuffer.Load(baseIndex + 2u);
    float2 spotAngles = ForwardLightData_ForwardLocalLightBuffer.Load(baseIndex + 3u).xy;
    float2 sourceShape = ForwardLightData_ForwardLocalLightBuffer.Load(baseIndex + 5u).xy;
    uint flags = asuint(directionAndFlags.w);
    float sourceRadius = sourceShape.x;
    float sourceLength = sourceShape.y;

    float3 toLight = positionAndInvRadius.xyz - worldPosition;
    float distanceSquared = dot(toLight, toLight);
    float normalizedDistanceSquared = Square(positionAndInvRadius.w) * distanceSquared;

    //---------------------------------------- simple lights (no shadow, no fresnel)
    if ((flags & WET_FILM_LOCAL_LIGHT_SIMPLE_PATH_BIT) != 0u)
    {
        float x2 = normalizedDistanceSquared * normalizedDistanceSquared;
        float x4 = x2 * x2;
        float s = saturate(1.0f - x4 * x4);
        float s2 = s * s;
        float s4 = s2 * s2;
        float simpleAttenuation = s4 * s4;

        if (simpleAttenuation <= 0.0f)
            return 0.0f;

        float3 R = reflect(-V, waterNormal);
        float3 L0;
        float3 L1;
        float3 specularL;
        float inverseDistanceSquared;

        if (sourceLength == 0.0f)
        {
            float3 L = distanceSquared > 1.0e-4f ? toLight * rsqrt(distanceSquared) : 0.0f;
            inverseDistanceSquared = rcp(max(1.0e-4f, max(1.0f, distanceSquared)));
            L0 = L;
            L1 = L;
            specularL = L;
        }
        else
        {
            //capsule light: the two segment ends for diffuse style NoL, the closest point to the reflection ray for the highlight
            float3 halfAxis = directionAndFlags.xyz * (sourceLength * 0.5f);
            float3 P0 = toLight - halfAxis;
            float3 P1 = toLight + halfAxis;
            float inverseLength0 = rsqrt(max(1.0e-5f, dot(P0, P0)));
            float inverseLength1 = rsqrt(max(1.0e-5f, dot(P1, P1)));
            float inverseLengthProduct = inverseLength0 * inverseLength1;
            L0 = P0 * inverseLength0;
            L1 = P1 * inverseLength1;
            inverseDistanceSquared = inverseLengthProduct / max(1.0e-4f, max(inverseLengthProduct, dot(P0, P1) * 0.5f * inverseLengthProduct + 0.5f));

            float3 segment = halfAxis * 2.0f;
            float segmentLengthSquared = dot(segment, segment);
            specularL = P0;

            if (segmentLengthSquared > 1.0e-4f)
            {
                float RoS = dot(R, segment);
                float t = saturate(dot(P0, R * RoS - segment) / (segmentLengthSquared - RoS * RoS));
                specularL = normalize(P0 + segment * t);
            }
        }

        float sphereFactor = Square(sourceRadius) * inverseDistanceSquared;
        float NoL = max(0.0f, ((dot(waterNormal, L0) + dot(waterNormal, L1)) * 0.5f + sphereFactor) / Square(sphereFactor + 1.0f));

        float3 H = normalize(specularL + V);
        float VoH = dot(V, H);
        float NoH = saturate(dot(waterNormal, H));

        //widen the lobe by the source's angular size, then renormalize for the line length
        float sourceAngle = saturate((1.0f - WET_FILM_ALPHA) * sourceRadius * sqrt(inverseDistanceSquared));
        float alpha2 = saturate(sourceAngle * 0.25f * (sourceAngle + 3.0f * WET_FILM_ALPHA) / max(1.0e-4f, VoH) + WET_FILM_ALPHA2);
        float lineNormalization = 1.0f;
        float endCos = saturate(dot(L0, L1));

        if (endCos < 1.0f)
        {
            float halfTan = sqrt(saturate((1.0f - endCos) / (endCos + 1.0f)));
            lineNormalization = alpha2 / saturate(0.25f * halfTan * (halfTan + 3.0f * sqrt(alpha2)) + alpha2);
        }

        float simpleSpecular = NoL * WetFilmDistribution(NoH, alpha2) * lineNormalization;
        return simpleAttenuation * color * inverseDistanceSquared * simpleSpecular;
    }

    //---------------------------------------- regular lights
    bool hasShadow = (flags & WET_FILM_LOCAL_LIGHT_SHADOW_BIT) != 0u;
    float shadow = hasShadow ? WetFilmLocalLightShadow(baseIndex, worldPosition, blueNoise) : 1.0f;

    float3 L = distanceSquared > 1.0e-4f ? toLight * rsqrt(distanceSquared) : 0.0f;
    float attenuation = Square(saturate(1.0f - Square(normalizedDistanceSquared))) * (distanceSquared >= Square(sourceRadius) ? 1.0f : 0.0f);

    if (spotAngles.x > -2.0f)
        attenuation *= Square(saturate((dot(L, directionAndFlags.xyz) - spotAngles.x) * spotAngles.y));

    if (attenuation <= 0.0f || (hasShadow && shadow <= 0.0f))
        return 0.0f;

    float clampedDistanceSquared = max(1.0e-4f, max(1.0f, distanceSquared));
    float inverseDistanceSquared = rcp(clampedDistanceSquared);
    float NoLRaw = dot(waterNormal, L);
    float NoL = NoLRaw;

    //sphere source: horizon handling of the lit cap
    if (sourceRadius > 0.0f)
    {
        float sinAlpha = sqrt(saturate(Square(sourceRadius) * inverseDistanceSquared));

        if (sinAlpha > max(1.0e-5f, NoLRaw))
            NoL = Square(max(-sinAlpha, NoLRaw) + sinAlpha) * (0.25f / sinAlpha);
    }

    NoL = max(0.0f, NoL);

    float sourceAngle = saturate((1.0f - WET_FILM_ALPHA) * sourceRadius * rsqrt(clampedDistanceSquared));
    float NoV = dot(waterNormal, V);
    float VoL = dot(V, L);
    float adjustedNoL = NoLRaw;
    float adjustedVoL = VoL;
    float NoH = 1.0f;
    float VoH = abs(NoV);
    bool alignedWithSource = false;

    //sphere source: bend L toward the reflection ray, inside the source cone the highlight peaks
    if (sourceAngle > 0.0f)
    {
        float sourceCos = sqrt(max(0.0f, 1.0f - sourceAngle * sourceAngle));
        float RoL = 2.0f * NoLRaw * NoV - VoL;

        if (!(RoL >= sourceCos))
        {
            float sourceScale = sourceAngle * rsqrt(max(1.0e-5f, 1.0f - RoL * RoL));
            adjustedNoL = sourceScale * (NoV - RoL * NoLRaw) + sourceCos * NoLRaw;
            adjustedVoL = sourceScale * ((2.0f * NoV * NoV - 1.0f) - RoL * VoL) + sourceCos * VoL;
        }
        else
        {
            alignedWithSource = true;
        }
    }

    if (!alignedWithSource)
    {
        float inverseHalfLength = rsqrt(max(1.0e-5f, 2.0f * adjustedVoL + 2.0f));
        NoH = saturate(inverseHalfLength * (adjustedNoL + NoV));
        VoH = min(inverseHalfLength * (adjustedVoL + 1.0f), 1.0f);
    }

    VoH = max(1.0e-5f, VoH);
    float absNoV = max(1.0e-5f, abs(NoV));
    float energyNormalization = sourceAngle > 0.0f ? WET_FILM_ALPHA2 / (sourceAngle * 0.25f * (sourceAngle + 3.0f * WET_FILM_ALPHA) / VoH + WET_FILM_ALPHA2) : 1.0f;

    float specular = energyNormalization * NoL * WetFilmDistribution(NoH, WET_FILM_ALPHA2) * WetFilmVisibility(NoL, absNoV);
    float horizonClamp = min(shadow, Square(saturate(NoL * 1000.0f)));

    return attenuation * color * inverseDistanceSquared * specular * WetFilmFresnel(VoH, customData) * horizonClamp * WetFilmEnergyCompensation(NoL);
}

//all clustered local lights of the pixel's light grid cell
float3 WetFilmLocalLights(uint2 viewPixel, float sceneDepth, float3 worldPosition, float3 waterNormal, float3 V, float4 customData, float4 blueNoise)
{
    uint2 gridPixel = viewPixel >> ForwardLightData_LightGridPixelSizeShift;
    float3 zParams = ForwardLightData_LightGridZParams;
    uint zSlice = min((uint)max(0.0f, log2(sceneDepth * zParams.x + zParams.y) * zParams.z), (uint)(ForwardLightData_CulledGridSize.z - 1));
    uint gridCell = (zSlice * (uint)ForwardLightData_CulledGridSize.y + gridPixel.y) * (uint)ForwardLightData_CulledGridSize.x + gridPixel.x;

    uint lightCount = min(ForwardLightData_NumCulledLightsGrid.Load(gridCell * 2u), ForwardLightData_NumLocalLights);
    uint lightDataStart = ForwardLightData_NumCulledLightsGrid.Load(gridCell * 2u + 1u);

    float3 lighting = 0.0f;

    [loop]
    for (uint lightOffset = 0u; lightOffset < lightCount; ++lightOffset)
    {
        uint lightIndex = ForwardLightData_CulledLightDataGrid.Load(lightDataStart + lightOffset);
        lighting += WetFilmLocalLight(lightIndex, worldPosition, waterNormal, V, customData, blueNoise);
    }

    return lighting;
}

#endif //REFLECTION_ENVIRONMENT_VARIANT_WET_SURFACES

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

        #if defined(SSR_SHARP)
            //the sharp SSR already faded its coverage by roughness and ray distance, so it is used as it is.
            //false when another SSR wrote the buffer (the filtered SSR passes), that is handled exactly like without SSR_SHARP.
            bool ssrIsSharp = IsSSRSharpMark(ScreenSpaceReflectionsTexture.Load(int3((int2)View_ViewRectMin.xy, 0)));
        #endif

        #if defined(SSR_SOFT_COVERAGE_ALPHA)
            // The filtered 1.0.0.5 SSR buffer now stores continuous coverage.
            // The legacy multiplier would turn every nonzero tap back into a
            // hard 1.0 after saturation and erase its soft edge.
            screenSpaceReflections.a = saturate(screenSpaceReflections.a);
        #elif defined(SSR_SHARP)
            screenSpaceReflections.a *= ssrIsSharp ? 1.0f : GLOBAL_SSR_CONTRIBUTION_MULTIPLIER;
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
    {
        accumulatedAmbientOcclusion = lerp(1.0f, accumulatedAmbientOcclusion, SSAO_EYE_INTENSITY);
    }

    //quick fix for some users complaining about thick hairy characters like cait sith/red/moogle where they appear grey
    if (gbufferData.ShadingModelID == SHADINGMODELID_HAIR)
        accumulatedAmbientOcclusion = lerp(1.0f, accumulatedAmbientOcclusion, SSAO_HAIR_INTENSITY);

    //quick fix for some users complaining about thick hairy characters like cait sith/red/moogle where they appear grey
    if (gbufferData.ShadingModelID == SHADINGMODELID_CLOTH)
        accumulatedAmbientOcclusion = lerp(1.0f, accumulatedAmbientOcclusion, GLOBAL_SHADING_CAIT_RED_AMBIENT_OCCLUSION_CONTRIBUTION_FIX);

	//apply material AO
    if (gbufferData.ShadingModelID == SHADINGMODELID_EYE)
        //materialAmbientOcclusion *= 1.0f - gbufferData.GBufferC.a; //NOTE TO SELF: keep this change or catalyst will murder you, this helps make the eyes not stand out as much as they normally would with it off 
        materialAmbientOcclusion *= lerp(1.0f, 1.0f - gbufferData.GBufferC.a, 0.75);
        //materialAmbientOcclusion = 1.0f; //DON'T DO THIS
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

    //attempts at bringing back a wee bit of specularity, namely using our calculated dominant direction highlights from sample GI
    //specularOcclusion = lerp(specularOcclusion, 1.0f, saturate(radianceVolume.a));
    //specularOcclusion = lerp(specularOcclusion, 1.0f, saturate(radianceVolume.a) * accumulatedAmbientOcclusion);
    specularOcclusion = lerp(specularOcclusion, 1.0f, saturate(radianceVolume.a) * accumulatedAmbientOcclusion * (1.0f - gbufferData.Roughness));

    //|||||||||||||||||||||||||||||||||| GET REFLECTION CUBEMAPS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| GET REFLECTION CUBEMAPS ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| GET REFLECTION CUBEMAPS ||||||||||||||||||||||||||||||||||

    //optimization: find out first whether this sample can reach the image at all. two cases throw it away completely:
    // - rough surfaces with a valid radiance volume. in the blend further down the cubemap luminance cancels out
    //   (target * volume / cubemap = volume), the roughness blend selects the volume, and the chromaticity control has no
    //   cubemap color left. only smoother surfaces keep some of the cubemap's color.
    // - pixels that SSR covers completely, as long as the diffuse part comes from the irradiance volume.
    //the original blend uses every cubemap term, so it always needs the sample.
    bool environmentReachesImage = true;

    #if !defined(ORIGINAL_BAKED_GI_AND_REFLECTION_SAMPLING)
        if (irradianceVolume.a != 0.0)
        {
            bool volumeReplacesCubemap = saturate((gbufferData.Roughness - 0.35f) * 3.5f) >= 1.0f &&
                saturate(gbufferData.Roughness) >= max(RADIANCE_CUBEMAP_MAX_SATURATION_ROUGHNESS, RADIANCE_CUBEMAP_FULL_RADIANCE_TINT_ROUGHNESS);

            environmentReachesImage = !volumeReplacesCubemap;

            #if !defined(GLOBAL_DISABLE_SSR)
                environmentReachesImage = environmentReachesImage && saturate(screenSpaceReflections.a) < 1.0f;
            #endif
        }
    #endif

    ProbeSelection probeSelection = (ProbeSelection)0;
    EnvironmentSamples environment = (EnvironmentSamples)0;

    #if defined(REFLECTION_ENVIRONMENT_VARIANT_WET_SURFACES)
        //the water film samples the probes again along its own mirror direction, so the search result is needed either way.
        bool probeSearchNeeded = environmentReachesImage || ((uint)round(saturate(gbufferData.GBufferE.a) * 255.0f) & 15u) != 0u;
    #else
        bool probeSearchNeeded = environmentReachesImage;
    #endif

    [branch]
    if (probeSearchNeeded)
    {
        probeSelection = FindProbeBound(
            vector_worldPosition,
            NumPrecomputedLightEnvironments,
            PLESceneInfo_PLEPositions,
            PrecomputedLightProbeBoundsInfoSRVs,
            PrecomputedLightProbeBoundsIndicesSRVs,
            false);
    }

    //BLOCK FIX (AMD): sample one probe environment at a time, with the sampling done INSIDE the loop.
    //the old loop broke out first and sampled afterwards. nothing used its result, so DXC deleted it and the probe descriptors
    //were indexed with a different value per pixel. that is the suspected cause of the pixel blocks reported on AMD cards.
    //batching on the environment alone is enough: the bound only indexes elements inside a buffer, and pixels without a valid
    //bound (or environment) take the fallback cubemap inside the sampling function.
    //keep the two identical tests and sample with batchSelection. with a "done" flag, a bool for the test, or a break next to
    //the sampling, DXC moves the sampling back out of the loop in some variants.
    [branch]
    if (environmentReachesImage)
    {
        [allow_uav_condition]
        [loop]
        for (;;)
        {
            ProbeSelection batchSelection = probeSelection;
            batchSelection.Environment = WaveReadLaneFirst(probeSelection.Environment);

            if (batchSelection.Environment == probeSelection.Environment)
            {
                #if defined(ORIGINAL_BAKED_GI_AND_REFLECTION_SAMPLING)
                    float axisBlend = (gbufferData.ShadingModelID == SHADINGMODELID_DEFAULT_LIT) ? gbufferData.GBufferD.b : 0.0;

                    environment = SampleProbeEnvironment(
                        batchSelection,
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
                    environment = SampleProbeEnvironmentSimplified(
                        batchSelection,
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
            }

            if (batchSelection.Environment == probeSelection.Environment)
                break;
        }
    }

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
    //optimization: this pixel of the target is read once here and written once at the end.
    float4 directSceneColor = OutTextureColor[vector_uvInt];

    #if defined(SPECULAR_OCCLUSION_DIRECT_LIGHT_SHADOW)
        float3 directLightContribution = directSceneColor.rgb * preExposureInverse;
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

	#if !defined(GLOBAL_DISABLE_SSR) && defined(SSR_SHARP)
        globalIlluminationRadiance = BlendSSRWithFallback(globalIlluminationRadiance, screenSpaceReflections, ssrIsSharp);
	#elif !defined(GLOBAL_DISABLE_SSR)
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

            if (gbufferData.ShadingModelID == SHADINGMODELID_PREINTEGRATED_SKIN || 
                gbufferData.ShadingModelID == SHADINGMODELID_SUBSURFACE_PROFILE || 
                gbufferData.ShadingModelID == SHADINGMODELID_EYE)
            {
                ssgiDirectionalHighlight *= SSGI_SH_DOMINANT_SPECULAR_CHARACTER_INTENSITY;
            }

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

    //|||||||||||||||||||||||||||||||||| WET SURFACES VARIANT: WATER FILM ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| WET SURFACES VARIANT: WATER FILM ||||||||||||||||||||||||||||||||||
    //|||||||||||||||||||||||||||||||||| WET SURFACES VARIANT: WATER FILM ||||||||||||||||||||||||||||||||||
    //the game's wet build layers a thin, near mirror water film over the surface: the film's reflection (probes + SSR + ambiguous
    //light) and its direct highlights (directional + clustered local lights) are added on top, and everything under the film,
    //including the direct lighting already in the target, is dimmed by what the film does not reflect.

    #if defined(REFLECTION_ENVIRONMENT_VARIANT_WET_SURFACES)
        float wetFilmTransmittance = 1.0f;

        uint packedWetness = (uint)round(saturate(gbufferData.GBufferE.a) * 255.0f);
        float waterAmount = (float)(packedWetness & 15u) * (1.0f / 15.0f);

        //wetness only applies to certain surfaces, should make it an option where whenever its actually wet/raining to force "wetness" on all surfaces
        //waterAmount = 1.0f;

        float wetFilm = waterAmount * (View_WetnessIntensity > 0.0f ? 1.0f : 0.0f);

        [branch]
        if (wetFilm > 0.0f)
        {
            float3 waterNormal = SafeNormalize(gbufferData.GBufferE.rgb * 2.0f - 1.0f);
            float waterNoV = max(1.0e-5f, abs(dot(waterNormal, vector_viewDirection)));

            //---------------------------------------- film reflection
            //the game samples the probes a second time along the film's mirror direction at mip 0
            float3 waterReflectionDirection = CalculateReflectionDirection(waterNormal, vector_viewDirection, 0.0f);

            //BLOCK FIX (AMD): one probe environment at a time, same loop as the base surface reflection above.
            EnvironmentSamples waterEnvironment = (EnvironmentSamples)0;

            [allow_uav_condition]
            [loop]
            for (;;)
            {
                ProbeSelection batchSelection = probeSelection;
                batchSelection.Environment = WaveReadLaneFirst(probeSelection.Environment);

                if (batchSelection.Environment == probeSelection.Environment)
                {
                    waterEnvironment = SampleProbeEnvironmentSimplified(
                        batchSelection,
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
                        waterReflectionDirection,
                        0.0f);
                }

                if (batchSelection.Environment == probeSelection.Environment)
                    break;
            }

            //NOTE: this is artistic... and not physically really that plausible, however I am very limited in what I can do in regards to specular occlusion
            //so an idea here is to actually leverage the existing OutTextureColor which by this point in the renderer effectively only contains the direct light information
            //now since this shader is primarly intended for handling the non-direct light portions of the image, we can do some tricker STUFF
            //for instance anything that is not within direct light... is likely dark/ambient so we will use this information to reduce the specular contribution
            //remake funny enough does a similar thing with their lightmaps in the first game... so we are kinda leveraging that same idea here
            #if defined(SPECULAR_OCCLUSION_DIRECT_LIGHT_SHADOW)
                //NOTE: only apply this to the reflection probes, radiance volume and SSR should remain at full intensity as it's the most accurate
                //waterEnvironment.CubemapReflection *= directLightSpecularOcclusion; 
            #endif

            #if defined(REFLECTIONS_DISABLE_CUBEMAP)
                waterEnvironment.CubemapReflection = 0.0f;
            #endif

            //SSR is traced along the base surface normal, the game blends it into the film reflection anyway
            float3 waterReflection = environmentModifier * waterEnvironment.CubemapReflection;

            #if !defined(GLOBAL_DISABLE_SSR) && defined(SSR_SHARP)
                waterReflection = BlendSSRWithFallback(waterReflection, screenSpaceReflections, ssrIsSharp);
            #else
                waterReflection = exp2(lerp(log2(max(waterReflection, 1.0e-9)), log2(max(screenSpaceReflections.rgb, 1.0e-9)), saturate(screenSpaceReflections.a)));
            #endif

            waterReflection += ambiguousLightA;
            //waterReflection *= GTAOMultiBounce(specularOcclusion, gbufferData.BaseColor);

            //---------------------------------------- film specular albedo / transmittance
            float waterAlbedo = WetFilmDirectionalAlbedo(waterNoV);
            float waterGrazing = Pow5(1.0f - waterNoV) * pow(pow(waterNoV, 0.190812f) * 2.36651f + 0.0387332f, 0.04f);
            float waterSpecularAlbedo = (1.0f + WET_FILM_F0 * (1.0f - waterAlbedo) / waterAlbedo) * ((waterAlbedo - waterGrazing) * WET_FILM_F0 + waterGrazing);
            float waterTransmittance = saturate(1.0f - waterSpecularAlbedo);

            float3 waterSpecular = waterSpecularAlbedo * waterReflection;

            //---------------------------------------- film direct lighting
            float4 wetBlueNoise = View_SpatiotemporalBlueNoiseVolumeTexture.Load(int4(int(vector_uvInt.x & 127u), int(vector_uvInt.y & 127u), View_StateFrameIndex & 7, 0));
            float wetSceneDepth = DeviceDepthToWorldDepth(gbufferData.DeviceDepth, View_InvDeviceZToWorldZTransform);

            waterSpecular += WetFilmDirectionalLight(vector_worldPosition, wetSceneDepth, waterNormal, vector_viewDirection, gbufferData.CustomData, gbufferData.PackedFlags, wetBlueNoise);
            waterSpecular += WetFilmLocalLights(dispatchThreadId.xy, wetSceneDepth, vector_worldPosition, waterNormal, vector_viewDirection, gbufferData.CustomData, wetBlueNoise);

            float wetCustomRoughness = 0.075f;

            #if defined(CAMERA_AMBIENT_LIGHT)
                #if defined(CAMERA_AMBIENT_LIGHT_APPLY_AO)
                    waterSpecular += cameraAmbientLightColor * cameraAmbientLight * CalculateSpecularHighlight(waterNormal, vector_viewDirection, wetCustomRoughness) * GTAOMultiBounce(specularOcclusion, gbufferData.BaseColor) * CAMERA_AMBIENT_LIGHT_SPECULAR_BOOST;
                #else
                    waterSpecular += cameraAmbientLightColor * cameraAmbientLight * CalculateSpecularHighlight(waterNormal, vector_viewDirection, wetCustomRoughness) * CAMERA_AMBIENT_LIGHT_SPECULAR_BOOST;
                #endif
            #endif

            #if defined(RENDER_PASS_VARIANT_REFLECTION_ENVIRONMENT_SSGI)
                //because the SSGI is done at 1/4th res for performance sake, and also we use spherical harmonics in order to get the best quality after filtering/upsampling
                //spherical harmonics actually affords us the opprotunity to do a fun trick to get extra specular/reflections out of the shading that we are doing
                //we can derrive the dominant direction of "bounce light" from the SSGI and use that to calculate a fresh specular highlight
                //this gives us a very nice kick and boost in quality for the specular term
                #if defined(SSGI_SH_DOMINANT_SPECULAR)
                    float3 ssgiDominantDirectionWet = waterNormal;

                    if (ssgiL1AxisLength > 1.0e-6f)
                        ssgiDominantDirectionWet = ssgiL1LuminanceAxis / ssgiL1AxisLength;

                    float ssgiDirectionalHighlightWet = CalculateDirectionalSpecularHighlight(
                        waterNormal,
                        vector_viewDirection,
                        ssgiDominantDirectionWet,
                        wetCustomRoughness);

                    waterSpecular += screenSpaceGlobalIllumination * ssgiDirectionalHighlightWet;
                #endif
            #endif

            waterSpecular *= GTAOMultiBounce(specularOcclusion, gbufferData.BaseColor);

            #if defined(GLOBAL_DEBUG_DIFFUSE_ONLY)
                waterSpecular = 0.0f;
            #endif

            //---------------------------------------- composite
            wetFilmTransmittance = lerp(1.0f, waterTransmittance, wetFilm);
            finalSpecular = finalSpecular * wetFilmTransmittance + waterSpecular * wetFilm;
            finalDiffuse *= wetFilmTransmittance;
        }
    #endif

    #if defined(DISABLE_IRRADIANCE)
        finalDiffuse = 0.0f;
    #endif

    #if defined(DISABLE_RADIANCE)
        finalSpecular = 0.0f;
    #endif

	float4 finalColor = preExposure * float4(finalSpecular + finalDiffuse, LuminanceRec709(finalDiffuse));

    //prevents NAN firefly madness
    finalColor = max(0.0002, finalColor);

    #if defined(REFLECTION_ENVIRONMENT_VARIANT_WET_SURFACES)
        //the water film also dims the direct lighting already in the target
        float4 shadedColor = directSceneColor * wetFilmTransmittance + finalColor;
    #else
        float4 shadedColor = directSceneColor + finalColor;
    #endif
	//OutTextureColor[vector_uvInt] = finalColor;

    //NOTE: Idea: for night time exposure we need to effectivley "undo" exposure adjustments done by post process volumes in the game world
    //this will keep everything locked, and correctly balanced for night time, allowing local light sources to be as bright as they should be
    //OutTextureColor[vector_uvInt] *= preExposure;
    //OutTextureColor[vector_uvInt] += finalColor * preExposure;
    //OutTextureColor[vector_uvInt] *= 0.001f;

    //artistic adjusmtent
    //this is also an attempt at giving users a potential solution for being able to configure image brightness if they are in HDR since there is no post process HDR variant (at the time of writing)
    OutTextureColor[vector_uvInt] = shadedColor * GLOBAL_SHADING_BRIGHTNESS;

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

    #if defined(GLOBAL_DEBUG_GBUFFER_BAKED_GI_RADIANCE)
        OutTextureColor[vector_uvInt] = preExposure * preExposure * float4(radianceVolume.rgb, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_GBUFFER_BAKED_GI_IRRADIANCE)
        OutTextureColor[vector_uvInt] = preExposure * preExposure * float4(irradianceVolume.rgb, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_DIFFUSE_OCCLUSION)
        OutTextureColor[vector_uvInt] = float4(GTAOMultiBounce(accumulatedAmbientOcclusion, gbufferData.BaseColor).xxx, 1.0f);
    #endif

    #if defined(GLOBAL_DEBUG_SPECULAR_OCCLUSION)
        OutTextureColor[vector_uvInt] = float4(GTAOMultiBounce(specularOcclusion, gbufferData.BaseColor).xxx, 1.0f);
    #endif
}
