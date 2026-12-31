//SampleGI.hlsl

//|||||||||||||||||||||||||||||||||| CONFIGURATION - PROBE LEAK REDUCTION ||||||||||||||||||||||||||||||||||
//these three must stay ABOVE the ShaderIncludes.hlsl include: the probe library is compiled there.
//baked irradiance probe sampling weights each of the 8 surrounding baked probes by visibility to reduce light leaking through walls.
//disabling a test saves its per-probe cost but lets baked lighting leak more where probes sit behind geometry.

//the game does two checks to stop ambient light from leaking through walls, this skips the first one (distance check)
//ON: tiny bit less work, but light can leak into places that should be dark
//OFF: original game light leak protection
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
// #define PROBE_LEAK_REDUCTION_DISABLE_DISTANCE_CUBEMAPS

//the game does two checks to stop ambient light from leaking through walls, this skips the second one (wall geometry check)
//ON: slightly faster, but light can leak into places that should be dark
//OFF: original game light leak protection
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
// #define PROBE_LEAK_REDUCTION_DISABLE_OCCLUDER_TRIANGLES

//neighboring pixels split the work of finding the ambient light around them, instead of each one doing all of it (faster, same image)
//turn this off if square blocks appear in the lighting or reflections (seen on some AMD cards with older versions)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
#define PROBE_SEARCH_SHARED_BETWEEN_PIXELS

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//this goes back to how the original game calculates ambient light, it's efficient but not the best quality and has its problems
//OFF: smoother and more accurate shading using spherical harmonics
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
// #define DEFAULT_GAME_SHADING

//|||||||||||||||||||||||||||||||||| CONFIGURATION - SPHERICAL HARMONICS IRRADIANCE/DIFFUSE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SPHERICAL HARMONICS IRRADIANCE/DIFFUSE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SPHERICAL HARMONICS IRRADIANCE/DIFFUSE ||||||||||||||||||||||||||||||||||

//in plain english: this is more accurate, and leads to less contrast and slightly improved probe shading
//technical yapping: this evaluates the converted spherical harmonics "irradiance/diffuse" global illumination term using zonal harmonics
//where the coefficents we reconstructed are effectively order 2, but with zonal harmonics we can "hallucinate" a 3rd order leading to less ringing

//(ONLY WHEN DEFAULT_GAME_SHADING IS OFF)
//in plain english: this is more accurate, and leads to less contrast and slightly improved ambient light shading
//technical yapping: this evaluates the spherical harmonics using zonal harmonics, which lets us "hallucinate" a 3rd order leading to less ringing
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
#define SPHERICAL_HARMONICS_IRRADIANCE_ZH3

//this explicitly "flattens" the shading on skin/hair/eye materials by dropping the order in which spherical harmonics get evaluated
//evaluation from order "2" to order 0
//NOTE TO SELF: this is an artistic choice, not physically based. technically all materials should get evaluated the same but characters can look unflattering.

//this explicitly "flattens" the ambient light on skin/hair/eye materials
//technically all materials should get treated the same but characters can look unflattering, so this is an artistic choice, not physically based (strength is CHARACTER_SHADING_SH_ORDER_REDUCTION_FACTOR)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
#define CHARACTER_SHADING_SH_ORDER_REDUCTION

//(CHARACTER_SHADING_SH_ORDER_REDUCTION ONLY)
//how much the ambient light on characters gets flattened, 0 is not at all and 1 is completely flat
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
#define CHARACTER_SHADING_SH_ORDER_REDUCTION_FACTOR 1.0

//this uses the dominant direction of baked global illumination to help give extra shading/contrast to characters when in ambient light (half-lambert)
//NOTE TO SELF: this is an artistic choice, not physically based.

//this uses the dominant direction of ambient light (where most of it comes from) to help give extra shading/contrast to characters
//this is an artistic choice, not physically based
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
#define CHARACTER_DOMINANT_DIRECTION_SHADING

//(CHARACTER_DOMINANT_DIRECTION_SHADING ONLY)
//controls how strong the extra contrast is on characters when in ambient light, 0 is none and 1 is strong
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.25
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
#define CHARACTER_DOMINANT_DIRECTION_SHADING_AMOUNT 0.7

//this is an experimental feature, that uses the dominant direction and treats it like a light source to get additional shading/contrast in ambient areas.
//it also uses contact shadows to help give a more grounded look to the shading, and to help mitigate some of the shortcomings of baked global illumination
//this is not physically accurate at all, this is purely just an artistic effect.

//this is an experimental feature, that uses the dominant direction of ambient light and treats it like a light source to get additional shading/contrast in ambient areas
//it can also use contact shadows to help give a more grounded look (those are in the "Sample GI" contact shadows category)
//this is not physically accurate at all, this is purely just an artistic effect
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Baked Global Illumination Diffuse
// #define SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE

