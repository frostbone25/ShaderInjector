//GlobalPreprocessorMacros.hlsl

//include guard
#ifndef GLOBAL_PREPROCESSOR_MACROS
//[NO CONFIG]
#define GLOBAL_PREPROCESSOR_MACROS

//|||||||||||||||||||||||||||||||||| CONFIGURATION - SCREEN SPACE REFLECTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SCREEN SPACE REFLECTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SCREEN SPACE REFLECTIONS ||||||||||||||||||||||||||||||||||

//this completely disables the entire SSR pass and effectively makes it return no data (performant)
//if you want no SSR you can enable this, you'll only have the simpler baked reflections left
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections
// #define GLOBAL_DISABLE_SSR

//controls how much of the SSR is visible
//higher values = SSR more visible
//lower vlaues = SSR less visible
//default is at 100000 (why? because I modified the SSR shader and now its way higher quality. reflection quality is better + way less specular leaks... and plus the original game reflection cubemaps are really ugly and bad. SSR is the only hope of retaining some dignity for good quality reflections)

//controls how much of the original SSR is visible over the cubemap reflections (1 = original game)
//HIGHER VALUES: SSR more visible
//LOWER VALUES: SSR less visible, more of the cubemaps shows through
//NOTE: does nothing when SSR_SOFT_COVERAGE_ALPHA or SSR_SHARP is on
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 100000
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections
#define GLOBAL_SSR_CONTRIBUTION_MULTIPLIER 1.0

//|||||||||||||||||||||||||||||||||| CONFIGURATION - SCREEN SPACE AMBIENT OCCLUSION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SCREEN SPACE AMBIENT OCCLUSION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SCREEN SPACE AMBIENT OCCLUSION ||||||||||||||||||||||||||||||||||

//this completely disables the SSAO pass and makes it return nothing (performant)
//you lose all of the soft shadowing in corners and under objects, so things can look like they're floating
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
// #define GLOBAL_DISABLE_SSAO

//|||||||||||||||||||||||||||||||||| CONFIGURATION - TIME OF DAY ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - TIME OF DAY ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - TIME OF DAY ||||||||||||||||||||||||||||||||||

//(EXPERIMENTAL) applies to all lighting shaders, and overrides sunlight/skylight colors based on the direction of the sunlight
//warm at sunset, blue and dark at night
//NOTE: this is meant to be used with a mod that moves the sun
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
// #define GLOBAL_MODE_TIME_OF_DAY

//[TIME OF DAY ONLY] this completely overrides the intensity of local light sources in the game world during night time
//because for the majority of the game light sources are authored for day-time, when it's "night-time" the balance is quite off and displeasing
//to improve night lighting, this will effectively "compresses" the intensity range of all local light sources in the game to roughly the same level
//this can have some side effects but in general this massively improves how light sources look during night time
//NOTE: this will also affect cutscene lights

//(GLOBAL_MODE_TIME_OF_DAY ONLY)
//this completely overrides the intensity of local light sources in the game world during night time
//because the majority of the game's light sources are authored for day-time, when it's "night-time" the balance is quite off and displeasing
//so this effectively "compresses" all of them to roughly the same level, can have some side effects but in general this massively improves how light sources look at night
//NOTE: this will also affect cutscene lights
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define GLOBAL_MODE_TIME_OF_DAY_FIX_LOCAL_LIGHT_INTENSITY_BALANCE

//|||||||||||||||||||||||||||||||||| CONFIGURATION - SHADING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SHADING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SHADING ||||||||||||||||||||||||||||||||||

//this controls the brightness of the total AMBIENT lighting term (diffuse + specular/reflections)
//this is basically all of the light in areas that aren't directly lit by anything (1 = normal)
//NOTE: this does not affect direct lighting
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting
#define GLOBAL_SHADING_AMBIENT_TOTAL_BRIGHTNESS 1.0

//this controls the brightness of the AMBIENT "diffuse/irradiance", the soft light on matte surfaces (does not affect reflections/specular, 1 = normal)
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting
#define GLOBAL_SHADING_AMBIENT_IRRADIANCE_BRIGHTNESS 1.0

//this controls the brightness of the AMBIENT "reflections/specular" (does not affect diffuse/irradiance, 1 = normal)
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting
#define GLOBAL_SHADING_AMBIENT_RADIANCE_BRIGHTNESS 1.0

//this controls the brightness of all DIRECT lighting sources, so the sun and every lamp (not AMBIENT, 1 = normal)
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting
#define GLOBAL_SHADING_DIRECT_TOTAL_BRIGHTNESS 1.0

