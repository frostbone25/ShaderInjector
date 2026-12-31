//Ocean.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||

//this changes the noise pattern every frame, which with Temporal Anti-Aliasing (or DLSS or anything related) you want to do
//that way samples change every frame and results get blended together over time for a better final appearance (recommend leaving this on)
//OFF: the noise stands still, and stays visible
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define RANDOM_ANIMATE_NOISE

//pure random noise pattern (looks the noisiest)
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
// #define RANDOM_WHITE_NOISE

//random noise pattern that has better distribution than white noise, so it looks finer and smoother
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define RANDOM_BLUE_NOISE

//more deterministic (less random) noise pattern, works really well with TAA but you can sometimes see the pattern
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
// #define RANDOM_INTERLEAVED_GRADIENT_NOISE

//|||||||||||||||||||||||||||||||||| CONFIGURATION - WAVE NORMALS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - WAVE NORMALS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - WAVE NORMALS ||||||||||||||||||||||||||||||||||

//this is an upgrade that effectively kills the pixelation artifacts when calculating fresh new displaced "wave" normals using operations such as ddx/ddx_fine
//the only downside is that this is more expensive having to explicitly resample displaced surface more than once

//this is an upgrade that effectively kills the pixelation artifacts on the waves
//the only downside is that this is more expensive, since we have to sample the waves more than once
//OFF: faster, but you can see the pixelation
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_HIGH_QUALITY
//(WAVE_NORMAL_HIGH_QUALITY ONLY)
//how far apart the points are that we use to figure out how steep a wave is, in centimeters
//HIGHER VALUES: smoother, softer waves
//LOWER VALUES: sharper, more detailed waves
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_HIGH_QUALITY_SAMPLE_DISTANCE_CM 2.0

//comment this out to disable parallax occlusion mapping for both wave normal quality modes

//gives the waves actual depth, so the top of a wave can hide what is behind it (without this the water looks flat)
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_PARALLAX_OCCLUSION

//keep the broad swell at its original coordinates: texture layer 3, or the first procedural octave
//comment this out to restore parallax on every wave layer

//(WAVE_NORMAL_PARALLAX_OCCLUSION ONLY)
//keeps the biggest, slowest waves out of the depth effect, so it doesn't look like the water is sliding around
//OFF: the depth effect is used on every wave (slightly slower)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_PARALLAX_EXCLUDE_LARGE_WAVES

//scales the apparent wave height used by the trace; 1.0 keeps the existing displacement height in centimeters

//(WAVE_NORMAL_PARALLAX_OCCLUSION ONLY)
//how tall the waves look in the depth effect (1 = the actual wave height)
//HIGHER VALUES: taller, deeper looking waves
//LOWER VALUES: flatter water
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_PARALLAX_HEIGHT_SCALE 3.0

//shallow viewing angles need more steps to find the first visible wave; increase these if crests appear to pop

//(WAVE_NORMAL_PARALLAX_OCCLUSION ONLY)
//how many steps are used for the wave depth when you look straight down at the water
//HIGHER VALUES: more precise, but slower
//LOWER VALUES: faster, but the wave tops can jump around
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_PARALLAX_MIN_STEPS 8
//(WAVE_NORMAL_PARALLAX_OCCLUSION ONLY)
//how many steps are used for the wave depth when you look across the water at a low angle, increase this if wave tops seem to pop in and out
//HIGHER VALUES: more precise, but slower
//LOWER VALUES: faster, but less precise
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_PARALLAX_MAX_STEPS 32

//bisect the first height crossing before interpolating the final sampling position

//(WAVE_NORMAL_PARALLAX_OCCLUSION ONLY)
//extra steps to find the exact edge of a wave once we hit one
//HIGHER VALUES: cleaner wave edges
//LOWER VALUES: slightly faster, but rougher edges
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_PARALLAX_REFINEMENT_STEPS 4

//performance option: cap the parallax step count by how many screen pixels the pixel's parallax ray spans, so distant
//and grazing water does not spend many steps inside one pixel. nearby water keeps the full count and the step count
//never drops below WAVE_NORMAL_PARALLAX_MIN_STEPS. on by default since 2026-12-12 (~0.8 ms at the coastal overlook,
//distant wave detail compared in game and kept); comment it out for the full angle-based step count everywhere.

//(WAVE_NORMAL_PARALLAX_OCCLUSION ONLY)
//OPTIMIZATION: uses less steps for water in the distance, where the detail would be smaller than a pixel anyway
//water close to you keeps the full quality (recommend leaving this on)
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_PARALLAX_SCREEN_FOOTPRINT_STEPS

//screen pixels covered per parallax step when the footprint cap is on; lower keeps more steps (higher quality)

//(WAVE_NORMAL_PARALLAX_SCREEN_FOOTPRINT_STEPS ONLY)
//how many screen pixels each step can cover on water in the distance
//HIGHER VALUES: faster, but less detail in the distance
//LOWER VALUES: more detail, but slower
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_PARALLAX_SCREEN_FOOTPRINT_PIXELS_PER_STEP 1.0

//|||||||||||||||||||||||||||||||||| CONFIGURATION - WAVE NORMALS PROCEDURAL ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - WAVE NORMALS PROCEDURAL ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - WAVE NORMALS PROCEDURAL ||||||||||||||||||||||||||||||||||

//makes the waves with math, just like the original game does
//NOTE: if this is on then WAVE_NORMAL_TEXTURES gets ignored
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Ocean
// #define WAVE_NORMAL_PROCEDURAL

//(WAVE_NORMAL_PROCEDURAL ONLY)
//how many different sizes of waves are layered on top of each other (game default is 6)
//HIGHER VALUES: more small ripples, but slower
//LOWER VALUES: simpler, smoother water
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_PROCEDURAL_OCTAVES 6

//game default 1.0

//(WAVE_NORMAL_PROCEDURAL ONLY)
//how tall the waves are (game default is 1)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_PROCEDURAL_AMPLITUDE 2.5

//game default 1.0

//(WAVE_NORMAL_PROCEDURAL ONLY)
//how many waves fit into the same area (game default is 1)
//HIGHER VALUES: more waves, but smaller
//LOWER VALUES: less waves, but wider
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_PROCEDURAL_FREQUENCY 1.0

//|||||||||||||||||||||||||||||||||| CONFIGURATION - WAVE NORMALS TEXTURES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - WAVE NORMALS TEXTURES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - WAVE NORMALS TEXTURES ||||||||||||||||||||||||||||||||||
//wave normals instead are calculated using perlin noise textures 64x64x64 already provided to the game shader
//using this to our advantage to swap out ALU for texture reads from the procedural method

//makes the waves by mixing 4 layers of different sizes together, and you can control the height, size and speed of each one
//NOTE: only used when WAVE_NORMAL_PROCEDURAL is off
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES

//layer 1 (small waves), how tall they are
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES_LAYER1_INTENSITY 4.0
//layer 1 (small waves), how closely packed they are
//HIGHER VALUES: smaller waves
//LOWER VALUES: wider waves
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES_LAYER1_SCALE 0.00375
//layer 1 (small waves), how fast they change shape
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES_LAYER1_TIME 0.35

//layer 2 (medium waves), how tall they are
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES_LAYER2_INTENSITY 25.0
//layer 2 (medium waves), how closely packed they are
//HIGHER VALUES: smaller waves
//LOWER VALUES: wider waves
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES_LAYER2_SCALE 0.00045
//layer 2 (medium waves), how fast they change shape
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES_LAYER2_TIME 0.15

//layer 3 (the biggest, slowest waves), how tall they are
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES_LAYER3_INTENSITY 125.0
//layer 3 (the biggest, slowest waves), how closely packed they are
//HIGHER VALUES: smaller waves
//LOWER VALUES: wider waves
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES_LAYER3_SCALE 0.000075
//layer 3 (the biggest, slowest waves), how fast they change shape
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES_LAYER3_TIME 0.1

//layer 4 (the tiniest ripples), how tall they are
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES_LAYER4_INTENSITY 0.5
//layer 4 (the tiniest ripples), how closely packed they are
//HIGHER VALUES: finer ripples
//LOWER VALUES: wider ripples
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES_LAYER4_SCALE 0.0135
//layer 4 (the tiniest ripples), how fast they change shape
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WAVE_NORMAL_TEXTURES_LAYER4_TIME 0.125

//unreal units are centimeters. 
//missing depth is treated as open water at this optical thickness instead of as an almost-clear black scene-buffer hole.

//how deep we assume the water is when there is nothing below it to see (like the open sea), in centimeters (10000 = 100 meters)
//HIGHER VALUES: darker, deeper looking open sea
//LOWER VALUES: clearer open sea
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WATER_FOG_MAX_OPTICAL_DEPTH_CM 10000.0

//softly fades the water where it touches the shore, rocks and characters, instead of ending in a hard line
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define WATER_INTERSECTION_FADE

//|||||||||||||||||||||||||||||||||| CONFIGURATION - REFRACTION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - REFRACTION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - REFRACTION ||||||||||||||||||||||||||||||||||

//refraction is what makes things under water look bent and shifted
//ON: original game version
//OFF: new version that you can control with REFRACTION_STRENGTH
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
// #define ORIGINAL_REFRACTION_SHADING

//how much things under water get bent and shifted by the waves (0 = not at all)
//NOTE: only used when ORIGINAL_REFRACTION_SHADING is off
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define REFRACTION_STRENGTH 0.025

//how strict we are about what counts as under water (in centimeters), so things above the surface don't show up inside of it
//HIGHER VALUES: lets in things that are slightly above the surface
//LOWER VALUES: stricter, negative values only allow things below the surface
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define REFRACTION_WATER_PLANE_Z_BIAS 0.0

//splits the bent view under water into slight rainbow colors, like light going through glass
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Ocean
#define ENABLE_REFRACTION_CHROMATIC_DISPERSION
//(ENABLE_REFRACTION_CHROMATIC_DISPERSION ONLY)
//how strong those rainbow colors under water are
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define REFRACTION_CHROMATIC_DISPERSION_STRENGTH 0.275

//blurs things that are deeper under water, so the water looks murkier the deeper it gets
//NOTE: only used when ORIGINAL_REFRACTION_SHADING is off
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define STOHASTIC_DEPTH_BLUR
//(STOHASTIC_DEPTH_BLUR ONLY)
//max amount of blur under water, in pixels
//HIGHER VALUES: blurrier deep water, but more noise
//LOWER VALUES: clearer water
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define STOHASTIC_DEPTH_BLUR_AMOUNT 100
//(STOHASTIC_DEPTH_BLUR ONLY)
//how quickly the blur builds up with depth
//HIGHER VALUES: even shallow water is blurry already
//LOWER VALUES: only deep water gets blurry
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define STOHASTIC_DEPTH_BLUR_DEPTH 0.00015

//|||||||||||||||||||||||||||||||||| CONFIGURATION - CAUSTICS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CAUSTICS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CAUSTICS ||||||||||||||||||||||||||||||||||

//shows caustics, those moving bright lines that sunlight makes on the ground under water
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Ocean
#define CAUSTICS_ENABLED
//(CAUSTICS_ENABLED ONLY)
//size of the caustics pattern
//HIGHER VALUES: smaller, denser pattern
//LOWER VALUES: bigger pattern
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define CAUSTICS_WORLD_SCALE 0.04
//(CAUSTICS_ENABLED ONLY)
//how fast the caustics pattern changes shape
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define CAUSTICS_ANIMATION_SPEED 5.7
//(CAUSTICS_ENABLED ONLY)
//how thick the bright lines of the caustics are
//HIGHER VALUES: thick soft lines
//LOWER VALUES: thin sharp lines
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define CAUSTICS_EDGE_WIDTH 0.095
//(CAUSTICS_ENABLED ONLY)
//how bright the caustics are
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define CAUSTICS_INTENSITY 5.5
//(CAUSTICS_ENABLED ONLY)
//how quickly the caustics show up once the water starts getting deeper
//HIGHER VALUES: you can see them right at the shore
//LOWER VALUES: you only see them in deeper water
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define CAUSTICS_SHALLOW_FADE 0.02
//(CAUSTICS_ENABLED ONLY)
//how quickly the caustics go away in deep water
//HIGHER VALUES: only visible in shallow water
//LOWER VALUES: reaches deep down
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define CAUSTICS_DEPTH_FALLOFF 0.0008

//|||||||||||||||||||||||||||||||||| CONFIGURATION - SCREEN SPACE REFLECTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SCREEN SPACE REFLECTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SCREEN SPACE REFLECTIONS ||||||||||||||||||||||||||||||||||

//lets the ocean reflect what is on screen (ships, cliffs, buildings)
//OFF: the ocean only reflects a simple cubemap of its surroundings
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Ocean SSR
#define ENABLE_SSR_REFLECTIONS

//sample the full-resolution scene depth during tracing instead of HZB mip 0.
//comment this out to restore the original HZB depth source.

//(ENABLE_SSR_REFLECTIONS ONLY)
//uses the full resolution depth buffer to find ocean reflections
//OFF: uses the simplified depth like the original game, slightly faster but less precise
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Ocean SSR
#define SSR_RAYMARCH_USE_FULL_RES_SCENE_DEPTH

//8 steps and a 1.0 thickness scale reproduce the original marcher settings.

//(ENABLE_SSR_REFLECTIONS ONLY)
//how many raymarching steps we do for the ocean reflections (game default is 8)
//HIGHER VALUES: more accurate reflections, but slower
//LOWER VALUES: faster, but more gaps and errors
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Ocean SSR
#define SSR_RAYMARCH_STEP_COUNT 8
//(ENABLE_SSR_REFLECTIONS ONLY)
//how thick should we assume objects are when the ocean reflects them (game default is 1)
//HIGHER VALUES: less gaps, but reflections can look stretched
//LOWER VALUES: cleaner shapes, but more gaps
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Ocean SSR
#define SSR_RAYMARCH_THICKNESS_SCALE 1.0

//Suppress reflected directions that the final wave normal bends below the
//smooth water-plane horizon. 1.0 reproduces the standard Marmoset fade;
//larger values reject below-horizon rays more aggressively.

//(ENABLE_SSR_REFLECTIONS ONLY)
//fades out ocean reflections that would point down into the water because of steep waves
//OFF: you can get weird bright spots on the waves
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Ocean SSR
#define SSR_VERTEX_NORMAL_HORIZON_FADE
//(SSR_VERTEX_NORMAL_HORIZON_FADE ONLY)
//how strict we are with those reflections that point down into the water (1 = normal)
//HIGHER VALUES: removes more of them
//LOWER VALUES: keeps more of them
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Ocean SSR
#define SSR_VERTEX_NORMAL_HORIZON_FADE_SCALE 1.0

//Hard-reject both rays and resolved geometry that fall below the smooth local
//water plane. The small centimeter tolerance avoids precision flicker at the
//waterline; set it to 0.0f for an exact half-space rejection.

//(ENABLE_SSR_REFLECTIONS ONLY)
//stops the ocean from reflecting things that are under water
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Ocean SSR
#define SSR_WATER_PLANE_REJECTION
//(SSR_WATER_PLANE_REJECTION ONLY)
//small bit of tolerance (in centimeters) for what counts as under water, this avoids flicker right at the waterline
//HIGHER VALUES: lets in things that are slightly below the surface
//LOWER VALUES: stricter, 0 is exactly at the surface
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Ocean SSR
#define SSR_WATER_PLANE_REJECTION_BIAS_CM 1.0

//'ENVIRONMENT_REFLECTION_SUPRESSION' kills much of the original cubemap reflection intensity in areas of shadow for improved specular quality/occlusion
//the issue here is that when doing SSR, there is no "sky" color in the render target (happens in a later draw), and much of the sky actually exists in the cubemaps gets supressed
//the environment reflection supression is an overcorrection, but with SSR during tracing we can actually check if a ray is hitting what should be the "sky"
//using that, we can use it to undo 'ENVIRONMENT_REFLECTION_SUPRESSION' when SSR is able to verify that a sky reflection SHOULD be visible for a pixel

//(ENABLE_SSR_REFLECTIONS ONLY)
//ENVIRONMENT_REFLECTION_SUPRESSION is a bit of an overcorrection, and it can kill the sky reflection too
//so this brings the sky reflection back wherever the ocean can actually see the sky
//OFF: water in shadow can look too dark
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Ocean SSR
#define SSR_REFLECTIONS_SKY_VALIDATION

//|||||||||||||||||||||||||||||||||| CONFIGURATION - CUBEMAP REFLECTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CUBEMAP REFLECTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CUBEMAP REFLECTIONS ||||||||||||||||||||||||||||||||||

//uses the original game method to reflect the sky and surroundings on the ocean (from cubemaps, images that are stored ahead of time)
//these fill in everywhere that screen space reflections can't find anything (recommend leaving this on)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Ocean
#define ORIGINAL_CUBEMAP_REFLECTION_SHADING

//supresses cubemap reflections reflections when in areas of "shadow" which is physically plausible.
//this gets rid of a large majority of specular light leak for water surfaces where reflections in a majority of areas should be dark.

//suppresses the cubemap reflections in areas that are in "shadow", which is physically plausible
//this gets rid of a large majority of the light leaking on water, where reflections should be dark
//OFF: water in shaded areas can glow when it really shouldn't
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define ENVIRONMENT_REFLECTION_SUPRESSION
//(ENVIRONMENT_REFLECTION_SUPRESSION ONLY)
//how much of the cubemap reflections are left on water in shadow, 0 is none and 1 is all of it
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define ENVIRONMENT_REFLECTION_SUPRESSION_FACTOR 0.1

//|||||||||||||||||||||||||||||||||| CONFIGURATION - SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SHADOWS ||||||||||||||||||||||||||||||||||

//blend the final regular directional-light cascade into the static shadow cascade over a portion of that cascade's depth range. 
//values are normalized within the last dynamic cascade: 
//0 starts the blend at its near boundary and 1.0 reaches fully static-shadowed visibility at its far boundary.
//comment out DIRECTIONAL_STATIC_CASCADE_FADE to restore the original hard handoff, or adjust the two values independently for a wider/narrower blend.

//smoothly blends between the detailed shadows near you and the simple shadows in the distance on the ocean
//OFF: you can see a hard line where they meet
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Ocean
#define DIRECTIONAL_STATIC_CASCADE_FADE
//(DIRECTIONAL_STATIC_CASCADE_FADE ONLY)
//where the blend into the distant shadows starts, 0 is at the start of the last detailed shadow cascade and 1 is at the end of it
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define DIRECTIONAL_STATIC_CASCADE_FADE_START 0.5
//(DIRECTIONAL_STATIC_CASCADE_FADE ONLY)
//where the blend into the distant shadows is finished, 0 is at the start of the last detailed shadow cascade and 1 is at the end of it
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define DIRECTIONAL_STATIC_CASCADE_FADE_END 1.0

//blend neighboring regular directional shadow cascades over the tail of each current cascade. 
//these use the same normalized [0, 1] convention, but are independent from the final dynamic-to-static handoff above.

//sun shadows are split into cascades (zones that drop in quality the farther out they are), this smoothly blends between them on the ocean
//OFF: you can see a line where the quality changes
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Ocean
#define DIRECTIONAL_CASCADE_FADE
//(DIRECTIONAL_CASCADE_FADE ONLY)
//where the blend into the next cascade starts, 0 is at the start of the current cascade and 1 is at the end of it
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define DIRECTIONAL_CASCADE_FADE_START 0.5
//(DIRECTIONAL_CASCADE_FADE ONLY)
//where the blend into the next cascade is finished, 0 is at the start of the current cascade and 1 is at the end of it
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Ocean
#define DIRECTIONAL_CASCADE_FADE_END 1.0

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointClampedSampler : register(s0, space0);
SamplerState View_SharedBilinearWrappedSampler : register(s1, space0);
SamplerState View_SharedBilinearClampedSampler : register(s2, space0);
SamplerState View_SharedTrilinearWrappedSampler : register(s3, space0);
SamplerState View_SharedTrilinearClampedSampler : register(s4, space0);
SamplerState View_SharedAnisotropic4XClampedSampler : register(s5, space0);

//128x128x64
Texture3D<float4> View_SpatiotemporalBlueNoiseVolumeTexture : register(t0, space0);

//64x64x64 R8_UNORM
Texture3D<float4> View_PerlinNoiseVolumeTexture : register(t1, space0);

#if defined(WATER_SHADER_1_0_0_4_VERSION)
    Texture2D<float4> TranslucentBasePass_Shared_Forward_DirectionalLightShadowmapAtlas : register(t2, space0);
    Buffer<int> TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowDepthTileIndices : register(t3, space0);
    Buffer<float2> TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowDepthRanges : register(t4, space0);
    Buffer<uint> TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowLoadedTileData : register(t5, space0);
    Buffer<uint> TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowDepthTileData : register(t6, space0);
    Buffer<float4> TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer : register(t7, space0);
    Buffer<uint> TranslucentBasePass_Shared_Forward_NumCulledLightsGrid : register(t8, space0);
    Buffer<uint> TranslucentBasePass_Shared_Forward_CulledLightDataGrid : register(t9, space0);

    Texture2D<float4> TranslucentBasePass_SceneTextures_SceneDepthTexture : register(t10, space0);
    Texture2D<float4> TranslucentBasePass_HZBTexture : register(t11, space0);

    //NOTE: no sky/fog rendered yet so those pixels are black
    Texture2D<float4> TranslucentBasePass_SceneColorCopyTexture : register(t12, space0);
    Texture2D<float4> Material_Texture2D_13 : register(t13, space0);
    Texture2D<float4> Material_Texture2D_14 : register(t14, space0);
    Texture2D<float4> Material_Texture2D_15 : register(t15, space0);
    Texture2D<float4> Material_Texture2D_16 : register(t16, space0);
    Texture2D<float4> Material_Texture2D_17 : register(t17, space0);
    Texture2D<float4> Material_Texture2D_19 : register(t18, space0);
    Texture2D<float4> ForwardLightProfileTextures[] : register(t0, space13);
