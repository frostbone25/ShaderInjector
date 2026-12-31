//PostProcessFinal.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//glare / starburst streaks: configuration lives in the library (category Post Processing | Glare),
//shared with the streak render pass so one toggle controls both.
#include "LibraryGlare.hlsl"

//contrast adaptive sharpening (AMD RCAS), selected with SHARPEN_CAS below.
#include "LibraryCAS.hlsl"

//auto exposure: the middle gray target lives in the library, shared with the exposure meter pass
//(RenderPass_AutoExposure_Temporal.hlsl meters the sky as middle gray so it neither raises nor lowers the exposure).
#include "LibraryAutoExposure.hlsl"

//only for debugging purposes
// [NO CONFIG]
//#define DEBUG_COLOR_CHART

//|||||||||||||||||||||||||||||||||| CONFIGURATION - VIGNETTE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - VIGNETTE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - VIGNETTE ||||||||||||||||||||||||||||||||||

//original game vignettes (darker corners and edges of the screen), disabled by default because I hate how strong and wide they tend to be
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Vignette
// #define VIGNETTE_ENABLED

//|||||||||||||||||||||||||||||||||| CONFIGURATION - GRADUATED ND FILTER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - GRADUATED ND FILTER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - GRADUATED ND FILTER ||||||||||||||||||||||||||||||||||

//adds a graduated neutral density (ND) filter over the final image, like what photographers use to tame a bright sky
//this is a gradient from top to bottom that darkens the top half of the image
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Graduated ND Filter
//#define GRADUATED_ND_ENABLE

//(GRADUATED_ND_ENABLE ONLY)
//how much the graduated neutral density (ND) filter darkens the image, in EV (0 is nothing, -1 is half as bright, -2 is a quarter)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Graduated ND Filter
#define GRADUATED_ND_EXPOSURE_DARKEN -2.0

//(GRADUATED_ND_ENABLE ONLY)
//controls how strong the gradient is
//HIGHER VALUES: smaller gradient, sharper
//LOWER VALUES: larger gradient, smoother
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Graduated ND Filter
#define GRADUATED_ND_GRADIENT_FACTOR 3.0

//(GRADUATED_ND_ENABLE ONLY)
//controls the vertical position of the gradient
//HIGHER VALUES: moves the gradient upward, less of the image is darkened
//LOWER VALUES: moves the gradient downward, more of the image is darkened
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Graduated ND Filter
#define GRADUATED_ND_GRADIENT_OFFSET 0.0

//|||||||||||||||||||||||||||||||||| CONFIGURATION - BLOOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - BLOOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - BLOOM ||||||||||||||||||||||||||||||||||

//(BLOOM) soft glow around bright lights, the game has bloom by default
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Bloom
#define BLOOM_ENABLE

//(BLOOM) this changes the bloom compositing to be more "physically" accurate
//this makes it more prevalent overall in some areas, but it's energy conserving (doesn't make the image brighter) and more natural
//NOTE: if you want the original game bloom just disable BLOOM_PHYSICAL and BLOOM_ADDITIVE
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Bloom
// [CONFIG ENUM]: Bloom Composite Type
#define BLOOM_PHYSICAL

//(BLOOM_PHYSICAL ONLY)
//how strong the physical bloom is
//HIGHER VALUES: more of a natural "soft-focus" effect
//LOWER VALUES: much less soft focus, only very bright sources still bloom
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.125
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Post Processing | Bloom
#define BLOOM_PHYSICAL_INTENSITY 0.25

//(BLOOM) this changes the bloom compositing to be more of a classic "additive", so the glow just gets added on top of the image
//stronger, but it brightens up everything around it
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Bloom
// [CONFIG ENUM]: Bloom Composite Type
// #define BLOOM_ADDITIVE

//(BLOOM_ADDITIVE ONLY)
//how strong the additive bloom is, higher values means a more intense bloom
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2
// [CONFIG CATEGORY]: Post Processing | Bloom
#define BLOOM_ADDITIVE_INTENSITY 2.0

//|||||||||||||||||||||||||||||||||| CONFIGURATION - SHARPEN ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SHARPEN ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SHARPEN ||||||||||||||||||||||||||||||||||

//basic sharpening, fast version
//most performant one, but can look a little blocky (strength is SHARPEN_BASIC_AMOUNT)
//(NOTE: only one sharpen type can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG ENUM]: Sharpen Type
// [CONFIG CATEGORY]: Post Processing | Sharpen
// #define SHARPEN_BASIC_FAST

//basic sharpening, a simple single-pixel wide sharpen filter
//smoother than the fast version (strength is SHARPEN_BASIC_AMOUNT)
//(NOTE: only one sharpen type can be active at a time)
//
//PERFORMANCE IMPACT: Low
// [CONFIG ENUM]: Sharpen Type
// [CONFIG CATEGORY]: Post Processing | Sharpen
// #define SHARPEN_BASIC

//AMD contrast adaptive sharpening (RCAS), adapted for HDR by Lilium.
//sharpens by local contrast: soft detail is sharpened the most, while edges that are already strong are limited to avoid halos.
//only brightness is sharpened, so it does not add color fringes. costs 4 extra texture samples per pixel.
//(NOTE: only one sharpen type can be active at a time)

//contrast adaptive sharpening from AMD (RCAS)
//sharpens soft detail the most, and goes easy on edges that are already sharp so you don't get those bright outlines (strength is SHARPEN_CAS_SHARPNESS)
//(NOTE: only one sharpen type can be active at a time)
//
//PERFORMANCE IMPACT: Low
// [CONFIG ENUM]: Sharpen Type
// [CONFIG CATEGORY]: Post Processing | Sharpen
// #define SHARPEN_CAS

//(SHARPEN_BASIC OR SHARPEN_BASIC_FAST ONLY)
//how strong to sharpen the image
//HIGHER VALUES: much sharper image, more detail, but can amplify blemishes in the image (noise/aliasing)
//LOWER VALUES: less sharp image, less detail
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.25
// [CONFIG RANGE]: [0, 3]
// [CONFIG CATEGORY]: Post Processing | Sharpen
#define SHARPEN_BASIC_AMOUNT 0.35

//(SHARPEN_CAS ONLY)
//how strong the contrast adaptive sharpening is
//HIGHER VALUES: sharper image, more detail, but can amplify blemishes in the image (noise/aliasing)
//LOWER VALUES: softer image, less detail (0 = no sharpening)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0.0, 3.0]
// [CONFIG CATEGORY]: Post Processing | Sharpen
#define SHARPEN_CAS_SHARPNESS 0.5

//(SHARPEN_CAS ONLY)
//reduces sharpening on single pixels that look like noise, so we don't make the noise worse
//recommend keeping this on
//OFF: really fine detail gets sharper, but so does the noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Sharpen
#define SHARPEN_CAS_NOISE_REMOVAL

//(SHARPEN_CAS ONLY)
//the brightness that is treated as peak white, in scene brightness after auto exposure (1.0 = 100 nits before tonemapping).
//edges between darker areas and areas near or above this brightness are sharpened less, which prevents halos around bright lights and the sky.
//HIGHER VALUES: more sharpening on bright edges, but halos can become visible around highlights
//LOWER VALUES: less sharpening on bright edges, cleaner highlights

//(SHARPEN_CAS ONLY)
//what brightness gets treated as pure white by the sharpening (1 = 100 nits)
//edges close to or above this get sharpened less, which prevents halos around lights and the sky
//HIGHER VALUES: more sharpening on bright edges, but you can get halos
//LOWER VALUES: less sharpening on bright edges, cleaner highlights
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 10.0
// [CONFIG RANGE]: [1.0, 100.0]
// [CONFIG CATEGORY]: Post Processing | Sharpen
#define SHARPEN_CAS_NORMALIZATION_POINT 10.0

//|||||||||||||||||||||||||||||||||| CONFIGURATION - AUTO EXPOSURE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - AUTO EXPOSURE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - AUTO EXPOSURE ||||||||||||||||||||||||||||||||||

//(AUTO_EXPOSURE) AUTO_EXPOSURE_MIDDLE_GRAY is defined in LibraryAutoExposure.hlsl (included above).

//(AUTO_EXPOSURE ONLY)
//this is the strength of the auto exposure, 0 is not at all and 1 makes every place end up equally bright
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG CATEGORY]: Post Processing | Automatic Exposure
#define AUTO_EXPOSURE_STRENGTH 1.0

//(AUTO_EXPOSURE ONLY)
//this is the minimum (darkened) exposure value that the auto exposure can go to, basically how far it can darken bright places
//this is in EV (exposure value), every step of -1 halves the brightness
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: -6.0
// [CONFIG CATEGORY]: Post Processing | Automatic Exposure
#define AUTO_EXPOSURE_MIN_EV -6.0

//(AUTO_EXPOSURE ONLY)
//this is the maximum (brightened) exposure value that the auto exposure can go to, basically how far it can brighten dark places
//this is in EV (exposure value), every step of +1 doubles the brightness
//HIGHER VALUES: dark places get easier to see
//LOWER VALUES: dark places stay dark
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Post Processing | Automatic Exposure
#define AUTO_EXPOSURE_MAX_EV 1.5

//(AUTO_EXPOSURE ONLY)
//extra brightness that gets added on top of the auto exposure
//this is in EV (exposure value), 0 is none, +1 is twice as bright, -1 is half as bright
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: -0.35
// [CONFIG CATEGORY]: Post Processing | Automatic Exposure
#define AUTO_EXPOSURE_COMPENSATION_EV 0.25

