//DeferredLocalLightPS.hlsl

//[NO CONFIG]
//#define SHADER_VARIANT_LOCAL_LIGHT_IES

//|||||||||||||||||||||||||||||||||| CONFIGURATION - FIXES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - FIXES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - FIXES ||||||||||||||||||||||||||||||||||

//disables micro shadows on local lights only (point lights, spot lights), sunlight keeps them.
//micro shadows can cause visual problems on surfaces lit by local lights in certain scenarios.
//ENABLED: local lights use the original game shading (same as turning off every micro shadow option, but only for local lights)
//DISABLED: local lights follow the micro shadow options just like sunlight does

//disables micro shadows on local lights only (point lights, spot lights), sunlight keeps them
//micro shadows can cause visual problems on surfaces lit by local lights in certain scenarios
//ON: local lights use the original game shading
//OFF: local lights follow the micro shadow options just like sunlight does
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Fixes
// #define LOCAL_LIGHT_DISABLE_MICRO_SHADOWS_FIX

//NOTE: the micro shadow options have to be overridden before the shading library in ShaderIncludes.hlsl reads them
#include "GlobalPreprocessorMacros.hlsl"

#if defined(LOCAL_LIGHT_DISABLE_MICRO_SHADOWS_FIX)
    #undef GLOBAL_SHADING_MICRO_SHADOWS
    #undef GLOBAL_SHADING_MICRO_SHADOWS_SKIN
    #undef GLOBAL_SHADING_MICRO_SHADOWS_HAIR
#endif

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//NOTE: if desired, noise can be disabled entirely by default
//that would lead to a performance speedup but worse looking reflections

//this changes the noise pattern every frame, which with Temporal Anti-Aliasing (or DLSS or anything related) you want to do
//that way samples change every frame and results get blended together over time for a better final appearance (recommend leaving this on)
//OFF: the noise stands still, and stays visible
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
#define RANDOM_ANIMATE_NOISE

//pure random noise pattern (looks the noisiest)
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
// #define RANDOM_WHITE_NOISE

//random noise pattern that has better distribution than white noise, so it looks finer and smoother
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
#define RANDOM_BLUE_NOISE

//more deterministic (less random) noise pattern, works really well with TAA but you can sometimes see the pattern
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
// #define RANDOM_INTERLEAVED_GRADIENT_NOISE

//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
//here are parameters that are wired up for easy tweakin...

//the main attraction, contact shadows!
//in short it raymarches against the scene depth buffer to estimate shadows (for lamps, fires and other local lights, a lot of them have no shadows at all in the original game)
//significantly improves overall shadow quality
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
#define ENABLE_CONTACT_SHADOWS

//(ENABLE_CONTACT_SHADOWS ONLY)
//this directly controls the quality of the contact shadows, the more the better!
//HIGHER VALUES: better quality shadows, less noise (more stable), and denser but expensive performance
//LOWER VALUES: lower quality shadows, more noise (less stable), and lighter but cheaper performance
//
//PERFORMANCE IMPACT: High
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 8
// [CONFIG RANGE]: [4, 128]
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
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
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 50.0
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
#define CONTACT_SHADOWS_RAY_LENGTH 100.0

//(ENABLE_CONTACT_SHADOWS ONLY)
//max thickness we assume objects have, in cm units (we only see the front of things, so we have to guess)
//HIGHER VALUES: fuller shadows, but thin objects can cast shadows that are way too wide
//LOWER VALUES: thinner shadows, but light can leak through
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 25.0
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
#define CONTACT_SHADOWS_THICKNESS 25.0

//(ENABLE_CONTACT_SHADOWS AND CONTACT_SHADOWS_IMPROVED_THICKNESS ONLY)
//minimum thickness we assume objects have, in cm units
//HIGHER VALUES: thin things like grass cast fuller shadows
//LOWER VALUES: finer shadows, but you can get gaps
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.065
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
#define CONTACT_SHADOWS_MIN_THICKNESS 5.0