#else
    Buffer<int> TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowDepthTileIndices : register(t2, space0);
    Buffer<float2> TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowDepthRanges : register(t3, space0);
    Buffer<uint> TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowLoadedTileData : register(t4, space0);
    Buffer<uint> TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowDepthTileData : register(t5, space0);
    Buffer<float4> TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer : register(t6, space0);
    Buffer<uint> TranslucentBasePass_Shared_Forward_NumCulledLightsGrid : register(t7, space0);
    Buffer<uint> TranslucentBasePass_Shared_Forward_CulledLightDataGrid : register(t8, space0);

    Texture2D<float4> TranslucentBasePass_SceneTextures_SceneDepthTexture : register(t9, space0);
    Texture2D<float4> TranslucentBasePass_HZBTexture : register(t10, space0);

    //NOTE: no sky/fog rendered yet so those pixels are black
    Texture2D<float4> TranslucentBasePass_SceneColorCopyTexture : register(t11, space0);
    Texture2D<float4> Material_Texture2D_13 : register(t12, space0);
    Texture2D<float4> Material_Texture2D_14 : register(t13, space0);
    Texture2D<float4> Material_Texture2D_15 : register(t14, space0);
    Texture2D<float4> Material_Texture2D_16 : register(t15, space0);
    Texture2D<float4> Material_Texture2D_17 : register(t16, space0);
    Texture2D<float4> Material_Texture2D_19 : register(t17, space0);
    Texture2D<float4> ForwardLightProfileTextures[] : register(t0, space13);
    Texture2D<float4> ShadowMaps[] : register(t0, space21);
#endif

TextureCube<float4> ReflectionCubemaps[] : register(t0, space1);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b0, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_PRIMITIVE_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_PRIMITIVE

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_TRANSLUCENT_BASE_PASS_BINDING b2, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_TRANSLUCENT_BASE_PASS

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

cbuffer ReflectionCapture : register(b3, space0) 
{
	float4 ReflectionCapture_PositionAndRadius[341] : packoffset(c0.x);
	float4 ReflectionCapture_CaptureProperties[341] : packoffset(c341.x);
	float4 ReflectionCapture_CaptureOffsetAndAverageBrightness[341] : packoffset(c682.x);
	row_major float4x4 ReflectionCapture_BoxTransform[341] : packoffset(c1023.x);
	float4 ReflectionCapture_BoxScales[341] : packoffset(c2387.x);
};

cbuffer Material : register(b4, space0) 
{
	float4 Material_VectorExpressions[20] : packoffset(c0.x);
	float4 Material_ScalarExpressions[6] : packoffset(c20.x);
};

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

struct InputStruct
{
    float4 TEXCOORD10 : TEXCOORD10;
    float4 TEXCOORD11 : TEXCOORD11;
    float2 TEXCOORD0 : TEXCOORD0;
    float4 VERTEX_EXPRESSION : VERTEX_EXPRESSION;
    float4 ENVIRONMENT_AMBIENT_DICE_0 : ENVIRONMENT_AMBIENT_DICE_0;
    float4 ENVIRONMENT_AMBIENT_DICE_1 : ENVIRONMENT_AMBIENT_DICE_1;
    float4 ENVIRONMENT_AMBIENT_DICE_2 : ENVIRONMENT_AMBIENT_DICE_2;
    linear noperspective float4 SV_Position : SV_Position;
    nointerpolation uint SV_IsFrontFace : SV_IsFrontFace;
};

//NOTE: Environment "DICE" is the baked GI probes which are stored in an ambient cube, the makeup is the following...
//ENVIRONMENT_AMBIENT_DICE_0.r | sh0.r
//ENVIRONMENT_AMBIENT_DICE_0.g | sh0.g
//ENVIRONMENT_AMBIENT_DICE_0.b | sh0.b
//ENVIRONMENT_AMBIENT_DICE_0.a | sh10.r
//
//ENVIRONMENT_AMBIENT_DICE_1.a | sh10.g
//ENVIRONMENT_AMBIENT_DICE_1.a | sh10.b
//ENVIRONMENT_AMBIENT_DICE_1.a | sh11.r
//ENVIRONMENT_AMBIENT_DICE_1.a | sh11.g
//
//ENVIRONMENT_AMBIENT_DICE_2.a | sh11.b
//ENVIRONMENT_AMBIENT_DICE_2.a | sh12.r
//ENVIRONMENT_AMBIENT_DICE_2.a | sh12.g
//ENVIRONMENT_AMBIENT_DICE_2.a | sh12.b

struct OutputStruct
{
    float4 SV_Target0 : SV_Target0;
    float4 SV_Target1 : SV_Target1;
};

struct SurfaceState
{
    float3 TranslatedWorldPosition;
    float3 WorldPosition;
    float3 CameraToPixelDirection;
    float3 Normal;
    float FilteredRoughness;
    float RoughnessSquared;
    float3 ReflectionDirection;
    float3 TransmissionDirection;
};

struct LightingComponents
{
    float3 Diffuse;
    float3 Transmission;
    float3 Subsurface;
    float3 Specular;
};

struct DirectLightingResult
{
    LightingComponents Primary;
    float3 SecondaryDiffuse;
    float3 SecondarySpecular;
};

struct DirectionalLightingResult
{
    LightingComponents Lighting;
    float Visibility;
};

struct HZBTraceResult
{
    float2 HZBUv;
    float DeviceZ;
    float Confidence;
    // True when the trace reaches a depth-clear sky candidate. The resolve
    // validates it against full-resolution SceneDepth before exposing it.
    bool IsSkyPixel;
};

struct WaterSurfaceEvaluation
{
    SurfaceState Surface;
    float4 BlueNoise;
    bool IgnoreViewLightModifier;
    float NormalViewDot;
    float AbsNormalViewDot;
    float3 ReflectionBasis;
    float ClampedNormalViewDot;
    float MinimumRoughness;
    float DielectricF0;
    float ParticipatingMediumMask;
    int ClusterCellIndex;
    float SurfaceCoverage;
    float OpenWaterMask;
    float ReferenceUnitTransmittance;
    float3 UnitTransmittance;
    float3 TransmissionTint;
    float TransmissionEnergy;
    float SurfaceDensityBlend;
    float ReferencePathTransmittance;
    float3 PathTransmittance;
    float DeepReferenceTransmittance;
    float3 DeepExtinctionLog;
    float AverageFresnelResponse;
    float MultipleScatteringWeight;
    float TransmissionWeight;
    float2 ScreenUv;
    float2 RefractionUv;
    float RefractionReceiverDeviceDepth;
    float RefractionReceiverLinearDepth;
    float3 RefractionReceiverWorldPosition;
    float RefractionWaterDepth;
};

struct WaterPattern
{
    float Coverage;
    float DensityBlend;
    float Displacement;
};

struct ReflectionCaptureLighting
{
    float3 Diffuse;
    float3 Specular;
    float3 SecondaryDiffuse;
    float3 SecondarySpecular;
};

struct WaterLightGeometry
{
    float NormalLight;
    float ViewLight;
    float NormalHalf;
    float ViewHalf;
    float SourceNormalization;
};

struct LocalLightData
{
    float3 Position;
    float InverseRadius;
    float3 Color;
    float3 Direction;
    uint Flags;
    float2 SpotAngles;
    float3 Tangent;
    float SourceRadius;
    float SourceLength;
    int ProfileTextureIndex;
    float4 ShadowUvBounds;
    int ShadowMapIndex;
    row_major float4x4 WorldToShadow;
};

struct SecondaryLocalLighting
{
    float3 Diffuse;
    float3 Specular;
};

struct AmbientCaptureMatch
{
    float3 AmbientColor;
    float InverseAmbientLuminance;
    float3 Diffuse;
    float3 Specular;
    float SecondaryDiffuseScale;
    float SecondarySpecularScale;
};

//|||||||||||||||||||||||||||||||||| HELPERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| HELPERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| HELPERS ||||||||||||||||||||||||||||||||||

float3 ReconstructTranslatedWorldPosition(float2 screenPosition, float deviceZ)
{
    float4 worldH = mul(float4(screenPosition, deviceZ, 1.0), View_SVPositionToTranslatedWorld);
    return worldH.xyz / worldH.w;
}

float3 ReconstructTranslatedWorldFromNdc(float2 ndc, float worldDepth)
{
    float3 position = ndc.x * View_ScreenToTranslatedWorld[0].xyz + ndc.y * View_ScreenToTranslatedWorld[1].xyz + worldDepth * View_ScreenToTranslatedWorld[2].xyz + View_ScreenToTranslatedWorld[3].xyz;
    return position;
}

float4 TransformHomogeneous(float3 position, row_major float4x4 transform)
{
    return mul(float4(position, 1.0), transform);
}

//|||||||||||||||||||||||||||||||||| CAUSTICS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CAUSTICS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CAUSTICS ||||||||||||||||||||||||||||||||||