//this controls the brightness of the sunlight/moonlight (not AMBIENT, 1 = normal)
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting
#define GLOBAL_SHADING_DIRECT_DIRECTIONAL_BRIGHTNESS 1.0

//this controls the brightness of local lights, so lamps, signs, fire, spells, etc (not AMBIENT, 1 = normal)
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting
#define GLOBAL_SHADING_DIRECT_LOCAL_BRIGHTNESS 1.0

//this controls the brightness of the total combined AMBIENT + DIRECT light (1 = normal)
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting
#define GLOBAL_SHADING_BRIGHTNESS 1.0

//this corrects the original strange stretched reflection vectors
//this created issues where reflections became incoherent and unrealistically stretched
//highly recommend you leave this on
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Fixes
#define GLOBAL_CORRECT_REFLECTION_DIRECTION

//this is the original shading model used for the game
//it's simple, and efficient, but not accurate
//if you want to retain the original game shading for direct lights then turn this on
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Material Shading
// [CONFIG ENUM]: Diffuse BRDF Type
// #define GLOBAL_SHADING_DEFAULT_LIT_LAMBERT

//new shading model, a little different but more accurate to diffuse shading in real life
//visually it makes diffuse materials more "diffuse" and matte as they should be, caused by retro-reflection (when you look away from the light direction)
//but for some artistically this might be undesirable
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Material Shading
// [CONFIG ENUM]: Diffuse BRDF Type
// #define GLOBAL_SHADING_DEFAULT_LIT_BURLEY

//new shading model, little different but more accurate to diffuse shading in real life
//similar to burley, visually it makes diffuse materials more "diffuse" and matte as it should caused by retro-reflection (when you look away from the light direction)
//but for some artistically this might be undesirable

//new shading model, a little different but more accurate to diffuse shading in real life
//similar to burley, visually it makes diffuse materials more "diffuse" and matte as they should be (stone, cloth, dirt)
//but for some artistically this might be undesirable
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Material Shading
// [CONFIG ENUM]: Diffuse BRDF Type
#define GLOBAL_SHADING_DEFAULT_LIT_OREN_NAYAR

//(GLOBAL_SHADING_DIRECT_LIGHTING_SAMPLE_SSAO ONLY)
//apply SSAO to the direct lighting for more contrast
//NOTE: I don't recommend this, as it's not only physically inaccurate, but can create too much "shadowing" for things that are supposed to be in direct light
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
// #define GLOBAL_SHADING_DIRECT_LIGHTING_APPLY_SSAO

//samples the SSAO in direct lighting passes internally, allowing certain effects to use it
//NOTE 1: this is required if you have GLOBAL_SHADING_DIRECT_LIGHTING_APPLY_SSAO enabled.
//NOTE 2: when micro shadowing is disabled, it reverts to the games default shading behavior in direct lighting.
//the default behavior is them using their own "micro shadowing" technique that also factors in SSAO
//however this is inaccurate and can create some wierd shading issues for surface when in direct light
//NOTE 3: I recomend leaving this off, also saves us from doing a texture sample

//samples the SSAO in the direct lighting passes, allowing certain effects to use it (required if you use GLOBAL_SHADING_DIRECT_LIGHTING_APPLY_SSAO)
//NOTE: with micro shadows off, the game's own "micro shadowing" also uses this, which can create some weird dark spots on surfaces in direct light
//I recommend leaving this off, also saves us from doing a texture sample
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
// #define GLOBAL_SHADING_DIRECT_LIGHTING_SAMPLE_SSAO

//(GLOBAL_SHADING_DIRECT_LIGHTING_APPLY_SSAO ONLY)
//this controls the "contrast" of the SSAO when applied to direct light
//HIGHER VALUES: more contrast, darker
//LOWER VALUES: less contrast, lighter
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GLOBAL_SHADING_DIRECT_LIGHTING_SSAO_POWER 1.0

//(GLOBAL_SHADING_DIRECT_LIGHTING_APPLY_SSAO ONLY)
//this controls the "brightness" of the SSAO when applied to direct light, I suggest using this in tandem with GLOBAL_SHADING_DIRECT_LIGHTING_SSAO_POWER
//HIGHER VALUES: brighter
//LOWER VALUES: darker
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GLOBAL_SHADING_DIRECT_LIGHTING_SSAO_BRIGHTNESS 1.0

//simulates micro-level shadowing on materials (using material ao) super cheap and performant! (from uncharted 4)
//but this can lead to some materials/objects looking much darker than usual
//if this is not desired you can just disable to revert to (mostly) original shading
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Micro Shadows
#define GLOBAL_SHADING_MICRO_SHADOWS