//(ENABLE_CONTACT_SHADOWS AND CONTACT_SHADOWS_IMPROVED_THICKNESS ONLY)
//how quickly the thickness we assume grows for things in the distance (one pixel covers a bigger area the farther away it is)
//HIGHER VALUES: fuller shadows in the distance
//LOWER VALUES: thinner shadows in the distance
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 32.0
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
#define CONTACT_SHADOWS_PIXEL_THICKNESS_SCALE 32.0

//FIX: this is a control specifically for local lights, where light sources placed inside geometry (that are supposed to emit light) would be occluded
//this controls up to what point shadows will start for the shadow trace, this factor scales with the light radius
//HIGHER VALUES: the shadows start much later, but too late and this can mean no contact shadows or shadowing for a majority of the light
//LOWER VALUES: the shadows start much earlier, but too early and some meshes/light sources will still wind up being fully occluded

//(ENABLE_CONTACT_SHADOWS ONLY)
//FIX: this is a control specifically for local lights, where light sources placed inside of geometry (that are supposed to emit light) would be blocked by it
//HIGHER VALUES: the shadows start much later, but too late and most of the light can end up with no contact shadows
//LOWER VALUES: the shadows start much earlier, but too early and some light sources will still wind up being blocked
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.175
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
#define CONTACT_SHADOWS_LOCAL_LIGHT_SHADOW_EXCLUSION_RADIUS_FACTOR 0.175

//(ENABLE_CONTACT_SHADOWS ONLY)
//this is a small bias factor to minimize contact shadow acne on sloped surfaces (dark dots or stripes)
//HIGHER VALUES: reduced acne, but shadows can appear less grounded
//LOWER VALUES: potentially increased acne, but keeps shadows grounded
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
#define CONTACT_SHADOWS_BIAS 0.01

//(ENABLE_CONTACT_SHADOWS ONLY)
//multiplies CONTACT_SHADOWS_BIAS for hair specifically, since hair is made of a lot of thin layers and gets acne easily
//HIGHER VALUES: reduced acne, brighter hair
//LOWER VALUES: more shadows in the hair, but potentially increased acne
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.1
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
#define CONTACT_SHADOWS_BIAS_HAIR_MULTIPLIER 1000.0

//(ENABLE_CONTACT_SHADOWS ONLY)
//this is a small bias factor to minimize contact shadow acne on sloped surfaces, same idea as CONTACT_SHADOWS_BIAS but it pushes away from the surface instead of towards the light
//HIGHER VALUES: reduced acne, but shadows can appear less grounded
//LOWER VALUES: potentially increased acne, but keeps shadows grounded
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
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
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
#define CONTACT_SHADOWS_STRENGTH 1.0

//this was requested by a couple of users who wanted to selectively disable contact shadows for specific material types
//while this could create visual inconsistencies, I've wired them up anyway so you can use them at your own descretion
//these both are used essentially for all materials within the game

//(ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on regular materials (which is most of the game world)
//ON: faster
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
// #define DISABLE_CONTACT_SHADOWS_FOR_DEFAULT_LIT

//(ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on cloth (this does get used on characters but it's not common)
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
// #define DISABLE_CONTACT_SHADOWS_FOR_CLOTH

//all these 4 below generally cover a majority of the character

//(ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on the simpler skin material (common on characters)
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
// #define DISABLE_CONTACT_SHADOWS_FOR_PREINTEGRATED_SKIN

//(ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on the more detailed skin material, where light glows through a little (common on characters, mostly faces)
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
// #define DISABLE_CONTACT_SHADOWS_FOR_SUBSURFACE_PROFILE

//(ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on hair, since they can look noisy or too dark there (common on characters)
//ON: slightly faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
// #define DISABLE_CONTACT_SHADOWS_FOR_HAIR