//cheap, deterministic 2-D hash used by the procedural Worley cells. 
//this avoids a texture dependency (and avoids the relatively expensive sin hash).
float2 HashWorleyCell(int2 cell)
{
    float3 p = frac(float3((float)cell.x, (float)cell.y, (float)cell.x) * float3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return frac((p.xx + p.yz) * p.zy);
}

//returns distance to the nearest Voronoi boundary (F2 - F1). 
//keeping the distance rather than thresholding here lets the caller use fwidth for stable, antialiased caustic lines.
float WorleyEdgeDistance(float2 position, float animationTime)
{
    int2 baseCell = int2(floor(position));
    float2 localPosition = frac(position);
    float nearestDistanceSq = 1.0e10;
    float secondDistanceSq = 1.0e10;

    [unroll]
    for (int cellY = -1; cellY <= 1; ++cellY)
    {
        [unroll]
        for (int cellX = -1; cellX <= 1; ++cellX)
        {
            int2 neighborOffset = int2(cellX, cellY);
            int2 neighborCell = baseCell + neighborOffset;
            float2 randomPhase = HashWorleyCell(neighborCell) * 6.28318530718;

            //feature points orbit inside their own cells, which gives motion without popping as points cross cell boundaries.
            float2 featurePoint = 0.5 + 0.42 * sin(randomPhase + animationTime * float2(1.0, 1.173));
            float2 delta = float2(neighborOffset) + featurePoint - localPosition;
            float distanceSq = dot(delta, delta);

            if (distanceSq < nearestDistanceSq)
            {
                secondDistanceSq = nearestDistanceSq;
                nearestDistanceSq = distanceSq;
            }
            else
            {
                secondDistanceSq = min(secondDistanceSq, distanceSq);
            }
        }
    }

    return sqrt(secondDistanceSq) - sqrt(nearestDistanceSq);
}

float3 ApplyProjectedWorleyCaustics(
    float3 backgroundSceneColor,
    float receiverDeviceDepth,
    float3 receiverWorldPosition,
    float waterToReceiverDepth,
    float directionalLightVisibility)
{
    //reuse the exact refracted receiver already sampled for water fog.
    float validReceiver = (float)(uint)(receiverDeviceDepth != 0.0 && waterToReceiverDepth > 0.0);
    receiverWorldPosition += View_GameTime * 35.1;

    float causticsScale = CAUSTICS_WORLD_SCALE;

    float3 causticLightDirection = SafeNormalize(TranslucentBasePass_Shared_Forward_DirectionalLightDirection);
    float3 causticReferenceAxis = abs(causticLightDirection.z) < 0.999 ? float3(0.0, 0.0, 1.0) : float3(0.0, 1.0, 0.0);
    float3 causticBasisX = SafeNormalize(cross(causticReferenceAxis, causticLightDirection));
    float3 causticBasisY = cross(causticLightDirection, causticBasisX);
    float2 causticProjection = float2(dot(receiverWorldPosition, causticBasisX), dot(receiverWorldPosition, causticBasisY)) * causticsScale;

    //a rotated second layer breaks up the recognizably regular Voronoi cells.
    float2 causticProjection2 = float2(mad(causticProjection.x, 0.798636, -causticProjection.y * 0.601815), mad(causticProjection.x, 0.601815,  causticProjection.y * 0.798636));
    causticProjection2 = causticProjection2 * 1.73 + float2(17.13, 41.71);

    float causticTime = View_GameTime * CAUSTICS_ANIMATION_SPEED;
    float causticEdge1 = WorleyEdgeDistance(causticProjection, causticTime);
    float causticEdge2 = WorleyEdgeDistance(causticProjection2, -causticTime * 0.73);
    float causticAA1 = max(fwidth(causticEdge1), 0.003);
    float causticAA2 = max(fwidth(causticEdge2), 0.003);
    float causticLayer1 = 1.0 - smoothstep(CAUSTICS_EDGE_WIDTH - causticAA1, CAUSTICS_EDGE_WIDTH + causticAA1, causticEdge1);
    float causticLayer2 = 1.0 - smoothstep(CAUSTICS_EDGE_WIDTH * 0.72 - causticAA2, CAUSTICS_EDGE_WIDTH * 0.72 + causticAA2, causticEdge2);
    float causticPattern = saturate(causticLayer1 * 0.78 + causticLayer2 * 0.55 - 0.36);
    causticPattern *= causticPattern;

    //fade grazing receivers to avoid extreme projection stretching.
    //abs() makes the result independent of reconstructed derivative winding.
    float3 receiverNormal = ReconstructNormalFromPosition_1TapFine(receiverWorldPosition);
    float receiverFacing = saturate(abs(dot(receiverNormal, causticLightDirection)) * 1.5);

    float causticDepthMask = saturate(waterToReceiverDepth * CAUSTICS_SHALLOW_FADE) * exp2(-waterToReceiverDepth * CAUSTICS_DEPTH_FALLOFF);
    float hasDirectionalLight = (float)(uint)(TranslucentBasePass_Shared_Forward_HasDirectionalLight != 0);
    float causticVisibility = validReceiver * hasDirectionalLight * receiverFacing * causticDepthMask * saturate(directionalLightVisibility);

    float3 causticRadiance = causticPattern * CAUSTICS_INTENSITY * causticVisibility;
    backgroundSceneColor *= 1.0f + causticRadiance;
    return backgroundSceneColor;
}

//||||||||||||||||||||||||||||||| WAVE NORMALS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| WAVE NORMALS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| WAVE NORMALS |||||||||||||||||||||||||||||||

float HashWrappedGridPoint(int2 gridPoint)
{
    float2 wrappedPoint = float2(gridPoint & 255);
    return frac(sin(dot(wrappedPoint, float2(127.1, 311.7))) * 43758.5);
}

float WrappedValueNoise2D(float2 position)
{
    ///*
    position += View_GameTime * 2.0;
    int2 cell = int2(floor(position));
    float2 blend = saturate(frac(position));
    blend = blend * blend * (3.0 - 2.0 * blend); // cubic Hermite curve

    float bottom = lerp(HashWrappedGridPoint(cell), HashWrappedGridPoint(cell + int2(1, 0)), blend.x);
    float top = lerp(HashWrappedGridPoint(cell + int2(0, 1)), HashWrappedGridPoint(cell + int2(1, 1)), blend.x);
    return lerp(bottom, top, blend.y);
    //*/

    //return View_PerlinNoiseVolumeTexture.SampleLevel(View_SharedBilinearWrappedSampler, float3(position * 0.025f, 0), 0).r;
    //return View_SpatiotemporalBlueNoiseVolumeTexture.SampleLevel(View_SharedBilinearWrappedSampler, float3(position * 0.1f, 0), 0).r;
}

float2 RotateDensityOctave(float2 value)
{
    return float2(mad(value.y,  0.809017, value.x * -0.587785), mad(value.y, -0.587785, value.x * -0.809017));
}

float EvaluateProceduralWaterDensity(float3 translatedWorldPosition, float4 vertexExpression, float materialPhase, bool largeScaleOnly = false, bool detailOnly = false)
{
    #if defined(WAVE_NORMAL_PROCEDURAL)
        float2 position = (translatedWorldPosition.xy - vertexExpression.xy) * 0.0025f;
        float2 translation = View_PreViewTranslation.xy * -0.0025f;

        float amplitude = WAVE_NORMAL_PROCEDURAL_AMPLITUDE;
        float frequency = WAVE_NORMAL_PROCEDURAL_FREQUENCY;
        float density = 0.0f;

        [unroll]
        for (int octave = 0; octave < WAVE_NORMAL_PROCEDURAL_OCTAVES; ++octave)
        {
            float2 scaledPosition = position * frequency;
            float2 scaledTranslation = translation * frequency;
            float2 wrappedNoiseUv = frac(frac(scaledTranslation * 0.01f) + frac(scaledPosition * 0.01f)) * 256.0f;
            float valueNoise = 0.5f * WrappedValueNoise2D(wrappedNoiseUv);
            float phaseJitter = frac(materialPhase * 7.95775f * sqrt(frequency * 0.00153938f));
            float2 phase = frac(frac(scaledTranslation) + frac(scaledPosition) + phaseJitter + valueNoise) * 6.28318530718f;
            float2 ridges = 1.0f - abs(sin(phase));
            float2 roundedRidges = lerp(ridges, abs(cos(phase)), ridges);
            density += (1.0f - sqrt(roundedRidges.x * roundedRidges.y)) * amplitude;

            //the first octave has the longest wavelength, so it is the procedural equivalent of the broad texture layer
            if (largeScaleOnly)
                return density;

            position = RotateDensityOctave(position);
            translation = RotateDensityOctave(translation);
            frequency *= 2.0f;
            amplitude *= 0.5f;
        }

        return density;
    #elif defined(WAVE_NORMAL_TEXTURES)
        float2 position = translatedWorldPosition.xy - vertexExpression.xy;

        float baseA = View_PerlinNoiseVolumeTexture.SampleLevel(View_SharedTrilinearWrappedSampler, float3(position * WAVE_NORMAL_TEXTURES_LAYER1_SCALE, frac(View_GameTime * WAVE_NORMAL_TEXTURES_LAYER1_TIME)), 0).r * WAVE_NORMAL_TEXTURES_LAYER1_INTENSITY;
        float baseB = View_PerlinNoiseVolumeTexture.SampleLevel(View_SharedTrilinearWrappedSampler, float3(position * WAVE_NORMAL_TEXTURES_LAYER2_SCALE, frac(View_GameTime * WAVE_NORMAL_TEXTURES_LAYER2_TIME)), 0).r * WAVE_NORMAL_TEXTURES_LAYER2_INTENSITY;
        float baseC = View_PerlinNoiseVolumeTexture.SampleLevel(View_SharedTrilinearWrappedSampler, float3(position * WAVE_NORMAL_TEXTURES_LAYER3_SCALE, frac(View_GameTime * WAVE_NORMAL_TEXTURES_LAYER3_TIME)), 0).r * WAVE_NORMAL_TEXTURES_LAYER3_INTENSITY;
        float baseD = View_PerlinNoiseVolumeTexture.SampleLevel(View_SharedTrilinearWrappedSampler, float3(position * WAVE_NORMAL_TEXTURES_LAYER4_SCALE, frac(View_GameTime * WAVE_NORMAL_TEXTURES_LAYER4_TIME)), 0).r * WAVE_NORMAL_TEXTURES_LAYER4_INTENSITY;

        //the caller passes a constant flag, allowing the compiler to remove the three unused detail samples here
        if (largeScaleOnly)
            return baseC;

        //the parallax trace can use just the detail layers after removing the broad swell.
        if (detailOnly)
            return baseA + baseB + baseD;

        return baseA + baseB + baseC + baseD;
    #else
        return 1.0f;
    #endif
}

float EvaluateWaterShorelineMask(float3 worldPosition, float4 heightAndFlowSample)
{
    float heightAboveReference = worldPosition.z - heightAndFlowSample.z * 100.0f;
    float shorelineMask =
        saturate(1.0f - heightAboveReference * 0.00333333f) *
        saturate(1.0f - heightAboveReference * 0.0025f) *
        saturate(1.0f - length(heightAndFlowSample.xy) * 0.00166667f);

    return shorelineMask;
}

WaterPattern EvaluateWaterPatternFromNoise(float3 vector_worldPosition, float4 vertexExpression, float4 heightAndFlowSample, float proceduralDensity, float perlinA, float perlinB)
{
    float shorelineMask = EvaluateWaterShorelineMask(vector_worldPosition, heightAndFlowSample);
    float shorelineMaskSquared = Square(shorelineMask);

    float densityBase = saturate(proceduralDensity * 0.1f) * 0.05f + 0.95f;
    float densityPowerEight = Square(Square(Square(densityBase)));
    float proceduralMask = saturate(densityPowerEight * (0.5f * sqrt(perlinA * perlinB) + 0.5f));
    float crestRange = saturate((vertexExpression.z - vertexExpression.w) * 0.0333333f);
    float crestFloor = saturate(abs(vertexExpression.w) * 0.0166667f);
    float crestWeight = Square(crestRange) * (1.0f - crestFloor) + crestFloor;
    float overlapMask = (float)(uint)(shorelineMaskSquared + proceduralMask > 1.0f);
    float rawBlend = sqrt(saturate((shorelineMaskSquared - 1.0f + proceduralMask) * proceduralMask)) * crestWeight * overlapMask;
    float densityBlend = rawBlend * rawBlend * (3.0f - 2.0f * rawBlend);

    WaterPattern result;
    result.Coverage = saturate(Square(Square(densityBlend)));
    result.DensityBlend = densityBlend;
    result.Displacement = shorelineMask * (proceduralMask * 4.0f - proceduralDensity) + proceduralDensity + densityBlend * 6.0f;

    return result;
}

WaterPattern EvaluateWaterPattern(float3 worldPosition, float4 vertexExpression, float4 heightAndFlowSample, float materialPhase, float proceduralDensity)
{
    float2 localPosition = worldPosition.xy - vertexExpression.xy;
    float perlinA = View_PerlinNoiseVolumeTexture.Sample(View_SharedTrilinearWrappedSampler, float3(localPosition * 0.00390625f, materialPhase * 0.0625f)).r;
    float perlinB = View_PerlinNoiseVolumeTexture.Sample(View_SharedTrilinearWrappedSampler, float3(materialPhase * 0.125f, localPosition * 0.001953125f)).r;

    return EvaluateWaterPatternFromNoise(worldPosition, vertexExpression, heightAndFlowSample, proceduralDensity, perlinA, perlinB);
}

float EvaluateWaterDisplacementAtPosition(
    float3 translatedWorldPosition,
    float3 worldPosition,
    float4 vertexExpression,
    float4 heightAndFlowSample,
    float materialPhase)
{
    #if defined(WAVE_NORMAL_PROCEDURAL)
        float proceduralDensity = EvaluateProceduralWaterDensity(translatedWorldPosition, vertexExpression, materialPhase);
    #elif defined(WAVE_NORMAL_TEXTURES)
        float proceduralDensity = EvaluateProceduralWaterDensity(worldPosition, vertexExpression, materialPhase);
    #else
        float proceduralDensity = 1.0f;
    #endif

    #if defined(WAVE_NORMAL_PARALLAX_OCCLUSION)
        //the trace has per-pixel loop counts, so its height samples must not depend on implicit screen derivatives
        //use the same explicit mip for the normal samples so their slopes match the height field we intersected
        //with no shoreline mask, the overlap and displacement blend are zero since proceduralMask is at most one.
        [branch]
        if (EvaluateWaterShorelineMask(worldPosition, heightAndFlowSample) == 0.0f)
            return proceduralDensity;

        float2 localPosition = worldPosition.xy - vertexExpression.xy;
        float perlinA = View_PerlinNoiseVolumeTexture.SampleLevel(View_SharedTrilinearWrappedSampler, float3(localPosition * 0.00390625f, materialPhase * 0.0625f), 0.0f).r;
        float perlinB = View_PerlinNoiseVolumeTexture.SampleLevel(View_SharedTrilinearWrappedSampler, float3(materialPhase * 0.125f, localPosition * 0.001953125f), 0.0f).r;

        return EvaluateWaterPatternFromNoise(worldPosition, vertexExpression, heightAndFlowSample, proceduralDensity, perlinA, perlinB).Displacement;
    #else
        return EvaluateWaterPattern(worldPosition, vertexExpression, heightAndFlowSample, materialPhase, proceduralDensity).Displacement;
    #endif
}

#if defined(WAVE_NORMAL_PARALLAX_OCCLUSION)
#if defined(WAVE_NORMAL_PARALLAX_EXCLUDE_LARGE_WAVES)
float EvaluateWaterLargeWaveDisplacementAtPosition(float3 translatedWorldPosition, float3 worldPosition, float4 vertexExpression, float4 heightAndFlowSample, float materialPhase)
{
    #if defined(WAVE_NORMAL_PROCEDURAL)
        float largeWaveDensity = EvaluateProceduralWaterDensity(translatedWorldPosition, vertexExpression, materialPhase, true);
    #elif defined(WAVE_NORMAL_TEXTURES)
        float largeWaveDensity = EvaluateProceduralWaterDensity(worldPosition, vertexExpression, materialPhase, true);
    #else
        return 0.0f;
    #endif

    #if defined(WAVE_NORMAL_PROCEDURAL) || defined(WAVE_NORMAL_TEXTURES)
        //match the broad density's contribution to the existing displacement, including its fade into shoreline waves
        float shorelineMask = EvaluateWaterShorelineMask(worldPosition, heightAndFlowSample);
        float densityDisplacementWeight = 1.0f - sqrt(Square(shorelineMask));

        return largeWaveDensity * densityDisplacementWeight;
    #endif
}
#endif

float EvaluateWaterParallaxDisplacementAtPosition(float3 translatedWorldPosition, float3 worldPosition, float4 vertexExpression, float4 heightAndFlowSample, float materialPhase)
{
    #if defined(WAVE_NORMAL_TEXTURES) && !defined(WAVE_NORMAL_PROCEDURAL) && defined(WAVE_NORMAL_PARALLAX_EXCLUDE_LARGE_WAVES)
        //without shoreline waves, the broad layer cancels when we subtract the swell.
        //sample the remaining detail layers directly to avoid reading and subtracting the broad layer.
        [branch]
        if (EvaluateWaterShorelineMask(worldPosition, heightAndFlowSample) == 0.0f)
        {
            float detailDensity = EvaluateProceduralWaterDensity(worldPosition, vertexExpression, materialPhase, false, true);
            return max(detailDensity, 0.0f);
        }
    #endif

    float displacement = EvaluateWaterDisplacementAtPosition(translatedWorldPosition, worldPosition, vertexExpression, heightAndFlowSample, materialPhase);

    #if defined(WAVE_NORMAL_PARALLAX_EXCLUDE_LARGE_WAVES)
        //removing this height from the trace prevents the large swell from dragging the smaller ripples sideways
        float largeWaveDisplacement = EvaluateWaterLargeWaveDisplacementAtPosition(translatedWorldPosition, worldPosition, vertexExpression, heightAndFlowSample, materialPhase);

        displacement = max(displacement - largeWaveDisplacement, 0.0f);
    #endif

    return displacement;
}

float3 EvaluateWaterParallaxOffset(InputStruct input, float3 translatedWorldPosition, float3 worldPosition, float3 cameraToPixelDirection, float4 heightAndFlowSample, float materialPhase)
{
    float3 waterPlaneNormal = SafeNormalize(input.TEXCOORD11.xyz);
    float3 pixelToCameraDirection = -cameraToPixelDirection;
    float viewPlaneDot = dot(waterPlaneNormal, pixelToCameraDirection);

    //fade the height near the horizon and over the same distance as the wave normals to avoid long, unstable offsets
    //the trace looks down from above the height field, so underwater views keep the original wave sampling position
    float grazingFade = saturate((viewPlaneDot - 0.02f) / 0.08f);
    float fadeDistance = input.SV_Position.w * 1.0e-5f;
    float distanceFade = rcp(Square(fadeDistance) + 1.0f);
    float heightScale = WAVE_NORMAL_PARALLAX_HEIGHT_SCALE * grazingFade * distanceFade;

    if (heightScale <= 0.0f)
        return float3(0.0f, 0.0f, 0.0f);

    //bound the active density layers, then allow another 4 cm for shoreline waves and 6 cm for their crest blend
    #if defined(WAVE_NORMAL_PROCEDURAL)
        float maximumDensity = WAVE_NORMAL_PROCEDURAL_AMPLITUDE * 2.0f * (1.0f - exp2(-(float)WAVE_NORMAL_PROCEDURAL_OCTAVES));

        #if defined(WAVE_NORMAL_PARALLAX_EXCLUDE_LARGE_WAVES) && WAVE_NORMAL_PROCEDURAL_OCTAVES > 0
            maximumDensity -= WAVE_NORMAL_PROCEDURAL_AMPLITUDE;
        #endif
    #elif defined(WAVE_NORMAL_TEXTURES)
        float maximumDensity = WAVE_NORMAL_TEXTURES_LAYER1_INTENSITY + WAVE_NORMAL_TEXTURES_LAYER2_INTENSITY + WAVE_NORMAL_TEXTURES_LAYER3_INTENSITY + WAVE_NORMAL_TEXTURES_LAYER4_INTENSITY;

        #if defined(WAVE_NORMAL_PARALLAX_EXCLUDE_LARGE_WAVES)
            maximumDensity -= WAVE_NORMAL_TEXTURES_LAYER3_INTENSITY;
        #endif
    #else
        float maximumDensity = 1.0f;
    #endif

    float maximumHeight = (maximumDensity + 10.0f) * heightScale;
    float3 tangentViewDirection = pixelToCameraDirection - waterPlaneNormal * viewPlaneDot;
    float3 rayStartOffset = tangentViewDirection * (maximumHeight / max(viewPlaneDot, 0.1f));

    //start above all crests on the camera ray, then march toward the original water plane until a wave occludes it
    int stepCount = max(1, (int)lerp((float)WAVE_NORMAL_PARALLAX_MAX_STEPS, (float)WAVE_NORMAL_PARALLAX_MIN_STEPS, saturate(viewPlaneDot)));

    #if defined(WAVE_NORMAL_PARALLAX_SCREEN_FOOTPRINT_STEPS)
    {
        //the march slides the wave lookup from the pixel toward rayStartOffset; project that span to the screen
        float4 spanStartClip = TransformHomogeneous(translatedWorldPosition, View_TranslatedWorldToClip);
        float4 spanEndClip = TransformHomogeneous(translatedWorldPosition + rayStartOffset, View_TranslatedWorldToClip);

        if (spanStartClip.w > 1.0e-4f && spanEndClip.w > 1.0e-4f)
        {
            float2 spanPixels = (spanEndClip.xy / spanEndClip.w - spanStartClip.xy / spanStartClip.w) * 0.5f * View_ViewSizeAndInvSize.xy;
            float footprintStepCount = ceil(length(spanPixels) * rcp(max(WAVE_NORMAL_PARALLAX_SCREEN_FOOTPRINT_PIXELS_PER_STEP, 1.0e-3f)));
            int minimumStepCount = min(max(1, WAVE_NORMAL_PARALLAX_MIN_STEPS), stepCount);

            stepCount = clamp((int)min(footprintStepCount, (float)stepCount), minimumStepCount, stepCount);
        }
    }
    #endif

    float inverseStepCount = rcp((float)stepCount);
    float previousRayDepth = 0.0f;
    //the height difference at the ray start (depth 0) only reaches the result when every step and refinement lands below
    //the field; it is evaluated lazily after refinement in that case instead of for every pixel.
    float previousHeightDifference = 0.0f;
    float currentRayDepth = 0.0f;
    float currentHeightDifference = 0.0f;

    //WAVE_NORMAL_PARALLAX_BATCH_STEPS > 1 evaluates that many independent heights per iteration and walks them in ray
    //order (same crossing and bracket as one step at a time; a short final batch repeats the last address and is never
    //examined). 2026-12-12: batches of 2 and 4 measured no faster than 1 at the coastal overlook (the march is limited by
    //3D texture filtering, not latency), so 1 is the default; only the lazy ray-start evaluation saved time (~0.06 ms).
    #ifndef WAVE_NORMAL_PARALLAX_BATCH_STEPS
        //[NO CONFIG]
        #define WAVE_NORMAL_PARALLAX_BATCH_STEPS 1
    #endif

    [loop]
    for (int firstStep = 1; firstStep <= stepCount; firstStep += WAVE_NORMAL_PARALLAX_BATCH_STEPS)
    {
        float batchRayDepth[WAVE_NORMAL_PARALLAX_BATCH_STEPS];
        float batchHeightDifference[WAVE_NORMAL_PARALLAX_BATCH_STEPS];

        [unroll]
        for (int fetch = 0; fetch < WAVE_NORMAL_PARALLAX_BATCH_STEPS; ++fetch)
        {
            int stepIndex = min(firstStep + fetch, stepCount);
            float rayDepth = (float)stepIndex * inverseStepCount;

            float3 sampleOffset = rayStartOffset * (1.0f - rayDepth);
            float waveHeight = EvaluateWaterParallaxDisplacementAtPosition(translatedWorldPosition + sampleOffset, worldPosition + sampleOffset, input.VERTEX_EXPRESSION, heightAndFlowSample, materialPhase) * heightScale;

            batchRayDepth[fetch] = rayDepth;
            batchHeightDifference[fetch] = maximumHeight * (1.0f - rayDepth) - waveHeight;
        }

        bool marchFinished = false;

        [unroll]
        for (int tap = 0; tap < WAVE_NORMAL_PARALLAX_BATCH_STEPS; ++tap)
        {
            if (firstStep + tap > stepCount)
            {
                marchFinished = true;
                break;
            }

            currentRayDepth = batchRayDepth[tap];
            currentHeightDifference = batchHeightDifference[tap];

            if (currentHeightDifference <= 0.0f)
            {
                marchFinished = true;
                break;
            }

            previousRayDepth = currentRayDepth;
            previousHeightDifference = currentHeightDifference;
        }

        if (marchFinished)
            break;
    }

    //keep the last point above the field and the first point below it as a bracket while refining the intersection
    [loop]
    for (int refinementIndex = 0; refinementIndex < WAVE_NORMAL_PARALLAX_REFINEMENT_STEPS; ++refinementIndex)
    {
        float refinedRayDepth = (previousRayDepth + currentRayDepth) * 0.5f;
        float3 sampleOffset = rayStartOffset * (1.0f - refinedRayDepth);
        float waveHeight = EvaluateWaterParallaxDisplacementAtPosition(translatedWorldPosition + sampleOffset, worldPosition + sampleOffset, input.VERTEX_EXPRESSION, heightAndFlowSample, materialPhase) * heightScale;
        float refinedHeightDifference = maximumHeight * (1.0f - refinedRayDepth) - waveHeight;

        if (refinedHeightDifference > 0.0f)
        {
            previousRayDepth = refinedRayDepth;
            previousHeightDifference = refinedHeightDifference;
        }
        else
        {
            currentRayDepth = refinedRayDepth;
            currentHeightDifference = refinedHeightDifference;
        }
    }

    //every step and refinement depth is above zero, so a zero bracket start means the ray start was never replaced.
    [branch]
    if (previousRayDepth == 0.0f)
        previousHeightDifference = maximumHeight - EvaluateWaterParallaxDisplacementAtPosition(translatedWorldPosition + rayStartOffset, worldPosition + rayStartOffset, input.VERTEX_EXPRESSION, heightAndFlowSample, materialPhase) * heightScale;

    float intersectionWeight = saturate(previousHeightDifference / max(previousHeightDifference - currentHeightDifference, 1.0e-6f));
    float intersectionDepth = lerp(previousRayDepth, currentRayDepth, intersectionWeight);

    return rayStartOffset * (1.0f - intersectionDepth);
}
#endif

float EvaluateWaterNormalDisplacementAtPosition(float3 translatedWorldPosition, float3 worldPosition, float4 vertexExpression, float4 heightAndFlowSample, float materialPhase, float3 parallaxOffset)
{
    float3 shiftedTranslatedWorldPosition = translatedWorldPosition + parallaxOffset;
    float3 shiftedWorldPosition = worldPosition + parallaxOffset;
    float displacement = EvaluateWaterDisplacementAtPosition(shiftedTranslatedWorldPosition, shiftedWorldPosition, vertexExpression, heightAndFlowSample, materialPhase);

    #if defined(WAVE_NORMAL_PARALLAX_OCCLUSION) && defined(WAVE_NORMAL_PARALLAX_EXCLUDE_LARGE_WAVES)
        //replace the shifted broad swell with its unshifted height before taking normal differences
        //this preserves the original swell slope while the detail height still follows the parallax intersection
        float shiftedLargeWaveDisplacement = EvaluateWaterLargeWaveDisplacementAtPosition(shiftedTranslatedWorldPosition, shiftedWorldPosition, vertexExpression, heightAndFlowSample, materialPhase);
        float originalLargeWaveDisplacement = EvaluateWaterLargeWaveDisplacementAtPosition(translatedWorldPosition, worldPosition, vertexExpression, heightAndFlowSample, materialPhase);

        displacement += originalLargeWaveDisplacement - shiftedLargeWaveDisplacement;
    #endif

    return displacement;
}

float3 EvaluateWaterNormalHighQuality(
    InputStruct input,
    float3 translatedWorldPosition,
    float3 worldPosition,
    float4 heightAndFlowSample,
    float materialPhase,
    float3 parallaxOffset)
{
    float3 tangentZ = SafeNormalize(input.TEXCOORD11.xyz);
    float3 tangentX = SafeNormalize(input.TEXCOORD10.xyz - tangentZ * dot(input.TEXCOORD10.xyz, tangentZ));
    float3 tangentY = SafeNormalize(-cross(tangentX, tangentZ)) * input.TEXCOORD11.w;

    const float sampleDistance = WAVE_NORMAL_HIGH_QUALITY_SAMPLE_DISTANCE_CM;
    float3 positionOffsetX = tangentX * sampleDistance;
    float3 positionOffsetY = tangentY * sampleDistance;

    float displacementNegativeX = EvaluateWaterNormalDisplacementAtPosition(translatedWorldPosition - positionOffsetX, worldPosition - positionOffsetX, input.VERTEX_EXPRESSION, heightAndFlowSample, materialPhase, parallaxOffset);
    float displacementPositiveX = EvaluateWaterNormalDisplacementAtPosition(translatedWorldPosition + positionOffsetX, worldPosition + positionOffsetX, input.VERTEX_EXPRESSION, heightAndFlowSample, materialPhase, parallaxOffset);
    float displacementNegativeY = EvaluateWaterNormalDisplacementAtPosition(translatedWorldPosition - positionOffsetY, worldPosition - positionOffsetY, input.VERTEX_EXPRESSION, heightAndFlowSample, materialPhase, parallaxOffset);
    float displacementPositiveY = EvaluateWaterNormalDisplacementAtPosition(translatedWorldPosition + positionOffsetY, worldPosition + positionOffsetY, input.VERTEX_EXPRESSION, heightAndFlowSample, materialPhase, parallaxOffset);

    float inverseSampleSpan = rcp(2.0f * sampleDistance);
    float displacementSlopeX = (displacementPositiveX - displacementNegativeX) * inverseSampleSpan;
    float displacementSlopeY = (displacementPositiveY - displacementNegativeY) * inverseSampleSpan;
    float3 displacedNormal = SafeNormalize(tangentZ - tangentX * displacementSlopeX - tangentY * displacementSlopeY);

    float fadeDistance = input.SV_Position.w * 1.0e-5f;
    float normalFade = rcp(Square(fadeDistance) + 1.0f);
    return SafeNormalize(lerp(float3(0.0f, 0.0f, 1.0f), displacedNormal, normalFade));
}

float3 EvaluateWaterNormal(InputStruct input, float3 translatedWorldPosition, float displacement)
{
    float3 tangentX = input.TEXCOORD10.xyz;
    float3 tangentZ = input.TEXCOORD11.xyz;
    float3 tangentY = -cross(tangentX, tangentZ) * input.TEXCOORD11.w;

    float3 positionDx = ddx_fine(translatedWorldPosition);
    float3 positionDy = ddy_fine(translatedWorldPosition);
    float3 geometricNormal = SafeNormalize(cross(positionDx, positionDy));
    float3 displacedPosition = translatedWorldPosition + geometricNormal * displacement;
    float3 displacedNormal = SafeNormalize(cross(ddx_fine(displacedPosition), ddy_fine(displacedPosition)));
    float3 correctedNormal = SafeNormalize(tangentZ - geometricNormal + displacedNormal);

    float fadeDistance = input.SV_Position.w * 1.0e-5f;
    float normalFade = rcp(Square(fadeDistance) + 1.0f);
    float3 tangentNormal = lerp(float3(tangentX.z, tangentY.z, tangentZ.z), float3(dot(tangentX, correctedNormal), dot(tangentY, correctedNormal), dot(tangentZ, correctedNormal)), normalFade);
    tangentNormal = SafeNormalize(tangentNormal);
    return SafeNormalize(tangentX * tangentNormal.x + tangentY * tangentNormal.y + tangentZ * tangentNormal.z);
}

//||||||||||||||||||||||||||||||| CUBEMAP REFLECTIONS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CUBEMAP REFLECTIONS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CUBEMAP REFLECTIONS |||||||||||||||||||||||||||||||

#if defined(GLOBAL_MODE_TIME_OF_DAY)
    ReflectionCaptureLighting SampleCubemapReflections(SurfaceState surface, int clusterCellIndex)
    {
        ReflectionCaptureLighting result = (ReflectionCaptureLighting)0;
        result.Specular = GetApproximateSkyReflection(surface.ReflectionDirection.xzy, View_DirectionalLightColor, View_DirectionalLightDirection) * View_OneOverPreExposure;
        return result;
    }
#else
    #if defined(ORIGINAL_CUBEMAP_REFLECTION_SHADING)
        ReflectionCaptureLighting SampleCubemapReflections(SurfaceState surface, int clusterCellIndex)
        {
            ReflectionCaptureLighting result = (ReflectionCaptureLighting)0;

            uint captureCellIndex = (uint)(TranslucentBasePass_Shared_Forward_NumGridCells + clusterCellIndex);
            uint gridHeaderIndex = captureCellIndex * 2u;
            uint captureCount = min(TranslucentBasePass_Shared_Forward_NumCulledLightsGrid.Load(gridHeaderIndex), (uint)TranslucentBasePass_Shared_Forward_NumReflectionCaptures);

            if (captureCount == 0u)
                return result;

            uint captureListOffset = TranslucentBasePass_Shared_Forward_NumCulledLightsGrid.Load(gridHeaderIndex | 1u);
            float roughness = saturate(surface.FilteredRoughness);
            float reflectionMip = clamp((7.0f - 3.0f * roughness) * roughness, 0.0f, 4.0f);
            float totalInfluence = 0.0f;

            [loop]
            for (uint listIndex = 0u; listIndex < captureCount; ++listIndex)
            {
                uint captureIndex = TranslucentBasePass_Shared_Forward_CulledLightDataGrid.Load(captureListOffset + listIndex);
                float4 positionAndRadius = ReflectionCapture_PositionAndRadius[captureIndex];
                float4 properties = ReflectionCapture_CaptureProperties[captureIndex];
                float influence = saturate(1.0f - distance(surface.WorldPosition, positionAndRadius.xyz) / max(1.0f, positionAndRadius.w));

                if (influence <= 0.0f)
                    continue;

                int cubemapIndex = (int)properties.y;
                float brightness = exp2(properties.x);

                float3 reflected = ReflectionCubemaps[NonUniformResourceIndex(cubemapIndex)].SampleLevel(View_SharedTrilinearClampedSampler, surface.ReflectionDirection, reflectionMip).rgb;
                float3 reflectedMip8 = ReflectionCubemaps[NonUniformResourceIndex(cubemapIndex)].SampleLevel(View_SharedBilinearClampedSampler, surface.ReflectionDirection, 8.0f).rgb;
                float3 normalMip4 = ReflectionCubemaps[NonUniformResourceIndex(cubemapIndex)].SampleLevel(View_SharedBilinearClampedSampler, surface.Normal, 4.0f).rgb;
                float3 normalMip8 = ReflectionCubemaps[NonUniformResourceIndex(cubemapIndex)].SampleLevel(View_SharedBilinearClampedSampler, surface.Normal, 8.0f).rgb;

                result.Specular += log2(max(1.0e-9f, reflected * brightness)) * influence;
                result.SecondarySpecular += log2(max(1.0e-9f, reflectedMip8 * brightness)) * influence;

                result.Diffuse += log2(max(1.0e-9f, normalMip4 * brightness)) * influence;
                result.SecondaryDiffuse += log2(max(1.0e-9f, normalMip8 * brightness)) * influence;

                totalInfluence += influence;
            }

            if (totalInfluence > 1.0e-4f)
            {
                float inverseInfluence = rcp(totalInfluence);

                result.Specular = exp2(result.Specular * inverseInfluence);
                result.SecondarySpecular = exp2(result.SecondarySpecular * inverseInfluence);

                result.Diffuse = exp2(result.Diffuse * inverseInfluence);
                result.SecondaryDiffuse = exp2(result.SecondaryDiffuse * inverseInfluence);
            }
        
            return result;
        }
    #else
        ReflectionCaptureLighting SampleCubemapReflections(SurfaceState surface, int clusterCellIndex)
        {
            ReflectionCaptureLighting result = (ReflectionCaptureLighting)0;

            uint captureCellIndex = (uint)(TranslucentBasePass_Shared_Forward_NumGridCells + clusterCellIndex);
            uint gridHeaderIndex = captureCellIndex * 2u;
            uint captureCount = min(TranslucentBasePass_Shared_Forward_NumCulledLightsGrid.Load(gridHeaderIndex), (uint)TranslucentBasePass_Shared_Forward_NumReflectionCaptures);

            if (captureCount == 0u)
                return result;

            uint captureListOffset = TranslucentBasePass_Shared_Forward_NumCulledLightsGrid.Load(gridHeaderIndex | 1u);
            float totalInfluence = 0.0f;

            [loop]
            for (uint listIndex = 0u; listIndex < captureCount; ++listIndex)
            {
                uint captureIndex = TranslucentBasePass_Shared_Forward_CulledLightDataGrid.Load(captureListOffset + listIndex);
                float4 positionAndRadius = ReflectionCapture_PositionAndRadius[captureIndex];
                float4 properties = ReflectionCapture_CaptureProperties[captureIndex];
                float influence = saturate(1.0f - distance(surface.WorldPosition, positionAndRadius.xyz) / max(1.0f, positionAndRadius.w));

                if (influence <= 0.0f)
                    continue;

                int cubemapIndex = (int)properties.y;
                float brightness = exp2(properties.x);
                float3 reflected = ReflectionCubemaps[NonUniformResourceIndex(cubemapIndex)].SampleLevel(View_SharedTrilinearClampedSampler, surface.ReflectionDirection, 0).rgb;

                result.Diffuse += log2(max(1.0e-9f, reflected * brightness)) * influence;
                totalInfluence += influence;
            }

            if (totalInfluence > 1.0e-4f)
            {
                float inverseInfluence = rcp(totalInfluence);
                result.Diffuse = exp2(result.Diffuse * inverseInfluence);
            }

            return result;
        }
    #endif
#endif

//||||||||||||||||||||||||||||||| SCREEN SPACE REFLECTIONS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SCREEN SPACE REFLECTIONS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SCREEN SPACE REFLECTIONS |||||||||||||||||||||||||||||||

HZBTraceResult TraceHierarchicalZ(float3 rayStartNdc, float3 rayEndNdc, float2 projectedLimitNdc, float projectedLimitDepth, float2 hzbUvScale, float randomOffset)
{
    HZBTraceResult result = (HZBTraceResult)0;

    float3 rayDelta = rayEndNdc - rayStartNdc;
    float2 projectedDelta = projectedLimitNdc - rayStartNdc.xy;
    float halfScreenLength = 0.5 * length(rayDelta.xy);

    //clip the screen-space ray to the conservative unit-square footprint used by the original UE forward-translucency HZB traversal.
    float2 centeredRay = rayDelta.xy + halfScreenLength * rayStartNdc.xy;
    float2 outsideDistance = max(abs(centeredRay) - halfScreenLength, 0.0);
    float2 remainingFraction = 1.0 - outsideDistance / abs(rayDelta.xy);
    float clipScale = min(remainingFraction.x, remainingFraction.y) / halfScreenLength;
    float3 traceStep = clipScale * rayDelta;
    float thickness = max(abs(traceStep.z), rayStartNdc.z - projectedLimitDepth);

#if !defined(SSR_RAYMARCH_USE_FULL_RES_SCENE_DEPTH)
    uint hzbWidth, hzbHeight, hzbMipCount;
    TranslucentBasePass_HZBTexture.GetDimensions(0, hzbWidth, hzbHeight, hzbMipCount);
#endif

    float projectedLength = length(projectedDelta);
    float stepLength = max(length(traceStep.xy), 1.0e-4);
    const uint configuredStepCount = max((uint)SSR_RAYMARCH_STEP_COUNT, 1u);
    float inverseConfiguredStepCount = rcp((float)configuredStepCount);
    uint traceStepCount = clamp((uint)ceil(saturate(projectedLength / stepLength) * (float)configuredStepCount + randomOffset), 1u, configuredStepCount);

    float2 traceUv = float2(rayStartNdc.x * 0.5 + 0.5, 0.5 - rayStartNdc.y * 0.5) * hzbUvScale;
    float2 uvStep = float2(hzbUvScale.x * 0.5f * inverseConfiguredStepCount * traceStep.x, hzbUvScale.y * -0.5f * inverseConfiguredStepCount * traceStep.y);
    float depthStep = traceStep.z * inverseConfiguredStepCount;
    thickness *= inverseConfiguredStepCount * SSR_RAYMARCH_THICKNESS_SCALE;

    float previousDepthDelta = 0.0;

    int2 viewportMin = int2(View_ViewRectMin.xy);
    int2 viewportMax = viewportMin + int2(View_ViewSizeAndInvSize.xy) - 1;

    //let four independent depth reads overlap, while keeping the hit interpolation in ray order
    static const uint batchSize = 4u;

    [loop]
    for (uint firstStep = 0u; firstStep < traceStepCount; firstStep += batchSize)
    {
        float sceneDepths[batchSize];

        [unroll]
        for (uint fetch = 0u; fetch < batchSize; ++fetch)
        {
            //repeat the final valid address for any padding in a short batch
            uint stepIndex = min(firstStep + fetch, traceStepCount - 1u);
            float sampleTime = (float)stepIndex + randomOffset;
            float2 sampleUv = mad(sampleTime, uvStep, traceUv);


#if defined(SSR_RAYMARCH_USE_FULL_RES_SCENE_DEPTH)
            float2 viewportUv = saturate(sampleUv / max(hzbUvScale, 1.0e-6f));
            int2 texel = clamp(int2(View_ViewRectMin.xy + viewportUv * View_ViewSizeAndInvSize.xy), viewportMin, viewportMax);
            sceneDepths[fetch] = TranslucentBasePass_SceneTextures_SceneDepthTexture.Load(int3(texel, 0)).x;
#else
            int2 texel = int2(floor(sampleUv * float2(hzbWidth, hzbHeight)));
            sceneDepths[fetch] = TranslucentBasePass_HZBTexture.Load(int3(texel, 0)).x;
#endif
        }

        [unroll]
        for (uint tap = 0u; tap < batchSize; ++tap)
        {
            uint stepIndex = firstStep + tap;

            if (stepIndex >= traceStepCount)
                break;

            float sceneDepth = sceneDepths[tap];
            float sampleTime = (float)stepIndex + randomOffset;
            float rayDepth = mad(sampleTime, depthStep, rayStartNdc.z);
            float depthDelta = rayDepth - sceneDepth;
            bool crossedSurface = abs(-thickness - depthDelta) < thickness;

            // In reversed-Z, a zero depth is the far-plane/sky clear. Keep it as a
            // separate result type instead of allowing it to become a finite hit.
            // The full-resolution SceneDepth texel is checked again by the resolve.
            bool hitSky = depthStep < 0.0 && crossedSurface && sceneDepth == 0.0 && rayDepth <= max(thickness, 1.0e-6);

            if (crossedSurface && (sceneDepth != 0.0 || hitSky))
            {
                float previous = stepIndex == 0u ? depthDelta - depthStep : previousDepthDelta;
                float interpolation = saturate(previous / (previous - depthDelta));
                float hitTime = abs(randomOffset - 1.0 + (float)stepIndex + interpolation);
                result.HZBUv = mad(hitTime, uvStep, traceUv);
                result.DeviceZ = hitSky ? 0.0 : mad(hitTime, depthStep, rayStartNdc.z);
                result.IsSkyPixel = hitSky;
                float edgeFade = min(hitTime * 0.125, 1.0);
                result.Confidence = hitSky ? 1.0 : 1.0 - edgeFade * edgeFade;
                return result;
            }

            previousDepthDelta = depthDelta;
        }
    }

    // The jittered loop does not necessarily sample its end boundary. Catch a
    // ray that reaches/passes the finite reversed-Z far plane in that interval.
    if (depthStep < 0.0)
    {
        float farPlaneTime = rayStartNdc.z / -depthStep;
        float traceEndTime = (float)traceStepCount;

        if (farPlaneTime >= 0.0 && farPlaneTime <= traceEndTime)
        {
            result.HZBUv = mad(farPlaneTime, uvStep, traceUv);
            result.DeviceZ = 0.0;
            result.Confidence = 1.0;
            result.IsSkyPixel = true;
            return result;
        }
    }

    return result;
}

float4 EvaluateScreenSpaceReflection(SurfaceState surface, float3 waterPlaneNormal, float pixelDepth, float randomOffset, out bool skyPixel)
{
    skyPixel = false;

    #if defined(SSR_WATER_PLANE_REJECTION)
        //A perturbed wave normal can bend the reflection ray beneath the
        //underlying water surface. Reject it before paying for the march.
        if (dot(surface.ReflectionDirection, waterPlaneNormal) <= 0.0f)
            return 0.0f;
    #endif

    float4 hzbUvFactorAndInverse = TranslucentBasePass_HZBUvFactorAndInvFactor;

    //Project the shaded point and the reflection-ray endpoint to clip space.
    //The nested mad order mirrors the original DXIL matrix expansion.
    float3 reflectionRayEndTranslated = mad(surface.ReflectionDirection, pixelDepth, surface.TranslatedWorldPosition);
    float4 reflectionStartClip = mad(surface.TranslatedWorldPosition.z, View_TranslatedWorldToClip[2], mad(surface.TranslatedWorldPosition.y, View_TranslatedWorldToClip[1], surface.TranslatedWorldPosition.x * View_TranslatedWorldToClip[0])) + View_TranslatedWorldToClip[3];
    float4 reflectionEndClip = mad(reflectionRayEndTranslated.z, View_TranslatedWorldToClip[2], mad(reflectionRayEndTranslated.y, View_TranslatedWorldToClip[1], reflectionRayEndTranslated.x * View_TranslatedWorldToClip[0])) + View_TranslatedWorldToClip[3];

    float inverseStartW = rcp(reflectionStartClip.w);
    float inverseEndW = rcp(reflectionEndClip.w);
    float roughnessRayScale = 10.0 / max(1.0e-5, surface.RoughnessSquared);
    float3 reflectionStartNdc = reflectionStartClip.xyz * inverseStartW;
    reflectionStartNdc.z += 0.05 * inverseStartW;
    float3 reflectionEndNdc = reflectionEndClip.xyz * inverseEndW;

    float projectedRayW = View_ViewToClip[0].w * roughnessRayScale + reflectionStartClip.w;
    float2 projectedRayXY = (View_ViewToClip[0].xy * roughnessRayScale + reflectionStartClip.xy) / projectedRayW;
    float projectedRayDepth = mad(pixelDepth, View_ViewToClip[2].z, reflectionStartClip.z) / mad(pixelDepth, View_ViewToClip[2].w, reflectionStartClip.w);

    HZBTraceResult reflectionHit = TraceHierarchicalZ(reflectionStartNdc, reflectionEndNdc, projectedRayXY, projectedRayDepth, hzbUvFactorAndInverse.xy, randomOffset);
    //HZBTraceResult reflectionHit = TraceHierarchicalZ(reflectionStartNdc, reflectionEndNdc, projectedRayXY, projectedRayDepth, hzbUvFactorAndInverse.xy, 0.0f);

    //with an infinite reversed-Z projection, DeviceZ approaches zero without crossing it. 
    //if the HZB trace misses, project the reflection direction itself (w = 0) to the screen-space point at infinity and use that as a candidate. 
    //full-resolution depth validation below decides whether it is genuinely sky.
    if (reflectionHit.Confidence <= 0.0)
    {
        float4 reflectionDirectionClip =
            surface.ReflectionDirection.x * View_TranslatedWorldToClip[0] +
            surface.ReflectionDirection.y * View_TranslatedWorldToClip[1] +
            surface.ReflectionDirection.z * View_TranslatedWorldToClip[2];

        bool travelsDeeperIntoView = reflectionDirectionClip.w > 1.0e-6;

        if (travelsDeeperIntoView)
        {
            float2 skyNdc = reflectionDirectionClip.xy / reflectionDirectionClip.w;
            bool skyDirectionIsOnScreen = all(abs(skyNdc) <= 1.0);

            if (skyDirectionIsOnScreen)
            {
                reflectionHit.HZBUv = float2(skyNdc.x * 0.5 + 0.5, 0.5 - skyNdc.y * 0.5) * hzbUvFactorAndInverse.xy;
                reflectionHit.DeviceZ = 0.0;
                reflectionHit.Confidence = 1.0;
                reflectionHit.IsSkyPixel = true;
            }
        }
    }

    float reflectionHitConfidence = reflectionHit.Confidence;

    //resolve the HZB hit into the scene-color/depth buffers.
    float4 screenSpaceReflection = 0.0;
    float2 reflectionHitNdc = float2(saturate(reflectionHit.HZBUv.x * hzbUvFactorAndInverse.z) * 2.0 - 1.0, 1.0 - saturate(reflectionHit.HZBUv.y * hzbUvFactorAndInverse.w) * 2.0);
    bool skyCandidate = reflectionHit.IsSkyPixel;

    if (reflectionHitConfidence > 0.0)
    {
        //fold coordinates outside [-1,1] back toward the viewport edge.
        float2 correctedHitNdc = clamp(reflectionHitNdc - 2.0 * sign(reflectionHitNdc) * max(0.0, abs(reflectionHitNdc) - 1.0), -1.0, 1.0);

        uint4 sceneColorDimensions;

        TranslucentBasePass_SceneColorCopyTexture.GetDimensions(0, sceneColorDimensions.x, sceneColorDimensions.y, sceneColorDimensions.z);

        float2 sceneColorUv = View_ScreenPositionScaleBias.xy * correctedHitNdc + View_ScreenPositionScaleBias.wz;
        int2 viewportMin = int2(View_ViewRectMin.xy);
        int2 viewportMax = int2(View_ViewRectMin.xy + View_ViewSizeAndInvSize.xy) - 1;
        int2 hitTexel = clamp(int2(float2(sceneColorDimensions.xy) * sceneColorUv), viewportMin, viewportMax);

        float sceneDepth = TranslucentBasePass_SceneTextures_SceneDepthTexture.Load(int3(hitTexel, 0)).x;

        if (skyCandidate)
        {
            //a conservative HZB can report sky over a full-resolution surface;
            //only expose the boolean when the resolved texel is truly sky.
            //deliberately leave SSR color and alpha at zero: SceneColor is black for sky in this pass, so the confirmed sky result is only a visibility signal for the later cubemap-reflection path.
            skyPixel = sceneDepth == 0.0;
        }
        else
        {
            //A finite trace must still resolve to finite full-resolution depth.
            //Without this check, a mismatched sky texel becomes an opaque black
            //SSR hit because SceneColor is clear when this water pass executes.
            bool acceptReflectionHit = sceneDepth != 0.0f;

            #if defined(SSR_WATER_PLANE_REJECTION)
                if (acceptReflectionHit)
                {
                    float3 hitTranslatedWorldPosition = ReconstructTranslatedWorldPosition(float2(hitTexel) + 0.5f, sceneDepth);
                    float hitHeightAboveWaterPlane = dot(hitTranslatedWorldPosition - surface.TranslatedWorldPosition, waterPlaneNormal);
                    acceptReflectionHit = hitHeightAboveWaterPlane >= -SSR_WATER_PLANE_REJECTION_BIAS_CM;
                }
            #endif

            if (acceptReflectionHit)
            {
                float3 reflectedSceneColor = TranslucentBasePass_SceneColorCopyTexture.Load(int3(hitTexel, 0)).rgb;
                screenSpaceReflection.rgb = View_OneOverPreExposure * min(reflectedSceneColor, 65504.0);
                screenSpaceReflection.a = reflectionHitConfidence;
            }
        }
    }

    return screenSpaceReflection;
}

//||||||||||||||||||||||||||||||| SHARED SHADOW MAPS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHARED SHADOW MAPS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHARED SHADOW MAPS |||||||||||||||||||||||||||||||

float SignedUnit(float value)
{
    return (float)((int)(value > 0.0f) - (int)(value < 0.0f));
}

float2 SafeNormalizeShadowDirection(float2 value)
{
    float lengthSquared = dot(value, value);
    return lengthSquared < 1.0e-24f ? 0.0f : value * rsqrt(lengthSquared);
}

//treat (shadow U, shadow V, receiver depth) as a screen-space plane. 
//the original shader uses this normal to orient its stochastic PCF footprint.
float3 ComputeShadowReceiverPlaneNormal(float2 shadowUv, float receiverDepth)
{
    float3 shadowDx = float3(ddx_fine(shadowUv), ddx_fine(receiverDepth));
    float3 shadowDy = float3(ddy_fine(shadowUv), ddy_fine(receiverDepth));
    return cross(shadowDx, shadowDy);
}

float4 CompareGatheredShadowDepths(float4 shadowDepths, float receiverDepth)
{
    const float depthStep = 1.0f / 65535.0f;
    float4 visibility = saturate((shadowDepths - receiverDepth + depthStep) * 65535.0f + 1.0f);

    //depths near one represent unwritten texels in this shadow-map format.
    return float4(
        shadowDepths.x > 0.99f ? 1.0f : visibility.x,
        shadowDepths.y > 0.99f ? 1.0f : visibility.y,
        shadowDepths.z > 0.99f ? 1.0f : visibility.z,
        shadowDepths.w > 0.99f ? 1.0f : visibility.w);
}

//unreal's gathered 3x3 PCF reconstruction.
//four GatherRed calls provide the overlapping 4x4 footprint, and the edge samples are weighted by the fractional location inside the current shadow texel.
float FilterGatheredShadow3x3(float2 texelFraction, float4 upperLeft, float4 upperRight, float4 lowerLeft, float4 lowerRight)
{
    float4 horizontalRows;
    horizontalRows.x = upperLeft.w * (1.0f - texelFraction.x) + upperLeft.z + upperRight.w + upperRight.z * texelFraction.x;
    horizontalRows.y = upperLeft.x * (1.0f - texelFraction.x) + upperLeft.y + upperRight.x + upperRight.y * texelFraction.x;
    horizontalRows.z = lowerLeft.w * (1.0f - texelFraction.x) + lowerLeft.z + lowerRight.w + lowerRight.z * texelFraction.x;
    horizontalRows.w = lowerLeft.x * (1.0f - texelFraction.x) + lowerLeft.y + lowerRight.x + lowerRight.y * texelFraction.x;

    return dot(horizontalRows, float4(1.0f - texelFraction.y, 1.0f, 1.0f, texelFraction.y)) * (1.0f / 9.0f);
}

float4 GatherWaterShadowMapRed(int shadowMapIndex, float2 uv, int2 offset)
{
    #if defined(WATER_SHADER_1_0_0_4_VERSION)
        return TranslucentBasePass_Shared_Forward_DirectionalLightShadowmapAtlas.GatherRed(View_SharedPointClampedSampler, uv, offset);
    #else
        return ShadowMaps[NonUniformResourceIndex(shadowMapIndex)].GatherRed(View_SharedPointClampedSampler, uv, offset);
    #endif
}

void GetWaterShadowMapDimensions(int shadowMapIndex, out uint width, out uint height, out uint mipCount)
{
    #if defined(WATER_SHADER_1_0_0_4_VERSION)
        TranslucentBasePass_Shared_Forward_DirectionalLightShadowmapAtlas.GetDimensions(0, width, height, mipCount);
    #else
        ShadowMaps[NonUniformResourceIndex(shadowMapIndex)].GetDimensions(0, width, height, mipCount);
    #endif
}

//||||||||||||||||||||||||||||||| DIRECTIONAL CASCADED SHADOW MAPS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DIRECTIONAL CASCADED SHADOW MAPS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DIRECTIONAL CASCADED SHADOW MAPS |||||||||||||||||||||||||||||||

float EvaluateDynamicDirectionalShadow(int cascadeIndex, float2 shadowUv, float receiverDepth, float4 blueNoise)
{
    float4 atlasSize = TranslucentBasePass_Shared_Forward_DirectionalLightShadowmapAtlasBufferSize;
    float3 receiverPlaneNormal = ComputeShadowReceiverPlaneNormal(shadowUv, receiverDepth);
    float2 filterDirection = SafeNormalizeShadowDirection(-receiverPlaneNormal.xy);

    float centeredNoiseY = blueNoise.y - 0.5f;
    float shiftedNoiseX = blueNoise.x + 0.5f;
    float2 jitteredTexel = shadowUv * atlasSize.xy + float2(filterDirection.y * centeredNoiseY + filterDirection.x * shiftedNoiseX, filterDirection.x * centeredNoiseY + filterDirection.y * shiftedNoiseX);

    //match the original truncation exactly.
    //shadow atlas coordinates are positive, so this is normally equivalent to floor.
    float2 continuousTexel = jitteredTexel - 0.5f;
    float2 baseTexel = trunc(continuousTexel);
    float2 texelFraction = continuousTexel - baseTexel;
    float2 gatherUv = baseTexel * atlasSize.zw;

    float4 upperLeft = CompareGatheredShadowDepths(GatherWaterShadowMapRed(cascadeIndex, gatherUv, int2(0, 0)), receiverDepth);
    float4 upperRight = CompareGatheredShadowDepths(GatherWaterShadowMapRed(cascadeIndex, gatherUv, int2(2, 0)), receiverDepth);
    float4 lowerLeft = CompareGatheredShadowDepths(GatherWaterShadowMapRed(cascadeIndex, gatherUv, int2(0, 2)), receiverDepth);
    float4 lowerRight = CompareGatheredShadowDepths(GatherWaterShadowMapRed(cascadeIndex, gatherUv, int2(2, 2)), receiverDepth);

    return FilterGatheredShadow3x3(texelFraction, upperLeft, upperRight, lowerLeft, lowerRight);
}

//||||||||||||||||||||||||||||||| STATIC SHADOW MAPS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STATIC SHADOW MAPS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STATIC SHADOW MAPS |||||||||||||||||||||||||||||||

float EvaluateStaticDirectionalShadow(float3 worldPosition, float4 blueNoise)
{
    if (TranslucentBasePass_Shared_Forward_DirectionalLightUseStaticShadowing == 0)
        return 1.0f;

    float4 shadowPosition = TransformHomogeneous(worldPosition, TranslucentBasePass_Shared_Forward_DirectionalLightWorldToStaticShadow);
    float2 shadowUv = shadowPosition.xy / shadowPosition.w;
    float receiverDepth = shadowPosition.z;

    int2 baseTile = int2((int)floor(shadowUv.x), (int)-floor(shadowUv.y));
    int4 tileRange = TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowDepthTileRange;
    bool baseTileInRange = all(baseTile >= tileRange.xy) && all(baseTile < tileRange.zw);

    if (!baseTileInRange)
        return 1.0f;

    float3 receiverPlaneNormal = ComputeShadowReceiverPlaneNormal(shadowUv, receiverDepth);
    float inverseJacobian = rcp(max(abs(receiverPlaneNormal.z), length(receiverPlaneNormal) * 0.1f));
    float planeOrientation = SignedUnit(receiverPlaneNormal.z);
    float2 filterDirection = SafeNormalizeShadowDirection(-receiverPlaneNormal.xy);

    float centeredNoiseY = blueNoise.y - 0.5f;
    float2 stochasticOffset = float2((filterDirection.y * centeredNoiseY + filterDirection.x * blueNoise.x) * 2.0f + filterDirection.x * 0.5f, (filterDirection.y * blueNoise.x + filterDirection.x * centeredNoiseY) * 2.0f + filterDirection.y * 0.5f);

    float2 subTilePosition = stochasticOffset + frac(shadowUv) * 256.0f;
    float2 subTileCenterDelta = floor(subTilePosition) + 0.5f - subTilePosition;
    float2 receiverDepthPerSubTexel = receiverPlaneNormal.xy * (256.0f * inverseJacobian * planeOrientation);
    float receiverPlaneOffset = dot(subTileCenterDelta, receiverDepthPerSubTexel);

    float2 samplePosition = shadowUv + stochasticOffset * (1.0f / 256.0f);
    int2 sampleTile = int2((int)floor(samplePosition.x), (int)-floor(samplePosition.y));
    float2 sampleFraction = frac(samplePosition);

    int tileGridWidth = tileRange.z - tileRange.x;
    uint relativeTileX = (uint)sampleTile.x - (uint)tileRange.x;
    uint relativeTileY = (uint)sampleTile.y - (uint)tileRange.y;
    uint linearTileIndex = relativeTileY * (uint)tileGridWidth + relativeTileX;

    uint loadedWord = TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowLoadedTileData.Load(linearTileIndex >> 5);
    uint loadedBit = 1u << (linearTileIndex & 31u);

    if ((loadedWord & loadedBit) == 0u)
        return 1.0f;

    int physicalTileIndex = TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowDepthTileIndices.Load(linearTileIndex);

    if (physicalTileIndex < 0)
        return 1.0f;

    uint texelX = (uint)floor(sampleFraction.x * 256.0f);
    uint texelY = (uint)floor(sampleFraction.y * 256.0f);
    uint packedTexelAddress = ((uint)physicalTileIndex << 16) + (texelY << 8) + texelX;
    uint packedDepthPair = TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowDepthTileData.Load(packedTexelAddress >> 1);
    uint encodedDepth = ((packedTexelAddress & 1u) == 0u ? packedDepthPair : (packedDepthPair >> 16)) & 65535u;
    float normalizedDepth = (float)encodedDepth * (1.0f / 65535.0f);

    if (normalizedDepth == 1.0f)
        return 1.0f;

    float2 depthRange = TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowDepthRanges.Load(physicalTileIndex);
    float decodedShadowDepth = depthRange.x + depthRange.y * normalizedDepth;
    float inverseDepthRange = rcp(depthRange.y);
    float receiverPlaneCorrection = min(abs(receiverPlaneOffset), inverseDepthRange * 10.0f) * SignedUnit(receiverPlaneOffset);

    const float depthStep = 1.0f / 65535.0f;
    return saturate((decodedShadowDepth - receiverDepth + depthStep + receiverPlaneCorrection) * 65535.0f + 1.0f);
}

float EvaluateDirectionalLightVisibility(SurfaceState surface, float sceneDepth, float4 blueNoise)
{
    int cascadeCount = TranslucentBasePass_Shared_Forward_NumDirectionalLightCascades;
    int cascadeIndex = cascadeCount;

    [loop]
    for (int candidateCascade = 0; candidateCascade < cascadeCount; ++candidateCascade)
    {
        if (sceneDepth < TranslucentBasePass_Shared_Forward_CascadeEndDepths[candidateCascade])
        {
            cascadeIndex = candidateCascade;
            break;
        }
    }

    if (cascadeIndex < cascadeCount)
    {
        float4 shadowPosition = TransformHomogeneous(surface.WorldPosition, TranslucentBasePass_Shared_Forward_DirectionalLightWorldToShadowMatrix[cascadeIndex]);
        float2 shadowUv = shadowPosition.xy / shadowPosition.w;
        float4 uvBounds = TranslucentBasePass_Shared_Forward_DirectionalLightShadowmapMinMax[cascadeIndex];
        bool insideCascade = all(shadowUv >= uvBounds.xy) && all(shadowUv <= uvBounds.zw);

        if (insideCascade)
        {
            float dynamicVisibility = EvaluateDynamicDirectionalShadow(cascadeIndex, shadowUv, shadowPosition.z, blueNoise);

            #if defined(DIRECTIONAL_CASCADE_FADE)
                //blend this cascade into the next regular directional cascade near their shared depth boundary.
                //if the next cascade's projected UV is unavailable, retain the current valid cascade result.
                if (cascadeIndex < cascadeCount - 1)
                {
                    float previousCascadeEndDepth = cascadeIndex > 0 ? TranslucentBasePass_Shared_Forward_CascadeEndDepths[cascadeIndex - 1] : max(View_NearPlane, 0.0f);
                    float currentCascadeEndDepth = TranslucentBasePass_Shared_Forward_CascadeEndDepths[cascadeIndex];
                    float currentCascadeDepthRange = max(currentCascadeEndDepth - previousCascadeEndDepth, 1.0e-4f);

                    float cascadeFadeStartT = saturate(min(DIRECTIONAL_CASCADE_FADE_START, DIRECTIONAL_CASCADE_FADE_END));
                    float cascadeFadeEndT = saturate(max(DIRECTIONAL_CASCADE_FADE_START, DIRECTIONAL_CASCADE_FADE_END));
                    float cascadeFadeStartDepth = mad(cascadeFadeStartT, currentCascadeDepthRange, previousCascadeEndDepth);
                    float cascadeFadeEndDepth = mad(cascadeFadeEndT, currentCascadeDepthRange, previousCascadeEndDepth);

                    float nextCascadeBlend = cascadeFadeEndT > cascadeFadeStartT ? smoothstep(cascadeFadeStartDepth, cascadeFadeEndDepth, sceneDepth) : (float)(uint)(sceneDepth >= cascadeFadeEndDepth);

                    if (nextCascadeBlend > 0.0f)
                    {
                        int nextCascadeIndex = cascadeIndex + 1;
                        float4 nextShadowPosition = TransformHomogeneous(surface.WorldPosition, TranslucentBasePass_Shared_Forward_DirectionalLightWorldToShadowMatrix[nextCascadeIndex]);
                        float2 nextShadowUv = nextShadowPosition.xy / nextShadowPosition.w;
                        float4 nextUvBounds = TranslucentBasePass_Shared_Forward_DirectionalLightShadowmapMinMax[nextCascadeIndex];
                        bool insideNextCascade = all(nextShadowUv >= nextUvBounds.xy) && all(nextShadowUv <= nextUvBounds.zw);

                        if (insideNextCascade)
                        {
                            float nextVisibility = EvaluateDynamicDirectionalShadow(nextCascadeIndex, nextShadowUv, nextShadowPosition.z, blueNoise);
                            //dynamicVisibility = lerp(dynamicVisibility, nextVisibility, nextCascadeBlend);
                            dynamicVisibility = saturate(lerp(dynamicVisibility, 1.0f, nextCascadeBlend) * nextVisibility);
                        }
                    }
                }
            #endif

            #if defined(DIRECTIONAL_STATIC_CASCADE_FADE)
                //only the final dynamic cascade transitions to the static-shadow representation. 
                //earlier dynamic cascades remain untouched.
                if (cascadeIndex == cascadeCount - 1)
                {
                    float previousCascadeEndDepth = cascadeIndex > 0 ? TranslucentBasePass_Shared_Forward_CascadeEndDepths[cascadeIndex - 1] : 0.0f;
                    float finalCascadeEndDepth = TranslucentBasePass_Shared_Forward_CascadeEndDepths[cascadeIndex];
                    float finalCascadeDepthRange = max(finalCascadeEndDepth - previousCascadeEndDepth, 1.0e-4f);

                    float fadeStartT = saturate(min(DIRECTIONAL_STATIC_CASCADE_FADE_START, DIRECTIONAL_STATIC_CASCADE_FADE_END));
                    float fadeEndT = saturate(max(DIRECTIONAL_STATIC_CASCADE_FADE_START, DIRECTIONAL_STATIC_CASCADE_FADE_END));
                    float fadeStartDepth = mad(fadeStartT, finalCascadeDepthRange, previousCascadeEndDepth);
                    float fadeEndDepth = mad(fadeEndT, finalCascadeDepthRange, previousCascadeEndDepth);

                    float staticBlend = fadeEndT > fadeStartT ? smoothstep(fadeStartDepth, fadeEndDepth, sceneDepth) : (float)(uint)(sceneDepth >= fadeEndDepth);
                    float staticVisibility = EvaluateStaticDirectionalShadow(surface.WorldPosition, blueNoise);

                    //return lerp(dynamicVisibility, staticVisibility, staticBlend);
                    return saturate(lerp(dynamicVisibility, 1.0f, staticBlend) * staticVisibility);
                }
            #endif

            return dynamicVisibility;
        }
    }

    #if defined(GLOBAL_MODE_TIME_OF_DAY)
        return 1.0f;
    #else
        return EvaluateStaticDirectionalShadow(surface.WorldPosition, blueNoise);
    #endif
}

//||||||||||||||||||||||||||||||| FORWARD LIGHTING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FORWARD LIGHTING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FORWARD LIGHTING |||||||||||||||||||||||||||||||

#define LOCAL_LIGHT_SIMPLE_PATH_BIT   0x00004000u
#define LOCAL_LIGHT_SHADOW_BIT        0x00020000u
#define LOCAL_LIGHT_PROFILE_BIT       0x00040000u

void AddLighting(inout LightingComponents total, LightingComponents contribution)
{
    total.Diffuse += contribution.Diffuse;
    total.Transmission += contribution.Transmission;
    total.Subsurface += contribution.Subsurface;
    total.Specular += contribution.Specular;
}

LocalLightData LoadLocalLight(uint lightIndex)
{
    uint baseIndex = lightIndex * 12u;
    float4 positionAndRadius = TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer.Load(baseIndex + 0u);
    float4 color = TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer.Load(baseIndex + 1u);
    float4 directionAndFlags = TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer.Load(baseIndex + 2u);
    float4 spotAngles = TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer.Load(baseIndex + 3u);
    float4 tangent = TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer.Load(baseIndex + 4u);
    float4 sourceShape = TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer.Load(baseIndex + 5u);
    float4 shadowBounds = TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer.Load(baseIndex + 6u);
    float4 shadowMetadata = TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer.Load(baseIndex + 7u);

    LocalLightData light;
    light.Position = positionAndRadius.xyz;
    light.InverseRadius = positionAndRadius.w;
    light.Color = color.rgb;
    light.Direction = directionAndFlags.xyz;
    light.Flags = asuint(directionAndFlags.w);
    light.SpotAngles = spotAngles.xy;
    light.Tangent = tangent.xyz;
    light.SourceRadius = sourceShape.x;
    light.SourceLength = sourceShape.y;
    light.ProfileTextureIndex = asint(sourceShape.z);
    light.ShadowUvBounds = shadowBounds;
    light.ShadowMapIndex = asint(shadowMetadata.x);
    light.WorldToShadow = float4x4(
        TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer.Load(baseIndex + 8u),
        TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer.Load(baseIndex + 9u),
        TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer.Load(baseIndex + 10u),
        TranslucentBasePass_Shared_Forward_ForwardLocalLightBuffer.Load(baseIndex + 11u));
    return light;
}

float4 CompareLocalShadowDepths(float4 shadowDepths, float receiverDepth)
{
    const float DepthScale = 65535.0f;
    return saturate((shadowDepths - receiverDepth + rcp(DepthScale)) * DepthScale + 1.0f);
}

float EvaluateLocalLightShadow(LocalLightData light, float3 worldPosition, float4 blueNoise)
{
    if ((light.Flags & LOCAL_LIGHT_SHADOW_BIT) == 0u)
        return 1.0f;

    float4 shadowPosition = mul(float4(worldPosition, 1.0f), light.WorldToShadow);
    float2 shadowUv = shadowPosition.xy / shadowPosition.w;

    if (any(shadowUv < light.ShadowUvBounds.xy) || any(shadowUv > light.ShadowUvBounds.zw))
        return 1.0f;

    uint shadowWidth, shadowHeight, shadowMipCount;
    GetWaterShadowMapDimensions(light.ShadowMapIndex, shadowWidth, shadowHeight, shadowMipCount);

    float2 shadowSize = float2(shadowWidth, shadowHeight);
    float3 receiverPlaneNormal = ComputeShadowReceiverPlaneNormal(shadowUv, shadowPosition.z);
    float2 filterDirection = SafeNormalizeShadowDirection(-receiverPlaneNormal.xy);
    float2 jitteredTexel = shadowUv * shadowSize + float2( filterDirection.y * (blueNoise.y - 0.5f) + filterDirection.x * (blueNoise.x + 0.5f), filterDirection.x * (blueNoise.y - 0.5f) + filterDirection.y * (blueNoise.x + 0.5f));

    float2 continuousTexel = jitteredTexel - 0.5f;
    float2 baseTexel = trunc(continuousTexel);
    float2 texelFraction = continuousTexel - baseTexel;
    float2 gatherUv = baseTexel / shadowSize;

    float4 upperLeft = CompareLocalShadowDepths(GatherWaterShadowMapRed(light.ShadowMapIndex, gatherUv, int2(0, 0)), shadowPosition.z);
    float4 upperRight = CompareLocalShadowDepths(GatherWaterShadowMapRed(light.ShadowMapIndex, gatherUv, int2(2, 0)), shadowPosition.z);
    float4 lowerLeft = CompareLocalShadowDepths(GatherWaterShadowMapRed(light.ShadowMapIndex, gatherUv, int2(0, 2)), shadowPosition.z);
    float4 lowerRight = CompareLocalShadowDepths(GatherWaterShadowMapRed(light.ShadowMapIndex, gatherUv, int2(2, 2)), shadowPosition.z);

    return FilterGatheredShadow3x3(texelFraction, upperLeft, upperRight, lowerLeft, lowerRight);
}

float EvaluateLocalLightAttenuation(LocalLightData light, float3 lightDirection, float distanceSquared)
{
    float normalizedDistanceSquared = Square(light.InverseRadius) * distanceSquared;
    float radialAttenuation = Square(saturate(1.0f - Square(normalizedDistanceSquared)));
    float outsideSource = (float)(uint)(distanceSquared >= Square(light.SourceRadius));

    float spotAttenuation = 1.0f;

    if (light.SpotAngles.x > -2.0f)
    {
        float cone = saturate((dot(lightDirection, light.Direction) - light.SpotAngles.x) * light.SpotAngles.y);
        spotAttenuation = cone * cone;
    }

    return radialAttenuation * outsideSource * spotAttenuation;
}

float3 SampleLocalLightProfile(LocalLightData light, float3 lightDirection)
{
    if ((light.Flags & LOCAL_LIGHT_PROFILE_BIT) == 0u)
        return 1.0f;

    float longitude = atan2(dot(light.Tangent, lightDirection), -dot(light.Direction, lightDirection));
    float latitude = asin(clamp(dot(cross(light.Tangent, light.Direction), lightDirection), -1.0f, 1.0f));
    float2 profileUv = float2(frac(longitude * 0.15915494309f + 1.0f), latitude * 0.31830988618f + 0.5f);
    return ForwardLightProfileTextures[NonUniformResourceIndex(light.ProfileTextureIndex)].Sample(View_SharedBilinearWrappedSampler, profileUv).rgb;
}

WaterLightGeometry ComputeWaterLightGeometry(
    SurfaceState surface,
    float3 lightDirection,
    float normalView,
    float absNormalView,
    float minimumRoughness,
    float sourceRadius,
    float distanceSquared)
{
    float normalLightRaw = dot(surface.Normal, lightDirection);
    float viewLight = dot(-surface.CameraToPixelDirection, lightDirection);
    float roughnessSquared = Square(minimumRoughness);
    float safeDistanceSquared = max(1.0f, distanceSquared);

    float normalLight = normalLightRaw;

    if (sourceRadius > 0.0f)
    {
        float sourceSin = sqrt(saturate(Square(sourceRadius) / safeDistanceSquared));

        if (sourceSin > max(1.0e-5f, normalLightRaw))
            normalLight = Square(max(-sourceSin, normalLightRaw) + sourceSin) * (0.25f / sourceSin);
    }

    float sourceAngularRadius = saturate((1.0f - roughnessSquared) * sourceRadius * rsqrt(safeDistanceSquared));
    float adjustedViewLight = viewLight;
    float adjustedNormalLight = normalLightRaw;
    float normalHalf;
    float viewHalf;
    bool alignedWithSource = false;

    if (sourceAngularRadius > 0.0f)
    {
        float sourceCos = sqrt(max(0.0f, 1.0f - Square(sourceAngularRadius)));
        float reflectedLightCos = 2.0f * normalView * normalLightRaw - viewLight;

        if (isnan(reflectedLightCos) || reflectedLightCos < sourceCos)
        {
            float sourceScale = sourceAngularRadius * rsqrt(max(1.0e-5f, 1.0f - Square(reflectedLightCos)));
            adjustedViewLight = sourceScale * ((2.0f * Square(normalView) - 1.0f) - reflectedLightCos * viewLight) + sourceCos * viewLight;
            adjustedNormalLight = sourceScale * (normalView - reflectedLightCos * normalLightRaw) + sourceCos * normalLightRaw;
        }
        else
        {
            normalHalf = 1.0f;
            viewHalf = absNormalView;
            alignedWithSource = true;
        }
    }

    if (!alignedWithSource)
    {
        float inverseHalfLength = rsqrt(max(1.0e-5f, 2.0f * adjustedViewLight + 2.0f));
        normalHalf = saturate(inverseHalfLength * (adjustedNormalLight + normalView));
        viewHalf = min(inverseHalfLength * (adjustedViewLight + 1.0f), 1.0f);
    }

    float roughnessFourth = Square(roughnessSquared);
    float sourceNormalization = sourceAngularRadius > 0.0f
        ? roughnessFourth / (sourceAngularRadius * 0.25f * (sourceAngularRadius + 3.0f * roughnessSquared) / max(1.0e-5f, viewHalf) + roughnessFourth)
        : 1.0f;

    WaterLightGeometry geometry;
    geometry.NormalLight = max(0.0f, normalLight);
    geometry.ViewLight = adjustedViewLight;
    geometry.NormalHalf = normalHalf;
    geometry.ViewHalf = viewHalf;
    geometry.SourceNormalization = sourceNormalization;
    return geometry;
}

void ComputeWaterDirectionalAlbedo(
    float roughness,
    float normalLight,
    float dielectricF0,
    out float energyCompensation,
    out float energyConservation)
{
    float safeNormalLight = max(normalLight, 1.0e-6f);
    float directionalAlbedo = max(
        1.0e-6f,
        1.0f - saturate(
            ((roughness * normalLight + 0.0266916f) / (normalLight + 0.466495f)) *
            exp2((normalLight / roughness) * log2(roughness))));

    float grazing = Pow5(1.0f - normalLight);
    float fittedTail = grazing * exp2(roughness * log2(exp2(roughness * 4.77030f * log2(safeNormalLight)) * 2.36651f + 0.0387332f));

    energyCompensation = (1.0f - directionalAlbedo) * dielectricF0 / directionalAlbedo + 1.0f;
    float averageResponse = energyCompensation * ((directionalAlbedo - fittedTail) * dielectricF0 + fittedTail);
    energyConservation = saturate(1.0f - averageResponse);
}

LightingComponents EvaluateWaterLightLobes(
    SurfaceState surface,
    WaterLightGeometry geometry,
    float3 lightDirection,
    float3 incidentRadiance,
    float visibility,
    float normalView,
    float clampedNormalView,
    float minimumRoughness,
    float dielectricF0,
    float3 reflectionBasis)
{
    float roughnessSquared = Square(minimumRoughness);
    float roughnessFourth = Square(roughnessSquared);
    float viewHalf = max(1.0e-5f, geometry.ViewHalf);

    float transmissionCosine = sqrt(max(0.0f, 1.0f - (1.0f - Square(normalView)) * 0.444444f));
    float3 transmissionAxis = SafeNormalize(reflectionBasis * 0.666667f - transmissionCosine * surface.Normal);
    float transmissionLightCos = dot(-transmissionAxis, lightDirection);

    float distributionDenominator = Square(geometry.NormalHalf) * (roughnessFourth - 1.0f) + 1.0f;
    float visibilityDenominator = roughnessSquared * (clampedNormalView + geometry.NormalLight - 2.0f * geometry.NormalLight * clampedNormalView) + 2.0f * geometry.NormalLight * clampedNormalView;

    float oneMinusViewHalf = 1.0f - viewHalf;
    float grazingF0 = min(dielectricF0 * 16.6667f, 1.0f);
    float fresnel = saturate(dielectricF0 + (grazingF0 - dielectricF0) * Pow5(oneMinusViewHalf));

    float energyCompensation;
    float energyConservation;
    ComputeWaterDirectionalAlbedo(minimumRoughness, geometry.NormalLight, dielectricF0, energyCompensation, energyConservation);

    float microfacet =
        roughnessFourth * 0.31830988618f * geometry.NormalLight * geometry.SourceNormalization /
        Square(distributionDenominator) *
        (0.5f / max(1.0e-6f, visibilityDenominator));

    float diffusePhase = (Square(geometry.ViewLight) + 1.0f) * 0.0596831f;
    float transmissionPhase =
        (Square(transmissionLightCos) + 1.0f) * 0.0323705f *
        exp2(-1.5f * log2(max(0.0f, transmissionLightCos * 1.2f + 1.36f)));

    float diffuseVisibility = min(visibility, 1.0f);
    float grazingVisibility = min(visibility, Square(saturate(geometry.NormalLight * 1000.0f)));

    LightingComponents result;
    result.Diffuse = incidentRadiance * diffusePhase * diffuseVisibility;
    result.Transmission = incidentRadiance * transmissionPhase * diffuseVisibility;
    result.Subsurface = incidentRadiance * fresnel * microfacet * energyCompensation * grazingVisibility;
    result.Specular = incidentRadiance * (0.257831f * geometry.NormalLight * energyConservation) * grazingVisibility;
    return result;
}

SecondaryLocalLighting EvaluateSimpleLocalLight(SurfaceState surface, LocalLightData light, float minimumRoughness)
{
    SecondaryLocalLighting result = (SecondaryLocalLighting)0;
    float3 toLight = light.Position - surface.WorldPosition;
    float distanceSquared = dot(toLight, toLight);
    float normalizedDistanceSquared = Square(light.InverseRadius) * distanceSquared;
    float rangeAttenuation = saturate(1.0f - Square(Square(Square(normalizedDistanceSquared))));
    rangeAttenuation = Square(Square(Square(rangeAttenuation)));

    if (rangeAttenuation <= 0.0f)
        return result;

    float3 reflectionDirection = reflect(surface.CameraToPixelDirection, surface.Normal);
    float distanceFactor;
    float sourceRadiusFactor;
    float3 directionA;
    float3 directionB;
    float3 specularLightDirection;

    if (light.SourceLength == 0.0f)
    {
        directionA = SafeNormalize(toLight);
        directionB = directionA;
        specularLightDirection = directionA;
        distanceFactor = rcp(max(1.0f, distanceSquared));
        sourceRadiusFactor = Square(light.SourceRadius) * distanceFactor;
    }
    else
    {
        float3 halfSegment = light.Direction * (0.5f * light.SourceLength);
        float3 endpointA = toLight - halfSegment;
        float3 endpointB = toLight + halfSegment;
        float distanceASquared = dot(endpointA, endpointA);
        float distanceBSquared = dot(endpointB, endpointB);
        float inverseDistanceA = rsqrt(max(1.0e-5f, distanceASquared));
        float inverseDistanceB = rsqrt(max(1.0e-5f, distanceBSquared));
        float inverseDistanceProduct = inverseDistanceA * inverseDistanceB;
        float endpointCosineTerm = 0.5f * dot(endpointA, endpointB) * inverseDistanceProduct + 0.5f;

        distanceFactor = inverseDistanceProduct / max(1.0e-4f, max(inverseDistanceProduct, endpointCosineTerm));
        sourceRadiusFactor = Square(light.SourceRadius) * distanceFactor;
        directionA = endpointA * inverseDistanceA;
        directionB = endpointB * inverseDistanceB;

        float3 segment = halfSegment * 2.0f;
        float segmentLengthSquared = dot(segment, segment);

        if (segmentLengthSquared > 1.0e-4f)
        {
            float reflectedSegment = dot(reflectionDirection, segment);
            float closestPoint = saturate(dot(endpointA, reflectedSegment * reflectionDirection - segment) / max(1.0e-5f, segmentLengthSquared - Square(reflectedSegment)));
            specularLightDirection = SafeNormalize(endpointA + closestPoint * segment);
        }
        else
        {
            specularLightDirection = directionA;
        }
    }

    float normalLightA = dot(surface.Normal, directionA);
    float normalLightB = dot(surface.Normal, directionB);
    float3 halfDirection = SafeNormalize(specularLightDirection - surface.CameraToPixelDirection);
    float viewHalf = max(1.0e-4f, dot(-surface.CameraToPixelDirection, halfDirection));
    float normalHalf = saturate(dot(surface.Normal, halfDirection));

    float roughnessSquared = Square(minimumRoughness);
    float roughnessFourth = Square(roughnessSquared);
    float sourceAngularRadius = saturate((1.0f - roughnessSquared) * light.SourceRadius * sqrt(distanceFactor));
    float broadenedRoughnessFourth = saturate(sourceAngularRadius * 0.25f * (sourceAngularRadius + 3.0f * roughnessSquared) / viewHalf + roughnessFourth);
    float broadenedRoughnessSquared = sqrt(broadenedRoughnessFourth);

    float directionCosine = saturate(dot(directionA, directionB));
    float sourceNormalization = 1.0f;

    if (directionCosine < 1.0f)
    {
        float tangentHalfAngle = sqrt(saturate((1.0f - directionCosine) / (1.0f + directionCosine)));
        sourceNormalization = broadenedRoughnessFourth / saturate(tangentHalfAngle * 0.25f * (tangentHalfAngle + 3.0f * broadenedRoughnessSquared) + broadenedRoughnessFourth);
    }

    float distributionDenominator = Square(normalHalf) * (broadenedRoughnessFourth - 1.0f) + 1.0f;
    float diffuseFactor = max(0.0f, ((normalLightA + normalLightB) * 0.5f + sourceRadiusFactor) / Square(sourceRadiusFactor + 1.0f)) * 0.31830988618f;
    float3 incidentRadiance = rangeAttenuation * light.Color * distanceFactor;

    result.Diffuse = incidentRadiance * (diffuseFactor * broadenedRoughnessFourth * sourceNormalization / Square(distributionDenominator));
    result.Specular = incidentRadiance * diffuseFactor;
    return result;
}

DirectLightingResult EvaluateClusteredLocalLighting(
    SurfaceState surface,
    int clusterCellIndex,
    float normalViewDot,
    float absNormalViewDot,
    float clampedNormalViewDot,
    float minimumRoughness,
    float dielectricF0,
    float3 reflectionBasis,
    float4 blueNoiseSample,
    LightingComponents directionalLighting)
{
    DirectLightingResult result;
    result.Primary = directionalLighting;
    result.SecondaryDiffuse = 0.0f;
    result.SecondarySpecular = 0.0f;

    uint gridHeaderIndex = (uint)clusterCellIndex * 2u;
    uint lightCount = min(TranslucentBasePass_Shared_Forward_NumCulledLightsGrid.Load(gridHeaderIndex), (uint)TranslucentBasePass_Shared_Forward_NumLocalLights);
    uint lightListOffset = TranslucentBasePass_Shared_Forward_NumCulledLightsGrid.Load(gridHeaderIndex | 1u);

    [loop]
    for (uint listIndex = 0u; listIndex < lightCount; ++listIndex)
    {
        uint lightIndex = TranslucentBasePass_Shared_Forward_CulledLightDataGrid.Load(lightListOffset + listIndex);
        LocalLightData light = LoadLocalLight(lightIndex);

        if ((light.Flags & LOCAL_LIGHT_SIMPLE_PATH_BIT) != 0u)
        {
            SecondaryLocalLighting secondary = EvaluateSimpleLocalLight(surface, light, minimumRoughness);
            result.SecondaryDiffuse += secondary.Diffuse;
            result.SecondarySpecular += secondary.Specular;
            continue;
        }

        float3 toLight = light.Position - surface.WorldPosition;
        float distanceSquared = dot(toLight, toLight);
        float3 lightDirection = distanceSquared > 1.0e-4f ? toLight * rsqrt(distanceSquared) : 0.0f;
        float attenuation = EvaluateLocalLightAttenuation(light, lightDirection, distanceSquared);

        if (attenuation <= 0.0f)
            continue;

        float shadowVisibility = EvaluateLocalLightShadow(light, surface.WorldPosition, blueNoiseSample);
        if (shadowVisibility <= 0.0f)
            continue;

        float3 profileColor = SampleLocalLightProfile(light, lightDirection);
        float3 incidentRadiance = attenuation * light.Color * profileColor / max(1.0f, distanceSquared);
        WaterLightGeometry geometry = ComputeWaterLightGeometry(
            surface,
            lightDirection,
            normalViewDot,
            absNormalViewDot,
            minimumRoughness,
            light.SourceRadius,
            distanceSquared);

        AddLighting(
            result.Primary,
            EvaluateWaterLightLobes(
                surface,
                geometry,
                lightDirection,
                incidentRadiance,
                shadowVisibility,
                normalViewDot,
                clampedNormalViewDot,
                minimumRoughness,
                dielectricF0,
                reflectionBasis));
    }

    return result;
}

//||||||||||||||||||||||||||||||| DIRECTIONAL LIGHTING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DIRECTIONAL LIGHTING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DIRECTIONAL LIGHTING |||||||||||||||||||||||||||||||

int SelectFogContext(float3 cameraRayDirection, float randomValue)
{
    int contextCount = View_NumberOfFogContext;
    int fallbackContext = (int)(contextCount != 1);

    if (contextCount <= 1)
        return fallbackContext;

    float weights[4] = { 0.0f, 0.0f, 0.0f, 0.0f };

    [unroll]
    for (int contextIndex = 0; contextIndex < 4; ++contextIndex)
    {
        if (contextIndex >= contextCount)
            continue;

        float4 sphere = View_FogContextRegionContext[contextIndex];
        float3 cameraToCenter = sphere.xyz - View_WorldCameraOrigin;
        float projectedCenter = dot(cameraToCenter, cameraRayDirection);
        float sphereEquation = dot(cameraToCenter, cameraToCenter) - Square(sphere.w);
        float discriminant = Square(projectedCenter) - sphereEquation;

        if (sphereEquation < 0.0f && discriminant >= 0.0f)
        {
            float root = sqrt(discriminant);
            weights[contextIndex] = min(abs(projectedCenter + root), abs(projectedCenter - root));
        }
    }

    float totalWeight = weights[0] + weights[1] + weights[2] + weights[3];
    float target = randomValue * 0.9999f * totalWeight;
    float cumulativeWeight = 0.0f;

    [unroll]
    for (int selectionIndex = 0; selectionIndex < 4; ++selectionIndex)
    {
        cumulativeWeight += weights[selectionIndex];
        if (cumulativeWeight > target)
            return selectionIndex;
    }

    return fallbackContext;
}

DirectionalLightingResult EvaluateDirectionalLighting(
    SurfaceState surface,
    float pixelDepth,
    float normalViewDot,
    float clampedNormalViewDot,
    float minimumRoughness,
    float dielectricF0,
    float3 reflectionBasis,
    float4 blueNoiseSample,
    bool ignoreViewLightModifier)
{
    DirectionalLightingResult result;
    result.Lighting = (LightingComponents)0;
    result.Visibility = 1.0f;

    if (TranslucentBasePass_Shared_Forward_HasDirectionalLight == 0)
        return result;

    float shadowVisibility = EvaluateDirectionalLightVisibility(surface, pixelDepth, blueNoiseSample);
    result.Visibility = shadowVisibility;

    float lightModifier = ignoreViewLightModifier ? 1.0f : View_LightModifierDirectionalLight;
    int fogContextIndex = SelectFogContext(surface.CameraToPixelDirection, blueNoiseSample.x);
    float fogContextWeight = fogContextIndex == -1 ? lightModifier : View_FogContextLightContext[fogContextIndex].x * lightModifier;

    if (fogContextWeight <= 0.0f)
        return result;

    float distanceFade = saturate(TranslucentBasePass_Shared_Forward_DirectionalLightDistanceFadeMAD.x * pixelDepth + TranslucentBasePass_Shared_Forward_DirectionalLightDistanceFadeMAD.y);
    float fadedVisibility = lerp(shadowVisibility, 1.0f, Square(distanceFade));

    if (fadedVisibility <= 0.0f)
        return result;

    float3 lightDirection = TranslucentBasePass_Shared_Forward_DirectionalLightDirection;

    WaterLightGeometry geometry = ComputeWaterLightGeometry(
        surface,
        lightDirection,
        normalViewDot,
        abs(normalViewDot),
        minimumRoughness,
        0.0f,
        1.0f);

    #if defined(GLOBAL_MODE_TIME_OF_DAY)
        float3 directionalLightColor = float3(1, 1, 1);
        float3 vector_sunDirection = GetSunlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);
        float3 vector_moonDirection = GetMoonlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);

        if(!IsDaylight(View_DirectionalLightColor))
        {
            float moonDot = dot(vector_moonDirection, TIME_OF_DAY_ZENITH_DIRECTION);
            float moonColorLerpFactor = saturate(moonDot * 2.5);
            float3 moonColor = GetDynamicMoonlightColor(moonColorLerpFactor);

            directionalLightColor *= moonColor * TIME_OF_DAY_NIGHT_MOONLIGHT_EXPOSURE * saturate(moonDot * 2.5f);
        }
        else
        {
            float sunDot = dot(vector_sunDirection, TIME_OF_DAY_ZENITH_DIRECTION);
            float sunColorLerpFactor = saturate(sunDot * 2.0f);

            //NOTE TO SELF: I've debated about this but I believe that to get a proper/accurate sunlight color it is best to stick to the original directional light color intensity
            //the biggest reason for this is that many of the post process volumes during daylight were authored with this intensity in mind
            //and manually overriding it with our own arbitrairly set exposure can potentially leave some areas looking off
            directionalLightColor *= LuminanceRec709(TranslucentBasePass_Shared_Forward_DirectionalLightColor) * TIME_OF_DAY_SUNLIGHT_EXPOSURE_BOOST;
            directionalLightColor *= GetDynamicSunlightColor(sunColorLerpFactor);
            directionalLightColor *= saturate(sunDot * 25.0f);
        }
    #else
        float3 directionalLightColor = TranslucentBasePass_Shared_Forward_DirectionalLightColor * fogContextWeight;
    #endif

    result.Lighting = EvaluateWaterLightLobes(
        surface,
        geometry,
        lightDirection,
        directionalLightColor,
        fadedVisibility,
        normalViewDot,
        clampedNormalViewDot,
        minimumRoughness,
        dielectricF0,
        reflectionBasis);

    return result;
}

