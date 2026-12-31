//DeferredDirectionalLightPS.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//|||||||||||||||||||||||||||||||||| CONFIGURATION - VOLUMETRIC CLOUD SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - VOLUMETRIC CLOUD SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - VOLUMETRIC CLOUD SHADOWS ||||||||||||||||||||||||||||||||||

//(DYNAMIC_SKY_ENABLE AND ENABLE_VOLUMETRIC_CLOUDS ONLY)
//lets the 3D clouds cast moving shadows onto the ground and scenery
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Dynamic Sky
#define ENABLE_DIRECTIONAL_LIGHT_CLOUD_SHADOWS

//(ENABLE_DIRECTIONAL_LIGHT_CLOUD_SHADOWS ONLY)
//how many steps are used for the cloud shadows on the ground
//HIGHER VALUES: smoother shadows that also catch thin clouds, but slower
//LOWER VALUES: faster, but thin clouds might not cast a shadow
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 6
// [CONFIG RANGE]: [1, 16]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shadows
#define DIRECTIONAL_LIGHT_CLOUD_SHADOW_STEPS_V2 6

//(ENABLE_DIRECTIONAL_LIGHT_CLOUD_SHADOWS ONLY)
//how dark the cloud shadows on the ground are, 0 is no shadow and 1 is full shadow
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shadows
#define DIRECTIONAL_LIGHT_CLOUD_SHADOW_STRENGTH 1.0

//(ENABLE_DIRECTIONAL_LIGHT_CLOUD_SHADOWS ONLY)
//[DEBUG] only shows the cloud shadows on the world (white = in the sun, black = under a cloud)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: false
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Shadows
// #define DEBUG_DIRECTIONAL_LIGHT_CLOUD_SHADOWS

//|||||||||||||||||||||||||||||||||| CONFIGURATION - FOG CONTEXT BLENDING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - FOG CONTEXT BLENDING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - FOG CONTEXT BLENDING ||||||||||||||||||||||||||||||||||

//smoothly changes the brightness of the sun when you go from one area to another
//OFF: original method, which can show noise/dithering during the change
//
//PERFORMANCE IMPACT: None
#define DIRECTIONAL_LIGHT_BLEND_CONTEXT_INTENSITY

//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||

//this changes the noise pattern every frame, which with Temporal Anti-Aliasing (or DLSS or anything related) you want to do
//that way samples change every frame and results get blended together over time for a better final appearance (recommend leaving this on)
//OFF: the noise stands still, and stays visible
//
//PERFORMANCE IMPACT: None
#define RANDOM_ANIMATE_NOISE

//pure random noise pattern (looks the noisiest)
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// #define RANDOM_WHITE_NOISE

//random noise pattern that has better distribution than white noise, so it looks finer and smoother
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// #define RANDOM_BLUE_NOISE

//more deterministic (less random) noise pattern, works really well with TAA but you can sometimes see the pattern
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
#define RANDOM_INTERLEAVED_GRADIENT_NOISE

//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
//here are parameters that are wired up for easy tweakin...

//the main attraction, contact shadows!
//in short it raymarches against the scene depth buffer to estimate shadows (the fine ones from sunlight that regular shadows are too coarse for, like on grass, pebbles, clothes and faces)
//significantly improves overall shadow quality
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
#define ENABLE_CONTACT_SHADOWS

//(ENABLE_CONTACT_SHADOWS ONLY)
//this directly controls the quality of the contact shadows, the more the better!
//HIGHER VALUES: better quality shadows, less noise (more stable), and denser but expensive performance
//LOWER VALUES: lower quality shadows, more noise (less stable), and lighter but cheaper performance
//
//PERFORMANCE IMPACT: High
//[CONFIG TYPE]: int
//[CONFIG DEFAULT]: 8
//[CONFIG RANGE]: [4, 128]
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
#define CONTACT_SHADOWS_SAMPLES 16

//this controls how far out the shadows go in screen space (and also can make shadows appear darker/denser or lighter depending on sample count)
//HIGHER VALUES: shadows can reach farther, but can become noiser, and more expensive (more screen area)
//LOWER VALUES: shadows don't reach as far, but can become more stable, and cheaper (less screen area)

//(ENABLE_CONTACT_SHADOWS ONLY)
//this controls how far out the shadows go, in cm units (and can also make shadows appear darker/denser or lighter depending on sample count)
//HIGHER VALUES: shadows can reach farther, but can become noisier (use more samples to help with that)
//LOWER VALUES: shadows don't reach as far, but are more stable
//
//PERFORMANCE IMPACT: Low
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 50.0
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
#define CONTACT_SHADOWS_RAY_LENGTH 75.0

//(ENABLE_CONTACT_SHADOWS ONLY)
//max thickness we assume objects have, in cm units (we only see the front of things, so we have to guess)
//HIGHER VALUES: fuller shadows, but thin objects can cast shadows that are way too wide
//LOWER VALUES: thinner shadows, but light can leak through
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.325
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
#define CONTACT_SHADOWS_THICKNESS 25.0

//(ENABLE_CONTACT_SHADOWS AND CONTACT_SHADOWS_IMPROVED_THICKNESS ONLY)
//minimum thickness we assume objects have, in cm units
//HIGHER VALUES: thin things like grass cast fuller shadows
//LOWER VALUES: finer shadows, but you can get gaps
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.065
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
#define CONTACT_SHADOWS_MIN_THICKNESS 10.0