//(GLOBAL_SHADING_MICRO_SHADOWS ONLY)
//applies micro shadows to skin
//generally shadowing should be mostly unified, however this can make characters look overly dark in certain conditions and areas
//I would leave it off if you want characters to stay true to their original game shading
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Micro Shadows
// #define GLOBAL_SHADING_MICRO_SHADOWS_SKIN

//(GLOBAL_SHADING_MICRO_SHADOWS ONLY)
//applies micro shadows to hair
//generally shadowing should be mostly unified, however this can make characters look overly dark in certain conditions and areas
//I would leave it off if you want characters to stay true to their original game shading
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Micro Shadows
// #define GLOBAL_SHADING_MICRO_SHADOWS_HAIR

//(GLOBAL_SHADING_MICRO_SHADOWS ONLY)
//requested feature for control over the strength of the micro shadows, 0 is invisible and 1 is full strength
//at full intensity they can be quite strong and leave some places a little too dark in direct sunlight
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
//[CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Shadows | Micro Shadows
#define GLOBAL_SHADING_MICRO_SHADOWS_STRENGTH 1.0

//highest quality contact shadows for sunlight and local lights, always uses 128 samples
//NOTE: when this is on CONTACT_SHADOWS_SAMPLES gets ignored for sunlight and local lights
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows
#define GLOBAL_SHADING_CONTACT_SHADOWS_PSYCHO_QUALITY

//this is a fix mostly to restore the apperance of cait sith and red xiii's
//because those suckers have dense fur and cloth cards this natrually has a consequence with contact shadows where alot of shadows in direct light can appear.
//this gives them the apperance of them looking too dark, so this reduces the contribution of contact shadows so they look normal again in direct light.
//
//NOTE: this has a visual side effect of making the accuracy of shadows look inconsistent. 
//For example at a distance red's arms might not cast a shadow on his own fur/body creating light leaks.
//In addition this affects all "cloth" materials so this also reduces accurate shadowing on clouds pants for example.abort
//Use at your own discretion.

//this is a fix mostly to restore the appearance of cait sith and red xiii
//because those suckers have dense fur and cloth cards, contact shadows can make them look way too dark in direct light
//so this reduces the contribution of contact shadows so they look normal again (0 = no contact shadows on them, 1 = full strength/no fix)
//NOTE: this affects all "cloth" materials, so this also reduces accurate shadowing on clouds pants for example, and at a distance you can get some light leaks
//use at your own discretion
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Fixes
#define GLOBAL_SHADING_CAIT_RED_CONTACT_SHADOW_CONTRIBUTION_FIX 0.5

//this is a fix mostly to restore the apperance of cait sith and red xiii's
//because those suckers have dense fur and cloth cards this natrually has a consequence with micro shadows where alot of simulated micro shadows (from material maps) in direct light can appear.
//this gives them the apperance of them looking too dark, so this reduces the contribution of micro shadows so they look normal again in direct light.
//
//NOTE: this has a visual side effect of making the accuracy of shadows look inconsistent. 
//For example at a distance red's arms might not cast a shadow on his own fur/body creating light leaks.
//In addition this affects all "cloth" materials so this also reduces accurate shadowing on clouds pants for example.abort
//Use at your own discretion.

//this is a fix mostly to restore the appearance of cait sith and red xiii
//because those suckers have dense fur and cloth cards, micro shadows (tiny shadows from material maps) can make them look way too dark in direct light
//so this reduces the contribution of micro shadows so they look normal again (0 = no micro shadows on them, 1 = full strength/no fix)
//NOTE: this affects all "cloth" materials, so this also reduces accurate shadowing on clouds pants for example
//use at your own discretion
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Fixes
#define GLOBAL_SHADING_CAIT_RED_CONTACT_MICRO_SHADOW_CONTRIBUTION_FIX 0.5

//this is a fix mostly to restore the apperance of cait sith and red xiii's
//because those suckers have dense fur and cloth cards this natrually has a consequence with ambient occlusion where alot of shadowing in ambient lighting can appear.
//this gives them the apperance of them looking too dark, so this reduces the contribution of ambient occlusion so they look normal again in ambient light.
//
//NOTE: this has a visual side effect of making cloth materials in ambient lighting brighter than they should be.
//There can be a mismatch between different surfaces in ambient lighting where some surfaces have correct ambient occlusion/shadowing information but cloth surfaces can appear too flat.
//Use at your own discretion.