#if defined(SHADER_VARIANT_POST_PROCESS_B)
	//[NO CONFIG]
	#undef AUTO_EXPOSURE
#endif

//|||||||||||||||||||||||||||||||||| CONFIGURATION - LOCAL EXPOSURE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - LOCAL EXPOSURE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - LOCAL EXPOSURE ||||||||||||||||||||||||||||||||||

//(actually samples the calculated local exposure buffers)
//this is used to locally brighten areas in shadow, and darken areas in highlights
//this can help you achieve a much more balanced image overall with less clipping and more visibility
//but can introduce ssao-like haloing artifacts when a region of the image goes from bright to dark, or dark to bright (think inverse bloom)
//and can also flatten the image too much if configured too strong

//this is used to locally brighten areas in shadow, and darken areas in highlights
//this can help you get a much more balanced image overall with less clipping and more visibility
//but it can introduce ssao-like haloing when the image goes from bright to dark (think inverse bloom), and can also flatten the image too much if it's too strong
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Post Processing | Local Exposure
#define LOCAL_EXPOSURE_ENABLE

//(LOCAL_EXPOSURE_ENABLE ONLY)
//how strong the local exposure is overall, 0 is off and 1 is full
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Post Processing | Local Exposure
#define LOCAL_EXPOSURE_STRENGTH 1.0

//(LOCAL_EXPOSURE_ENABLE ONLY)
//how much dark areas get brightened (0 = not at all)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Post Processing | Local Exposure
#define LOCAL_EXPOSURE_SHADOW_STRENGTH 0.5

//(LOCAL_EXPOSURE_ENABLE ONLY)
//how much bright areas get darkened (0 = not at all)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Post Processing | Local Exposure
#define LOCAL_EXPOSURE_HIGHLIGHT_STRENGTH 0.15

//(LOCAL_EXPOSURE_ENABLE ONLY)
//the brightness that counts as "normal", anything darker gets brightened and anything brighter gets darkened (0.18 is the standard)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.18
// [CONFIG RANGE]: [0.01, 1.0]
// [CONFIG CATEGORY]: Post Processing | Local Exposure
#define LOCAL_EXPOSURE_MIDDLE_GRAY 0.18

//(LOCAL_EXPOSURE_ENABLE ONLY)
//limit for how much an area can get brightened, in EV (1 is up to twice as bright, 2 is up to four times)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.0
// [CONFIG RANGE]: [0.0, 4.0]
// [CONFIG CATEGORY]: Post Processing | Local Exposure
#define LOCAL_EXPOSURE_MAXIMUM_BRIGHTEN_EV 2.0

//(LOCAL_EXPOSURE_ENABLE ONLY)
//limit for how much an area can get darkened, in EV (1 is down to half as bright, 2 is down to a quarter)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.0
// [CONFIG RANGE]: [0.0, 4.0]
// [CONFIG CATEGORY]: Post Processing | Local Exposure
#define LOCAL_EXPOSURE_MAXIMUM_DARKEN_EV 2.0

//|||||||||||||||||||||||||||||||||| CONFIGURATION - COLOR / BRIGHTNESS ADJUSTMENTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - COLOR / BRIGHTNESS ADJUSTMENTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - COLOR / BRIGHTNESS ADJUSTMENTS ||||||||||||||||||||||||||||||||||
//these are simple artistic controls for being able to control the final image
//these get applied BEFORE the tonemaps

//how bright the image is, in EV (0 is no change, +1 is twice as bright, -1 is half as bright)
//(applied before tonemap)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: -0.35
// [CONFIG CATEGORY]: Post Processing | Image Adjustments
#define ADJUSTMENT_BRIGHTNESS_EV 0.0

//how much contrast the image has (1 = no change)
//HIGHER VALUES: darker darks, brighter brights
//LOWER VALUES: flatter, softer image
//(applied before tonemap)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Post Processing | Image Adjustments
#define ADJUSTMENT_CONTRAST 1.0

//the pivot point for the contrast adjustment, this is the brightness that stays the same when you change the contrast
//anything darker than this gets darker, anything brighter gets brighter (0.18 = middle gray)
//(applied before tonemap)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.18
// [CONFIG CATEGORY]: Post Processing | Image Adjustments
#define ADJUSTMENT_CONTRAST_PIVOT 0.18

//how much saturation the image has, 0 is black and white, 1 is no change, higher is more colorful
//(applied before tonemap)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Post Processing | Image Adjustments
#define ADJUSTMENT_SATURATION 1.0

//how much vibrance the image has, this is a more subtle saturation adjustment that mostly affects the less saturated colors (0 = no change)
//(applied before tonemap)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0
// [CONFIG CATEGORY]: Post Processing | Image Adjustments
#define ADJUSTMENT_VIBRANCE 0.0

//white balance temperature, shifts the image between cool and warm without changing its brightness (0 = no change)
//HIGHER VALUES: warmer (amber)
//LOWER VALUES: cooler (blue)
//(applied before tonemap)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0
// [CONFIG RANGE]: [-1.0, 1.0]
// [CONFIG CATEGORY]: Post Processing | Image Adjustments
#define ADJUSTMENT_WHITE_BALANCE_TEMPERATURE 0.0

//white balance tint, shifts the image between green and magenta without changing its brightness (0 = no change)
//HIGHER VALUES: more magenta
//LOWER VALUES: more green
//(applied before tonemap)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0
// [CONFIG RANGE]: [-1.0, 1.0]
// [CONFIG CATEGORY]: Post Processing | Image Adjustments
#define ADJUSTMENT_WHITE_BALANCE_TINT 0.0

//what color to tint the whole image with (red, green, blue), you'll only see this if ADJUSTMENT_TINT_FACTOR is above 0
//(applied before tonemap)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float3
// [CONFIG DEFAULT]: (1.0, 1.0, 1.0)
// [CONFIG CATEGORY]: Post Processing | Image Adjustments
#define ADJUSTMENT_TINT_COLOR float3(1.0, 1.0, 1.0)

//how much the image gets tinted by ADJUSTMENT_TINT_COLOR, 0 is no tint and 1 is full tint
//(applied before tonemap)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0
// [CONFIG RANGE]: [0, 1]
// [CONFIG CATEGORY]: Post Processing | Image Adjustments
#define ADJUSTMENT_TINT_FACTOR 0.0

//how much gamma the image has, think of it as a "soft" contrast adjustment that mostly changes the midtones (1 = no change)
//HIGHER VALUES: brighter, less contrasty image
//LOWER VALUES: darker, more contrasty image
//(applied before tonemap)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Post Processing | Image Adjustments
#define ADJUSTMENT_GAMMA 1.0

//raises or lowers mostly the dark parts of the image, per color (red, green, blue), useful to brighten or tint the shadows (0 = no change)
//(applied before tonemap)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float3
// [CONFIG DEFAULT]: (0.0, 0.0, 0.0)
// [CONFIG CATEGORY]: Post Processing | Image Adjustments
#define ADJUSTMENT_LIFT float3(0.0, 0.0, 0.0)

//multiplies the brightness per color (red, green, blue), you'll notice it the most in the bright parts of the image (1 = no change)
//(applied before tonemap)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float3
// [CONFIG DEFAULT]: (1.0, 1.0, 1.0)
// [CONFIG CATEGORY]: Post Processing | Image Adjustments
#define ADJUSTMENT_GAIN float3(1.0, 1.0, 1.0)

//|||||||||||||||||||||||||||||||||| CONFIGURATION - TONEMAPPING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - TONEMAPPING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - TONEMAPPING ||||||||||||||||||||||||||||||||||

//(HDR) max brightness of the image in nits, match this with your display's peak brightness (400, 1000, 1500, etc)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1000.0
// [CONFIG RANGE]: [80.0, 10000.0]
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
#define RENODX_HDR_PEAK_WHITE_NITS 1000.0

//(HDR) how bright normal white is in nits (paper, a white wall), this basically sets how bright the whole game looks
//HIGHER VALUES: brighter image
//LOWER VALUES: darker image, but highlights stand out more
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 250.0
// [CONFIG RANGE]: [80.0, 500.0]
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
#define RENODX_HDR_DIFFUSE_WHITE_NITS 250.0

//(SDR) max brightness that the tonemap works with on a normal screen, in nits
//HIGHER VALUES: more room for detail in bright areas
//LOWER VALUES: bright areas get compressed more
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 25.0
// [CONFIG RANGE]: [80.0, 10000.0]
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
#define RENODX_SDR_PEAK_WHITE_NITS 250.0

//(SDR) how bright normal white is on a normal screen, in nits
//HIGHER VALUES: brighter image
//LOWER VALUES: darker image
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 250.0
// [CONFIG RANGE]: [80.0, 500.0]
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
#define RENODX_SDR_DIFFUSE_WHITE_NITS 250.0

//NOTE: this only applies if a tonemap is enabled
//I would recomend leaving this on, but this very accurately preserves the original game color grade when applying a new tonemap
//because in the original game the tonemapping is baked into the LUTs that get used, good for performance but not for flexibility

//(ONLY WHEN A TONEMAP IS PICKED)
//keeps the original color grading of the game when you use a different tonemap
//OFF: colors only come from the tonemap you picked, so scenes can lose the mood they were meant to have
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// #define TONEMAP_PRESERVE_COLOR_GRADE