//(ENABLE_CONTACT_SHADOWS AND CONTACT_SHADOWS_IMPROVED_THICKNESS ONLY)
//how quickly the thickness we assume grows for things in the distance (one pixel covers a bigger area the farther away it is)
//HIGHER VALUES: fuller shadows in the distance
//LOWER VALUES: thinner shadows in the distance
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 25.0
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
#define CONTACT_SHADOWS_PIXEL_THICKNESS_SCALE 25.0

//(ENABLE_CONTACT_SHADOWS ONLY)
//this is a small bias factor to minimize contact shadow acne on sloped surfaces (dark dots or stripes)
//HIGHER VALUES: reduced acne, but shadows can appear less grounded
//LOWER VALUES: potentially increased acne, but keeps shadows grounded
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.1
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
#define CONTACT_SHADOWS_BIAS 0.1

//(ENABLE_CONTACT_SHADOWS ONLY)
//multiplies CONTACT_SHADOWS_BIAS for hair specifically, since hair is made of a lot of thin layers and gets acne easily
//HIGHER VALUES: reduced acne, brighter hair
//LOWER VALUES: more shadows in the hair, but potentially increased acne
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.1
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
#define CONTACT_SHADOWS_BIAS_HAIR_MULTIPLIER 10.0

//(ENABLE_CONTACT_SHADOWS ONLY)
//this is a small bias factor to minimize contact shadow acne on sloped surfaces, same idea as CONTACT_SHADOWS_BIAS but it pushes away from the surface instead of towards the light
//HIGHER VALUES: reduced acne, but shadows can appear less grounded
//LOWER VALUES: potentially increased acne, but keeps shadows grounded
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.1
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
#define CONTACT_SHADOWS_NORMAL_BIAS 0.01

//this was requested by quite a few people who wanted to control the strength of the shadows
//physical accuracy is at 1.0 full power, and natrually global illumination (ambient, bounce, transmission light) fills in shadows
//however the games GI term is far from perfect and can leave some areas quite dark so here you can control it
//reduction in shadow strength can create an odd 90s style look where you can see a semblance of light leaking through to "fill in" for the shadow.
//not a fan of it, and it's not accurate, but hey to each their own!

//(ENABLE_CONTACT_SHADOWS ONLY)
//this was requested by quite a few people who wanted to control the strength of the shadows
//physical accuracy is at 1.0 full power, 0 is invisible
//reduction in shadow strength can create an odd 90s style look where you can see a semblance of light leaking through to "fill in" for the shadow
//not a fan of it, and it's not accurate, but hey to each their own!
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
//[CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
#define CONTACT_SHADOWS_STRENGTH 1.0

//this was requested by a couple of users who wanted to selectively disable contact shadows for specific material types
//while this could create visual inconsistencies, I've wired them up anyway so you can use them at your own descretion
//these both are used essentially for all materials within the game

//(ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on regular materials (which is most of the game world)
//ON: faster
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
// #define DISABLE_CONTACT_SHADOWS_FOR_DEFAULT_LIT

//(ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on cloth (this does get used on characters but it's not common)
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
// #define DISABLE_CONTACT_SHADOWS_FOR_CLOTH

//all these 4 below generally cover a majority of the character

//(ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on the simpler skin material (common on characters)
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
// #define DISABLE_CONTACT_SHADOWS_FOR_PREINTEGRATED_SKIN

//(ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on the more detailed skin material, where light glows through a little (common on characters, mostly faces)
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
// #define DISABLE_CONTACT_SHADOWS_FOR_SUBSURFACE_PROFILE

//(ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on hair, since they can look noisy or too dark there (common on characters)
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
#define DISABLE_CONTACT_SHADOWS_FOR_HAIR

//(ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on eyes (common on characters)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Directional Light
// #define DISABLE_CONTACT_SHADOWS_FOR_EYE

#if defined(GLOBAL_SHADING_CONTACT_SHADOWS_PSYCHO_QUALITY)
    //[NO CONFIG]
    #undef CONTACT_SHADOWS_SAMPLES

    //[NO CONFIG]
    #define CONTACT_SHADOWS_SAMPLES 128
#endif

//|||||||||||||||||||||||||||||||||| CONFIGURATION - NORMAL MAP SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - NORMAL MAP SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - NORMAL MAP SHADOWS ||||||||||||||||||||||||||||||||||

//boris vorontsov normal mapping shadows technique (from ENB)
//calculates shadowing similar to contact shadows, but localized to the small details in normal maps (bricks, bark, stitching)
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
// #define ENABLE_NORMAL_MAP_SHADOWS

//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//how many steps are used to find the normal map shadows
//HIGHER VALUES: smoother and more accurate, but slower
//LOWER VALUES: faster, but more noise
//
//PERFORMANCE IMPACT: High
//[CONFIG TYPE]: int
//[CONFIG DEFAULT]: 8
//[CONFIG RANGE]: [2, 32]
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
#define NORMAL_MAP_SHADOWS_SAMPLES 16