//||||||||||||||||||||||||||||||| REFRACTION |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| REFRACTION |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| REFRACTION |||||||||||||||||||||||||||||||

float2 ClampRefractionUvToView(float2 uv)
{
    float2 uvMin = (View_ViewRectMin.xy + 0.5) * View_BufferSizeAndInvSize.zw;
    float2 uvMax = (View_ViewRectMin.xy + View_ViewSizeAndInvSize.xy - 0.5) * View_BufferSizeAndInvSize.zw;
    return clamp(uv, uvMin, uvMax);
}

int2 RefractionUvToTexel(float2 uv)
{
    int2 viewMin = int2(View_ViewRectMin.xy);
    int2 viewMax = int2(View_ViewRectMin.xy + View_ViewSizeAndInvSize.xy) - 1;
    return clamp(int2(uv * View_BufferSizeAndInvSize.xy), viewMin, viewMax);
}

bool RefractionTexelIsBelowWater(int2 texel, float waterSurfaceWorldZ)
{
    float deviceDepth = TranslucentBasePass_SceneTextures_SceneDepthTexture.Load(int3(texel, 0)).x;

    if (deviceDepth == 0.0)
        return false;

    float2 receiverPixel = float2(texel) + 0.5;
    float3 receiverTranslatedWorldPosition = ReconstructTranslatedWorldPosition(receiverPixel, deviceDepth);
    float3 receiverWorldPosition = receiverTranslatedWorldPosition - View_PreViewTranslation.xyz;
    return receiverWorldPosition.z <= waterSurfaceWorldZ + REFRACTION_WATER_PLANE_Z_BIAS;
}

