#ifndef LIBRARY_DYNAMIC_SKY_AERIAL_SETTINGS
//[NO CONFIG]
#define LIBRARY_DYNAMIC_SKY_AERIAL_SETTINGS

//these switches and shell distances are shared by the low-resolution air pass and the full-resolution cloud composite.

//(DYNAMIC_SKY_ENABLE ONLY)
//adds thin flat clouds really high up in the sky (wispy cirrus and small patchy ones)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Dynamic Sky
#define ENABLE_CLOUDS_2D
//how high up the lower flat clouds (stratus) are, in kilometers
//HIGHER VALUES: looks farther away and more spread out
//LOWER VALUES: looks closer and bigger
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_STRATUS_ALTITUDE_KM 9.8
//how high up the upper flat clouds (altocumulus, the small patchy ones) are, in kilometers
//HIGHER VALUES: looks farther away and smaller
//LOWER VALUES: looks closer and bigger
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_ALTOCUMULUS_ALTITUDE_KM 13.5
//how far away the flat clouds still get drawn, in kilometers
//HIGHER VALUES: clouds reach closer to the horizon
//LOWER VALUES: clouds end earlier, so you get clear sky near the horizon
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 2D
#define CLOUD_2D_MAX_TRACE_DISTANCE_KM 800.0

//(DYNAMIC_SKY_ENABLE ONLY)
//adds haze between the camera and the scenery, so mountains far away fade into the air like they should
//fog, light shafts and storm haze are all part of this
//OFF: scenery in the distance stays perfectly clear
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Dynamic Sky
#define ENABLE_INNER_ATMOSTPHERE
//lets the clouds cast shadows into the haze, so the air under a cloud gets darker
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define ENABLE_INNER_ATMOSTPHERE_CLOUD_SHADOWS

//use the game's authored far fog, including clear contexts, for local haze.

//uses the fog that the game authored for each area, so foggy areas stay foggy and clear areas stay clear
//OFF: only the natural haze from the dynamic sky
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define ENABLE_AERIAL_GAME_FOG_CONTEXTS

//light the game's far fog contexts with the dynamic sky instead of their authored colors. The contexts keep their
//authored density (height density and falloff, scattering share, transmit density); their light color, far
//scattering texture, albedo tint and colored extinction are replaced by the sun/moon and sky ambient the clouds use,
//so the haze follows the time of day.

//lights up the game's fog in the distance with the dynamic sun, moon and sky, so the fog actually matches the time of day
//OFF: the fog keeps the colors that the game gave it
//NOTE: this only changes the color, not how thick the fog is
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define ENABLE_AERIAL_GAME_FOG_DYNAMIC_LIGHTING

//0 = fog colors come only from the dynamic sky, 1 = the game's authored fog colors (density is always authored).

//(ENABLE_AERIAL_GAME_FOG_DYNAMIC_LIGHTING ONLY)
//blends the fog color, 0 is colored by the dynamic sky and 1 is the original game fog colors
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_GAME_FOG_ORIGINAL_COLOR_BLEND 0.0

//scales the sun/moon light scattered by the far fog (same light as the volumetric clouds).

//(ENABLE_AERIAL_GAME_FOG_DYNAMIC_LIGHTING ONLY)
//how bright the sun/moon lights up the fog in the distance
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG RANGE]: [0.0, 4.0]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_GAME_FOG_SUN_STRENGTH 1.0

//scales the sky light scattered by the far fog (the average radiance of the dynamic sky).

//(ENABLE_AERIAL_GAME_FOG_DYNAMIC_LIGHTING ONLY)
//how bright the sky lights up the fog in the distance
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG RANGE]: [0.0, 4.0]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_GAME_FOG_AMBIENT_STRENGTH 1.0

//scales local fog optical depth. zero clears both near and far fog.

//how thick the game's fog is while the dynamic sky is on, 1 is the original
//HIGHER VALUES: thicker fog
//LOWER VALUES: clearer view (0 = no fog)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG RANGE]: [0.0, 10.0]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_FOG_DENSITY_MULTIPLIER 1.0

//Lets the far field (exterior) fog start closer to the camera than the game's near fog volume ends. Without it the
//far fog only begins past that distance, which leaves a clear bubble around the camera when the haze is dense
//(storms). The game's near field fog still covers the first stretch on top of it.

//lets the fog in the distance start closer to the camera than what the game allows
//this gets rid of that weird clear bubble around you in dense fog or storms
//(the distance is set with AERIAL_FAR_FOG_START_DISTANCE_M)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define ENABLE_AERIAL_FAR_FOG_START_OVERRIDE

//Distance (meters, along the view direction) where the far field fog starts when the override is on. 0 = right at
//the camera. It never starts later than the game would start it.