//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//how far out the normal map shadows go, in cm units
//HIGHER VALUES: longer shadows from bigger bumps
//LOWER VALUES: only the finest detail casts shadows
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 2.0
//[CONFIG RANGE]: [0.25, 10.0]
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
#define NORMAL_MAP_SHADOWS_RAY_LENGTH 10.0

//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//how quickly bumps turn into shadow
//HIGHER VALUES: darker, harder shadows
//LOWER VALUES: lighter, softer shadows
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
//[CONFIG RANGE]: [0.0, 4.0]
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
#define NORMAL_MAP_SHADOWS_HARDNESS 32.0

//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//how far something can be in front of the surface and still count as part of it, in cm units
//HIGHER VALUES: less gaps, but objects in front can cause false shadows
//LOWER VALUES: cleaner around objects, but shadows can be missing on slopes
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.5
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
#define NORMAL_MAP_SHADOWS_FRONT_DEPTH_TOLERANCE 0.5

//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//how far something can be behind the surface and still count as part of it, in cm units
//HIGHER VALUES: less gaps on slopes, but false shadows at edges
//LOWER VALUES: cleaner edges, but shadows can be missing on slopes
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 3.0
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
#define NORMAL_MAP_SHADOWS_BACK_DEPTH_TOLERANCE 3.0

//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//how much both tolerances grow the farther out the shadow goes, helps with sloped surfaces
//HIGHER VALUES: less gaps on slopes, but more false shadows
//LOWER VALUES: stricter
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.5
//[CONFIG RANGE]: [0.0, 2.0]
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
#define NORMAL_MAP_SHADOWS_DEPTH_TOLERANCE_RAY_SCALE 0.5

//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//how dark the normal map shadows are, 0 is invisible and 1 is full strength
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
//[CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
#define NORMAL_MAP_SHADOWS_STRENGTH 1.0

//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//disables normal map shadows on regular materials (which is most of the game world)
//ON: faster
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
// #define DISABLE_NORMAL_MAP_SHADOWS_FOR_DEFAULT_LIT
//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//disables normal map shadows on cloth
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
// #define DISABLE_NORMAL_MAP_SHADOWS_FOR_CLOTH
//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//disables normal map shadows on the simpler skin material, try this if skin looks dirty or rough
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
// #define DISABLE_NORMAL_MAP_SHADOWS_FOR_PREINTEGRATED_SKIN
//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//disables normal map shadows on the more detailed skin material (like faces), try this if skin looks dirty or rough
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
// #define DISABLE_NORMAL_MAP_SHADOWS_FOR_SUBSURFACE_PROFILE
//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//disables normal map shadows on hair
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
// #define DISABLE_NORMAL_MAP_SHADOWS_FOR_HAIR
//(ENABLE_NORMAL_MAP_SHADOWS ONLY)
//disables normal map shadows on eyes
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Screen Space Normal Map Shadows
// #define DISABLE_NORMAL_MAP_SHADOWS_FOR_EYE

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointClampedSampler : register(s0);
SamplerState View_SharedBilinearClampedSampler : register(s1);
SamplerState LightAttenuationTextureSampler : register(s2);

Texture3D<float4> View_SpatiotemporalBlueNoiseVolumeTexture : register(t0);

Texture2D<float4> SceneTexturesStruct_SceneDepthTexture : register(t2);
Texture2D<float4> SceneTexturesStruct_GBufferATexture : register(t3);
Texture2D<float4> SceneTexturesStruct_GBufferBTexture : register(t4);
Texture2D<float4> SceneTexturesStruct_GBufferCTexture : register(t5);
Texture2D<float4> SceneTexturesStruct_GBufferDTexture : register(t6);
Texture2D<float4> SceneTexturesStruct_GBufferETexture : register(t7);
Texture2D<float4> SceneTexturesStruct_ScreenSpaceAOTexture : register(t8);
Texture2D<float4> LightAttenuationTexture : register(t9);
Texture2D<float4> View_ThinFilmTableTexture : register(t1);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//NOTE TO SELF: these global cbuffers are pretty unique for basically all shaders, so these need to remain locally defined
cbuffer _Globals : register(b0) 
{
	float4 HZBCoordinateContext : packoffset(c0.x);
};

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_DEFERRED_LIGHT_UNIFORMS_BINDING b2, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_DEFERRED_LIGHT_UNIFORMS

//FIX: have to include the cbuffers manually here, can't include it 
#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

//IMPORTANT NOTE: DO NOT CHANGE THE ORDER OF THE VARIABLES HERE! (we need to match the signature of the original shader!)
struct PixelShaderInput
{
    float2 ScreenUV   : TEXCOORD0;
    float3 CameraRay  : TEXCOORD1;
    noperspective float4 SVPosition : SV_Position;
};

//|||||||||||||||||||||||||||||||||| VOLUMETRIC CLOUD SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| VOLUMETRIC CLOUD SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| VOLUMETRIC CLOUD SHADOWS ||||||||||||||||||||||||||||||||||

#if defined(ENABLE_DIRECTIONAL_LIGHT_CLOUD_SHADOWS) && defined(ENABLE_VOLUMETRIC_CLOUDS)
#include "LibraryDynamicSkyOuterAtmosphere.hlsl"