bool RefractionUvFootprintIsBelowWater(float2 uv, float waterSurfaceWorldZ)
{
    uv = ClampRefractionUvToView(uv);

    float2 texelPosition = uv * View_BufferSizeAndInvSize.xy - 0.5;
    int2 baseTexel = int2(floor(texelPosition));
    int2 viewMin = int2(View_ViewRectMin.xy);
    int2 viewMax = int2(View_ViewRectMin.xy + View_ViewSizeAndInvSize.xy) - 1;

    int2 texel00 = clamp(baseTexel,              viewMin, viewMax);
    int2 texel10 = clamp(baseTexel + int2(1, 0), viewMin, viewMax);
    int2 texel01 = clamp(baseTexel + int2(0, 1), viewMin, viewMax);
    int2 texel11 = clamp(baseTexel + int2(1, 1), viewMin, viewMax);

    //the candidate is accepted only when every texel touched by bilinear filtering belongs below the water surface.
    return
        RefractionTexelIsBelowWater(texel00, waterSurfaceWorldZ) &&
        RefractionTexelIsBelowWater(texel10, waterSurfaceWorldZ) &&
        RefractionTexelIsBelowWater(texel01, waterSurfaceWorldZ) &&
        RefractionTexelIsBelowWater(texel11, waterSurfaceWorldZ);
}