//(ENABLE_CONTACT_SHADOWS ONLY)
//disables contact shadows on eyes (common on characters)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Local Light
// #define DISABLE_CONTACT_SHADOWS_FOR_EYE

//|||||||||||||||||||||||||||||||||| CONFIGURATION - LIGHT PROFILES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - LIGHT PROFILES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - LIGHT PROFILES ||||||||||||||||||||||||||||||||||

//samples IES light profiles / light cookies with a smooth cubic B-spline filter (4 bilinear taps) instead of a single bilinear tap.
//low resolution profile textures get stretched over large surfaces, where plain bilinear filtering shows blocky texel
//edges and stair-stepped gradients. the B-spline is non-negative, so it never rings or overshoots, it only smooths.
//ENABLED: smooth light profiles, 4 texture fetches per IES light pixel instead of 1
//DISABLED: original game filtering (single bilinear fetch)

//some lights in the game use a small texture to shape their light (IES profiles/light cookies), this samples them with a much smoother filter
//those textures are low resolution, so when they get stretched over big walls and floors you can see blocky edges
//OFF: original game filtering, blocky edges and all
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Fixes
#define LOCAL_LIGHT_IES_BSPLINE_FILTERING

#if defined(GLOBAL_SHADING_CONTACT_SHADOWS_PSYCHO_QUALITY)
    //[NO CONFIG]
    #undef CONTACT_SHADOWS_SAMPLES

    //[NO CONFIG]
    #define CONTACT_SHADOWS_SAMPLES 128

    //[NO CONFIG]
    #undef CONTACT_SHADOWS_RAY_LENGTH

    //[NO CONFIG]
    #define CONTACT_SHADOWS_RAY_LENGTH 128.0
#endif

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

#if defined(SHADER_VARIANT_LOCAL_LIGHT_IES)
    SamplerState View_SharedPointClampedSampler : register(s0);
    SamplerState View_SharedBilinearWrappedSampler : register(s1);
    SamplerState View_SharedBilinearClampedSampler : register(s2);
    SamplerState LightAttenuationTextureSampler : register(s3);

    Texture3D<float4> View_SpatiotemporalBlueNoiseVolumeTexture : register(t0);

    Texture2D<float4> View_ThinFilmTableTexture : register(t1);
    Texture2D<float4> SceneTexturesStruct_SceneDepthTexture : register(t2);
    Texture2D<float4> SceneTexturesStruct_GBufferATexture : register(t3);
    Texture2D<float4> SceneTexturesStruct_GBufferBTexture : register(t4);
    Texture2D<float4> SceneTexturesStruct_GBufferCTexture : register(t5);
    Texture2D<float4> SceneTexturesStruct_GBufferDTexture : register(t6);
    Texture2D<float4> SceneTexturesStruct_GBufferETexture : register(t7);
    Texture2D<float4> SceneTexturesStruct_ScreenSpaceAOTexture : register(t8);
    Texture2D<float4> DeferredLightUniforms_SourceTexture : register(t9);
    Texture2D<float4> LightAttenuationTexture : register(t10);
    Texture2D<float4> ClosestHZBTexture : register(t11);
#else
    SamplerState View_SharedPointClampedSampler    : register(s0, space0);
    SamplerState View_SharedBilinearClampedSampler : register(s1, space0);
    SamplerState LightAttenuationTextureSampler    : register(s2, space0);

    Texture3D<float4> View_SpatiotemporalBlueNoiseVolumeTexture : register(t0, space0);

    Texture2D<float4> View_ThinFilmTableTexture                  : register(t1, space0);
    Texture2D<float4> SceneTexturesStruct_SceneDepthTexture      : register(t2, space0);
    Texture2D<float4> SceneTexturesStruct_GBufferATexture        : register(t3, space0);
    Texture2D<float4> SceneTexturesStruct_GBufferBTexture        : register(t4, space0);
    Texture2D<float4> SceneTexturesStruct_GBufferCTexture        : register(t5, space0);
    Texture2D<float4> SceneTexturesStruct_GBufferDTexture        : register(t6, space0);
    Texture2D<float4> SceneTexturesStruct_GBufferETexture        : register(t7, space0);
    Texture2D<float4> SceneTexturesStruct_ScreenSpaceAOTexture   : register(t8, space0);
    Texture2D<float4> LightAttenuationTexture                    : register(t9, space0);
    Texture2D<float4> ClosestHZBTexture                          : register(t10, space0);