//this is a fix mostly to restore the appearance of cait sith and red xiii
//because those suckers have dense fur and cloth cards, ambient occlusion can make them look way too dark in ambient light
//so this reduces the contribution of ambient occlusion so they look normal again (0 = no ambient occlusion on them, 1 = full strength/no fix)
//NOTE: this affects all "cloth" materials, so cloth in ambient light can look brighter and flatter than it should
//use at your own discretion
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Fixes
#define GLOBAL_SHADING_CAIT_RED_AMBIENT_OCCLUSION_CONTRIBUTION_FIX 0.5

//|||||||||||||||||||||||||||||||||| CONFIGURATION - DEBUG ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - DEBUG ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - DEBUG ||||||||||||||||||||||||||||||||||

//[DEBUG] changes material albedo colors to be pure white
//this is used to help check what the raw unpolluted lighting looks like
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_WHITE_ALBEDO

//[DEBUG] disables specular/reflections entirely, only showing raw diffuse lighting (the soft matte part)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_DIFFUSE_ONLY

//[DEBUG] disables diffuse/irradiance entirely, only showing raw specular/reflection lighting (the shiny part)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_SPECULAR_ONLY

//[DEBUG] this allows you to override material roughness for all materials to check specular/reflections
//(the value comes from GLOBAL_DEBUG_ROUGHNESS_OVERRIDE_VALUE)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_ROUGHNESS_OVERRIDE

//(GLOBAL_DEBUG_ROUGHNESS_OVERRIDE ONLY)
//[DEBUG] what roughness every material gets, 0 is a perfect mirror and 1 is completely matte
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
#define GLOBAL_DEBUG_ROUGHNESS_OVERRIDE_VALUE 0.0

//[DEBUG] this allows you to override material metallic for all materials to check specular/reflections
//(the value comes from GLOBAL_DEBUG_METALLIC_OVERRIDE_VALUE)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_METALLIC_OVERRIDE

//(GLOBAL_DEBUG_METALLIC_OVERRIDE ONLY)
//[DEBUG] how metallic every material gets, 0 is not metal at all (stone, skin, plastic) and 1 is full on metal
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
#define GLOBAL_DEBUG_METALLIC_OVERRIDE_VALUE 1.0

//[DEBUG] World Normal (RGB)
//which direction every surface is facing, shown as a color
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_A_RGB

//[DEBUG] Specular Scale? (A)
//not 100% sure on this one, but it seems to be how strong a surface reflects
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_A_A

//[DEBUG] Metallic (R) Unknown (G) Roughness (B)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_B_RGB

//[DEBUG] Packed Flags (A)
//tells the game what kind of material each surface is
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_B_A

//[DEBUG] Albedo (RGB)
//the raw color of every surface with no lighting on it at all
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_C_RGB

//[DEBUG] Material Occlusion (A)
//the small shadows that are baked into the textures (cracks, folds, that kind of stuff)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_C_A

//[DEBUG] Custom Data (RGB)
//extra info that special materials use (skin, hair, cloth)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_D_RGB

//[DEBUG] Custom Data (A)
//extra info that special materials use (skin, hair, cloth)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_D_A

//[DEBUG] Secondary Normal (RGB)
//a second surface direction that only some materials have
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_E_RGB

//[DEBUG] Unknown Nibble (A)
//still no idea what this one is for
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_E_A

//[DEBUG] raw depth buffer, basically how far away each pixel is
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_DEVICE_DEPTH

//[DEBUG] ambient occlusion on its own (darker = more occluded)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_SCREEN_AO

//[DEBUG] what type of material each surface is (default, skin, hair, cloth, eyes, etc)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_SHADING_MODEL_ID

//[DEBUG] which direction every surface is facing, after it gets unpacked
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_WORLD_NORMAL

//[DEBUG] how metallic each surface is (black = not metal, white = metal)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_METALLIC

//[DEBUG] how rough each surface is (black = smooth like a mirror, white = matte)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_ROUGHNESS

//(SSGI_ENABLE ONLY)
//[DEBUG] only shows the bounce light from SSGI
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_SSGI

//[DEBUG] only shows the screen space reflections, before they get blended into the image
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_SSR

//[DEBUG] only shows the baked global illumination diffuse/irradiance (soft ambient light)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_BAKED_GI_IRRADIANCE

//[DEBUG] only shows the baked global illumination specular/radiance (ambient reflections)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_BAKED_GI_RADIANCE

//[DEBUG] only shows the baked global illumination specular/radiance (ambient reflections)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_GBUFFER_BAKED_GI_RADIANCE

//[DEBUG] only shows the final occlusion term used for diffuse lighting
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_DIFFUSE_OCCLUSION

//[DEBUG] only shows the final occlusion term used for specular lighting
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Debug
// #define GLOBAL_DEBUG_SPECULAR_OCCLUSION

#endif //GLOBAL_PREPROCESSOR_MACROS