//raw untonemapped image straight to the screen, bright areas lose all of their detail and just turn white (mostly useful for testing)
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG ENUM]: Tonemap Type
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// #define TONEMAP_NONE

//modern tonemap with natural colors and bright, colorful highlights, works with both HDR and SDR
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: Low
// [CONFIG ENUM]: Tonemap Type
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
//#define TONEMAP_PSYCHO

//(TONEMAP_PSYCHO ONLY)
//tunes the psycho tonemap to look close to ACES (the filmic look that the original game uses)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
#define TONEMAP_PSYCHO_ACES_PRESET

//(TONEMAP_PSYCHO AND TONEMAP_PSYCHO_ACES_PRESET ONLY)
//brightness adjustment for the ACES look of the psycho tonemap
//HIGHER VALUES: brighter image
//LOWER VALUES: darker image
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
#define TONEMAP_PSYCHO_ACES_PRESET_EXPOSURE_OFFSET -0.75

//personal favorite, 'filmic' but gives a much more natural tonal and color response (ironically this matches more closely to the pre-rendered cutscenes)
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: Low
// [CONFIG ENUM]: Tonemap Type
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
#define TONEMAP_GRAN_TURISMO_7

//(TONEMAP_GRAN_TURISMO_7 ONLY)
//modification of GT7 that softens the highlight rolloff, so there isn't such a harsh transition into pure white
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
#define TONEMAP_GRAN_TURISMO_7_HIGHLIGHT_COMPRESSION

//(TONEMAP_GRAN_TURISMO_7_HIGHLIGHT_COMPRESSION ONLY)
//how much to soften the highlight rolloff of GT7
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
#define TONEMAP_GRAN_TURISMO_7_HIGHLIGHT_COMPRESSION_VALUE 2.5

//soft, neutral tonemap that you might know from blender, bright colors gently fade to white and it's low contrast
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_AGX

//the tonemap from gran turismo sport, with contrast you can adjust (check out the other TONEMAP_UCHIMURA settings)
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_UCHIMURA

//very simple, classic tonemap
//keeps detail in bright areas, but it looks flat and a bit gray
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_REINHARD

//improved reinhard with a white point that you can adjust, so bright areas can actually reach white
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_REINHARD2

//filmic tonemap from uncharted 2, soft highlights and slightly washed out darks
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_UNCHARTED2

//filmic tonemap that is used in a lot of movies and games, strong contrast and rich colors
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_ACES

//more exact version of ACES, this is what the game is definitely using (so use this if you want to stay close to the original look)
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_ACES_FITTED

//classic filmic tonemap, strong contrast and deep blacks
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_FILMIC

//the tonemap from the older unreal engine 3, high contrast
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_UNREAL_3

//neutral tonemap made to show product colors correctly, so it changes colors as little as possible
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_KHRONOS_NEUTRAL

//tonemap from timothy lottes (AMD), filmic with clear contrast
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_LOTTES

//simple tonemap that brightens the image and smoothly fades to white
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_EXPONENTIAL

//same as TONEMAP_EXPONENTIAL, but with darker shadows and more contrast
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_EXPONENTIAL_SQUARED

//(metal gear solid v)
//natural midtones, only the brightest areas get softened
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_MGSV

//neutral modern tonemap, bright colors naturally fade to white without a lot of extra contrast
//(NOTE: only one tonemap can be active at a time)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Post Processing | Tonemapping / HDR
// [CONFIG ENUM]: Tonemap Type
// #define TONEMAP_TONY_MC_MAP_FACE

//|||||||||||||||||||||||||||||||||| PERMUTATIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| PERMUTATIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| PERMUTATIONS ||||||||||||||||||||||||||||||||||

//permutation id: 
// appendix               | 
// noise<<1               | 
// correction<<2          | 
// HDR composition<<3     | 
// composite SDR<<4       | 
// composite SDR extra<<5 | 
// surface<<6             | 
// destination<<7
#ifdef FF7_TONEMAP_PERMUTATION
	//[NO CONFIG]
	#define ENABLED_APPENDIX            ((FF7_TONEMAP_PERMUTATION >> 0) & 1)
	//[NO CONFIG]
	#define ENABLED_NOISE               ((FF7_TONEMAP_PERMUTATION >> 1) & 1)
	//[NO CONFIG]
	#define ENABLED_CORRECTION          ((FF7_TONEMAP_PERMUTATION >> 2) & 1)
	//[NO CONFIG]
	#define ENABLED_HDR_COMPOSITION     ((FF7_TONEMAP_PERMUTATION >> 3) & 1)
	//[NO CONFIG]
	#define ENABLED_COMPOSITE_SDR       ((FF7_TONEMAP_PERMUTATION >> 4) & 1)
	//[NO CONFIG]
	#define ENABLED_COMPOSITE_SDR_EXTRA ((FF7_TONEMAP_PERMUTATION >> 5) & 1)
	//[NO CONFIG]
	#define ENABLED_COMPOSITE_SURFACE   ((FF7_TONEMAP_PERMUTATION >> 6) & 1)
	//[NO CONFIG]
	#define DESTINATION_ENCODING        (FF7_TONEMAP_PERMUTATION >> 7)
#endif

#ifndef ENABLED_APPENDIX
	//[NO CONFIG]
	#define ENABLED_APPENDIX 0
#endif

#ifndef ENABLED_NOISE
	//[NO CONFIG]
	#define ENABLED_NOISE 0
#endif

#ifndef ENABLED_CORRECTION
	//[NO CONFIG]
	#define ENABLED_CORRECTION 0
#endif

#ifndef ENABLED_HDR_COMPOSITION
	//[NO CONFIG]
	#define ENABLED_HDR_COMPOSITION 0
#endif

#ifndef ENABLED_COMPOSITE_SDR
	//[NO CONFIG]
	#define ENABLED_COMPOSITE_SDR 0
#endif

#ifndef ENABLED_COMPOSITE_SDR_EXTRA
	//[NO CONFIG]
	#define ENABLED_COMPOSITE_SDR_EXTRA 0
#endif

#ifndef ENABLED_COMPOSITE_SURFACE
	//[NO CONFIG]
	#define ENABLED_COMPOSITE_SURFACE 0
#endif

#ifndef DESTINATION_ENCODING
	//[NO CONFIG]
	#define DESTINATION_ENCODING 1
#endif

//forced to 1 by the game's ModifyCompilationEnvironment for every permutation.
#ifndef ENABLED_GLARE
	//[NO CONFIG]
	#define ENABLED_GLARE 1
#endif

#ifndef ENABLED_VIGNETTE
	//[NO CONFIG]
	#define ENABLED_VIGNETTE 1
#endif

#ifndef ENABLED_TONEMAP
	//[NO CONFIG]
	#define ENABLED_TONEMAP 1
#endif

#ifndef ENABLED_HARD_CLIP_SDR
	//[NO CONFIG]
	#define ENABLED_HARD_CLIP_SDR 1
#endif

//[NO CONFIG]
#define DESTINATION_ENCODING_SDR 1

//[NO CONFIG]
#define DESTINATION_ENCODING_HDR 2

#if DESTINATION_ENCODING != DESTINATION_ENCODING_SDR && DESTINATION_ENCODING != DESTINATION_ENCODING_HDR
#error Only DESTINATION_ENCODING 1 (SDR) and 2 (HDR10) are selected at runtime and reconstructed.
#endif

#if ENABLED_COMPOSITE_SURFACE
#error ENABLED_COMPOSITE_SURFACE is never selected at runtime and was not reconstructed.
#endif

//[NO CONFIG]
#define OUTPUT_HDR         (DESTINATION_ENCODING == DESTINATION_ENCODING_HDR)

//[NO CONFIG]
#define HAS_OVERLAY_LAYERS (ENABLED_HDR_COMPOSITION || ENABLED_COMPOSITE_SDR || ENABLED_COMPOSITE_SDR_EXTRA)

//[NO CONFIG]
#define USES_SRGB_LUT      (!OUTPUT_HDR || ENABLED_HDR_COMPOSITION)

//[NO CONFIG]
#define USES_PEAK_LUT      (ENABLED_CORRECTION && (OUTPUT_HDR || ENABLED_HDR_COMPOSITION))

#if defined(TONEMAP_NONE) || \
	defined(TONEMAP_GRAN_TURISMO_7) || \
	defined(TONEMAP_AGX) || \
	defined(TONEMAP_UCHIMURA) || \
	defined(TONEMAP_REINHARD) || \
	defined(TONEMAP_REINHARD2) || \
	defined(TONEMAP_UNCHARTED2) || \
	defined(TONEMAP_ACES) || \
	defined(TONEMAP_ACES_FITTED) || \
	defined(TONEMAP_FILMIC) || \
	defined(TONEMAP_UNREAL_3) || \
	defined(TONEMAP_KHRONOS_NEUTRAL) || \
	defined(TONEMAP_LOTTES) || \
	defined(TONEMAP_EXPONENTIAL) || \
	defined(TONEMAP_EXPONENTIAL_SQUARED) || \
	defined(TONEMAP_MGSV) || \
	defined(TONEMAP_TONY_MC_MAP_FACE)
	//[NO CONFIG]
	#define TONEMAP_SDR_ALTERNATIVE 1
#else
	//[NO CONFIG]
	#define TONEMAP_SDR_ALTERNATIVE 0
#endif

//HDR always uses psycho; SDR uses it unless another tonemap is selected
#if OUTPUT_HDR || (defined(TONEMAP_PSYCHO) && !TONEMAP_SDR_ALTERNATIVE)
	//[NO CONFIG]
	#define USES_PSYCHO_TONEMAP 1