//(ENABLE_AERIAL_FAR_FOG_START_OVERRIDE ONLY)
//how far from the camera the fog starts in meters, 0 is right at the camera (it never starts later than the original game does)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0
// [CONFIG RANGE]: [0, 500]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_FAR_FOG_START_DISTANCE_M 0.0

//view-depth (cm) where the far field fog begins, from the game's near-volume end distance.
float GetAerialFarFogStartDepthCm(float gameNearFogDistanceCm)
{
#if defined(ENABLE_AERIAL_FAR_FOG_START_OVERRIDE)
    return min(gameNearFogDistanceCm, max(AERIAL_FAR_FOG_START_DISTANCE_M, 0.0) * 100.0);
#else
    return gameNearFogDistanceCm;
#endif
}

//Turns off the game's near-field volumetric fog (the fog and light shafts close to the camera).

//gets rid of the game's fog and light shafts close to the camera while the dynamic sky is on
//OFF: keeps them
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: false
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
// #define DISABLE_AERIAL_NEAR_FOG

//Brightness of the game's near-field fog, exactly like FOG_DENSITY_NEAR_FIELD_MULTIPLIER in the original fog shader
//(it scales the fog's light; how much it hides stays as the game made it). 1 = the game's own near fog.

//how bright the game's fog close to the camera is while the dynamic sky is on (1 = original)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0, 10]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_NEAR_FOG_MULTIPLIER 1.0

//keep the user's atmosphere and cloud-shadow sample budgets; the expensive integration now runs at quarter width and height.

//how many steps are used to calculate the haze between you and the scenery
//HIGHER VALUES: smoother, more accurate haze, but slower
//LOWER VALUES: faster, but the haze can look uneven
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_STEPS 16
//how many steps are used to check for cloud shadows inside of the haze
//HIGHER VALUES: more accurate shadows in the air, but slower
//LOWER VALUES: faster, but rougher shadows
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_CLOUD_SHADOW_SAMPLES 8
//adds randomness to the haze steps, this trades visible banding for noise that gets smoothed out after (0 = off, 1 = full)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_JITTER_STRENGTH 1.0
//adds randomness to the cloud shadow steps in the haze, this trades visible banding for noise (0 = off, 1 = full)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_CLOUD_SHADOW_JITTER_STRENGTH 1.0

//how much of the previous frames we keep to smooth out the haze
//HIGHER VALUES: smoother, but reacts slower
//LOWER VALUES: reacts faster, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_HISTORY_WEIGHT 0.95
//how much the distance of a pixel can change between frames before its old haze gets thrown away, as a fraction of the distance (0.03 = 3%)
//HIGHER VALUES: smoother, but haze can trail behind moving objects
//LOWER VALUES: less trails, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_HISTORY_DEPTH_RELATIVE_TOLERANCE 0.03
//same as the relative tolerance, but as a fixed distance in kilometers (mainly matters for things close to the camera)
//HIGHER VALUES: smoother, but more trails
//LOWER VALUES: less trails, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_HISTORY_DEPTH_ABSOLUTE_TOLERANCE_KM 0.002
//if a frame takes longer than this (in seconds) the smoothing starts over, so old haze doesn't hang around after a stutter
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_HISTORY_MAX_FRAME_SECONDS 0.25
//if the camera jumps farther than this in a single frame (in kilometers) the smoothing starts over, this is meant for camera cuts and teleports
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_HISTORY_MAX_CAMERA_MOVEMENT_KM 1.0
//how far the haze can shift between frames (in pixels) before the old haze gets thrown away
//HIGHER VALUES: smoother when moving, but can smear
//LOWER VALUES: cleaner in motion, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_HISTORY_MAX_PREFIX_PARALLAX_PIXELS 0.5

//the upsample follows SSGI's nine bilinear taps and inverse depth-difference weights, with sky/geometry kept separate.

//tiny safety value for when the low resolution haze gets upsampled to full resolution, there is really no reason to touch this
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_UPSAMPLE_DEPTH_EPSILON_CM 0.0001
//how depth is read when the haze gets upsampled to full resolution
//1 is smooth blended depth (recommended), 0 is the exact depth of single pixels
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_UPSAMPLE_BILINEAR_DEPTH 1
//how different in distance two pixels can be and still share haze when it gets upsampled, as a fraction of the distance
//HIGHER VALUES: smoother, but haze can bleed over the edges of objects
//LOWER VALUES: cleaner edges, but can look blocky
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_UPSAMPLE_FALLBACK_DEPTH_RELATIVE_TOLERANCE 0.05
//same as the relative tolerance, but as a fixed distance in centimeters (mainly matters for things close to the camera)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_UPSAMPLE_FALLBACK_DEPTH_ABSOLUTE_TOLERANCE_CM 200.0