//this changes the noise pattern every frame, which with Temporal Anti-Aliasing (or DLSS or anything related) you want to do
//that way samples change every frame and results get blended together over time for a better final appearance (recommend leaving this on)
//OFF: the noise stands still, and stays visible
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
#define RANDOM_ANIMATE_NOISE

//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
//here are parameters that are wired up for easy tweakin...

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE ONLY!)
//raymarch against the scene depth buffer to estimate shadows in screen space
//with the dominant direction diffuse shading enabled, this adds shadowing by effectively treating the dominant direction like a light source
//anything facing away will have shadowing, adding more details

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE ONLY)
//contact shadows, but for ambient light
//this adds shadowing by effectively treating the dominant direction of ambient light like a light source, anything facing away will have shadowing, adding more details
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
// #define ENABLE_CONTACT_SHADOWS

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//this directly controls the quality of the contact shadows, the more the better!
//HIGHER VALUES: better quality shadows, less noise (more stable), and denser but expensive performance
//LOWER VALUES: lower quality shadows, more noise (less stable), and lighter but cheaper performance
//
//PERFORMANCE IMPACT: High
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 8
// [CONFIG RANGE]: [4, 128]
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
#define CONTACT_SHADOWS_SAMPLES 16

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE ONLY!)
//this controls how far out the shadows go in screen space (and also can make shadows appear darker/denser or lighter depending on sample count)
//HIGHER VALUES: shadows can reach farther, but can become noiser, and more expensive (more screen area)
//LOWER VALUES: shadows don't reach as far, but can become more stable, and cheaper (less screen area)

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//this controls how far out the shadows go, in cm units (and can also make shadows appear darker/denser or lighter depending on sample count)
//HIGHER VALUES: shadows can reach farther, but can become noisier (use more samples to help with that)
//LOWER VALUES: shadows don't reach as far, but are more stable
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 50.0
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
#define CONTACT_SHADOWS_RAY_LENGTH 100.0

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE ONLY!)
//maximum assumed view-space thickness of an occluder. 
//with the improved path, the actual thickness starts at CONTACT_SHADOWS_MIN_THICKNESS and grows with the projected pixel footprint up to this cap. 
//with the legacy path this is the constant thickness used for every sample.

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//max thickness we assume objects have, in cm units (we only see the front of things, so we have to guess)
//HIGHER VALUES: fuller shadows, but thin objects can cast shadows that are way too wide
//LOWER VALUES: thinner shadows, but light can leak through
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.325
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
#define CONTACT_SHADOWS_THICKNESS 25.0

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE, ENABLE_CONTACT_SHADOWS AND CONTACT_SHADOWS_IMPROVED_THICKNESS ONLY)
//minimum thickness we assume objects have, in cm units
//HIGHER VALUES: thin things like grass cast fuller shadows
//LOWER VALUES: finer shadows, but you can get gaps
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.065
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
#define CONTACT_SHADOWS_MIN_THICKNESS 10.0

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE, ENABLE_CONTACT_SHADOWS AND CONTACT_SHADOWS_IMPROVED_THICKNESS ONLY)
//how quickly the thickness we assume grows for things in the distance (one pixel covers a bigger area the farther away it is)
//HIGHER VALUES: fuller shadows in the distance
//LOWER VALUES: thinner shadows in the distance
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 25.0
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
#define CONTACT_SHADOWS_PIXEL_THICKNESS_SCALE 25.0

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//this is a small bias factor to minimize contact shadow acne on sloped surfaces (dark dots or stripes)
//HIGHER VALUES: reduced acne, but shadows can appear less grounded
//LOWER VALUES: potentially increased acne, but keeps shadows grounded
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.1
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
#define CONTACT_SHADOWS_BIAS 0.1

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE ONLY!)
//this is a small bias factor to minimize contact shadow acne on sloped surfaces for hair specifically
//high values = reduced acne but can introduce visual issues where shadows appear less grounded
//low values = potentially increased acne but keeps shadows grounded

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//multiplies CONTACT_SHADOWS_BIAS for hair specifically, since hair is made of a lot of thin layers and gets acne easily
//HIGHER VALUES: reduced acne, brighter hair
//LOWER VALUES: more shadows in the hair, but potentially increased acne
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.1
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
#define CONTACT_SHADOWS_BIAS_HAIR_MULTIPLIER 1.0

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE ONLY!)
//this is a small bias factor to minimize contact shadow acne on sloped surfaces using surface normal
//high values = reduced acne but can introduce visual issues where shadows appear less grounded
//low values = potentially increased acne but keeps shadows grounded

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//this is a small bias factor to minimize contact shadow acne on sloped surfaces, same idea as CONTACT_SHADOWS_BIAS but it pushes away from the surface instead of towards the light
//HIGHER VALUES: reduced acne, but shadows can appear less grounded
//LOWER VALUES: potentially increased acne, but keeps shadows grounded
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.1
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
#define CONTACT_SHADOWS_NORMAL_BIAS 0.0

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE ONLY!)
//this was requested by quite a few people who wanted to control the strength of the shadows
//physical accuracy is at 1.0 full power, and natrually global illumination (ambient, bounce, transmission light) fills in shadows
//however the games GI term is far from perfect and can leave some areas quite dark so here you can control it
//reduction in shadow strength can create an odd 90s style look where you can see a semblance of light leaking through to "fill in" for the shadow.
//not a fan of it, and it's not accurate, but hey to each their own!

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//this was requested by quite a few people who wanted to control the strength of the shadows
//physical accuracy is at 1.0 full power, 0 is invisible
//reduction in shadow strength can create an odd 90s style look where you can see a semblance of light leaking through to "fill in" for the shadow
//not a fan of it, and it's not accurate, but hey to each their own!
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
#define CONTACT_SHADOWS_STRENGTH 1.0