float CalculateDirectionalCloudShadow(float3 worldPosition, float deviceDepth, int2 screenPixel)
{
    //sky has no receiving surface; avoid using its reconstructed infinite world position.
    if (deviceDepth <= 0.0)
        return 1.0;

    //the scene uses centimeters and z-up, while the shared cloud model expects kilometers in the same world axes.
    //keep the sky's camera-relative curvature reference and game time so the shadow follows the visible cloud field.
    float3 cameraPositionKm = View_WorldCameraOrigin * 1.0e-5;
    float3 worldPositionKm = worldPosition * 1.0e-5;
    //the same sun/moon direction that lights the visible clouds and the light shafts, so the ground shadows always line
    //up with them (the game's deferred light direction can differ from the dynamic sky's sun).
    float3 lightDirection = IsDaylight(View_DirectionalLightColor) ?
        SafeNormalize(GetSunlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection)) :
        SafeNormalize(GetMoonlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection));
    VolumetricCloudContext cloudContext = CreateVolumetricCloudContext(cameraPositionKm, View_GameTime, RUNTIME_ATMOSPHERE_BOTTOM_RADIUS_KM, RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-5);

    //stratified steps with a per-pixel, per-frame phase: the game's temporal anti-aliasing integrates the jitter into a
    //smooth shadow, so a few steps resolve clouds thinner than the step spacing.
    float stepPhase = InterleavedGradientNoise(screenPixel, View_StateFrameIndex);
    float cloudTransmittance = SampleCloudSunTransmittance(worldPositionKm, lightDirection, DIRECTIONAL_LIGHT_CLOUD_SHADOW_STEPS_V2, stepPhase, cloudContext);

    return lerp(1.0, cloudTransmittance, saturate(DIRECTIONAL_LIGHT_CLOUD_SHADOW_STRENGTH));
}
#endif

//|||||||||||||||||||||||||||||||||| FOG CONTEXT BLENDING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FOG CONTEXT BLENDING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FOG CONTEXT BLENDING ||||||||||||||||||||||||||||||||||

#if defined(DIRECTIONAL_LIGHT_BLEND_CONTEXT_INTENSITY)
float GetBlendedDirectionalLightContextIntensity(float3 viewDirection)
{
    //SelectDirectionalFogContext uses context 0 for one context and context 1
    //as its fallback for zero contexts or for rays outside every active sphere.
    int fallbackContext = (View_NumberOfFogContext != 1) ? 1 : 0;

    if (View_NumberOfFogContext <= 1)
        return View_FogContextLightContext[fallbackContext].x;

    float totalDistance = 0.0;
    float weightedIntensity = 0.0;

    [unroll]
    for (int context = 0; context < 4; ++context)
    {
        if (context < View_NumberOfFogContext)
        {
            float distance = DistanceToContainingSphere(
                View_WorldCameraOrigin,
                viewDirection,
                View_FogContextRegionContext[context]);

            totalDistance += distance;
            weightedIntensity += distance * View_FogContextLightContext[context].x;
        }
    }

    return totalDistance > 0.0
        ? weightedIntensity / totalDistance
        : View_FogContextLightContext[fallbackContext].x;
}
#endif

//||||||||||||||||||||||||||||||| CONTACT SHADOWS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONTACT SHADOWS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONTACT SHADOWS |||||||||||||||||||||||||||||||