#else
	//[NO CONFIG]
	#define USES_PSYCHO_TONEMAP 0
#endif

#if OUTPUT_HDR
	//local exposure is SDR cope unfortunately that we do and should not be active in HDR
	//[NO CONFIG]
	#undef LOCAL_EXPOSURE_ENABLE

	//unsure about this but auto exposure according to izueh doesn't look the best in HDR even with our improvements
	//[NO CONFIG]
	//#undef AUTO_EXPOSURE
#endif

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

//declaration order is the binding order (t0 blue noise, then these).

SamplerState View_SharedBilinearClampedSampler : register(s0);
Texture3D<float4> View_SpatiotemporalBlueNoiseVolumeTexture : register(t0);

//IMPORTANT NOTE: Declaration order is the binding order (t0 blue noise, then these).
Texture2D<float4> ColorTexture;
Texture2D<float4> GlareTexture;

#if ENABLED_COMPOSITE_SDR
	Texture2D<float4> CompositeSDRTexture;
#endif

#if ENABLED_COMPOSITE_SDR_EXTRA
    Texture2D<float4> CompositeSDRBackgroundTexture : register(t4);
    Texture2D<float4> CompositeSDRForegroundTexture : register(t5);
#endif

Texture3D<float4> BT709PQToBT2020PQLUT;

#if USES_SRGB_LUT
	Texture3D<float4> BT2020PQTosRGBLUT;
#endif

#if USES_PEAK_LUT
	Texture3D<float4> BT2020PQ1000ToBT2020PQ250LUT;
#endif

#if defined(AUTO_EXPOSURE)
	Texture2D<float2> AutoExposureHistory : register(t16);
#endif

#if defined(LOCAL_EXPOSURE_ENABLE) && defined(LOCAL_EXPOSURE_RENDER_PASS_AVAILABLE)
	Texture2D<float> LocalExposureBlurredLuminance : register(t17);
#endif

#if defined(GLARE_ENABLE) && defined(GLARE_RENDER_PASS_AVAILABLE) && !defined(SHADER_VARIANT_POST_PROCESS_B)
	//reduced resolution starburst from RenderPass_145 (scene-buffer layout, sampled at the color UV).
	Texture2D<float4> GlareStreakTexture : register(t18);
#endif

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//NOTE TO SELF: these global cbuffers are pretty unique for basically all shaders, so these need to remain locally defined
cbuffer _Globals : register(b0) 
{
	float4 PostprocessInput0Size : packoffset(c0.x);
	float4 PostprocessInput1Size : packoffset(c1.x);
	float4 PostprocessInput2Size : packoffset(c2.x);
	float4 PostprocessInput3Size : packoffset(c3.x);
	float4 PostprocessInput4Size : packoffset(c4.x);
	float4 PostprocessInput5Size : packoffset(c5.x);
	float4 PostprocessInput6Size : packoffset(c6.x);
	float4 PostprocessInput7Size : packoffset(c7.x);
	float4 PostprocessInput8Size : packoffset(c8.x);
	float4 PostprocessInput9Size : packoffset(c9.x);
	float4 PostprocessInput10Size : packoffset(c10.x);
	float4 PostprocessInput0MinMax : packoffset(c11.x);
	float4 PostprocessInput1MinMax : packoffset(c12.x);
	float4 PostprocessInput2MinMax : packoffset(c13.x);
	float4 PostprocessInput3MinMax : packoffset(c14.x);
	float4 PostprocessInput4MinMax : packoffset(c15.x);
	float4 PostprocessInput5MinMax : packoffset(c16.x);
	float4 PostprocessInput6MinMax : packoffset(c17.x);
	float4 PostprocessInput7MinMax : packoffset(c18.x);
	float4 PostprocessInput8MinMax : packoffset(c19.x);
	float4 PostprocessInput9MinMax : packoffset(c20.x);
	float4 PostprocessInput10MinMax : packoffset(c21.x);
	float4 ViewportSize : packoffset(c22.x);
	int4 ViewportRect : packoffset(c23.x);
	float4 ScreenPosToPixel : packoffset(c24.x);
	float4 SceneColorBufferUVViewport : packoffset(c25.x);
	float3 MappingPolynomial : packoffset(c26.x);
	float2 ViewportColor_Extent : packoffset(c27.x);
	float2 ViewportColor_ExtentInverse : packoffset(c27.z);
	float2 ViewportColor_ScreenPosToViewportScale : packoffset(c28.x);
	float2 ViewportColor_ScreenPosToViewportBias : packoffset(c28.z);
	int2 ViewportColor_ViewportMin : packoffset(c29.x);
	int2 ViewportColor_ViewportMax : packoffset(c29.z);
	float2 ViewportColor_ViewportSize : packoffset(c30.x);
	float2 ViewportColor_ViewportSizeInverse : packoffset(c30.z);
	float2 ViewportColor_UVViewportMin : packoffset(c31.x);
	float2 ViewportColor_UVViewportMax : packoffset(c31.z);
	float2 ViewportColor_UVViewportSize : packoffset(c32.x);
	float2 ViewportColor_UVViewportSizeInverse : packoffset(c32.z);
	float2 ViewportColor_UVViewportBilinearMin : packoffset(c33.x);
	float2 ViewportColor_UVViewportBilinearMax : packoffset(c33.z);
	float2 ViewportGlare_Extent : packoffset(c34.x);
	float2 ViewportGlare_ExtentInverse : packoffset(c34.z);
	float2 ViewportGlare_ScreenPosToViewportScale : packoffset(c35.x);
	float2 ViewportGlare_ScreenPosToViewportBias : packoffset(c35.z);
	int2 ViewportGlare_ViewportMin : packoffset(c36.x);
	int2 ViewportGlare_ViewportMax : packoffset(c36.z);
	float2 ViewportGlare_ViewportSize : packoffset(c37.x);
	float2 ViewportGlare_ViewportSizeInverse : packoffset(c37.z);
	float2 ViewportGlare_UVViewportMin : packoffset(c38.x);
	float2 ViewportGlare_UVViewportMax : packoffset(c38.z);
	float2 ViewportGlare_UVViewportSize : packoffset(c39.x);
	float2 ViewportGlare_UVViewportSizeInverse : packoffset(c39.z);
	float2 ViewportGlare_UVViewportBilinearMin : packoffset(c40.x);
	float2 ViewportGlare_UVViewportBilinearMax : packoffset(c40.z);
	float2 ViewportDestination_Extent : packoffset(c41.x);
	float2 ViewportDestination_ExtentInverse : packoffset(c41.z);
	float2 ViewportDestination_ScreenPosToViewportScale : packoffset(c42.x);
	float2 ViewportDestination_ScreenPosToViewportBias : packoffset(c42.z);
	int2 ViewportDestination_ViewportMin : packoffset(c43.x);
	int2 ViewportDestination_ViewportMax : packoffset(c43.z);
	float2 ViewportDestination_ViewportSize : packoffset(c44.x);
	float2 ViewportDestination_ViewportSizeInverse : packoffset(c44.z);
	float2 ViewportDestination_UVViewportMin : packoffset(c45.x);
	float2 ViewportDestination_UVViewportMax : packoffset(c45.z);
	float2 ViewportDestination_UVViewportSize : packoffset(c46.x);
	float2 ViewportDestination_UVViewportSizeInverse : packoffset(c46.z);
	float2 ViewportDestination_UVViewportBilinearMin : packoffset(c47.x);
	float2 ViewportDestination_UVViewportBilinearMax : packoffset(c47.z);
	float4 VignetteContext : packoffset(c48.x);
	float4 GlareContext : packoffset(c49.x);
	float4 NoiseContext : packoffset(c50.x);
	float4 HDRCompositionContext : packoffset(c51.x);
	float4 HDRCompositionContextColor : packoffset(c52.x);
	float4 CompositeSurfaceContext : packoffset(c53.x);
	float4 DeviceCorrectorContext : packoffset(c54.x);

#if !defined(GAME_VERSION_1_0_0_3)
	float4 DevelopmentContext : packoffset(c55.x);
#endif

};

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

struct PixelInput
{
    float2 ScreenUV           : TEXCOORD0; //Present in the signature; unused here?
    float4 VignetteRayContext : TEXCOORD1;
    float4 Position           : SV_Position;
};

struct PixelOutput
{
	float4 Color : SV_Target0;

	#if ENABLED_APPENDIX
		//frame generation inputs (tagged to DLSS-G / FSR3 by the renderer).
		float4 WithoutHUD : SV_Target1;
		float4 HUD : SV_Target2;
	#endif
};

//||||||||||||||||||||||||||||||| TONEMAPPING / COLOR GRADING (ORIGINAL GAME) |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| TONEMAPPING / COLOR GRADING (ORIGINAL GAME) |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| TONEMAPPING / COLOR GRADING (ORIGINAL GAME) |||||||||||||||||||||||||||||||

static const float PQ_M1 = 0.1593017578125f;
static const float PQ_M2 = 78.84375f;
static const float PQ_C1 = 0.8359375f;
static const float PQ_C2 = 18.8515625f;
static const float PQ_C3 = 18.6875f;

static const float3 LUMA_REC709 = float3(0.2126f, 0.7152f, 0.0722f);