bool RefractionCandidateIsSafe(float2 refractedUv, float2 unrefractedUv, float waterSurfaceWorldZ)
{
    bool isSafe = RefractionUvFootprintIsBelowWater(refractedUv, waterSurfaceWorldZ);

#if defined(ENABLE_REFRACTION_CHROMATIC_DISPERSION)
    float2 dispersionOffset = (refractedUv - unrefractedUv) * REFRACTION_CHROMATIC_DISPERSION_STRENGTH;
    isSafe =
        isSafe &&
        RefractionUvFootprintIsBelowWater(refractedUv + dispersionOffset, waterSurfaceWorldZ) &&
        RefractionUvFootprintIsBelowWater(refractedUv - dispersionOffset, waterSurfaceWorldZ);
#endif

    return isSafe;
}

float3 SampleRefractedSceneColor(float2 refractedUv, float2 unrefractedUv)
{
#if defined(ENABLE_REFRACTION_CHROMATIC_DISPERSION)
    //green follows the base ray; red bends farther and blue bends less.
    float2 dispersionOffset = (refractedUv - unrefractedUv) * REFRACTION_CHROMATIC_DISPERSION_STRENGTH;
    float red = TranslucentBasePass_SceneColorCopyTexture.SampleLevel(View_SharedBilinearClampedSampler, ClampRefractionUvToView(refractedUv + dispersionOffset), 0.0).r;
    float green = TranslucentBasePass_SceneColorCopyTexture.SampleLevel(View_SharedBilinearClampedSampler, ClampRefractionUvToView(refractedUv), 0.0).g;
    float blue = TranslucentBasePass_SceneColorCopyTexture.SampleLevel(View_SharedBilinearClampedSampler, ClampRefractionUvToView(refractedUv - dispersionOffset), 0.0).b;
    return float3(red, green, blue);
#else
    return TranslucentBasePass_SceneColorCopyTexture.SampleLevel(View_SharedBilinearClampedSampler, ClampRefractionUvToView(refractedUv), 0.0).rgb;
#endif
}