#endif

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//NOTE TO SELF: these global cbuffers are pretty unique for basically all shaders, so these need to remain locally defined
cbuffer Globals : register(b0, space0)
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
    float4 ScreenVector : TEXCOORD0;
    noperspective float4 SVPosition : SV_Position;
};

//||||||||||||||||||||||||||||||| GET LIGHT DATA |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| GET LIGHT DATA |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| GET LIGHT DATA |||||||||||||||||||||||||||||||

#if defined(SHADER_VARIANT_LOCAL_LIGHT_IES)
    #if defined(LOCAL_LIGHT_IES_BSPLINE_FILTERING)
        //cubic B-spline built from 4 bilinear taps (Sigg & Hadwiger, "Fast Third-Order Texture Filtering").
        //the 4x4 texel footprint is grouped into 2x2 bilinear fetches whose sub-texel offsets carry the cubic weights.
        //U wraps (azimuth) through the wrapped sampler; V (elevation) tap centers are clamped so the poles don't bleed
        //into the opposite edge of the profile. gradients are passed in explicitly so mip selection matches the original fetch.
        float3 SampleLightProfileBSpline(float2 profileUV, float2 uvDDX, float2 uvDDY)
        {
            float2 textureSize;
            DeferredLightUniforms_SourceTexture.GetDimensions(textureSize.x, textureSize.y);
            float2 inverseTextureSize = rcp(textureSize);

            float2 texelPosition = profileUV * textureSize - 0.5;
            float2 texelBase = floor(texelPosition);
            float2 f = texelPosition - texelBase;
            float2 f2 = f * f;
            float2 f3 = f2 * f;

            //uniform cubic B-spline basis
            float2 w0 = (1.0 / 6.0) * (-f3 + 3.0 * f2 - 3.0 * f + 1.0);
            float2 w1 = (1.0 / 6.0) * (3.0 * f3 - 6.0 * f2 + 4.0);
            float2 w2 = (1.0 / 6.0) * (-3.0 * f3 + 3.0 * f2 + 3.0 * f + 1.0);
            float2 w3 = (1.0 / 6.0) * f3;

            float2 g0 = w0 + w1;
            float2 g1 = w2 + w3;

            //texel-center positions of the two bilinear groups per axis, converted to UV
            float2 uv0 = (texelBase - 0.5 + w1 / g0) * inverseTextureSize;
            float2 uv1 = (texelBase + 1.5 + w3 / g1) * inverseTextureSize;

            float minV = 0.5 * inverseTextureSize.y;
            float maxV = 1.0 - minV;
            uv0.y = clamp(uv0.y, minV, maxV);
            uv1.y = clamp(uv1.y, minV, maxV);

            float3 s00 = DeferredLightUniforms_SourceTexture.SampleGrad(View_SharedBilinearWrappedSampler, float2(uv0.x, uv0.y), uvDDX, uvDDY).rgb;
            float3 s10 = DeferredLightUniforms_SourceTexture.SampleGrad(View_SharedBilinearWrappedSampler, float2(uv1.x, uv0.y), uvDDX, uvDDY).rgb;
            float3 s01 = DeferredLightUniforms_SourceTexture.SampleGrad(View_SharedBilinearWrappedSampler, float2(uv0.x, uv1.y), uvDDX, uvDDY).rgb;
            float3 s11 = DeferredLightUniforms_SourceTexture.SampleGrad(View_SharedBilinearWrappedSampler, float2(uv1.x, uv1.y), uvDDX, uvDDY).rgb;

            return g0.y * (g0.x * s00 + g1.x * s10) + g1.y * (g0.x * s01 + g1.x * s11);
        }
    #endif

    float3 SampleLightProfile(PixelVectors pixel, DeferredLight light)
    {
        float3 profileDirection = float3(
            dot(pixel.LightVector, -light.Direction),
            dot(pixel.LightVector,  light.Tangent),
            dot(pixel.LightVector, cross(-light.Direction, light.Tangent))
        );

        float2 profileUV = float2(
            frac(atan2(profileDirection.y, profileDirection.x) * MATH_PI_INV2 + 1.0),
            asin(profileDirection.z) * MATH_PI_INV + 0.5
        );

        #if defined(LOCAL_LIGHT_IES_BSPLINE_FILTERING)
            //the azimuth wraps through frac(), so remove the 0->1 jump from the U gradient at the seam
            //(otherwise the seam picks the smallest mip and shows a visible line)
            float2 uvDDX = ddx(profileUV);
            float2 uvDDY = ddy(profileUV);
            uvDDX.x -= round(uvDDX.x);
            uvDDY.x -= round(uvDDY.x);

            return SampleLightProfileBSpline(profileUV, uvDDX, uvDDY);
        #else
            return DeferredLightUniforms_SourceTexture.Sample(View_SharedBilinearWrappedSampler, profileUV).rgb;
        #endif
    }