//linear (1.0 = 10000 nits) -> PQ
float3 LinearToPQ(float3 linearColor)
{
	float3 luminancePower = exp2(log2(saturate(linearColor)) * PQ_M1);
	return saturate(exp2(log2(max(0.0f, ((luminancePower * PQ_C2) + PQ_C1) * (1.0f / ((luminancePower * PQ_C3) + 1.0f)))) * PQ_M2));
}

//PQ -> linear (1.0 = 10000 nits)
float3 PQToLinear(float3 pq)
{
	float3 p = exp2(log2(saturate(pq)) * (1.0f / PQ_M2));
	return exp2(log2(max(0.0f, (p - PQ_C1) * (1.0f / (PQ_C2 - (p * PQ_C3))))) * (1.0f / PQ_M1));
}

//NOTE: it appears that the game's tonemapping is baked into the LUTs
//NOTE 2: this was checked later but it looks like the game is using ACES 1... pretty standard for UE
float3 SampleColorConversionLUT(Texture3D<float4> lut, float3 pq)
{
    //all LUTs are 32^3; map [0,1] to texel centers [0.5 / 32, 31.5 / 32].
    const float lutScale = 31.0f / 32.0f;
    const float lutBias  = 0.5f / 32.0f;
    return lut.SampleLevel(View_SharedBilinearClampedSampler, pq * lutScale + lutBias, 0.0f).rgb;
}

//||||||||||||||||||||||||||||||| UV |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| UV |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| UV |||||||||||||||||||||||||||||||

float2 ApplyDeviceCorrectorSamplingGrid(float2 destinationUV, float2 viewportPixel)
{
	//deviceCorrectorContext.z selects the center of the containing 2x2 block.
	if (DeviceCorrectorContext.z != 0.0f)
	{
		float2 blockCenter = floor(viewportPixel * 0.5f) * 2.0f + 1.0f;
		return saturate(blockCenter * ViewportDestination_ViewportSizeInverse);
	}

	return destinationUV;
}

float2 DestinationUVToTextureUV(
	float2 destinationUV,
	float2 viewportSize,
	int2 viewportMin,
	float2 extentInverse,
	float2 UVViewportBilinearMin,
	float2 UVViewportBilinearMax)
{
    float2 viewportPixel = destinationUV * viewportSize + float2(viewportMin);
    float2 textureUV = viewportPixel * extentInverse;
    return clamp(textureUV, UVViewportBilinearMin, UVViewportBilinearMax);
}

float2 DestinationUVToColorTextureUV(float2 destinationUV)
{
    float2 viewportPixel = destinationUV * ViewportColor_ViewportSize + float2(ViewportColor_ViewportMin);
    float2 textureUV = viewportPixel * ViewportColor_ExtentInverse;
    return clamp(textureUV, ViewportColor_UVViewportBilinearMin, ViewportColor_UVViewportBilinearMax);
}

float2 DestinationUVToGlareTextureUV(float2 destinationUV)
{
    float2 viewportPixel = destinationUV * ViewportGlare_ViewportSize + float2(ViewportGlare_ViewportMin);
    float2 textureUV = viewportPixel * ViewportGlare_ExtentInverse;
    return clamp(textureUV, ViewportGlare_UVViewportBilinearMin, ViewportGlare_UVViewportBilinearMax);
}

float2 MakeCenteredCompositeUV(float2 destinationUV)
{
    //fit a 16:9 surface inside the destination while retaining a centered UV.
    float2 fitScale;
    fitScale.x = min(ViewportDestination_ViewportSize.x * (9.0f / 16.0f) * ViewportDestination_ViewportSizeInverse.y, 1.0f);
    fitScale.y = min(ViewportDestination_ViewportSize.y * (16.0f / 9.0f) * ViewportDestination_ViewportSizeInverse.x, 1.0f);
    return (destinationUV - 0.5f) * fitScale + 0.5f;
}

//||||||||||||||||||||||||||||||| VIGNETTE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| VIGNETTE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| VIGNETTE |||||||||||||||||||||||||||||||

//natural vignette falloff (cos^4 law) driven by the interpolated view ray.
float GameVignette(float2 ray, float rayZ, float focalScale)
{
	float z = (1.0f / max(0.001f, focalScale)) * rayZ;
	float cos2 = (z * z) * (1.0f / max(1e-5f, dot(float3(ray, z), float3(ray, z))));
	return cos2 * cos2;
}

//||||||||||||||||||||||||||||||| BLOOM / GLARE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| BLOOM / GLARE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| BLOOM / GLARE |||||||||||||||||||||||||||||||
//NOTE: for the most part this is just the final composition stage of the bloom
//there are a number of draw passes prior where bloom is being calculated via downsample/upsample blurring

float3 ApplyGlare(float3 sceneColor, float2 correctedDestinationUV)
{
	float2 glareUV = DestinationUVToGlareTextureUV(correctedDestinationUV);
	float3 glareColor = min(GlareTexture.SampleLevel(View_SharedBilinearClampedSampler, glareUV, 0.0f).rgb, 64512.0f.xxx);

	#if defined(BLOOM_PHYSICAL)
		//more physically-based style bloom, energy conserving and non-additive
		//NOTE: the 15 is arbitrary, boosting the glare to be roughly the same brightness as the original exposure
		return lerp(sceneColor, glareColor * 15, BLOOM_PHYSICAL_INTENSITY);
	#elif defined(BLOOM_ADDITIVE)
		//additive bloom, simple
		return sceneColor + glareColor * BLOOM_ADDITIVE_INTENSITY;
	#else
		//original game
		return sceneColor + GlareContext.x * (glareColor - sceneColor + GlareContext.y * sceneColor);
	#endif
}

//||||||||||||||||||||||||||||||| FILM GRAIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FILM GRAIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FILM GRAIN |||||||||||||||||||||||||||||||
//NoiseContext: x = intensity, y = desaturation, z = pre-exposure response, w = time

#if ENABLED_NOISE
	float3 ComputeFilmGrain(int2 pixelPosition)
	{
		float resolution = saturate(ViewportColor_ViewportSize.x * (1.0f / 3840.0f));

		float pixelX = float(pixelPosition.x);
		float a = pixelX * 0.618034f;
		float b = float(pixelPosition.y) * 0.618034f;
		float hash = max(1e-7f, frac(tan(sqrt((b * b) + (a * a))) * pixelX));
		float3 seed = hash + float3(0.0f, 1.0f / 3.0f, 2.0f / 3.0f);

		float frame = floor(frac(NoiseContext.w) * 59.94006f);
		float3 noise0 = (frac((frame * 63.131245f) + seed) * 2.0f) - 1.0f;
		float3 noise1 = (frac(((frame + 1.0f) * 63.131245f) + seed) * 2.0f) - 1.0f;
		float3 noise = select(abs(noise0) > abs(noise1), noise0, noise1);

		float preExposureScale = ((View_OneOverPreExposure - 1.0f) * NoiseContext.z) + 1.0f;
		float shape = resolution * resolution;
		return (((sign(noise) * NoiseContext.x) * (1.0f - exp2(log2(max(0.0f, 1.0f - abs(noise))) * shape))) * View_PreExposure) * preExposureScale;
	}
#endif

//|||||||||||||||||||||||||||||||||||||||||||| AUTO EXPOSURE ||||||||||||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||||||||||||| AUTO EXPOSURE ||||||||||||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||||||||||||| AUTO EXPOSURE ||||||||||||||||||||||||||||||||||||||||||||

#if defined(AUTO_EXPOSURE)
	float CalculateExposureFromAverageLuminance(float averageLuminance)
	{
		averageLuminance = max(averageLuminance, 1.0e-5f);

		float meteredEV = log2(AUTO_EXPOSURE_MIDDLE_GRAY / averageLuminance);
		float exposureEV = meteredEV * AUTO_EXPOSURE_STRENGTH + AUTO_EXPOSURE_COMPENSATION_EV;

		exposureEV = clamp(exposureEV, AUTO_EXPOSURE_MIN_EV, AUTO_EXPOSURE_MAX_EV);

		return exp2(exposureEV);
	}

	float CalculateAutoExposure()
	{
		//the history stores log2(scene luminance) so adaptation is linear in exposure stops instead of being biased by very bright linear values.
		float2 temporalExposureState = AutoExposureHistory.Load(int3(0, 0, 0));

		if (temporalExposureState.y > 0.5f && all(isfinite(temporalExposureState)))
		{
			float temporalAverageLuminance = exp2(clamp(temporalExposureState.x, -16.0f, 16.0f));
			return CalculateExposureFromAverageLuminance(temporalAverageLuminance);
		}

		return 1.0f;
	}
#endif

//|||||||||||||||||||||||||||||||||| LOCAL EXPOSURE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| LOCAL EXPOSURE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| LOCAL EXPOSURE ||||||||||||||||||||||||||||||||||