float CalculateContactShadows(int2 pixelPos, float3 vector_worldPosition, float3 vector_worldNormal, float3 vector_worldLightDirection, float rawDepth, float random, int shadingModelID)
{
    //OPTIMIZATION: this avoids calculating contact shadows for sky pixels
    if (rawDepth <= 0.0f)
        return 1.0;

    //OPTIMIZATION: added controls for some users wanting to disable contact shadows for specific materials
    #if defined(DISABLE_CONTACT_SHADOWS_FOR_DEFAULT_LIT)
        if (shadingModelID == SHADINGMODELID_DEFAULT_LIT)
            return 1.0;
    #endif
        
    #if defined(DISABLE_CONTACT_SHADOWS_FOR_CLOTH)
        if (shadingModelID == SHADINGMODELID_CLOTH)
            return 1.0;
    #endif

    #if defined(DISABLE_CONTACT_SHADOWS_FOR_PREINTEGRATED_SKIN)
        if (shadingModelID == SHADINGMODELID_PREINTEGRATED_SKIN)
            return 1.0;
    #endif

    #if defined(DISABLE_CONTACT_SHADOWS_FOR_SUBSURFACE_PROFILE)
        if (shadingModelID == SHADINGMODELID_SUBSURFACE_PROFILE)
            return 1.0;
    #endif

    #if defined(DISABLE_CONTACT_SHADOWS_FOR_HAIR)
        if (shadingModelID == SHADINGMODELID_HAIR)
            return 1.0;
    #endif

    #if defined(DISABLE_CONTACT_SHADOWS_FOR_EYE)
        if (shadingModelID == SHADINGMODELID_EYE)
            return 1.0;
    #endif

    float contactShadow = 1.0;
    float contactShadowBias = CONTACT_SHADOWS_BIAS;

    if(shadingModelID == SHADINGMODELID_HAIR)
		contactShadowBias *= CONTACT_SHADOWS_BIAS_HAIR_MULTIPLIER;

    #if defined(CONTACT_SHADOW_CHECKERBOARD)
        bool checkerboardTest = ((pixelPos.x + pixelPos.y + (int)View_TemporalAAParams.x) & 1) != 0;
        if (checkerboardTest)
    #endif
    {
        #if defined(GLOBAL_SHADING_CONTACT_SHADOWS_PSYCHO_QUALITY)
            contactShadow = ScreenSpaceContactShadowsVariant(
                SceneTexturesStruct_SceneDepthTexture,
                View_SharedPointClampedSampler,
                vector_worldPosition, 
                vector_worldNormal, 
                vector_worldLightDirection, 
                0.0f, //lightDistance (only for local lights, we're doing a directional light here)
                0.0f, //lightRadius (only for local lights, we're doing a directional light here)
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
        #else
            contactShadow = ScreenSpaceContactShadows(
                SceneTexturesStruct_SceneDepthTexture,
                View_SharedPointClampedSampler,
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
        #endif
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

    //QUICK FIX: this is a hack to fix up red and cait looking too dark with contact shadows
    //unfortunately due to the nature of how these shaders are applied, this affects all cloth materials... so have to suck up!
    if (shadingModelID == SHADINGMODELID_CLOTH)
        contactShadow = lerp(1.0f, contactShadow, GLOBAL_SHADING_CAIT_RED_CONTACT_SHADOW_CONTRIBUTION_FIX);

    return lerp(1.0f, contactShadow, CONTACT_SHADOWS_STRENGTH);
}

//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

//this is what executes for every pixel, the start of it for this pass
float4 main(PixelShaderInput input) : SV_Target0
{
    float4 finalColor = float4(0, 0, 0, 0);

    int2 vector_uvInt = GetScreenUVInt(input.ScreenUV, View_BufferSizeAndInvSize);

	//|||||||||||||||||||||||||||||||||| SHADOW MASK ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SHADOW MASK ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SHADOW MASK ||||||||||||||||||||||||||||||||||
    //optimization: read the shadow mask first. a fully shadowed pixel returns black whatever its material is, so it never needs the gbuffer.

    //the light's context bit tells us whether the mask is used at all.
    //skip the texture read and depth fade when the light ignores this mask.
    bool skipLightAttenuationTexture = ((DeferredLightUniforms_LightContextBitField & 131072) == 0);
    float fadedTextureAttenuation = 1.0f;

    [branch]
    if (!skipLightAttenuationTexture)
    {
        float maskDeviceDepth = SceneTexturesStruct_SceneDepthTexture.Load(int3(vector_uvInt, 0)).r;
        float4 lightMask = LightAttenuationTexture.SampleLevel(LightAttenuationTextureSampler, input.ScreenUV, 0.0);
        float textureLightAttenuation = lightMask.r * lightMask.b;
        float shadowFade = saturate(DeferredLightUniforms_DistanceFadeMAD.x * DeviceDepthToWorldDepth(maskDeviceDepth, View_InvDeviceZToWorldZTransform) + DeferredLightUniforms_DistanceFadeMAD.y);

        fadedTextureAttenuation = textureLightAttenuation + shadowFade * shadowFade * (1.0 - textureLightAttenuation);

        //if the bit is set, labels 21-22 require the faded texture attenuation to be positive before any material branch runs.
        if (fadedTextureAttenuation <= 0.0)
            return finalColor;
    }

	//|||||||||||||||||||||||||||||||||| GBUFFERS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| GBUFFERS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| GBUFFERS ||||||||||||||||||||||||||||||||||

    #if defined(GLOBAL_SHADING_DIRECT_LIGHTING_SAMPLE_SSAO) //NOTE: default game behavior
        GBufferData graphicsBuffer = SampleGBuffers(
            vector_uvInt,
            SceneTexturesStruct_GBufferATexture,
            SceneTexturesStruct_GBufferBTexture,
            SceneTexturesStruct_GBufferCTexture,
            SceneTexturesStruct_GBufferDTexture,
            SceneTexturesStruct_GBufferETexture,
            SceneTexturesStruct_SceneDepthTexture,
            SceneTexturesStruct_ScreenSpaceAOTexture,
            View_WetnessIntensity,
            View_FogContextMediumIOR);
    #else
        GBufferData graphicsBuffer = SampleGBuffers(
            vector_uvInt,
            SceneTexturesStruct_GBufferATexture,
            SceneTexturesStruct_GBufferBTexture,
            SceneTexturesStruct_GBufferCTexture,
            SceneTexturesStruct_GBufferDTexture,
            SceneTexturesStruct_GBufferETexture,
            SceneTexturesStruct_SceneDepthTexture,
            View_WetnessIntensity,
            View_FogContextMediumIOR);
    #endif

    //optimization: early out if the material is supposed to be unlit (no light)
    if (graphicsBuffer.ShadingModelID == SHADINGMODELID_UNLIT)
        return finalColor;

	//|||||||||||||||||||||||||||||||||| DEFERRED LIGHT ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| DEFERRED LIGHT ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| DEFERRED LIGHT ||||||||||||||||||||||||||||||||||

    DeferredLight light = GetDeferredLight(
        DeferredLightUniforms_DistanceFadeMAD,
        DeferredLightUniforms_LightContextBitField,
        DeferredLightUniforms_Position,
        DeferredLightUniforms_InvRadius,
        DeferredLightUniforms_Color,
        DeferredLightUniforms_Direction,
        DeferredLightUniforms_Tangent,
        DeferredLightUniforms_SpotAngles,
        DeferredLightUniforms_SourceRadius,
        DeferredLightUniforms_SourceLength);

    //|||||||||||||||||||||||||||||||||| RANDOM ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| RANDOM ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| RANDOM ||||||||||||||||||||||||||||||||||

    #if defined(RANDOM_WHITE_NOISE)
        #if defined(RANDOM_ANIMATE_NOISE)
            float random = GenerateHashedRandomFloat(int3(vector_uvInt, View_StateFrameIndex));
        #else
            float random = GenerateHashedRandomFloat(vector_uvInt);
        #endif
    #elif defined(RANDOM_BLUE_NOISE)
        #if defined(RANDOM_ANIMATE_NOISE)
            float random = SpatiotemporalBlueNoise(View_SpatiotemporalBlueNoiseVolumeTexture, vector_uvInt, View_StateFrameIndex).r;
        #else
            float random = SpatiotemporalBlueNoise(View_SpatiotemporalBlueNoiseVolumeTexture, vector_uvInt).r;
        #endif
    #elif defined(RANDOM_INTERLEAVED_GRADIENT_NOISE)
        #if defined(RANDOM_ANIMATE_NOISE)
            float random = InterleavedGradientNoise(vector_uvInt, View_StateFrameIndex);
        #else
            float random = InterleavedGradientNoise(vector_uvInt);
        #endif
    #else
        float random = 1.0f;
    #endif

	//|||||||||||||||||||||||||||||||||| PIXEL VECTORS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| PIXEL VECTORS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| PIXEL VECTORS ||||||||||||||||||||||||||||||||||

    PixelVectors pixelVectors;
    pixelVectors.ScreenUV = input.ScreenUV;
    pixelVectors.PixelPos = GetScreenUVInt(pixelVectors.ScreenUV, View_BufferSizeAndInvSize);
    pixelVectors.WorldPosition = CalculateWorldPosition(input.CameraRay, graphicsBuffer.DeviceDepth, View_WorldCameraOrigin, View_InvDeviceZToWorldZTransform);

    #if defined(ENABLE_STORM_WET_SURFACES)
        //storm rain directly overhead makes the surface wet: glossier and more reflective (shared with every
        //lighting/reflection pass; the metallic offset also rebuilds the material's diffuse and F0).
        float stormWetness = GET_STORM_SURFACE_WETNESS(pixelVectors.WorldPosition, graphicsBuffer.WorldNormal);
        graphicsBuffer.Roughness = ApplyStormWetRoughness(graphicsBuffer.Roughness, stormWetness);
        ApplyStormWetMetallic(graphicsBuffer, stormWetness, STORM_WET_METALLIC_OFFSET);
    #endif

    pixelVectors.CameraVector = SafeNormalize(-input.CameraRay);
    pixelVectors.LightVector = light.Direction;
    pixelVectors.LightDistance = 1.0f;
    pixelVectors.LightDistanceSq = max(1.0, dot(light.Direction, light.Direction));
    pixelVectors.ContactShadow = 1.0f;

    pixelVectors.ShadowedLightAttenuation = fadedTextureAttenuation;

    int packedModelAndMask = (int)round(graphicsBuffer.GBufferB.a * 255.0);
    bool useDirectionalLightModifier = ((packedModelAndMask & 32) != 0);
    float lightScaleModifier = useDirectionalLightModifier ? View_LightModifierDirectionalLight : 1.0;

    #if defined(DIRECTIONAL_LIGHT_BLEND_CONTEXT_INTENSITY)
        lightScaleModifier *= GetBlendedDirectionalLightContextIntensity(-pixelVectors.CameraVector);
    #else
        int fogContext = SelectDirectionalFogContext(View_WorldCameraOrigin, View_NumberOfFogContext, View_FogContextRegionContext, 1, -pixelVectors.CameraVector, random);

        if (fogContext != -1)
            lightScaleModifier *= View_FogContextLightContext[fogContext].x;
    #endif

    pixelVectors.DistanceAttenuation = lightScaleModifier;

    //optimization: early out if we are too far from a light
    if (pixelVectors.DistanceAttenuation <= 0.0)
        return finalColor;

    float preExposure = GetPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);
    float preExposureInverse = GetOneOverPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);

	//|||||||||||||||||||||||||||||||||| CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
	//contact shadows!

	#if defined(ENABLE_CONTACT_SHADOWS)
		float contactShadow = 1.0f;

        //the checkerboard reconstruction exchanges results inside the 2x2 quad, so there every pixel has to run.
        #if !defined(CONTACT_SHADOW_CHECKERBOARD)
            [branch]
            if (ContactShadowAffectsShading(graphicsBuffer, pixelVectors, light))
        #endif
        {
    		contactShadow = CalculateContactShadows(
                vector_uvInt, 
                pixelVectors.WorldPosition, 
                graphicsBuffer.WorldNormal, 
                pixelVectors.LightVector, 
                graphicsBuffer.DeviceDepth, 
                random, 
                graphicsBuffer.ShadingModelID);
        }

        //pixelVectors.ShadowedLightAttenuation *= contactShadow;
        pixelVectors.ContactShadow = contactShadow;
	#endif

	//|||||||||||||||||||||||||||||||||| NORMAL MAP SHADOWS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| NORMAL MAP SHADOWS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| NORMAL MAP SHADOWS ||||||||||||||||||||||||||||||||||
    //normal-map microsurface shadows!

    #if defined(ENABLE_NORMAL_MAP_SHADOWS)
        float normalMapShadow = NormalMapShadows(
            SceneTexturesStruct_GBufferATexture,
            SceneTexturesStruct_SceneDepthTexture,
            vector_uvInt,
            graphicsBuffer.DeviceDepth,
            pixelVectors.WorldPosition,
            graphicsBuffer.WorldNormal,
            pixelVectors.LightVector,
            NORMAL_MAP_SHADOWS_SAMPLES,
            NORMAL_MAP_SHADOWS_RAY_LENGTH,
            NORMAL_MAP_SHADOWS_HARDNESS,
            NORMAL_MAP_SHADOWS_FRONT_DEPTH_TOLERANCE,
            NORMAL_MAP_SHADOWS_BACK_DEPTH_TOLERANCE,
            NORMAL_MAP_SHADOWS_DEPTH_TOLERANCE_RAY_SCALE,
            View_BufferSizeAndInvSize,
            View_InvDeviceZToWorldZTransform,
            View_ScreenPositionScaleBias,
            View_WorldToClip);

        #if defined(DISABLE_NORMAL_MAP_SHADOWS_FOR_DEFAULT_LIT)
            if (graphicsBuffer.ShadingModelID == SHADINGMODELID_DEFAULT_LIT)
                normalMapShadow = 1.0f;
        #endif

        #if defined(DISABLE_NORMAL_MAP_SHADOWS_FOR_CLOTH)
            if (graphicsBuffer.ShadingModelID == SHADINGMODELID_CLOTH)
                normalMapShadow = 1.0f;
        #endif

        #if defined(DISABLE_NORMAL_MAP_SHADOWS_FOR_PREINTEGRATED_SKIN)
            if (graphicsBuffer.ShadingModelID == SHADINGMODELID_PREINTEGRATED_SKIN)
                normalMapShadow = 1.0f;
        #endif

        #if defined(DISABLE_NORMAL_MAP_SHADOWS_FOR_SUBSURFACE_PROFILE)
            if (graphicsBuffer.ShadingModelID == SHADINGMODELID_SUBSURFACE_PROFILE)
                normalMapShadow = 1.0f;
        #endif

        #if defined(DISABLE_NORMAL_MAP_SHADOWS_FOR_HAIR)
            if (graphicsBuffer.ShadingModelID == SHADINGMODELID_HAIR)
                normalMapShadow = 1.0f;
        #endif

        #if defined(DISABLE_NORMAL_MAP_SHADOWS_FOR_EYE)
            if (graphicsBuffer.ShadingModelID == SHADINGMODELID_EYE)
                normalMapShadow = 1.0f;
        #endif

        pixelVectors.ShadowedLightAttenuation *= lerp(1.0f, normalMapShadow, NORMAL_MAP_SHADOWS_STRENGTH);
    #endif

	//|||||||||||||||||||||||||||||||||| EARLY OUT SHADOW ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| EARLY OUT SHADOW ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| EARLY OUT SHADOW ||||||||||||||||||||||||||||||||||

    //NOTE TO SELF: this breaks subsurface/foliage shading!
    //optimization: early out if we are already in shadow (from either the shadowmap, contact shadows, or normal map shadows)
    if (pixelVectors.ShadowedLightAttenuation <= 0.0)
        return finalColor;

	//|||||||||||||||||||||||||||||||||| TIME OF DAY SUPPORT ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| TIME OF DAY SUPPORT ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| TIME OF DAY SUPPORT ||||||||||||||||||||||||||||||||||

    #if defined(GLOBAL_MODE_TIME_OF_DAY)
        float3 lightScale = pixelVectors.DistanceAttenuation;

        float3 vector_sunDirection = GetSunlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);
        float3 vector_moonDirection = GetMoonlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);

        if(!IsDaylight(View_DirectionalLightColor))
        {
            float moonDot = dot(vector_moonDirection, TIME_OF_DAY_ZENITH_DIRECTION);
            float moonColorLerpFactor = saturate(moonDot * 2.5);
            float3 moonColor = GetDynamicMoonlightColor(moonColorLerpFactor);

            lightScale *= moonColor * TIME_OF_DAY_NIGHT_MOONLIGHT_EXPOSURE * saturate(moonDot * 2.5f);
        }
        else
        {
            float sunDot = dot(vector_sunDirection, TIME_OF_DAY_ZENITH_DIRECTION);
            float sunColorLerpFactor = saturate(sunDot * 2.0f);

            //NOTE TO SELF: I've debated about this but I believe that to get a proper/accurate sunlight color it is best to stick to the original directional light color intensity
            //the biggest reason for this is that many of the post process volumes during daylight were authored with this intensity in mind
            //and manually overriding it with our own arbitrairly set exposure can potentially leave some areas looking off
            lightScale *= LuminanceRec709(light.Color) * TIME_OF_DAY_SUNLIGHT_EXPOSURE_BOOST;
            lightScale *= GetDynamicSunlightColor(sunColorLerpFactor);
            lightScale *= saturate(sunDot * 25.0f);
        }
    #else
        float3 lightScale = pixelVectors.DistanceAttenuation * light.Color;
    #endif

	//|||||||||||||||||||||||||||||||||| SHADING ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SHADING ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SHADING ||||||||||||||||||||||||||||||||||

    //custom artistic controls that can be set by a user for balance over the game light
    lightScale *= GLOBAL_SHADING_DIRECT_DIRECTIONAL_BRIGHTNESS * GLOBAL_SHADING_DIRECT_TOTAL_BRIGHTNESS;

    #if defined(ENABLE_DIRECTIONAL_LIGHT_CLOUD_SHADOWS) && defined(ENABLE_VOLUMETRIC_CLOUDS)
        //attenuate the complete direct-light scale, including specular and material transmission, without entering geometry-shadow early-outs.
        float directionalCloudShadow = CalculateDirectionalCloudShadow(pixelVectors.WorldPosition, graphicsBuffer.DeviceDepth, vector_uvInt);
        lightScale *= directionalCloudShadow;

        #if defined(DEBUG_DIRECTIONAL_LIGHT_CLOUD_SHADOWS)
            return float4(directionalCloudShadow.xxx, directionalCloudShadow) * preExposure;
        #endif
    #endif

    LightingTerms lightingTerms = ShadeMaterial(
        graphicsBuffer, 
        pixelVectors, 
        light,
        View_ThinFilmTableTexture,
        View_SharedBilinearClampedSampler,
        View_WetnessIntensity,
        View_FogContextMediumIOR);

    #if defined(GLOBAL_DEBUG_DIFFUSE_ONLY)
        lightingTerms.Specular = float3(0, 0, 0);
    #endif

    #if defined(GLOBAL_DEBUG_SPECULAR_ONLY)
        lightingTerms.Diffuse = float3(0, 0, 0);
    #endif

    float3 specularLit = lightingTerms.Specular * lightScale;
    float3 extraLit = lightingTerms.Extra * lightScale;
    float3 diffuseLit = lightingTerms.Diffuse * lightScale;

    //fake/cheap bounce light approximation
    //float lightColorLuma = LuminanceRec709(light.Color);
    //float3 bounceChromaticity = light.Color / lightColorLuma;
    //bounceChromaticity *= bounceChromaticity;
    //float3 bounceColor = light.Color;
    //float3 bounceColor = bounceChromaticity * lightColorLuma;
    //float basicSunNdotL = saturate(dot(graphicsBuffer.WorldNormal, pixelVectors.LightVector));
    //float basicSunNdotL = saturate(dot(graphicsBuffer.WorldNormal, pixelVectors.LightVector) * 0.5f + 0.5f);
    //float3 fakeBounce = 1.0f - (graphicsBuffer.ScreenAO * gbufferData.MaterialAO);
    //fakeBounce *= basicSunNdotL * MATH_PI;
    //fakeBounce *= pixelVectors.DistanceAttenuation * bounceColor;
    //fakeBounce *= pixelVectors.ContactShadow * pixelVectors.ShadowedLightAttenuation;
    //fakeBounce *= graphicsBuffer.ShadingDiffuseColor;
    //diffuseLit += fakeBounce;

	//IMPORTANT NOTE: the game stores the final luminance color in the alpha channel
	//however IT IS NOT FINAL COLOR (diffuse + specular), it is just diffuse only????
	//if you return final color you end up killing the specular highlights on the
	//final rendered image making them look dead... why the hell can't we return the whole color?
	float3 diffuseLighting = diffuseLit + extraLit;
    float3 totalLighting = diffuseLighting + specularLit;
    float diffuseLuminance = LuminanceRec709(diffuseLighting.rgb);

	//combine final color (rgb) and diffuse luma (a), apply exposure to make sure everything is in range
    finalColor = float4(totalLighting, diffuseLuminance) * preExposure;

	//|||||||||||||||||||||||||||||||||| SSAO ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SSAO ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SSAO ||||||||||||||||||||||||||||||||||
    //applying screen-space ambient occlusion to the direct light term
    //technically this is inaccurate and inplausible...
    //but some people really like it so lets just give them the power of choice!

    if(graphicsBuffer.ShadingModelID == SHADINGMODELID_HAIR)
        finalColor *= graphicsBuffer.ScreenAO;

    #if defined(GLOBAL_SHADING_DIRECT_LIGHTING_APPLY_SSAO) && defined(GLOBAL_SHADING_DIRECT_LIGHTING_SAMPLE_SSAO)
        finalColor *= saturate(pow(graphicsBuffer.ScreenAO, GLOBAL_SHADING_DIRECT_LIGHTING_SSAO_POWER) * GLOBAL_SHADING_DIRECT_LIGHTING_SSAO_BRIGHTNESS);
    #endif

    //last ditch effort to ensure that we dont get nan's or fireflies later
    finalColor = max(0.0002f, finalColor);

    return finalColor;
}