#endif

//||||||||||||||||||||||||||||||| CONTACT SHADOWS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONTACT SHADOWS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONTACT SHADOWS |||||||||||||||||||||||||||||||

float CalculateContactShadows(int2 vector_uvInt, float3 vector_worldPosition, float3 vector_worldNormal, float3 vector_worldLightDirection, float lightDistance, float lightRadius, float rawDepth, float random, int shadingModelID)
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
        bool checkerboardTest = ((vector_uvInt.x + vector_uvInt.y + (int)View_TemporalAAParams.x) & 1) != 0;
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
                lightDistance,
                lightRadius,
                contactShadowBias,
                CONTACT_SHADOWS_NORMAL_BIAS,
                CONTACT_SHADOWS_SAMPLES,
                CONTACT_SHADOWS_RAY_LENGTH,
                CONTACT_SHADOWS_THICKNESS,
                CONTACT_SHADOWS_PIXEL_THICKNESS_SCALE,
                CONTACT_SHADOWS_MIN_THICKNESS,
                CONTACT_SHADOWS_LOCAL_LIGHT_SHADOW_EXCLUSION_RADIUS_FACTOR,
                true,
                View_BufferSizeAndInvSize,
                View_InvDeviceZToWorldZTransform,
                View_ScreenPositionScaleBias,
                View_ViewToClip,
                View_TranslatedWorldToClip); //View_WorldToClip
        #else
            contactShadow = ScreenSpaceContactShadows(
                SceneTexturesStruct_SceneDepthTexture,
                View_SharedPointClampedSampler,
                vector_worldPosition,
                vector_worldNormal,
                vector_worldLightDirection,
                lightDistance,
                lightRadius,
                random,
                contactShadowBias,
                CONTACT_SHADOWS_NORMAL_BIAS,
                CONTACT_SHADOWS_SAMPLES,
                CONTACT_SHADOWS_RAY_LENGTH,
                CONTACT_SHADOWS_THICKNESS,
                CONTACT_SHADOWS_PIXEL_THICKNESS_SCALE,
                CONTACT_SHADOWS_MIN_THICKNESS,
                CONTACT_SHADOWS_LOCAL_LIGHT_SHADOW_EXCLUSION_RADIUS_FACTOR,
                true,
                View_BufferSizeAndInvSize,
                View_InvDeviceZToWorldZTransform,
                View_ScreenPositionScaleBias,
                View_ViewToClip,
                View_TranslatedWorldToClip); //View_WorldToClip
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