float2 ComputeWaterRefractionUv(
    float2 screenUv, 
    float2 pixelPosition, 
    float pixelDepth, 
    float nativeWaterThickness, 
    float3 refractedDirection, 
    float3 worldPosition,
    float3 surfaceNormal, 
    float2 random)
{
    #if defined(ORIGINAL_REFRACTION_SHADING)
        float refractionStrength = saturate(nativeWaterThickness / (nativeWaterThickness + 49.0f)) * 50.0f;
        float3 refractedViewDirection = mul(float4(refractedDirection, 0.0f), View_TranslatedWorldToView).xyz;
        refractedViewDirection *= rsqrt(max(1.0e-6f, dot(refractedViewDirection, refractedViewDirection)));

        float safePixelDepth = max(10.0f, pixelDepth);
        float2 projectedOffset = refractedViewDirection.xy * refractionStrength * View_ScreenPositionScaleBias.xy / (float2(View_ClipToView[0].x, View_ClipToView[1].y) * safePixelDepth);

        float2 viewUv = (pixelPosition - View_ViewRectMin.xy) * View_ViewSizeAndInvSize.zw;
        float minimumInverseViewSize = min(View_ViewSizeAndInvSize.z, View_ViewSizeAndInvSize.w);
        float2 offsetExtent = minimumInverseViewSize * View_ViewSizeAndInvSize.yx;
        float2 softenedOffset = projectedOffset / (1.0f + 12.5f * abs(projectedOffset) / offsetExtent);
        float2 edgeWeight = Square(Square(saturate(abs(viewUv * 2.0f - 1.0f))));
        float2 targetPixel = (viewUv + softenedOffset * (1.0f - edgeWeight)) * View_ViewSizeAndInvSize.xy + View_ViewRectMin.xy;

        targetPixel = float2(int2(clamp(targetPixel, View_ViewRectMin.xy, View_ViewRectMin.xy + View_ViewSizeAndInvSize.xy - 1.0f))) + 0.5f;

        float2 refractionUv = screenUv + saturate(nativeWaterThickness * 0.02f) * View_BufferSizeAndInvSize.zw * (targetPixel - pixelPosition);
        refractionUv = ClampRefractionUvToView(refractionUv);
        refractionUv = RefractionCandidateIsSafe(refractionUv, screenUv, worldPosition.z) ? refractionUv : screenUv;

        return refractionUv;
    #else
        float2 refractionUv = screenUv + surfaceNormal.xy * REFRACTION_STRENGTH;

        refractionUv = ClampRefractionUvToView(refractionUv);
        refractionUv = RefractionCandidateIsSafe(refractionUv, screenUv, worldPosition.z) ? refractionUv : screenUv;

        #if defined(STOHASTIC_DEPTH_BLUR)
            //uniform area distribution over a disk centered at zero.
            float angle = random.x * 6.28318530718f;
            float radius = sqrt(random.y);
            float sine;
            float cosine;
            sincos(angle, sine, cosine);

            float2 diskSample = float2(cosine, sine) * radius;
            float blurRadiusPixels = STOHASTIC_DEPTH_BLUR_AMOUNT * saturate(nativeWaterThickness * STOHASTIC_DEPTH_BLUR_DEPTH);

            refractionUv += diskSample * blurRadiusPixels * View_BufferSizeAndInvSize.zw;
        #endif

        refractionUv = ClampRefractionUvToView(refractionUv);
        refractionUv = RefractionCandidateIsSafe(refractionUv, screenUv, worldPosition.z) ? refractionUv : screenUv;

        return refractionUv;
    #endif
}

//||||||||||||||||||||||||||||||| SURFACE SHADING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SURFACE SHADING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SURFACE SHADING |||||||||||||||||||||||||||||||

int ComputeClusterCellIndex(float2 pixelPosition, float pixelDepth)
{
    int2 scaledPixel = int2(View_LightProbeSizeRatioAndInvSizeRatio.zw * pixelPosition - View_ViewRectMin.xy);
    int zSlice = (int)max(0.0f, log2(TranslucentBasePass_Shared_Forward_LightGridZParams.x * pixelDepth + TranslucentBasePass_Shared_Forward_LightGridZParams.y) * TranslucentBasePass_Shared_Forward_LightGridZParams.z);

    zSlice = min(zSlice, TranslucentBasePass_Shared_Forward_CulledGridSize.z - 1);

    int pixelShift = TranslucentBasePass_Shared_Forward_LightGridPixelSizeShift & 31;
    int2 cellXY = scaledPixel >> pixelShift;

    return (zSlice * TranslucentBasePass_Shared_Forward_CulledGridSize.y + cellXY.y) * TranslucentBasePass_Shared_Forward_CulledGridSize.x + cellXY.x;
}

float EvaluateAverageFresnelResponse(float roughness, float normalView, float dielectricF0)
{
    float directionalAlbedo = max(1.0e-6f, 1.0f - saturate(((roughness * normalView + 0.0266916f) / (normalView + 0.466495f)) * exp2((normalView / roughness) * log2(roughness))));
    float grazing = Pow5(1.0f - normalView);
    float fittedTail = grazing * exp2(roughness * log2(exp2(roughness * 4.77030f * log2(max(normalView, 1.0e-6f))) * 2.36651f + 0.0387332f));
    float compensation = (1.0f - directionalAlbedo) * dielectricF0 / directionalAlbedo + 1.0f;
    return compensation * ((directionalAlbedo - fittedTail) * dielectricF0 + fittedTail);
}

float DecodeRootTransmittance(float encodedTransmittance, float encodedDistance)
{
    float inverseDistance = rcp(max(1.0e-6f, encodedDistance * 100.0f));
    return exp2(log2(saturate(encodedTransmittance)) * inverseDistance);
}

WaterSurfaceEvaluation EvaluateWaterSurface(InputStruct input)
{
    WaterSurfaceEvaluation result = (WaterSurfaceEvaluation)0;

    SurfaceState surface = (SurfaceState)0;

    float2 vector_pixelPosition = input.SV_Position.xy;
    int2 vector_pixelPositionInt = (int2)vector_pixelPosition;

    #if defined(RANDOM_WHITE_NOISE)
		#if defined(RANDOM_ANIMATE_NOISE)
			float4 random = float4(
				GenerateHashedRandomFloat(int4(vector_pixelPositionInt, View_StateFrameIndex, 214135)), 
				GenerateHashedRandomFloat(int4(vector_pixelPositionInt, View_StateFrameIndex, 127331)),
                GenerateHashedRandomFloat(int4(vector_pixelPositionInt, View_StateFrameIndex, 713424)),
                GenerateHashedRandomFloat(int4(vector_pixelPositionInt, View_StateFrameIndex, 726761)));
		#else
			float4 random = float4(
				GenerateHashedRandomFloat(int3(vector_pixelPositionInt, 214135)), 
				GenerateHashedRandomFloat(int3(vector_pixelPositionInt, 127331)),
                GenerateHashedRandomFloat(int3(vector_pixelPositionInt, 713424)),
                GenerateHashedRandomFloat(int3(vector_pixelPositionInt, 726761)));
		#endif
	#elif defined(RANDOM_BLUE_NOISE)
		#if defined(RANDOM_ANIMATE_NOISE)
			float4 random = SpatiotemporalBlueNoise(View_SpatiotemporalBlueNoiseVolumeTexture, vector_pixelPositionInt, View_StateFrameIndex);
		#else
			float4 random = SpatiotemporalBlueNoise(View_SpatiotemporalBlueNoiseVolumeTexture, vector_pixelPositionInt);
		#endif
	#elif defined(RANDOM_INTERLEAVED_GRADIENT_NOISE)
		#if defined(RANDOM_ANIMATE_NOISE)
			float4 random = float4(
				InterleavedGradientNoise(vector_pixelPositionInt, View_StateFrameIndex),
				InterleavedGradientNoise(vector_pixelPositionInt, View_StateFrameIndex + 1),
                InterleavedGradientNoise(vector_pixelPositionInt, View_StateFrameIndex + 2),
                InterleavedGradientNoise(vector_pixelPositionInt, View_StateFrameIndex + 3));
		#else
			float4 random = float4(
				InterleavedGradientNoise(vector_pixelPositionInt, 0),
				InterleavedGradientNoise(vector_pixelPositionInt, 1),
                InterleavedGradientNoise(vector_pixelPositionInt, 2),
                InterleavedGradientNoise(vector_pixelPositionInt, 3));
		#endif
	#else
		float4 random = float4(1.0f, 1.0f, 1.0f, 1.0f);
	#endif

    //bool survivesDither = Primitive_DynamicCoverage > random.w * 0.996094f + 0.00195313f && random.x * 0.996094f + 0.00195313f < 1.0f;

    //if (!survivesDither)
        //discard;

    float2 vector_materialUV = input.TEXCOORD0;

    float4 texture_transmissionTint = Material_Texture2D_13.SampleBias(View_SharedAnisotropic4XClampedSampler, vector_materialUV, View_TemporalSamplerBias.y);
    float4 texture_referenceTransmittance = Material_Texture2D_14.SampleBias(View_SharedAnisotropic4XClampedSampler, vector_materialUV, View_TemporalSamplerBias.y);
    float4 texture_referenceDistance = Material_Texture2D_15.SampleBias(View_SharedAnisotropic4XClampedSampler, vector_materialUV, View_TemporalSamplerBias.y);
    float4 texture_spectralTransmittance = Material_Texture2D_16.SampleBias(View_SharedAnisotropic4XClampedSampler, vector_materialUV, View_TemporalSamplerBias.y);
    float4 texture_spectralDistance = Material_Texture2D_17.SampleBias(View_SharedAnisotropic4XClampedSampler, vector_materialUV, View_TemporalSamplerBias.y);
    float4 texture_heightAndFlow = Material_Texture2D_19.SampleLevel(View_SharedBilinearClampedSampler, vector_materialUV, 0.0f);

    float referenceUnitTransmittance = DecodeRootTransmittance(texture_referenceTransmittance.r, texture_referenceDistance.r);
    float referenceExtinctionLog = log2(max(0.0f, referenceUnitTransmittance));

    float3 unitTransmittance = float3(
        DecodeRootTransmittance(texture_spectralTransmittance.r, texture_spectralDistance.r),
        DecodeRootTransmittance(texture_spectralTransmittance.g, texture_spectralDistance.r),
        DecodeRootTransmittance(texture_spectralTransmittance.b, texture_spectralDistance.r));

    float3 extinctionLog = log2(max(0.0f, unitTransmittance));

    surface.TranslatedWorldPosition = ReconstructTranslatedWorldPosition(vector_pixelPosition, input.SV_Position.z);
    surface.WorldPosition = surface.TranslatedWorldPosition - View_PreViewTranslation.xyz;
    surface.CameraToPixelDirection = SafeNormalize(surface.TranslatedWorldPosition);

    float materialPhase = Material_VectorExpressions[15].x;
    float waterProceduralDensity = EvaluateProceduralWaterDensity(surface.TranslatedWorldPosition, input.VERTEX_EXPRESSION, materialPhase);

    WaterPattern waterPattern = EvaluateWaterPattern(surface.WorldPosition, input.VERTEX_EXPRESSION, texture_heightAndFlow, materialPhase, waterProceduralDensity);

    float3 normalTranslatedWorldPosition = surface.TranslatedWorldPosition;
    float3 normalWorldPosition = surface.WorldPosition;
    float3 parallaxOffset = float3(0.0f, 0.0f, 0.0f);

    #if defined(WAVE_NORMAL_PARALLAX_OCCLUSION)
        //move only the wave sampling position; depth, shoreline coverage, lighting positions, and water thickness stay on the mesh
        //height and flow stay anchored to this mesh pixel, matching the existing finite-difference normal samples
        parallaxOffset = EvaluateWaterParallaxOffset(input, surface.TranslatedWorldPosition, surface.WorldPosition, surface.CameraToPixelDirection, texture_heightAndFlow, materialPhase);

        normalTranslatedWorldPosition += parallaxOffset;
        normalWorldPosition += parallaxOffset;
    #endif

    #if defined(WAVE_NORMAL_HIGH_QUALITY)
        surface.Normal = EvaluateWaterNormalHighQuality(input, surface.TranslatedWorldPosition, surface.WorldPosition, texture_heightAndFlow, materialPhase, parallaxOffset);
    #else
        #if defined(WAVE_NORMAL_PARALLAX_OCCLUSION)
            float normalDisplacement = EvaluateWaterParallaxDisplacementAtPosition(normalTranslatedWorldPosition, normalWorldPosition, input.VERTEX_EXPRESSION, texture_heightAndFlow, materialPhase);

            surface.Normal = EvaluateWaterNormal(input, normalTranslatedWorldPosition, normalDisplacement);

            #if defined(WAVE_NORMAL_PARALLAX_EXCLUDE_LARGE_WAVES) && (defined(WAVE_NORMAL_PROCEDURAL) || defined(WAVE_NORMAL_TEXTURES))
                //differentiate the swell at the mesh coordinates, then add its slope to the parallax detail normal
                //using separate coordinate derivatives prevents the parallax warp from stretching the broad normal
                float largeWaveDisplacement = EvaluateWaterLargeWaveDisplacementAtPosition(surface.TranslatedWorldPosition, surface.WorldPosition, input.VERTEX_EXPRESSION, texture_heightAndFlow, materialPhase);
                float3 largeWaveNormal = EvaluateWaterNormal(input, surface.TranslatedWorldPosition, largeWaveDisplacement);
                float3 waterPlaneNormal = SafeNormalize(input.TEXCOORD11.xyz);
                float3 detailNormalSlope = surface.Normal / max(dot(surface.Normal, waterPlaneNormal), 1.0e-4f);
                float3 largeNormalSlope = largeWaveNormal / max(dot(largeWaveNormal, waterPlaneNormal), 1.0e-4f);

                surface.Normal = SafeNormalize(detailNormalSlope + largeNormalSlope - waterPlaneNormal);
            #endif
        #else
            surface.Normal = EvaluateWaterNormal(input, surface.TranslatedWorldPosition, waterPattern.Displacement);
        #endif
        //surface.Normal = EvaluateWaterNormal(input, surface.WorldPosition, waterPattern.Displacement);
    #endif

    //surface.Normal = float3(0, 0, 1);






/*
// Geometric normal anti-aliasing.  The normal generated by the wave
    // evaluation can change by a large amount inside one pixel at distance,
    // which produces sparkling and geometric-looking noise.  Use the
    // rasterized surface normal as the low-frequency target and only blend
    // toward it when the evaluated normal is changing rapidly across the
    // pixel.  The derivatives make this footprint-aware, so the filtering
    // increases naturally as waves become undersampled with distance.
    float3 unfilteredNormal = SafeNormalize(surface.Normal);
    float3 positionDx = ddx_fine(surface.TranslatedWorldPosition);
    float3 positionDy = ddy_fine(surface.TranslatedWorldPosition);
    float3 geometricNormalUnnormalized = cross(positionDx, positionDy);
    float geometricNormalLengthSquared = dot(geometricNormalUnnormalized, geometricNormalUnnormalized);
    float3 geometricNormal = SafeNormalize(geometricNormalUnnormalized);
    // Keep both normals in the same hemisphere.  The cross-product winding
    // can vary with the rasterization convention or projection orientation.
    if (dot(geometricNormal, unfilteredNormal) < 0.0f)
        geometricNormal = -geometricNormal;
    float3 normalFilterDx = ddx_fine(unfilteredNormal);
    float3 normalFilterDy = ddy_fine(unfilteredNormal);
    float normalFilterVariance = dot(normalFilterDx, normalFilterDx) + dot(normalFilterDy, normalFilterDy);
    // A 90-degree normal change over one pixel has variance near 2.0.  This
    // keeps gentle wave slopes intact while strongly filtering sub-pixel waves.
    float geometricNormalFilter = saturate(normalFilterVariance * 0.5f) * step(1.0e-8f, geometricNormalLengthSquared);
    surface.Normal = SafeNormalize(lerp(unfilteredNormal, geometricNormal, geometricNormalFilter));
*/






    #if defined(WAVE_NORMAL_HIGH_QUALITY)
        surface.FilteredRoughness = 0.0f; 
        surface.RoughnessSquared = 0.0f;
        float roughnessCubed = 0.0f;
    #else
        float3 normalDx = ddx_fine(surface.Normal);
        float3 normalDy = ddy_fine(surface.Normal);
        float normalVariance = dot(normalDx, normalDx) + dot(normalDy, normalDy);
        float normalCoverage = sqrt(saturate(waterPattern.Coverage));
        surface.FilteredRoughness = sqrt(saturate(min(normalVariance * 0.15915494309f, 0.18f) + Square(normalCoverage))); 
        surface.RoughnessSquared = Square(surface.FilteredRoughness);
        float roughnessCubed = surface.RoughnessSquared * surface.FilteredRoughness;
    #endif

    //surface.Normal = float3(0, 0, 1);

    //basic attempt at reducing aliasing at a distance
    float fade = length(surface.TranslatedWorldPosition);
    float transitionValue = 1.0f - saturate(exp(-fade * 0.00025f));
    surface.Normal = lerp(surface.Normal, float3(0, 0, 1), transitionValue * 0.75f);
    surface.Normal = normalize(surface.Normal);

    float participatingMediumMask = saturate((float)(uint)(View_FogContextMediumIOR > 1.0f));
    float dielectricF0 = 0.0203732f - participatingMediumMask * 0.0203569f;
    bool ignoreViewLightModifier = ((int)Primitive_PixelAttribute & 2) == 0;

    float3 viewDirection = -surface.CameraToPixelDirection;
    float normalViewDot = dot(surface.Normal, viewDirection);
    float absNormalViewDot = abs(normalViewDot);
    float clampedNormalViewDot = max(1.0e-5f, absNormalViewDot);
    float3 reflectionBasis = normalViewDot * surface.Normal + surface.CameraToPixelDirection;
    float transmittedCosine = sqrt(max(0.0f, 1.0f - (1.0f - Square(normalViewDot)) * 0.562781f));
    float3 refractedDirection = SafeNormalize(0.750188f * reflectionBasis - transmittedCosine * surface.Normal);

    surface.ReflectionDirection = CalculateReflectionDirection(surface.Normal, -surface.CameraToPixelDirection, surface.FilteredRoughness);
    surface.TransmissionDirection = SafeNormalize(lerp(refractedDirection, -surface.Normal, roughnessCubed));

    float nativeDeviceDepth = TranslucentBasePass_SceneTextures_SceneDepthTexture.Load(int3(vector_pixelPositionInt, 0)).x;
    float nativeLinearDepth = DeviceDepthToWorldDepth(nativeDeviceDepth, View_InvDeviceZToWorldZTransform);
    float nativeWaterThickness = max(0.0f, nativeLinearDepth - input.SV_Position.w);
    float2 screenUv = vector_pixelPosition * View_BufferSizeAndInvSize.zw;

    float2 refractionUv = ComputeWaterRefractionUv(
        screenUv, 
        vector_pixelPosition, 
        input.SV_Position.w, 
        nativeWaterThickness, 
        refractedDirection, 
        surface.WorldPosition,
        surface.Normal, 
        random.xy);

    int2 receiverTexel = RefractionUvToTexel(refractionUv);
    float receiverDeviceDepth = TranslucentBasePass_SceneTextures_SceneDepthTexture.Load(int3(receiverTexel, 0)).x;
    float receiverLinearDepth = DeviceDepthToWorldDepth(receiverDeviceDepth, View_InvDeviceZToWorldZTransform);
    float3 receiverWorldPosition = surface.WorldPosition;

    if (receiverDeviceDepth != 0.0f)
    {
        float3 receiverTranslatedWorldPosition = ReconstructTranslatedWorldPosition(float2(receiverTexel) + 0.5f, receiverDeviceDepth);
        receiverWorldPosition = receiverTranslatedWorldPosition - View_PreViewTranslation.xyz;
    }

    bool receiverDepthIsMissing = receiverDeviceDepth == 0.0f;
    bool hasReceiver = !receiverDepthIsMissing && receiverLinearDepth > input.SV_Position.w && receiverWorldPosition.z <= surface.WorldPosition.z + REFRACTION_WATER_PLANE_Z_BIAS;
    float rawWaterDepth = hasReceiver ? max(receiverLinearDepth - input.SV_Position.w, 0.0f) : 0.0f;
    float waterDepth = hasReceiver ? min(rawWaterDepth, WATER_FOG_MAX_OPTICAL_DEPTH_CM) : (receiverDepthIsMissing ? WATER_FOG_MAX_OPTICAL_DEPTH_CM : 0.0f);
    float rayThickness = max(0.001f, waterDepth);
    float verticalThickness = hasReceiver ? max(0.001f, min(max(surface.WorldPosition.z - receiverWorldPosition.z, 0.0f), WATER_FOG_MAX_OPTICAL_DEPTH_CM)) : (receiverDepthIsMissing ? WATER_FOG_MAX_OPTICAL_DEPTH_CM : 0.001f);

    float oneMinusRoughness = 1.0f - surface.FilteredRoughness;
    float fresnelFit = (min(Square(oneMinusRoughness), exp2(absNormalViewDot * -9.28f)) * oneMinusRoughness + 0.0425f - surface.FilteredRoughness * 0.0275f) * 1.04f;
    float transmissionEnergy = 1.0f - saturate(surface.FilteredRoughness * 0.022f - 0.04f + fresnelFit + (1.04f - surface.FilteredRoughness * 0.572f - fresnelFit) * 0.0203732f);
    float minimumRoughness = max(0.04f, surface.FilteredRoughness);
    float averageFresnelResponse = EvaluateAverageFresnelResponse(minimumRoughness, clampedNormalViewDot, dielectricF0);
    float transmissionWeight = saturate(exp2(log2(clampedNormalViewDot + 1.0f) * exp2(-1.0f - surface.FilteredRoughness * 16.0f)));




    result.Surface = surface;
    result.BlueNoise = random;
    result.IgnoreViewLightModifier = ignoreViewLightModifier;
    result.NormalViewDot = normalViewDot;
    result.AbsNormalViewDot = absNormalViewDot;
    result.ReflectionBasis = reflectionBasis;
    result.ClampedNormalViewDot = clampedNormalViewDot;
    result.MinimumRoughness = minimumRoughness;
    result.DielectricF0 = dielectricF0;
    result.ParticipatingMediumMask = participatingMediumMask;
    result.ClusterCellIndex = ComputeClusterCellIndex(vector_pixelPosition, input.SV_Position.w);
    result.SurfaceCoverage = waterPattern.Coverage;
    result.OpenWaterMask = 1.0f - waterPattern.Coverage;
    result.ReferenceUnitTransmittance = referenceUnitTransmittance;
    result.UnitTransmittance = unitTransmittance;
    result.TransmissionTint = texture_transmissionTint.rgb;
    result.TransmissionEnergy = transmissionEnergy;
    result.SurfaceDensityBlend = saturate(waterDepth * 0.02f) * saturate(waterPattern.DensityBlend);
    result.ReferencePathTransmittance = exp2(referenceExtinctionLog * rayThickness);
    result.PathTransmittance = exp2(extinctionLog * rayThickness);
    result.DeepReferenceTransmittance = exp2(referenceExtinctionLog * verticalThickness);
    result.DeepExtinctionLog = extinctionLog * verticalThickness;
    result.AverageFresnelResponse = averageFresnelResponse;
    result.MultipleScatteringWeight = saturate(averageFresnelResponse);
    result.TransmissionWeight = transmissionWeight;
    result.ScreenUv = screenUv;
    result.RefractionUv = refractionUv;
    result.RefractionReceiverDeviceDepth = receiverDeviceDepth;
    result.RefractionReceiverLinearDepth = receiverLinearDepth;
    result.RefractionReceiverWorldPosition = receiverWorldPosition;
    result.RefractionWaterDepth = waterDepth;
    return result;
}