#if defined(LOCAL_EXPOSURE_ENABLE) && defined(LOCAL_EXPOSURE_RENDER_PASS_AVAILABLE) && !defined(SHADER_VARIANT_POST_PROCESS_B)
	float3 ApplyLocalExposure(float3 sceneColor, float2 colorUV, SamplerState linearClampSampler)
	{
		if (LOCAL_EXPOSURE_STRENGTH <= 0.0f)
			return sceneColor;

		float blurredLuminance = LocalExposureBlurredLuminance.SampleLevel(linearClampSampler, colorUV, 0.0f);
		float ratioEV = log2(max(LOCAL_EXPOSURE_MIDDLE_GRAY, 1.0e-5f) / max(blurredLuminance, 1.0e-5f));
		float shadowLiftEV = min(max(ratioEV, 0.0f) * saturate(LOCAL_EXPOSURE_SHADOW_STRENGTH), max(LOCAL_EXPOSURE_MAXIMUM_BRIGHTEN_EV, 0.0f));
		float highlightReductionEV = min(max(-ratioEV, 0.0f) * saturate(LOCAL_EXPOSURE_HIGHLIGHT_STRENGTH), max(LOCAL_EXPOSURE_MAXIMUM_DARKEN_EV, 0.0f));
		float correctionEV = (shadowLiftEV - highlightReductionEV) * saturate(LOCAL_EXPOSURE_STRENGTH);

		return min(sceneColor * exp2(correctionEV), 64512.0f.xxx);
	}
#endif

//|||||||||||||||||||||||||||||||||| GRADUATED ND FILTER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| GRADUATED ND FILTER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| GRADUATED ND FILTER ||||||||||||||||||||||||||||||||||

float3 ApplyGraduatedND(float3 sceneColor, float2 colorUV)
{
	float graduatedND = 1.0f - saturate((colorUV.y + GRADUATED_ND_GRADIENT_OFFSET) * GRADUATED_ND_GRADIENT_FACTOR);
	return sceneColor * exp2(graduatedND * GRADUATED_ND_EXPOSURE_DARKEN);
}

//||||||||||||||||||||||||||||||| DITHER |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DITHER |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DITHER |||||||||||||||||||||||||||||||

#if OUTPUT_HDR
	static const float DITHER_QUANTIZATION = 1023.0f;
#else
	static const float DITHER_QUANTIZATION = 255.0f;
#endif

float TriangularBlueNoise(float uniformNoise)
{
    float signedNoise = uniformNoise * 2.0f - 1.0f;
    return sign(signedNoise) * (1.0f - sqrt(1.0f - abs(signedNoise)));
}

float3 ApplyOutputDither(float3 encodedColor, float uniformNoise)
{
    float dither = TriangularBlueNoise(uniformNoise) * (1.0f / DITHER_QUANTIZATION);
	bool3 safelyInsideRange = abs(encodedColor * 2.0f - 1.0f) < (1.0f - (2.0f / DITHER_QUANTIZATION));

	return saturate(select(safelyInsideRange, encodedColor + dither, encodedColor));
}

//||||||||||||||||||||||||||||||| SHARPEN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHARPEN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHARPEN |||||||||||||||||||||||||||||||

float3 ApplySharpenBasicFast(float3 centerColor, float2 pixelPosition)
{
	float3 neighborAcrossX = QuadReadAcrossX(centerColor);
	float3 neighborAcrossY = QuadReadAcrossY(centerColor);
	float3 neighborDiagonal = QuadReadAcrossDiagonal(centerColor);

	int2 pixel = int2(pixelPosition);
	int2 viewportPixel = pixel - ViewportDestination_ViewportMin;
	int2 viewportSize = int2(ViewportDestination_ViewportSize);

	int2 pairedPixelOffset = int2(((pixel.x & 1) == 0) ? 1 : -1, ((pixel.y & 1) == 0) ? 1 : -1);

	int2 pairedPixelX = viewportPixel + int2(pairedPixelOffset.x, 0);
	int2 pairedPixelY = viewportPixel + int2(0, pairedPixelOffset.y);
	int2 pairedPixelDiagonal = viewportPixel + pairedPixelOffset;

	bool validX = pairedPixelX.x >= 0 && pairedPixelX.x < viewportSize.x;
	bool validY = pairedPixelY.y >= 0 && pairedPixelY.y < viewportSize.y;
	bool validDiagonal = pairedPixelDiagonal.x >= 0 && pairedPixelDiagonal.x < viewportSize.x && pairedPixelDiagonal.y >= 0 && pairedPixelDiagonal.y < viewportSize.y;

	float3 neighborSum = 0.0f;
	float neighborCount = 0.0f;

	if (validX)
	{
		neighborSum += neighborAcrossX;
		neighborCount += 1.0f;
	}

	if (validY)
	{
		neighborSum += neighborAcrossY;
		neighborCount += 1.0f;
	}

	if (validDiagonal)
	{
		neighborSum += neighborDiagonal;
		neighborCount += 1.0f;
	}

	float3 neighborAverage = neighborCount > 0.0f ? neighborSum / neighborCount : centerColor;
	float3 sharpenedColor = centerColor + (centerColor - neighborAverage) * max(SHARPEN_BASIC_AMOUNT, 0.0f);

	return max(sharpenedColor, 0.0f);
}

float3 ApplySharpenBasic(float3 centerColor, float2 pixelPosition)
{
	float2 uvLeft = (pixelPosition + float2(-1, 0)) * ViewportDestination_ViewportSizeInverse;
	float2 uvRight = (pixelPosition + float2(1, 0)) * ViewportDestination_ViewportSizeInverse;
	float2 uvUp = (pixelPosition + float2(0, -1)) * ViewportDestination_ViewportSizeInverse;
	float2 uvDown = (pixelPosition + float2(0, 1)) * ViewportDestination_ViewportSizeInverse;

	float3 sceneColorLeft  = min(ColorTexture.SampleLevel(View_SharedBilinearClampedSampler, uvLeft, 0.0f).rgb, 64512.0f.xxx);
	float3 sceneColorRight = min(ColorTexture.SampleLevel(View_SharedBilinearClampedSampler, uvRight, 0.0f).rgb, 64512.0f.xxx);
	float3 sceneColorUp    = min(ColorTexture.SampleLevel(View_SharedBilinearClampedSampler, uvUp, 0.0f).rgb, 64512.0f.xxx);
	float3 sceneColorDown  = min(ColorTexture.SampleLevel(View_SharedBilinearClampedSampler, uvDown, 0.0f).rgb, 64512.0f.xxx);

	float3 neighborAverage = (sceneColorLeft + sceneColorRight + sceneColorUp + sceneColorDown) * 0.25f;
	float3 sharpenedColor = centerColor + (centerColor - neighborAverage) * max(SHARPEN_BASIC_AMOUNT, 0.0f);

	return max(sharpenedColor, 0.0f);
}

//||||||||||||||||||||||||||||||| UI COMPOSITING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| UI COMPOSITING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| UI COMPOSITING |||||||||||||||||||||||||||||||
//overlay layers are accumulated as premultiplied color in linear SDR space:
//  overlay.rgb = overlay.rgb * layer.a + layer.rgb ; overlay.a *= layer.a
//overlay.a is how much of the scene stays visible underneath.

void BlendLayerUnder(inout float4 overlay, float4 layer)
{
	overlay.rgb = (overlay.rgb * layer.a) + layer.rgb;
	overlay.a *= layer.a;
}

static const float SDR_OVERLAY_NITS = 250.0f;
static const float3 BT709_TO_BT2020_R = float3(0.6274039f, 0.3292830f, 0.0433131f);
static const float3 BT709_TO_BT2020_G = float3(0.0690973f, 0.9195406f, 0.0113623f);
static const float3 BT709_TO_BT2020_B = float3(0.0163914f, 0.0880133f, 0.8955953f);

//puts the SDR overlay on top of the HDR scene. the scene is rolled off under partially
//transparent overlay pixels so bright highlights don't wash out the UI.
float3 ComposeOverlayHDR(float3 sceneNits, float4 overlay)
{
	float3 overlayGamma = saturate(pow(LinearToSRGB(overlay.rgb), 2.2f));
	float3 rolloff = 1.0f / ((sceneNits * (40.0f / 10000.0f)) + 1.0f);
	float3 overlayBT2020 = float3(dot(BT709_TO_BT2020_R, overlayGamma), dot(BT709_TO_BT2020_G, overlayGamma), dot(BT709_TO_BT2020_B, overlayGamma));
	float3 nits = (overlayBT2020 * SDR_OVERLAY_NITS) + ((overlay.a * sceneNits) * lerp(rolloff, 1.0f, overlay.a * overlay.a));
	return LinearToPQ(nits * (1.0f / 10000.0f));
}

float3 ComposeOverlaySDR(float3 sceneSRGB, float4 overlay)
{
	//return LinearToSRGB(saturate((SRGBToLinear(sceneSRGB) * overlay.a) + overlay.rgb));
	return LinearToSRGB(((SRGBToLinear(sceneSRGB) * overlay.a) + overlay.rgb));
}

//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