float4 main(PixelShaderInput input) : SV_Target0
{
    float4 finalColor = float4(0, 0, 0, 0);

    float2 vector_uvNormalized = ResolveScreenUV(input.ScreenVector, View_ScreenPositionScaleBias);
    int2 vector_uvInt = GetScreenUVInt(vector_uvNormalized, View_BufferSizeAndInvSize);

	//|||||||||||||||||||||||||||||||||| LIGHT REACH ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| LIGHT REACH ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| LIGHT REACH ||||||||||||||||||||||||||||||||||
    //optimization: the light volume covers many pixels that the light never reaches (behind it, outside the radius or cone, or fully shadowed).
    //those return black whatever their material is, so find them from depth and the shadow mask before reading the gbuffer.

    float receiverDeviceDepth = SceneTexturesStruct_SceneDepthTexture.Load(int3(vector_uvInt, 0)).r;
    float3 receiverWorldPosition = CalculateWorldPosition(input.ScreenVector, receiverDeviceDepth, View_InvDeviceZToWorldZTransform, View_ViewToClip, View_ScreenToWorld);
    float3 toLight = DeferredLightUniforms_Position - receiverWorldPosition;
    float lightDistanceSq = dot(toLight, toLight);
    float3 lightVector = (lightDistanceSq > 0.0001) ? toLight * rsqrt(lightDistanceSq) : float3(0, 0, 0);

    float invRadiusSqDist = DeferredLightUniforms_InvRadius * DeferredLightUniforms_InvRadius * lightDistanceSq;
    float attenuation = saturate(1.0 - invRadiusSqDist * invRadiusSqDist);
    attenuation *= attenuation;

    bool hasSpotCone = (DeferredLightUniforms_SpotAngles.x > -2.0);

    if (hasSpotCone)
    {
        float cone = saturate((dot(lightVector, DeferredLightUniforms_Direction) - DeferredLightUniforms_SpotAngles.x) * DeferredLightUniforms_SpotAngles.y);
        attenuation *= cone * cone;
    }

    //optimization: early out if resolved light distance attenuation is 0!
    [branch]
    if (attenuation <= 0.0)
        return finalColor;

    //disassembly multiplies LightAttenuationTexture.r and .b.
    float4 lightMask = LightAttenuationTexture.SampleLevel(LightAttenuationTextureSampler, vector_uvNormalized, 0.0);
    float textureLightAttenuation = lightMask.r * lightMask.b;
    bool skipLightAttenuationTexture = ((DeferredLightUniforms_LightContextBitField & 131072) == 0);

    //if the bit is set, we require a positive texture attenuation?
    [branch]
    if (!skipLightAttenuationTexture && textureLightAttenuation <= 0.0)
        return finalColor;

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

	//optimization: early out if shading model is unlit only (no lighting!)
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

    //noise used by contact shadows
    #if defined(ENABLE_CONTACT_SHADOWS)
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
    #endif

    //|||||||||||||||||||||||||||||||||| PIXEL VECTORS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| PIXEL VECTORS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| PIXEL VECTORS ||||||||||||||||||||||||||||||||||

    PixelVectors pixelVectors;
    pixelVectors.ScreenUV = ResolveScreenUV(input.ScreenVector, View_ScreenPositionScaleBias);
    pixelVectors.PixelPos = GetScreenUVInt(pixelVectors.ScreenUV, View_BufferSizeAndInvSize);
    pixelVectors.WorldPosition = receiverWorldPosition;

    #if defined(ENABLE_STORM_WET_SURFACES)
        //storm rain directly overhead makes the surface wet: glossier and more reflective (shared with every
        //lighting/reflection pass; the metallic offset also rebuilds the material's diffuse and F0).
        float stormWetness = GET_STORM_SURFACE_WETNESS(pixelVectors.WorldPosition, graphicsBuffer.WorldNormal);
        graphicsBuffer.Roughness = ApplyStormWetRoughness(graphicsBuffer.Roughness, stormWetness);
        ApplyStormWetMetallic(graphicsBuffer, stormWetness, STORM_WET_METALLIC_OFFSET);
    #endif

    pixelVectors.CameraVector = SafeNormalize(View_WorldCameraOrigin - pixelVectors.WorldPosition);
    pixelVectors.ContactShadow = 1.0f;

    pixelVectors.LightDistance = length(toLight);
    pixelVectors.LightDistanceSq = lightDistanceSq;
    pixelVectors.LightVector = lightVector;
    pixelVectors.ShadowedLightAttenuation = skipLightAttenuationTexture ? 1.0 : textureLightAttenuation;
    pixelVectors.DistanceAttenuation = attenuation;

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
                //FIX: apparently we use "pre" translation? seems like there is an extra necessary offset to get an accurate world position vector
                pixelVectors.WorldPosition + View_PreViewTranslation,
                graphicsBuffer.WorldNormal, 
                pixelVectors.LightVector, 
                pixelVectors.LightDistance,
                rcp(light.InvRadius),
                graphicsBuffer.DeviceDepth, 
                random, 
                graphicsBuffer.ShadingModelID);
        }

        //pixelVectors.ShadowedLightAttenuation *= contactShadow;
        pixelVectors.ContactShadow = contactShadow;
	#endif

	//|||||||||||||||||||||||||||||||||| EARLY OUT SHADOW ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| EARLY OUT SHADOW ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| EARLY OUT SHADOW ||||||||||||||||||||||||||||||||||

    //optimization: early out if we are already in shadow (from either the shadowmap, contact shadows, or normal map shadows)
    if (pixelVectors.ShadowedLightAttenuation <= 0.0)
        return finalColor;

    float preExposure = GetPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);

	//|||||||||||||||||||||||||||||||||| TIME OF DAY SUPPORT ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| TIME OF DAY SUPPORT ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| TIME OF DAY SUPPORT ||||||||||||||||||||||||||||||||||

    #if defined(GLOBAL_MODE_TIME_OF_DAY) && defined(GLOBAL_MODE_TIME_OF_DAY_FIX_LOCAL_LIGHT_INTENSITY_BALANCE)
        float timeOfDayNightTerm = GetNightLerpTerm(View_DirectionalLightColor, View_DirectionalLightDirection);

        //unfortunately some lights in the world are not authored "correctly" when we expose for night
        //the variance between light intensities are too large, so our attempt to resolve this is to basically compress the range
        float3 originalLightColor = max(light.Color, 0.0);
        float originalLightColorLuminance = max(LuminanceRec709(originalLightColor), MATH_FLT_EPSILON);
        float3 originalLightColorChromaticity = light.Color / originalLightColorLuminance;

        //================= EXPOSURE REBALANCE ATTEMPT A =================
        //reinhard tonemap the color... cursed idea but allows us to normalize the intensity of local lights in the game world during night-time
        float3 rebalancedLightColor = (originalLightColorLuminance / (1.0f + originalLightColorLuminance));
        rebalancedLightColor *= originalLightColorChromaticity; //reapply the original colors
        rebalancedLightColor *= TIME_OF_DAY_NIGHT_LOCAL_LIGHT_REBALANCE_EXPOSURE; //re-expose the light color back into an acceptable range for us

        //NOTE TO SELF: we have an issue here where most lights in the original game world have the intentional behavior to fade out and vanish
        //however the changes we made to the coloring now lose this behavior and when the light gets too far it pops out of existence now
        //this is a quick fix that somewhat softens the transition (still pretty harsh)
        rebalancedLightColor = min(originalLightColor, rebalancedLightColor);

        light.Color = LerpHDRPreserveColor(light.Color, rebalancedLightColor, timeOfDayNightTerm);

        //================= EXPOSURE REBALANCE ATTEMPT B =================
        //NOTE TO SELF: this retains the original distance fade behavior really well, but the balancing is not as good as attempt a
        //const float REBALANCE_CAP = 1.0;
        //const float REBALANCE_KNEE_POWER = 1.0;
        //const float REBALANCE_STRENGTH = 0.999f;

        //float normalizedLuminance = originalLightColorLuminance / REBALANCE_CAP;
        //float compressedLuminance = originalLightColorLuminance / pow(1.0 + pow(normalizedLuminance, REBALANCE_KNEE_POWER), rcp(REBALANCE_KNEE_POWER));
        //float targetLuminance = lerp(originalLightColorLuminance, compressedLuminance, REBALANCE_STRENGTH);
        //float3 rebalancedColor = originalLightColorChromaticity * targetLuminance;

        //light.Color = LerpHDRPreserveColor(originalLightColor, rebalancedColor, timeOfDayNightTerm);
    #endif

	//|||||||||||||||||||||||||||||||||| SHADING ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SHADING ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SHADING ||||||||||||||||||||||||||||||||||

    LightingTerms lightingTerms = ShadeMaterial(
        graphicsBuffer, 
        pixelVectors, 
        light,
        View_ThinFilmTableTexture,
        View_SharedBilinearClampedSampler,
        View_WetnessIntensity,
        View_FogContextMediumIOR);

    float3 lightScale = pixelVectors.DistanceAttenuation * light.Color;

    //custom artistic controls that can be set by a user for balance over the game light
    lightScale *= GLOBAL_SHADING_DIRECT_LOCAL_BRIGHTNESS * GLOBAL_SHADING_DIRECT_TOTAL_BRIGHTNESS;

	#if defined(SHADER_VARIANT_LOCAL_LIGHT_IES)
        lightScale *= SampleLightProfile(pixelVectors, light);
	#endif

    float3 specularLit = lightingTerms.Specular * lightScale;
    float3 diffuseLit = lightingTerms.Diffuse * lightScale;
    float3 extraLit = lightingTerms.Extra * lightScale;

    #if defined(GLOBAL_DEBUG_DIFFUSE_ONLY)
        specularLit = float3(0, 0, 0);
    #endif

    #if defined(GLOBAL_DEBUG_SPECULAR_ONLY)
        diffuseLit = float3(0, 0, 0);
    #endif

	//IMPORTANT NOTE: the game stores the final luminance color in the alpha channel
	//however IT IS NOT FINAL COLOR (diffuse + specular), it is just diffuse only????
	//if you return final color you end up killing the specular highlights on the
	//final rendered image making them look dead... why the hell can't we return the whole color?
    float3 diffuseLighting = diffuseLit + extraLit;
    float3 totalLighting = diffuseLighting + specularLit;
    float diffuseLuminance = LuminanceRec709(diffuseLighting);

	//combine final color (rgb) and diffuse luma (a), apply exposure to make sure everything is in range
    finalColor = float4(totalLighting, diffuseLuminance) * preExposure;

	//|||||||||||||||||||||||||||||||||| SSAO ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SSAO ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| SSAO ||||||||||||||||||||||||||||||||||
    //applying screen-space ambient occlusion to the direct light term
    //technically this is inaccurate and inplausible...
    //but some people really like it so lets just give them the power of choice!

    #if defined(GLOBAL_SHADING_DIRECT_LIGHTING_APPLY_SSAO) && defined(GLOBAL_SHADING_DIRECT_LIGHTING_SAMPLE_SSAO)
        finalColor *= saturate(pow(graphicsBuffer.ScreenAO, GLOBAL_SHADING_DIRECT_LIGHTING_SSAO_POWER) * GLOBAL_SHADING_DIRECT_LIGHTING_SSAO_BRIGHTNESS);
    #endif

    //last ditch effort to ensure that we dont get nan's or fireflies later
    finalColor = max(0.0002f, finalColor);

    return finalColor;
}