float ComputeEnergyMatchBlend(float scale)
{
    float errorSquared = Square(scale - 1.0f);
    return saturate(errorSquared / (errorSquared + 0.25f));
}

float EvaluateAmbientDice(float3 direction, float3 positiveAxisWeights, float3 negativeAxisWeights)
{
    float3 positiveLobes = saturate(direction);
    float3 negativeLobes = saturate(-direction);
    return dot(positiveAxisWeights, positiveLobes * positiveLobes) + dot(negativeAxisWeights, negativeLobes * negativeLobes);
}

AmbientCaptureMatch MatchReflectionCapturesToAmbientDice(InputStruct input, SurfaceState surface, ReflectionCaptureLighting reflectionCubemaps, DirectionalLightingResult directional)
{
    AmbientCaptureMatch result = (AmbientCaptureMatch)0;

    #if defined(ORIGINAL_CUBEMAP_REFLECTION_SHADING)
        result.AmbientColor = View_OneOverPreExposure * input.ENVIRONMENT_AMBIENT_DICE_0.xyz;
        float ambientLuminance = LuminanceRec709(input.ENVIRONMENT_AMBIENT_DICE_0.xyz);
        result.InverseAmbientLuminance = ambientLuminance > 0.0f ? rcp(ambientLuminance) : 0.0f;

        float reflectionAmbient = EvaluateAmbientDice(surface.ReflectionDirection, input.ENVIRONMENT_AMBIENT_DICE_1.xyz, input.ENVIRONMENT_AMBIENT_DICE_2.xyz);
        float normalAmbient = EvaluateAmbientDice(surface.Normal, input.ENVIRONMENT_AMBIENT_DICE_1.xyz, input.ENVIRONMENT_AMBIENT_DICE_2.xyz);
        float3 reflectionIrradiance = result.AmbientColor * reflectionAmbient * result.InverseAmbientLuminance;
        float3 normalIrradiance = result.AmbientColor * normalAmbient * result.InverseAmbientLuminance;

        float reflectionIrradianceLuminance = LuminanceRec709(reflectionIrradiance);
        float normalIrradianceLuminance = LuminanceRec709(normalIrradiance);
        float secondaryDiffuseLuminance = LuminanceRec709(reflectionCubemaps.SecondaryDiffuse);
        float secondarySpecularLuminance = Luminance(reflectionCubemaps.SecondarySpecular);
        result.SecondaryDiffuseScale = (secondaryDiffuseLuminance > 0.0f ? rcp(secondaryDiffuseLuminance) : 0.0f) * reflectionIrradianceLuminance;
        result.SecondarySpecularScale = (secondarySpecularLuminance > 0.0f ? rcp(secondarySpecularLuminance) : 0.0f) * normalIrradianceLuminance;

        float3 matchedDiffuse = reflectionIrradiance * LuminanceRec709(reflectionCubemaps.Diffuse) / max(reflectionIrradianceLuminance, 1.0e-30f);
        float3 matchedSpecular = normalIrradiance * LuminanceRec709(reflectionCubemaps.Specular) / max(normalIrradianceLuminance, 1.0e-30f);

        //the "diffuse" actually seems to be actual reflections
        result.Diffuse = lerp(reflectionCubemaps.Diffuse, matchedDiffuse, ComputeEnergyMatchBlend(result.SecondaryDiffuseScale));
        result.Specular = lerp(reflectionCubemaps.Specular, matchedSpecular, ComputeEnergyMatchBlend(result.SecondarySpecularScale));
    #else
        //|||||||||||||||||||||||||||||||||||| RADIANCE ||||||||||||||||||||||||||||||||||||
        //|||||||||||||||||||||||||||||||||||| RADIANCE ||||||||||||||||||||||||||||||||||||
        //|||||||||||||||||||||||||||||||||||| RADIANCE ||||||||||||||||||||||||||||||||||||

        //use the ambient-dice reflection for chromaticity and as the luminance ceiling.
        //the inaccurate capture contributes only a bounded luminance modulation, so it can darken this result but never make it brighter.
        float radianceVariance = EvaluateAmbientDice(surface.ReflectionDirection, input.ENVIRONMENT_AMBIENT_DICE_1.xyz, input.ENVIRONMENT_AMBIENT_DICE_2.xyz);
        float3 radiance = input.ENVIRONMENT_AMBIENT_DICE_0.xyz * radianceVariance;

        float radianceLuminance = LuminanceRec709(radiance);
        float captureLuminance = max(LuminanceRec709(reflectionCubemaps.Diffuse * View_PreExposure), 0.0f);

        //compress the capture luminance into [0, 1]. 
        //this preserves its relative brightness information while guaranteeing a non-amplifying modulation.
        float captureLuminanceWeight = captureLuminance / (1.0f + captureLuminance);
        float finalReflectionLuminance = min(radianceLuminance, captureLuminance);

        float3 reflectionChromaticity = (reflectionCubemaps.Diffuse * View_PreExposure) / max(radianceLuminance, 1.0e-6f);
        //result.Specular = View_OneOverPreExposure * reflectionChromaticity * finalReflectionLuminance;

        #if defined(ENVIRONMENT_REFLECTION_SUPRESSION)
            result.Specular = lerp(reflectionCubemaps.Specular, View_OneOverPreExposure * reflectionChromaticity * finalReflectionLuminance, saturate(directional.Visibility));
        #else
            result.Specular = reflectionCubemaps.Specular;
        #endif

        result.SecondarySpecularScale = finalReflectionLuminance;

        //|||||||||||||||||||||||||||||||||||| IRRADIANCE ||||||||||||||||||||||||||||||||||||
        //|||||||||||||||||||||||||||||||||||| IRRADIANCE ||||||||||||||||||||||||||||||||||||
        //|||||||||||||||||||||||||||||||||||| IRRADIANCE ||||||||||||||||||||||||||||||||||||

        float irradianceVariance = EvaluateAmbientDice(surface.Normal, input.ENVIRONMENT_AMBIENT_DICE_1.xyz, input.ENVIRONMENT_AMBIENT_DICE_2.xyz);
        float3 irradiance = input.ENVIRONMENT_AMBIENT_DICE_0.xyz * irradianceVariance;
        float irradianceLuminance = LuminanceRec709(irradiance);

        result.Diffuse = irradiance;
        result.SecondaryDiffuseScale = irradianceLuminance;
        result.AmbientColor = View_OneOverPreExposure * irradiance;
        result.InverseAmbientLuminance = rcp(View_OneOverPreExposure * irradianceLuminance);
    #endif

    return result;
}

float3 EvaluateSpectralTransmissionWeight(WaterSurfaceEvaluation water)
{
    if (water.ReferenceUnitTransmittance >= 1.0f)
        return 0.0f;

    float referenceExtinction = log2(water.ReferenceUnitTransmittance);
    float3 channelExtinction = log2(water.UnitTransmittance);
    return water.TransmissionTint / (channelExtinction / referenceExtinction + 1.0f);
}

//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

OutputStruct main(InputStruct input)
{
    OutputStruct output = (OutputStruct)0;

    float2 vector_pixelPosition = input.SV_Position.xy;

    WaterSurfaceEvaluation water = EvaluateWaterSurface(input);

    SurfaceState surface = water.Surface;

    DirectionalLightingResult directionalLighting = EvaluateDirectionalLighting(
        surface,
        input.SV_Position.w,
        water.NormalViewDot,
        water.ClampedNormalViewDot,
        water.MinimumRoughness,
        water.DielectricF0,
        water.ReflectionBasis,
        water.BlueNoise,
        water.IgnoreViewLightModifier);

    DirectLightingResult direct = EvaluateClusteredLocalLighting(
        surface,
        water.ClusterCellIndex,
        water.NormalViewDot,
        water.AbsNormalViewDot,
        water.ClampedNormalViewDot,
        water.MinimumRoughness,
        water.DielectricF0,
        water.ReflectionBasis,
        water.BlueNoise,
        directionalLighting.Lighting);

    float reflectionCaptureWeight = water.ReferencePathTransmittance * water.TransmissionEnergy * (1.0 - (water.SurfaceDensityBlend * water.OpenWaterMask + water.SurfaceCoverage));

    ReflectionCaptureLighting cubemapReflections = SampleCubemapReflections(surface, water.ClusterCellIndex);

    AmbientCaptureMatch ambient = MatchReflectionCapturesToAmbientDice(input, surface, cubemapReflections, directionalLighting);



    //Beer-Lambert loss becomes the in-scattering weight. 
    //Missing floor depth has already been mapped to the finite deep-water optical-depth clamp.
    float3 channelAttenuation = saturate(1.0 - water.PathTransmittance * water.ReferencePathTransmittance);

    float3 spectralTransmissionWeight = EvaluateSpectralTransmissionWeight(water);
    float transmissionAmbient = EvaluateAmbientDice(surface.TransmissionDirection, input.ENVIRONMENT_AMBIENT_DICE_1.xyz, input.ENVIRONMENT_AMBIENT_DICE_2.xyz);
    float3 ambientTransmission = ambient.AmbientColor + direct.Primary.Transmission + (ambient.AmbientColor * (transmissionAmbient * ambient.InverseAmbientLuminance) - ambient.AmbientColor) * 0.648;
    float3 transmittedDiffuse = spectralTransmissionWeight * water.TransmissionEnergy * channelAttenuation * ambientTransmission;

    transmittedDiffuse *= lerp(0.25, 1.0, saturate(directionalLighting.Visibility));

    float3 baseDiffuse = ambient.AmbientColor + direct.Primary.Diffuse;
    float3 diffuseLighting = lerp(transmittedDiffuse, baseDiffuse * 0.979627, water.SurfaceDensityBlend) * saturate(water.OpenWaterMask);
    //diffuseLighting = 0.0f;

    float3 secondarySpecular = ambient.Specular * ambient.SecondarySpecularScale + direct.SecondarySpecular;
    float specularStrength = saturate(1.0 - water.AverageFresnelResponse) * 0.81 * max(1.0, 1.00001 - water.ParticipatingMediumMask * 4.57652e-6);
    float3 specularLighting = (specularStrength * secondarySpecular + direct.Primary.Specular) * water.SurfaceCoverage;
    secondarySpecular = 0.0f;
    specularLighting = 0.0f;

    #if defined(ENABLE_SSR_REFLECTIONS)
        bool skyReflectionVisible = false;
        float3 waterPlaneNormal = SafeNormalize(input.TEXCOORD11.xyz);

        float4 screenSpaceReflection = EvaluateScreenSpaceReflection(surface, waterPlaneNormal, input.SV_Position.w, water.BlueNoise.x, skyReflectionVisible);

        #if defined(SSR_VERTEX_NORMAL_HORIZON_FADE)
            //The perturbed surface normal determines the reflection ray, while
            //the interpolated vertex normal defines the true water-plane horizon.
            float reflectionHorizonDot = dot(surface.ReflectionDirection, waterPlaneNormal);
            float reflectionHorizonFade = saturate(1.0f + reflectionHorizonDot * SSR_VERTEX_NORMAL_HORIZON_FADE_SCALE);
            reflectionHorizonFade *= reflectionHorizonFade;

            //A ray below the water plane cannot legitimately validate the sky.
            skyReflectionVisible = skyReflectionVisible && (reflectionHorizonDot >= 0.0f);
        #endif

        float3 safeReflectionColor = max(1.0e-9, screenSpaceReflection.rgb);
        //float3 safeTransmissionColor = max(1.0e-9, ambient.Diffuse * ambient.SecondaryDiffuseScale);
        float3 safeTransmissionColor = max(1.0e-9, ambient.Specular);
        //safeTransmissionColor = 0.0f;

        #if defined(ENVIRONMENT_REFLECTION_SUPRESSION)
            //occlude reflections in shadow
            float shadowTransmissionScale = lerp(ENVIRONMENT_REFLECTION_SUPRESSION_FACTOR, 1.0, saturate(directionalLighting.Visibility));

            #if defined(SSR_REFLECTIONS_SKY_VALIDATION)
                if (skyReflectionVisible)
                    shadowTransmissionScale = 1.0;
            #endif

            safeTransmissionColor *= shadowTransmissionScale;

            #if defined(SSR_REFLECTIONS_SKY_VALIDATION)
                //when sky reflections are visible, fully revert back to the fallback cubemaps when appropriate at full intensity
                if (skyReflectionVisible)
                    safeTransmissionColor = cubemapReflections.Specular;
            #endif
        #endif

        //SSR contribution should be very strong, because it's the most accurate reflection data we have access to
        screenSpaceReflection.a = saturate(screenSpaceReflection.a * 10000000000);

        float3 blendedTransmissionColor = exp2(lerp(log2(safeTransmissionColor), log2(safeReflectionColor), screenSpaceReflection.a));

        #if defined(SSR_VERTEX_NORMAL_HORIZON_FADE)
            //Apply after SSR selection so the alpha amplification above cannot
            //erase the soft horizon rejection, and darken the fallback as well.
            blendedTransmissionColor *= reflectionHorizonFade;
        #endif
    #else
        //float3 safeTransmissionColor = max(1.0e-9, ambient.Diffuse * ambient.SecondaryDiffuseScale);
        float3 safeTransmissionColor = max(1.0e-9, ambient.Specular);
        //safeTransmissionColor = 0.0f;

        #if defined(ENVIRONMENT_REFLECTION_SUPRESSION)
            //occlude reflections in shadow
            safeTransmissionColor *= lerp(ENVIRONMENT_REFLECTION_SUPRESSION_FACTOR, 1.0, saturate(directionalLighting.Visibility));
        #endif

        float3 blendedTransmissionColor = safeTransmissionColor;
    #endif





    float3 backgroundSceneColor = SampleRefractedSceneColor(water.RefractionUv, water.ScreenUv) * View_OneOverPreExposure;

    #if defined(CAUSTICS_ENABLED)
        backgroundSceneColor = ApplyProjectedWorleyCaustics(backgroundSceneColor, water.RefractionReceiverDeviceDepth, water.RefractionReceiverWorldPosition, water.RefractionWaterDepth, directionalLighting.Visibility);
    #endif

    float3 mediumTransmittance = saturate(reflectionCaptureWeight * water.PathTransmittance * water.DeepReferenceTransmittance * exp2(water.DeepExtinctionLog));
    float3 refractedSceneColor = backgroundSceneColor * mediumTransmittance * saturate(water.OpenWaterMask);


    float3 transmissionContribution = water.TransmissionWeight * water.MultipleScatteringWeight * (blendedTransmissionColor + direct.SecondaryDiffuse);


    float3 accumulatedColor = specularLighting + direct.Primary.Subsurface + diffuseLighting + refractedSceneColor + transmissionContribution;
    //float3 accumulatedColor = specularLighting + direct.Primary.Subsurface + refractedSceneColor + transmissionContribution;
    //float3 accumulatedColor = transmissionContribution;

    float3 finalColor = View_PreExposure * accumulatedColor;

    //water-surface edge test: intentionally stays at the original pixel and is not a refracted-receiver lookup.
    #if defined(WATER_INTERSECTION_FADE)
        float sceneDeviceDepth = TranslucentBasePass_SceneTextures_SceneDepthTexture.Load(int3(vector_pixelPosition, 0)).x;
        float sceneLinearDepth = DeviceDepthToWorldDepth(sceneDeviceDepth, View_InvDeviceZToWorldZTransform);
        float3 originalSceneColor = TranslucentBasePass_SceneColorCopyTexture.SampleLevel(View_SharedBilinearClampedSampler, vector_pixelPosition * View_BufferSizeAndInvSize.zw, 0).rgb;
        float intersectionFade = saturate(max(0.0, sceneLinearDepth - input.SV_Position.w) * 0.02);
        finalColor = lerp(originalSceneColor, finalColor, saturate(intersectionFade * 2.0));
    #endif

    //last ditch effort to ensure that we dont get nan's or fireflies later
    finalColor = max(0.0002f, finalColor);

    output.SV_Target0 = float4(finalColor, 1.0);
    output.SV_Target1 = float4(1.0, 1.0, 1.0, 0.0);
    return output;
}