PixelOutput main(noperspective PixelInput input)
{
    float2 viewportPixel = input.Position.xy - float2(ViewportDestination_ViewportMin);
    float2 destinationUV =  saturate(viewportPixel * ViewportDestination_ViewportSizeInverse);

    float2 correctedDestinationUV = ApplyDeviceCorrectorSamplingGrid(destinationUV, input.Position.xy);

    float2 colorUV = DestinationUVToColorTextureUV(correctedDestinationUV);
    float2 compositeUV = MakeCenteredCompositeUV(destinationUV);

    float3 sceneColor = min(ColorTexture.SampleLevel(View_SharedBilinearClampedSampler, colorUV, 0.0f).rgb, 64512.0f.xxx);
    
	//custom sharpen filters
	#if defined(SHARPEN_CAS)
		#if defined(AUTO_EXPOSURE)
			float sharpenExposure = CalculateAutoExposure();
		#else
			float sharpenExposure = 1.0f;
		#endif

		#if defined(SHARPEN_CAS_NOISE_REMOVAL)
			const bool sharpenNoiseRemoval = true;
		#else
			const bool sharpenNoiseRemoval = false;
		#endif

		sceneColor = ApplySharpenCAS(
			sceneColor,
			ColorTexture,
			View_SharedBilinearClampedSampler,
			colorUV,
			ViewportColor_ExtentInverse,
			ViewportColor_UVViewportBilinearMin,
			ViewportColor_UVViewportBilinearMax,
			sharpenExposure,
			SHARPEN_CAS_SHARPNESS,
			SHARPEN_CAS_NORMALIZATION_POINT,
			sharpenNoiseRemoval);
	#elif defined(SHARPEN_BASIC_FAST)
		sceneColor = ApplySharpenBasicFast(sceneColor, input.Position.xy);
	#elif defined(SHARPEN_BASIC)
		sceneColor = ApplySharpenBasic(sceneColor, input.Position.xy);
	#endif

	//custom local exposure
	#if defined(LOCAL_EXPOSURE_ENABLE)
		#if defined(LOCAL_EXPOSURE_RENDER_PASS_AVAILABLE) && !defined(SHADER_VARIANT_POST_PROCESS_B)
			sceneColor = ApplyLocalExposure(sceneColor, colorUV, View_SharedBilinearClampedSampler);
		#endif
	#endif

	//UE4 vignette
	#if defined(VIGNETTE_ENABLED)
		#if ENABLED_VIGNETTE
			sceneColor *= ((GameVignette(input.VignetteRayContext.xy, input.VignetteRayContext.z, VignetteContext.y) - 1.0f) * VignetteContext.x) + 1.0f;
		#endif
	#endif

	//UE4 bloom/glare
	#if defined(BLOOM_ENABLE)
		#if ENABLED_GLARE
			sceneColor = ApplyGlare(sceneColor, correctedDestinationUV);
		#endif
	#endif

	//custom glare / starburst streaks (energy conserving, upsampled in the fetch)
	#if defined(GLARE_ENABLE) && defined(GLARE_RENDER_PASS_AVAILABLE) && !defined(SHADER_VARIANT_POST_PROCESS_B)
		sceneColor = ApplyGlareStreaks(sceneColor, GlareStreakTexture, View_SharedBilinearClampedSampler, colorUV);
	#endif

	//UE4 noise/grain
	#if ENABLED_NOISE
		float3 filmGrain = ComputeFilmGrain(int2(input.Position.xy));
		sceneColor = max(0.0f, (sceneColor + filmGrain) + ((dot(filmGrain, LUMA_REC709) - filmGrain) * NoiseContext.y));
	#endif

	//custom auto exposure
    #if defined(AUTO_EXPOSURE)
        sceneColor *= CalculateAutoExposure();
    #endif

	//custom graduated ND exposure
	#if defined(GRADUATED_ND_ENABLE)
		sceneColor = ApplyGraduatedND(sceneColor, colorUV);
	#endif

	//custom artistic adjustments before we tonemap
	sceneColor = ColorAdjustments(
		sceneColor,
		ADJUSTMENT_WHITE_BALANCE_TEMPERATURE,
		ADJUSTMENT_WHITE_BALANCE_TINT,
		ADJUSTMENT_LIFT,
		ADJUSTMENT_BRIGHTNESS_EV,
		ADJUSTMENT_GAIN,
		ADJUSTMENT_CONTRAST_PIVOT,
		ADJUSTMENT_CONTRAST,
		ADJUSTMENT_SATURATION,
		ADJUSTMENT_VIBRANCE,
		ADJUSTMENT_TINT_FACTOR,
		ADJUSTMENT_TINT_COLOR,
		ADJUSTMENT_GAMMA);

	#if defined(DEBUG_COLOR_CHART)
		sceneColor = GrangerRainbow(destinationUV);
	#endif

	//|||||||||||||||||||||||||||||||||||||||||||| APPLY TONEMAPPING ||||||||||||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||||||||||||| APPLY TONEMAPPING ||||||||||||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||||||||||||| APPLY TONEMAPPING ||||||||||||||||||||||||||||||||||||||||||||
	//tonemapping! this is about taking our wide color/brightness range image and compressing it down into SDR/HDR for display

	//scene linear (1.0 = 100 nits) -> PQ -> tonemap + gamut LUT (BT.2020 PQ out).
	float3 scenePQ = LinearToPQ(sceneColor * 0.01f);

	float3 sceneGradedPQ = SampleColorConversionLUT(BT709PQToBT2020PQLUT, scenePQ);
	scenePQ = sceneGradedPQ;
	//float3 sceneGradedPQ = scenePQ;

	float3 sceneNits = PQToLinear(scenePQ) * 10000.0f;

	#if USES_PSYCHO_TONEMAP || TONEMAP_SDR_ALTERNATIVE
		#if defined(TONEMAP_PRESERVE_COLOR_GRADE)
			float3 tonemapInput = renodx_custom::aces_lut_tonemap_fit::EstimateSceneBT709FromPQ(sceneGradedPQ);
		#else
			float3 tonemapInput = sceneColor;
		#endif

		#if OUTPUT_HDR
			const float psycho_PeakWhiteNits = RENODX_HDR_PEAK_WHITE_NITS;
			const float psycho_DiffuseWhiteNits = RENODX_HDR_DIFFUSE_WHITE_NITS;
		#else
			const float psycho_PeakWhiteNits = RENODX_SDR_PEAK_WHITE_NITS;
			const float psycho_DiffuseWhiteNits = RENODX_SDR_DIFFUSE_WHITE_NITS;
		#endif

		#if USES_PSYCHO_TONEMAP
			#if defined(TONEMAP_PSYCHO_ACES_PRESET)
				const float psycho_MID_GRAY_IN = 0.24908324f;
				const float psycho_MID_GRAY_OUT = 0.16727666f;
				const float psycho_CONTRAST = 1.3477825f;
				const float psycho_exposure = 2.0f + TONEMAP_PSYCHO_ACES_PRESET_EXPOSURE_OFFSET;
				const float psycho_highlights = 1.0f;
				const float psycho_shadows = 1.06054f;
				const float psycho_flare = 0.00304522f;
				const float psycho_highlightContrast = 1.0f;
				const float psycho_shadowContrast = 1.69612f;
				const float psycho_purity = 1.0f;
				const float psycho_highlightSaturation = 1.0f;
				const float psycho_dechroma = 0.0f;
				const float psycho_SDR_EOTF_emulation = 0.0f;
				const float psycho_gamutCompressionStrength = 0.5f;
				const float psycho_highlightCompression = 3.52065f;
				const float psycho_shadowMeanA2Weight = 1.0f;
				const float psycho_midgrayMeanA2Weight = 1.0f;
				const float psycho_highlightMeanA2Weight = 1.0f;
				const float psycho_sourceAwareness = 1.0f;
			#else
				const float psycho_MID_GRAY_IN = 0.18f;
				const float psycho_MID_GRAY_OUT = 0.18f;
				const float psycho_CONTRAST = 1.0f;
				const float psycho_exposure = 1.0f;
				const float psycho_highlights = 1.0f;
				const float psycho_shadows = 1.0f;
				const float psycho_flare = 0.0f;
				const float psycho_highlightContrast = 1.0f;
				const float psycho_shadowContrast = 1.0f;
				const float psycho_purity = 1.0f;
				const float psycho_highlightSaturation = 1.0f;
				const float psycho_dechroma = 0.0f;
				const float psycho_SDR_EOTF_emulation = 0.0f;
				const float psycho_gamutCompressionStrength = 0.5f;
				const float psycho_highlightCompression = 1.5f;
				const float psycho_shadowMeanA2Weight = 1.0f;
				const float psycho_midgrayMeanA2Weight = 1.0f;
				const float psycho_highlightMeanA2Weight = 1.0f;
				const float psycho_sourceAwareness = 1.0f;
			#endif

			//BT.2020 target for HDR, BT.709 for SDR
			const float psycho_BT2020_target = OUTPUT_HDR ? 1.0f : 0.0f;

			float3 tonemapOutput = custom_psychotm_test31(
				tonemapInput,
				psycho_PeakWhiteNits / psycho_DiffuseWhiteNits,
				psycho_exposure,
				psycho_highlights,
				psycho_shadows,
				psycho_CONTRAST,
				psycho_flare,
				psycho_highlightContrast,
				psycho_shadowContrast,
				psycho_purity,
				psycho_highlightSaturation,
				psycho_dechroma,
				psycho_MID_GRAY_IN,
				psycho_MID_GRAY_OUT,
				psycho_SDR_EOTF_emulation,
				psycho_gamutCompressionStrength,
				psycho_BT2020_target,
				psycho_highlightCompression,
				psycho_shadowMeanA2Weight,
				psycho_midgrayMeanA2Weight,
				psycho_highlightMeanA2Weight,
				PSYCHO30_SOURCE_BOUNDARY_NONE, // Source boundary
				psycho_sourceAwareness);
		#elif defined(TONEMAP_NONE)
			float3 tonemapOutput = tonemapInput;
		#elif defined(TONEMAP_GRAN_TURISMO_7)
			float3 tonemapOutput = ApplyTonemap_GranTurismo7(tonemapInput);
		#elif defined(TONEMAP_AGX)
			//NOTE TO SELF: this * 4 is arbitrary, but I added it so the final tonemapped output will match the original final game exposure almost 1:1
			float3 tonemapOutput = ApplyTonemap_Agx(tonemapInput * 4.0f);
		#elif defined(TONEMAP_UCHIMURA)
			float3 tonemapOutput = ApplyTonemap_Uchimura(tonemapInput);
		#elif defined(TONEMAP_REINHARD)
			float3 tonemapOutput = ApplyTonemap_Reinhard(tonemapInput);
		#elif defined(TONEMAP_REINHARD2)
			float3 tonemapOutput = ApplyTonemap_Reinhard2(tonemapInput);
		#elif defined(TONEMAP_UNCHARTED2)
			float3 tonemapOutput = ApplyTonemap_Uncharted2(tonemapInput);
		#elif defined(TONEMAP_ACES)
			float3 tonemapOutput = ApplyTonemap_Aces2015(tonemapInput);
		#elif defined(TONEMAP_ACES_FITTED) //NOTE: this appears to be what the game is effectively using
			//NOTE TO SELF: this * 2 is arbitrary, but I added it so the final tonemapped output will match the original final game exposure almost 1:1
			float3 tonemapOutput = ApplyTonemap_AcesFitted(tonemapInput * 2.0f);
		#elif defined(TONEMAP_FILMIC)
			float3 tonemapOutput = ApplyTonemap_Filmic(tonemapInput);
		#elif defined(TONEMAP_UNREAL_3)
			float3 tonemapOutput = ApplyTonemap_Unreal3(tonemapInput);
		#elif defined(TONEMAP_KHRONOS_NEUTRAL)
			float3 tonemapOutput = ApplyTonemap_KhronosNeutral(tonemapInput);
		#elif defined(TONEMAP_LOTTES)
			float3 tonemapOutput = ApplyTonemap_Lottes(tonemapInput);
		#elif defined(TONEMAP_EXPONENTIAL)
			float3 tonemapOutput = ApplyTonemap_Exponential(tonemapInput);
		#elif defined(TONEMAP_EXPONENTIAL_SQUARED)
			float3 tonemapOutput = ApplyTonemap_ExponentialSquared(tonemapInput);
		#elif defined(TONEMAP_MGSV)
			float3 tonemapOutput = ApplyTonemap_MGSV(tonemapInput);
		#elif defined(TONEMAP_TONY_MC_MAP_FACE)
			float3 tonemapOutput = ApplyTonemap_TonyMcMapFaceNeuralNetwork(tonemapInput);
		#endif

		//ui compositing has to happen in linear
		//NOTE: AgX is not listed, its EOTF already returns linear BT.709
		#if !USES_PSYCHO_TONEMAP && defined(TONEMAP_UNREAL_3)
			tonemapOutput = SRGBToLinear(tonemapOutput);
		#endif

		#if !USES_PSYCHO_TONEMAP
			tonemapOutput = saturate(tonemapOutput);
		#endif

		float3 displayBT2020Nits = mul(BT709_TO_BT2020_MAT, tonemapOutput) * psycho_DiffuseWhiteNits;
		scenePQ = LinearToPQ(displayBT2020Nits * (1.0f / 10000.0f));
		sceneNits = PQToLinear(scenePQ) * 10000.0f;

		//testing combinations
		//scenePQ = LinearToPQ(tonemapOutput * (1.0f / 10000.0f));
		//sceneNits = PQToLinear(scenePQ) * 10000.0f;
		//scenePQ = LinearToPQ(tonemapOutput);
		//sceneNits = PQToLinear(scenePQ);
		//scenePQ = tonemapOutput;
		//sceneNits = scenePQ;
		//scenePQ = tonemapInput;
		//sceneNits = scenePQ;
		//scenePQ = LinearToSRGB(tonemapOutput);
		//sceneNits = scenePQ;
	#elif ENABLED_CORRECTION //ORIGINAL GAME TONEMAPPING/COLOR HANDLING
		//DeviceCorrectorContext: x = gamma correction, y = peak blend (1 = 1000 nits, 0 = 250 nits).
		float correctionGamma = saturate(DeviceCorrectorContext.x);
		float correctionPeak = saturate(DeviceCorrectorContext.y);

		if (correctionGamma > 0.0f)
		{
			float3 corrected = exp2(log2(saturate(PQToLinear(scenePQ) * 10.0f)) * (1.0f - (correctionGamma * 0.29289323f)));
			scenePQ = LinearToPQ(corrected * 0.1f);
			sceneNits = corrected * 1000.0f;
		}

		#if USES_PEAK_LUT
			if (correctionPeak < 1.0f)
			{
				float3 nits250 = PQToLinear(SampleColorConversionLUT(BT2020PQ1000ToBT2020PQ250LUT, scenePQ)) * 10000.0f;
				sceneNits = lerp(nits250, sceneNits, correctionPeak);

				#if OUTPUT_HDR
					scenePQ = LinearToPQ(sceneNits * (1.0f / 10000.0f));
				#endif
			}
		#endif
	#endif

	//scene in destination encoding (also the "without HUD" frame generation output).
	#if OUTPUT_HDR
		float3 sceneOutput = scenePQ;
	#elif USES_PSYCHO_TONEMAP || TONEMAP_SDR_ALTERNATIVE
		//the custom tonemap already produced SDR, so encode it directly instead of using the game's HDR -> SDR LUT (which would map it down a second time)
		float3 sceneOutput = LinearToSRGB(saturate(mul(XYZ_TO_BT709_MAT, mul(BT2020_TO_XYZ_MAT, sceneNits)) * (1.0f / psycho_DiffuseWhiteNits)));
	#else
		//original game tonemap: the LUT maps the HDR result down to SDR and encodes it to sRGB
		float3 sceneOutput = SampleColorConversionLUT(BT2020PQTosRGBLUT, scenePQ);
	#endif

	float3 encodedOutput = sceneOutput;

	//|||||||||||||||||||||||||||||||||||||||||||| UI COMPOSITE ||||||||||||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||||||||||||| UI COMPOSITE ||||||||||||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||||||||||||| UI COMPOSITE ||||||||||||||||||||||||||||||||||||||||||||

	float4 overlay = float4(0.0f, 0.0f, 0.0f, 1.0f);

	#if HAS_OVERLAY_LAYERS
		#if ENABLED_HDR_COMPOSITION
			//luminance-preserving color tint, faded in towards the edges.
			//HDRCompositionContext: x = intensity, y = vignette intensity, z = vignette focal scale.
			float3 tintColor = max(1e-4f, HDRCompositionContextColor.rgb);
			float sceneLuminance = dot(sceneNits, LUMA_REC709) * (1.0f / 10000.0f);
			float3 tint = SRGBToLinear(SampleColorConversionLUT(BT2020PQTosRGBLUT, LinearToPQ((sceneLuminance * tintColor) * (1.0f / dot(tintColor, LUMA_REC709)))));

			float tintMask = (saturate(GameVignette(input.VignetteRayContext.xy, input.VignetteRayContext.w, HDRCompositionContext.z)) - 1.0f) * HDRCompositionContext.y;
			overlay = float4((tint * HDRCompositionContext.x) * -tintMask, (tintMask * HDRCompositionContext.x) + 1.0f);
		#endif

		#if ENABLED_COMPOSITE_SDR_EXTRA
			BlendLayerUnder(overlay, CompositeSDRBackgroundTexture.SampleLevel(View_SharedBilinearClampedSampler, compositeUV, 0.0f));
		#endif

		#if ENABLED_COMPOSITE_SDR
			BlendLayerUnder(overlay, CompositeSDRTexture.SampleLevel(View_SharedBilinearClampedSampler, compositeUV, 0.0f));
		#endif

		#if ENABLED_COMPOSITE_SDR_EXTRA
			BlendLayerUnder(overlay, CompositeSDRForegroundTexture.SampleLevel(View_SharedBilinearClampedSampler, compositeUV, 0.0f));
		#endif

		#if OUTPUT_HDR
			encodedOutput = ComposeOverlayHDR(sceneNits, overlay);
		#else
			encodedOutput = ComposeOverlaySDR(sceneOutput, overlay);
		#endif
	#endif

	//|||||||||||||||||||||||||||||||||||||||||||| DITHER / OUTPUT ||||||||||||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||||||||||||| DITHER / OUTPUT ||||||||||||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||||||||||||| DITHER / OUTPUT ||||||||||||||||||||||||||||||||||||||||||||

	//game applies a dither to the final image
    uint3 noiseAddress = uint3((uint2)input.Position.xy & 127u, (uint)View_StateFrameIndex & 63u);
    float blueNoise = View_SpatiotemporalBlueNoiseVolumeTexture.Load(int4(noiseAddress, 0)).r;

	PixelOutput output;
	output.Color = float4(ApplyOutputDither(encodedOutput, blueNoise), 0.0f);

	#if ENABLED_APPENDIX
		#if HAS_OVERLAY_LAYERS
			#if OUTPUT_HDR
				float3 sceneOnly = ApplyOutputDither(LinearToPQ(sceneNits * (1.0f / 10000.0f)), blueNoise);
			#else
				float3 sceneOnly = ApplyOutputDither(sceneOutput, blueNoise);
			#endif
		#else
			//no overlay layers: the without-HUD target stays black and the full frame goes to the HUD
			//target with zero scene weight (alpha 0).
			float3 sceneOnly = 0.0f;
		#endif

		output.WithoutHUD = float4(sceneOnly, 0.0f);
		output.HUD = float4(max(0.0f, output.Color.rgb - (sceneOnly * overlay.a)), max(0.0f, 1.0f - overlay.a));
	#endif

	return output;
}