//scale linear radiance down before storing it, giving the half-float reconstruction targets more HDR headroom.
//raw integration and history remain float32; this scale is undone only when the main sky reads the reconstructed prefixes.

//internal scale that keeps really bright haze from getting cut off, it gets undone later so it doesn't change the look at all
//just leave this one alone
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_SCATTERING_STORAGE_SCALE 0.015625

//|||||||||||||||||||||||||||||||||| RECONSTRUCTION BLUR ||||||||||||||||||||||||||||||||||

//Radius (low-resolution pixels) of the depth-aware blur that runs after the temporal pass, horizontally then
//vertically. Larger values smooth the haze, shafts and rain more in motion; 0 turns the blur off.

//how big the final blur is on the haze, light shafts and rain in the distance, in low resolution pixels (0 = no blur)
//HIGHER VALUES: smoother, calmer in motion
//LOWER VALUES: sharper, but more noise
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 3
// [CONFIG RANGE]: [0, 8]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_BLUR_RADIUS 3

//How different in depth two pixels may be (relative) and still blur together. Lower keeps edges crisper.

//how different in distance two pixels can be and still get blurred together
//HIGHER VALUES: smoother, but haze can bleed over the edges of objects
//LOWER VALUES: crisper edges
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.05
// [CONFIG RANGE]: [0.005, 0.5]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere
#define AERIAL_PERSPECTIVE_BLUR_DEPTH_TOLERANCE 0.05

//|||||||||||||||||||||||||||||||||| LIGHT SHAFTS ||||||||||||||||||||||||||||||||||

//Lets the volumetric clouds shadow the sunlight (or moonlight) scattered by the game's fog, in front of terrain and
//the sky, so cloud shadows and light shafts show up in the haze.

//(ENABLE_VOLUMETRIC_CLOUDS AND ENABLE_AERIAL_GAME_FOG_CONTEXTS ONLY)
//lets the clouds block sunlight inside of the fog, which gives you actual visible beams of light in the air (god rays)
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere | Light Shafts
#define ENABLE_AERIAL_LIGHT_SHAFTS

//Artistic boost for cloud shadows in the air. 1 is physically based; higher values deepen the shadowed air so light
//shafts stand out more. Applies to the game fog in front of terrain and the sky.

//how much the light beams stand out, 1 is realistic
//HIGHER VALUES: darker shadows in the air so the beams are easier to see
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [1, 8]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere | Light Shafts
#define AERIAL_LIGHT_SHAFT_BOOST 1.0

//Height over which the haze thins out. Shadows are weighted by where the haze actually scatters light, so lower
//values favor the shadowed air right under the clouds near the ground.

//how high up the haze for the light beams goes before it thins out, in kilometers
//HIGHER VALUES: you can see the beams higher up
//LOWER VALUES: beams stay close to the ground
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.2
// [CONFIG RANGE]: [0.1, 8]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere | Light Shafts
#define AERIAL_LIGHT_SHAFT_HAZE_HEIGHT_KM 1.2

//Typical distance seen through the haze at ground level. Shorter values weight nearby shadows more than distant ones.

//how far you can typically see through the haze, in kilometers
//HIGHER VALUES: beams in the distance count more
//LOWER VALUES: beams near you count more
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 25.0
// [CONFIG RANGE]: [1, 200]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere | Light Shafts
#define AERIAL_LIGHT_SHAFT_HAZE_DISTANCE_KM 25.0

//Samples of cloud shadow along each view ray (quarter resolution). More samples give cleaner, sharper shafts.

//how many points get checked for the light beams along each view direction
//HIGHER VALUES: cleaner, sharper beams, but slower
//LOWER VALUES: faster, but rougher beams
//
//PERFORMANCE IMPACT: High
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 8
// [CONFIG RANGE]: [2, 24]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere | Light Shafts
#define AERIAL_LIGHT_SHAFT_SAMPLES 8

//Steps of each shadow ray toward the sun through the cloud layer.

//how many steps are taken towards the sun to see if a cloud is in the way
//HIGHER VALUES: more accurate beams, but slower
//LOWER VALUES: faster, but thin clouds can get missed
//
//PERFORMANCE IMPACT: High
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 4
// [CONFIG RANGE]: [1, 8]
// [CONFIG CATEGORY]: Dynamic Sky | Inner Atmosphere | Light Shafts
#define AERIAL_LIGHT_SHAFT_SHADOW_STEPS 4

//[NO CONFIG]
#define AERIAL_LIGHT_SHAFT_LAYER 4

//[NO CONFIG]
//rain optical depth at four fixed distances along each view direction (independent of the scene depth, so it stays
//smooth across silhouettes; the main sky evaluates it at each full-resolution pixel's own depth).
#define AERIAL_RAIN_SLICE_LAYER 5

#endif