//this was requested by a couple of users who wanted to selectively disable contact shadows for specific material types
//while this could create visual inconsistencies, I've wired them up anyway so you can use them at your own descretion
//these both are used essentially for all materials within the game

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on regular materials (which is most of the game world)
//ON: faster
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
// #define DISABLE_CONTACT_SHADOWS_FOR_DEFAULT_LIT

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on cloth (this does get used on characters but it's not common)
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
// #define DISABLE_CONTACT_SHADOWS_FOR_CLOTH

//all these 4 below generally cover a majority of the character

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on the simpler skin material (common on characters)
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
// #define DISABLE_CONTACT_SHADOWS_FOR_PREINTEGRATED_SKIN

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on the more detailed skin material, where light glows through a little (common on characters, mostly faces)
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
// #define DISABLE_CONTACT_SHADOWS_FOR_SUBSURFACE_PROFILE

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on hair, since they can look noisy or too dark there (common on characters)
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
// #define DISABLE_CONTACT_SHADOWS_FOR_HAIR

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE AND ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on eyes (common on characters)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Sample GI
// #define DISABLE_CONTACT_SHADOWS_FOR_EYE

//|||||||||||||||||||||||||||||||||| CONFIGURATION - SPHERICAL HARMONICS RADIANCE/REFLECTION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SPHERICAL HARMONICS RADIANCE/REFLECTION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SPHERICAL HARMONICS RADIANCE/REFLECTION ||||||||||||||||||||||||||||||||||

//adds a specular highlight based on the dominant direction of ambient light (where most of it comes from)
//this helps give shiny materials a very nice and plausible/accurate kick of reflection that is based on the baked global illumination
//I HIGHLY recommend keeping this on
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT

//(SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT ONLY)
//how intense the specular highlight from the dominant direction is
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.0
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT_BOOST 2.0

//(SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT ONLY)
//for an extra "artistic" specular kick we can calculate another specular highlight, but coming from the opposite direction
//this can help give an extra shine in areas of shadow, or facing away from the main dominant direction
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT_DUAL

//(SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT_DUAL ONLY)
//how intense that second specular highlight is
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.05
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT_DUAL_BOOST 0.05

//derrive a specular highlight from the camera
//this is more artistic admittedly, and is not entirely accurate/plausible unless there is a light at camera
//with that said this also like the dominant SH specular highlight gives a very nice kick to the reflection term for the baked ambient global illumination

//adds a specular highlight that comes from the camera
//this is more artistic admittedly, and is not entirely accurate unless there is an actual light at the camera
//with that said it gives a very nice kick to the reflections, just like the dominant specular highlight does
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define CAMERA_VIEW_SPECULAR_HIGHLIGHT

//darkens reflections on surfaces that are facing away from the dominant direction of ambient light, where bright reflections would look wrong
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define SPHERICAL_HARMONICS_DOMINANT_DIRECTION_SPECULAR_OCCLUSION

//(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_SPECULAR_OCCLUSION ONLY)
//controls how strong that specular occlusion is, 0 is not at all and 1 is fully
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Reflections | Baked Global Illumination Specular
#define SPHERICAL_HARMONICS_DOMINANT_DIRECTION_SPECULAR_OCCLUSION_FACTOR 0.5

//DONT TOUCH
//NOTE TO SELF: since this shader does get a little heavier with the extra specular highlights
//this is our attempt at reducing the cost, since most of the terms are based on dominant direction
#if defined(SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT) || defined(CAMERA_VIEW_SPECULAR_HIGHLIGHT) || defined(CHARACTER_DOMINANT_DIRECTION_SHADING)

	//[NO CONFIG]
	#define REQUIRE_NOV

#endif

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedBilinearClampedSampler : register(s0, space0);
SamplerState View_PointSampler : register(s1, space0);

Texture2D<float4> GBufferATexture   : register(t0, space0);
Texture2D<float4> GBufferBTexture   : register(t1, space0);
Texture2D<float4> GBufferDTexture   : register(t2, space0);
Texture2D<float4> SceneDepthTexture : register(t3, space0);

RWTexture2D<float4> RWEnvironmentIrradianceATexture : register(u0, space0);
RWTexture2D<float4> RWEnvironmentIrradianceBTexture : register(u1, space0);

StructuredBuffer<FPrecomputedLightEnvironmentProbeBoundsInfo> PrecomputedLightProbeBoundsInfoSRVs[]    : register(t0, space20);
StructuredBuffer<FPrecomputedLightEnvironmentProbe>           PrecomputedLightProbeSRVs[]              : register(t0, space5);
StructuredBuffer<FPrecomputedLightEnvironmentProbeBound>      PrecomputedLightProbeBoundsSRVs[]        : register(t0, space7);
StructuredBuffer<int>                                         PrecomputedLightProbeBoundsIndicesSRVs[] : register(t0, space8);
StructuredBuffer<float>                                       PrecomputedLightDataSRVs[]               : register(t0, space3);

TextureCubeArray<float4> DistanceCubeArray[] : register(t0, space10);

Buffer<float> OccluderTrianglesSRVs[] : register(t0, space11);
Buffer<uint>  OccluderIndicesSRVs[]   : register(t0, space12);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//NOTE TO SELF: these global cbuffers are pretty unique for basically all shaders, so these need to remain locally defined
cbuffer _Globals : register(b0) 
{
	float4 DistantViewEnvironmentContext : packoffset(c0.x);
	int NumPrecomputedLightEnvironments : packoffset(c1.x);
	int bSceneLightingChannelsValid : packoffset(c1.y);
	float4 HZBCoordinateContext : packoffset(c2.x);
	float3 TranslucentLightingVolumeMin : packoffset(c3.x);
	float TranslucentLightingVolumeVoxelSize : packoffset(c3.w);
	int TranslucentLightingVolumeDim : packoffset(c4.x);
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

//||||||||||||||||||||||||||||||| SPHERICAL HARMONICS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SPHERICAL HARMONICS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SPHERICAL HARMONICS |||||||||||||||||||||||||||||||
//NOTE: it looks like unfortunately probe data is very similar to ambient cube?
//this is perplexing and unfortunately means I can't do some cool shading stuff... but....
//we can convert this "ambient cube" into spherical harmonics by reprojecting ambient cube into SH coefficents
//this will allow us to do stuff with spherical harmonics!

SimplifiedSH2 AmbientCubeToSH2(RebirthIrradianceProbe field)
{
    float3 axisAverage = 0.5f * (field.PositiveAxisLobes + field.NegativeAxisLobes);
    float3 axisDifference = 0.5f * (field.PositiveAxisLobes - field.NegativeAxisLobes);
    float baseLuminance = LuminanceRec709(field.BaseColor);
    float validProbe = baseLuminance > 1e-6f ? 1.0f : 0.0f;

    SimplifiedSH2 result;
    result.Chromaticity = validProbe > 0.0f ? field.BaseColor / baseLuminance : 0.0f;

	//order 0
	result.Coefficient0 = validProbe * SH_Y00_A * (axisAverage.x + axisAverage.y + axisAverage.z);

	//order 1
	result.Coefficient1 = validProbe * SH_Y1_PI * axisDifference.y;
	result.Coefficient2 = validProbe * SH_Y1_PI * axisDifference.z;
	result.Coefficient3 = validProbe * SH_Y1_PI * axisDifference.x;

	//order 2
	result.Coefficient6 = validProbe * SH_Y20_A * (2.0f * axisAverage.z - axisAverage.x - axisAverage.y);
	result.Coefficient8 = validProbe * SH_Y22_A * (axisAverage.x - axisAverage.y);

    return result;
}

//||||||||||||||||||||||||||||||| GGX SPECULAR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| GGX SPECULAR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| GGX SPECULAR |||||||||||||||||||||||||||||||

float DistributionGGX(float NoH, float alpha2)
{
    float denominator = NoH * NoH * (alpha2 - 1.0f) + 1.0f;
    return alpha2 / max(MATH_PI * denominator * denominator, 1e-6f);
}

float GeometrySchlickGGX(float NoX, float k)
{
    return NoX / max(NoX * (1.0f - k) + k, 1e-6f);
}

float GGXSpecular(
	float3 normalDirection,
	float3 directionToCamera,
	float3 lightDirection,
	float NoL,
	float NoV,
	float geometryV,
	float alpha2,
	float k)
{
	//NOTE TO SELF: we ignore F0 and fresnel, as this is handled in a later pass when we combine specular
	//we only want a sharp highlight that scales with surface roughness
	//because in theory, the "radiance" should be just a cubemap

    if (NoL <= 1e-5f || NoV <= 1e-5f)
        return 0.0f;

    float3 H = normalize(directionToCamera + lightDirection);
    float NoH = saturate(dot(normalDirection, H));
    float distribution = DistributionGGX(NoH, alpha2);
	float geometryL = GeometrySchlickGGX(NoL, k);

	//the final NoL exactly cancels the BRDF denominator's NoL away from the rejected horizon epsilon.
    return (distribution * geometryV * geometryL) / max(4.0f * NoV, 1e-6f);
}

float GGXViewSpecular(float NoV, float geometryV, float alpha2)
{
	float distribution = DistributionGGX(NoV, alpha2);
	return (distribution * geometryV * geometryV) / max(4.0f * NoV, 1e-6f);
}


//||||||||||||||||||||||||||||||| CONTACT SHADOWS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONTACT SHADOWS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONTACT SHADOWS |||||||||||||||||||||||||||||||

float CalculateContactShadows(int2 pixelPos, float3 vector_worldPosition, float3 vector_worldNormal, float3 vector_worldLightDirection, float rawDepth, float random, int shadingModelID)
{
    //OPTIMIZATION: this avoids calculating contact shadows for sky pixels
    if (rawDepth <= 0.0f)
        return 1.0;

    float contactShadow = 1.0;
    float contactShadowBias = CONTACT_SHADOWS_BIAS;

    if(shadingModelID == SHADINGMODELID_HAIR)
		contactShadowBias *= CONTACT_SHADOWS_BIAS_HAIR_MULTIPLIER;

    #if defined(CONTACT_SHADOW_CHECKERBOARD)
        bool checkerboardTest = ((pixelPos.x + pixelPos.y + (int)View_TemporalAAParams.x) & 1) != 0;
        if (checkerboardTest)
    #endif
    {
        contactShadow = ScreenSpaceContactShadows(
            SceneDepthTexture,
            View_PointSampler,
            vector_worldPosition, 
            vector_worldNormal, 
            vector_worldLightDirection, 
            0.0f, //lightDistance (only for local lights, we're doing a directional light here)
            0.0f, //lightRadius (only for local lights, we're doing a directional light here)
            random,
            contactShadowBias, 
            CONTACT_SHADOWS_NORMAL_BIAS, 
            CONTACT_SHADOWS_SAMPLES,
            CONTACT_SHADOWS_RAY_LENGTH,
            CONTACT_SHADOWS_THICKNESS,
            CONTACT_SHADOWS_PIXEL_THICKNESS_SCALE,
            CONTACT_SHADOWS_MIN_THICKNESS,
            0.0f, //contactShadowExclusionRadiusMultiplier (only for local lights, we're doing a directional light here)
            false, //contactShadowExclusionRadius (only for local lights, we're doing a directional light here)
            View_BufferSizeAndInvSize,
            View_InvDeviceZToWorldZTransform,
            View_ScreenPositionScaleBias,
            View_ViewToClip,
            View_WorldToClip);
    }

    #if defined(CONTACT_SHADOW_CHECKERBOARD) && defined(CONTACT_SHADOW_CHECKERBOARD_QUAD_RECONSTRUCTION)
        float lane0 = QuadReadLaneAt(contactShadow, 0);
        float lane1 = QuadReadLaneAt(contactShadow, 1);
        float lane2 = QuadReadLaneAt(contactShadow, 2);
        float lane3 = QuadReadLaneAt(contactShadow, 3);

        if (!checkerboardTest)
        {
            #if defined(CONTACT_SHADOW_CHECKERBOARD_QUAD_RECONSTRUCTION_TYPE_MIN)
                contactShadow = min(min(lane0, lane1), min(lane2, lane3));
            #elif defined(CONTACT_SHADOW_CHECKERBOARD_QUAD_RECONSTRUCTION_TYPE_AVG)
                contactShadow = saturate((lane0 + lane1 + lane2 + lane3) * 0.5 - 1.0);
            #endif
        }
    #endif

    return contactShadow;
}

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadId : SV_DispatchThreadID)
{
    uint2 localPixel = dispatchThreadId.xy;

    if (any(float2(localPixel) >= View_ViewSizeAndInvSize.xy))
        return;

    uint2 outputPixel = uint2(float2(localPixel) + 0.5f + View_ViewRectMin.xy);

    float4 gBufferB = GBufferBTexture.Load(int3(outputPixel, 0));
    uint packedShadingModel = (uint)round(gBufferB.a * 255.0f);
    uint shadingModelID = packedShadingModel & 0x0fu;

	if (shadingModelID == SHADINGMODELID_UNLIT)
	{
		RWEnvironmentIrradianceATexture[outputPixel] = float4(0, 0, 0, 0);
		RWEnvironmentIrradianceBTexture[outputPixel] = float4(0, 0, 0, 0);
		return;
	}

    float3 encodedNormal = GBufferATexture.Load(int3(outputPixel, 0)).xyz;
    float deviceZ = SceneDepthTexture.Load(int3(outputPixel, 0)).x;
    float roughness = gBufferB.b;

	float3 worldNormal = DecodeGBufferNormal(encodedNormal);
	float worldDepth = DeviceDepthToWorldDepth(deviceZ, View_InvDeviceZToWorldZTransform);
	float3 worldPosition = CalculateWorldPosition(localPixel, worldDepth, View_ViewSizeAndInvSize, View_ViewToClip, View_ScreenToWorld);
	float3 directionToCamera = normalize(View_WorldCameraOrigin - worldPosition);

    #if defined(ENABLE_STORM_WET_SURFACES)
        //storm rain directly overhead makes the surface wet and glossy (shared with every lighting/reflection pass).
        roughness = ApplyStormWetRoughness(roughness, GET_STORM_SURFACE_WETNESS(worldPosition, worldNormal));
    #endif


	//these two material-specific roughness adjustments are explicit in DXIL for some reason
	if (shadingModelID == SHADINGMODELID_PREINTEGRATED_SKIN)
		roughness *= 0.93655f;
	else if (shadingModelID == SHADINGMODELID_HAIR)
		roughness = 0.48f;

	ProbeSelection selection = FindProbeBound(
		worldPosition,
		NumPrecomputedLightEnvironments,
		PLESceneInfo_PLEPositions,
		PrecomputedLightProbeBoundsInfoSRVs,
		PrecomputedLightProbeBoundsIndicesSRVs,
		true);

	if (!IsProbeSelectionValid(selection))
	{
		RWEnvironmentIrradianceATexture[outputPixel] = float4(0, 0, 0, 0);
    	RWEnvironmentIrradianceBTexture[outputPixel] = float4(0, 0, 0, 0);
		return;
	}

	float3 radiance = 0.0f;
    float3 irradiance = 0.0f;
    float outputAlpha = 0.0f;

	//BLOCK FIX (AMD): blend one probe environment at a time, with the work done INSIDE the loop, so every probe descriptor of a
	//batch is indexed with the same value. a different index per pixel is the suspected cause of the pixel blocks reported on AMD cards.
	//keep the two identical tests and blend with batchSelection. with a "done" flag, a bool for the test, or a break next to the
	//blend, DXC moves the blend back out of the loop.
	RebirthIrradianceProbe field = (RebirthIrradianceProbe)0;

	[loop]
	for (;;)
	{
		ProbeSelection batchSelection = selection;
		batchSelection.Environment = WaveReadLaneFirst(selection.Environment);

		if (batchSelection.Environment == selection.Environment)
		{
			field = BlendProbeField(
				batchSelection,
				PrecomputedLightProbeBoundsSRVs,
				PrecomputedLightProbeSRVs,
				PrecomputedLightDataSRVs,
				DistanceCubeArray,
				OccluderTrianglesSRVs,
				OccluderIndicesSRVs,
				View_SharedBilinearClampedSampler,
				PLESceneInfo_NumProbeBounds);
		}

		if (batchSelection.Environment == selection.Environment)
			break;
	}

	float3 reflectionDirection = CalculateReflectionDirection(worldNormal, directionToCamera, roughness);

	#if defined(DEFAULT_GAME_SHADING)
		radiance = EvaluateDirectionalField(field, reflectionDirection);
		irradiance = EvaluateDirectionalField(field, worldNormal);

		//the captured default-lit path uses GBufferD.z to blend the normal-evaluated result back toward the field's base color
		if (shadingModelID == SHADINGMODELID_DEFAULT_LIT)
		{
			float environmentLobeBlend = GBufferDTexture.Load(int3(outputPixel, 0)).z;
			irradiance = lerp(irradiance, field.BaseColor, environmentLobeBlend);
		}

		outputAlpha = 1.0f;
	#else //improved shading
		//the ambient-cube projection shares one chromaticity, so keep only its six non-zero scalar SH coefficients.
		SimplifiedSH2 sphericalHarmonicsIrradiance = AmbientCubeToSH2(field);

		//now that our probe data is in spherical harmonics
		//we can use this to derive a dominant direction of light, and with this direction, we can use it to calculate a fresh specular highlight!
		//now even if our coefficents were spherical harmonics (and not ambient cube) trying to get sharp rough reflections is not possible
		//so the best thing we can do is to approximate a sharp specular highlight that varies with roughness, this will aid in our final "rough reflection" quality
		SphericalHarmonicsDominantLight dominantLight = ExtractDominantLight(sphericalHarmonicsIrradiance);

		#if defined(CHARACTER_SHADING_SH_ORDER_REDUCTION)
			if (shadingModelID == SHADINGMODELID_HAIR || 
				shadingModelID == SHADINGMODELID_EYE ||
				shadingModelID == SHADINGMODELID_PREINTEGRATED_SKIN)
			{
				float characterShadingReductionFactor = 1.0f - CHARACTER_SHADING_SH_ORDER_REDUCTION_FACTOR;
				sphericalHarmonicsIrradiance.Coefficient1 *= characterShadingReductionFactor;
				sphericalHarmonicsIrradiance.Coefficient2 *= characterShadingReductionFactor;
				sphericalHarmonicsIrradiance.Coefficient3 *= characterShadingReductionFactor;
				sphericalHarmonicsIrradiance.Coefficient6 *= characterShadingReductionFactor;
				sphericalHarmonicsIrradiance.Coefficient8 *= characterShadingReductionFactor;
			}
		#endif

		//diffuse lighting
		#if defined(SPHERICAL_HARMONICS_IRRADIANCE_ZH3)
			irradiance = EvaluateIrradianceZH3Hallucinated(
				sphericalHarmonicsIrradiance,
				worldNormal,
				dominantLight.Direction,
				dominantLight.MomentLength);
		#else
			irradiance = EvaluateSphericalHarmonics(sphericalHarmonicsIrradiance, worldNormal);
		#endif
        
		//specular lighting
		//NOTE: now I have some things to say about this... while normally in theory we shouldn't at all be sampling from this irradiance volume for reflections/specular at all
		//given the size of the game, and the sparse nature of reflection probes, and their quality, the best thing we can do is actually combine them which is a smart idea the game does
		//however there is a problem, because this probe data is diffuse/irradiance, not specular/radiance. so the resulting value is actually brighter and more blurry than it should be for reflections
		//for radiance it should be darker and a little more contrasty, to a point you should almost be able to make out some broad highlights
		//soooo, with that in mind, the neat thing is that now that we converted these coeffiecnts into SH, we can utilize some tricks to make this more plausible/accurate
		//the assumption is that these coefficents are already convolved for irradiance/diffuse, but thanks to spherical harmonic math it's possible to deconvolve these coefficents back into radiance
		//and that, is what we want for reflections!
		float alpha = roughness * roughness;
		float alpha2 = alpha * alpha;
		radiance = EvaluateRoughnessFilteredRadiance(sphericalHarmonicsIrradiance, reflectionDirection, alpha2);

		//since we know the dominant light direction
		//we can try to use this to occlude specular reflections that are away from the dominant source of light
		//this can certainly help us get a little more dimension and shape out of the radiance data and make it appear somewhat less flat and blurry
		#if defined(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_SPECULAR_OCCLUSION)
			radiance *= lerp(1.0f, saturate(dot(reflectionDirection, dominantLight.Direction) * 0.5f + 0.5f), SPHERICAL_HARMONICS_DOMINANT_DIRECTION_SPECULAR_OCCLUSION_FACTOR);
		#endif
                
		float domiantHighlightLuminance = 0.0f;

		//calculate NdotV
		#if defined(REQUIRE_NOV)
			float NoV = saturate(dot(worldNormal, directionToCamera));
		#endif

		#if defined(SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT) || defined(CAMERA_VIEW_SPECULAR_HIGHLIGHT)
			float k = roughness + 1.0f;
			k = (k * k) * 0.125f;
			float geometryV = GeometrySchlickGGX(NoV, k);
		#endif

		#if defined(SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT)
			float3 highlightDirection = dominantLight.Direction;
			float signedDominantNoL = dot(worldNormal, highlightDirection);
			float dominantNoL;
			float highlightScale = 1.0f;

			//for extra artistic specular kick
			#if defined(SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT_DUAL)
				bool useDualHighlight = signedDominantNoL < 0.0f;
				highlightDirection = useDualHighlight ? -highlightDirection : highlightDirection;
				dominantNoL = saturate(abs(signedDominantNoL));
				highlightScale = useDualHighlight ? SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT_DUAL_BOOST : 1.0f;
			#else
				dominantNoL = saturate(signedDominantNoL);
			#endif

			float dominantSpecular = GGXSpecular(worldNormal, directionToCamera, highlightDirection, dominantNoL, NoV, geometryV, alpha2, k);
			float3 dominantHighlight = dominantLight.HighlightRadiance * (dominantSpecular * highlightScale);

			dominantHighlight *= MATH_PI * SPHERICAL_HARMONICS_DOMINANT_SPECULAR_HIGHLIGHT_BOOST * (1.0f + dominantLight.Directionality);

			radiance += dominantHighlight;
			domiantHighlightLuminance = LuminanceRec709(dominantHighlight);
		#endif

		#if defined(CAMERA_VIEW_SPECULAR_HIGHLIGHT)
			float viewSpecularHighlight = GGXViewSpecular(NoV, geometryV, alpha2);
			radiance += radiance * viewSpecularHighlight * MATH_PI_INV;
			//domiantHighlightLuminance = saturate(domiantHighlightLuminance + viewSpecularHighlight);
		#endif

		#if defined(SPHERICAL_HARMONICS_DOMINANT_DIRECTION_DIFFUSE)
			float dominantDiffuseShading = saturate(dot(worldNormal, dominantLight.Direction));

			#if defined(ENABLE_CONTACT_SHADOWS)
				float random = InterleavedGradientNoise(outputPixel, View_FrameNumber);
				dominantDiffuseShading *= CalculateContactShadows(outputPixel, worldPosition, worldNormal, dominantLight.Direction, deviceZ, random, shadingModelID);
			#endif

			irradiance *= lerp(dominantDiffuseShading, 1.0f, 0.0f);
			radiance *= lerp(dominantDiffuseShading, 1.0f, 0.0f);
		#endif

		#if defined(CHARACTER_DOMINANT_DIRECTION_SHADING)
			if (shadingModelID == SHADINGMODELID_HAIR || 
				shadingModelID == SHADINGMODELID_EYE || 
				shadingModelID == SHADINGMODELID_PREINTEGRATED_SKIN)
			{
				float skinDominantDiffuseContrast = saturate(dot(worldNormal, dominantLight.Direction) * 0.5f + 0.5f);
				irradiance *= lerp(1.0f, skinDominantDiffuseContrast, CHARACTER_DOMINANT_DIRECTION_SHADING_AMOUNT);
			}
		#endif

		//the captured default-lit path uses GBufferD.z to blend the normal-evaluated result back toward the field's base color
		if (shadingModelID == SHADINGMODELID_DEFAULT_LIT)
		{
			float environmentLobeBlend = GBufferDTexture.Load(int3(outputPixel, 0)).z;
			irradiance = lerp(irradiance, field.BaseColor, environmentLobeBlend);
		}

		//the brightness of the dominant highlight. ReflectionEnvironment uses it as a mask to keep the highlights at full strength.
		//never exactly 0, because the game's own reflection shaders can still read a 0 as "there is no volume here".
		outputAlpha = saturate(0.0001f + domiantHighlightLuminance);
	#endif

	//downside with SH is negative values can happen, so make sure we don't output them
	irradiance = max(0.004f, irradiance);
	radiance = max(0.004f, radiance);

	irradiance *= GLOBAL_SHADING_AMBIENT_IRRADIANCE_BRIGHTNESS;
    radiance *= GLOBAL_SHADING_AMBIENT_RADIANCE_BRIGHTNESS;

	//artistic adjustment users can do for those complaining about darkness... (little do they know most of them are too used to seeing the games inaccurate bright light leaks in shadows)
    //this is also an attempt at giving users a potential solution for being able to configure image brightness if they are in HDR since there is no post process HDR variant (at the time of writing)
    irradiance *= GLOBAL_SHADING_AMBIENT_TOTAL_BRIGHTNESS;
	radiance *= GLOBAL_SHADING_AMBIENT_TOTAL_BRIGHTNESS;

    //NOTE TO SELF: the two alphas mean different things, don't swap them!
    //A (radiance): the highlight mask from above
    //B (irradiance): 1 = this pixel has a light volume. ReflectionEnvironment falls back to the raw cubemap when it is 0.
    //the highlight is exactly 0 on edges that face away from the camera, so storing it in B made those edges glow with outdoor light
    RWEnvironmentIrradianceATexture[outputPixel] = float4(radiance * View_PreExposure, outputAlpha);
    RWEnvironmentIrradianceBTexture[outputPixel] = float4(irradiance * View_PreExposure, 1.0f);
}