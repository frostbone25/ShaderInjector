

//StaticShadowmaps.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//RENDERDOC TIMING NOTES (3840x2160):
// - Original: ~0.175ms
// - Base: ~0.162ms
// - STATIC_SHADOW_BILINEAR: ~0.196ms
// - STATIC_SHADOW_BSPLINE: ~0.547ms

//|||||||||||||||||||||||||||||||||| CONFIGURATION - STATIC SHADOWMAP ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - STATIC SHADOWMAP ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - STATIC SHADOWMAP ||||||||||||||||||||||||||||||||||

//uses the static shadows of the game world, so mountains, buildings and everything else in the distance
//OFF: scenery in the distance loses its shadows (recommend leaving this on)
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define SAMPLE_STATIC_SHADOWMAPS

//Prevent reverse-Z clear depth from contaminating receiver-plane derivatives
//on geometry silhouettes. This uses quad register reads, not extra depth fetches.

//FIX: gets rid of wrong pixels where the edge of an object meets the sky
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_SKY_DERIVATIVE_FIX

//NOTE: by default static shadowmaps are sampled once, and blur is achieved with noise/jitter

//uses a stable bilinear PCF filter for static shadowmaps instead of jittering them with noise
//this is a little more expensive (samples static shadowmaps 4 times) but is perfectly noise-less, though the low resolution shadows will be noticable

//uses a stable bilinear filter for static shadows instead of jittering them with noise
//perfectly noise-less, though the low resolution of the shadows will be noticeable
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
// [CONFIG ENUM]: Static Shadow Map Filtering Type
// #define STATIC_SHADOW_BILINEAR

//uses a stable cubic b-spline filter for static shadowmaps instead of jittering them with noise
//this is more expensive than the bilinear method (samples static shadowmaps 16 times) but is perfectly noise-less, and very smooth and clean

//uses a stable b-spline filter for static shadows instead of jittering them with noise
//more samples than the bilinear one, but it's perfectly noise-less and very smooth and clean
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
// [CONFIG ENUM]: Static Shadow Map Filtering Type
#define STATIC_SHADOW_BSPLINE

// PCSS-style contact hardening for the packed virtual static shadowmap.
// Each blocker and filter tap reads one packed depth. Disable this switch to
// restore the B-spline (or other legacy mode) selected above.

//realistic shadow softness for static shadows, so sharp close to the object that casts the shadow and softer the farther away it is
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
// [CONFIG ENUM]: Static Shadow Map Filtering Type
// #define STATIC_SHADOW_CONTACT_HARDENING

// UE world units are centimeters. These radii are converted through the
// static-shadow transform, so the blur size is independent of tile density.

//(STATIC_SHADOW_CONTACT_HARDENING ONLY)
//how big the sun is, which controls how quickly shadows get softer with distance
//HIGHER VALUES: softer shadows
//LOWER VALUES: sharper shadows
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_CONTACT_HARDENING_ANGULAR_RADIUS 0.0525

//(STATIC_SHADOW_CONTACT_HARDENING ONLY)
//how far around each point we look for things that cast a shadow, in centimeters
//NOTE: only matters when it's bigger than STATIC_SHADOW_CONTACT_HARDENING_MAX_FILTER_RADIUS_CM
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SEARCH_RADIUS_CM 32.0

//(STATIC_SHADOW_CONTACT_HARDENING ONLY)
//the softest a shadow edge can get, in centimeters
//HIGHER VALUES: really soft shadows from tall objects, but more noise
//LOWER VALUES: shadows stay sharper
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_CONTACT_HARDENING_MAX_FILTER_RADIUS_CM 128.0

//(STATIC_SHADOW_CONTACT_HARDENING ONLY)
//the sharpest a shadow edge can get, in centimeters
//HIGHER VALUES: softer edges, hides the pixelation
//LOWER VALUES: sharper edges, but you can start to see pixelation
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_CONTACT_HARDENING_MIN_FILTER_RADIUS_CM 5.0

//(STATIC_SHADOW_CONTACT_HARDENING ONLY)
//extra minimum softness, in pixels of the shadow map (0 = off)
//leave it at 0, and only increase it if shadows look pixelated
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_CONTACT_HARDENING_MIN_FILTER_RADIUS_TEXELS 0.0

//(STATIC_SHADOW_CONTACT_HARDENING ONLY)
//small bias (in centimeters) so a surface doesn't count as casting a shadow onto itself
//HIGHER VALUES: less false shadows, but softness can be off close to objects
//LOWER VALUES: more precise, but surfaces can shadow themselves
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_BIAS_CM 0.5

//(STATIC_SHADOW_CONTACT_HARDENING ONLY)
//how gradually something starts to count as casting a shadow, in centimeters
//HIGHER VALUES: smoother change from sharp to soft
//LOWER VALUES: more sudden change
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SOFTNESS_CM 3.0

//(STATIC_SHADOW_CONTACT_HARDENING ONLY)
//how quickly we get to full softness at the outer edge of a shadow
//HIGHER VALUES: full softness sooner
//LOWER VALUES: shadow edges stay sharper
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_COVERAGE_GAIN 2.0

//(STATIC_SHADOW_CONTACT_HARDENING ONLY)
//how many samples are used to figure out how soft a shadow should be
//HIGHER VALUES: cleaner, but slower
//LOWER VALUES: faster, but more noise
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES 8

//(STATIC_SHADOW_CONTACT_HARDENING ONLY)
//how many samples are used for the soft shadow edge itself
//HIGHER VALUES: smoother edges with less noise, but slower
//LOWER VALUES: faster, but more noise
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES 8

//|||||||||||||||||||||||||||||||||| CONFIGURATION - STATIC SHADOWMAP BIAS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - STATIC SHADOWMAP BIAS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - STATIC SHADOWMAP BIAS ||||||||||||||||||||||||||||||||||

// Static shadow bias controls.  The engine already supplies ShadowReceiverBias,
// but this path previously never used it.  Positive bias moves the receiver
// toward the light and suppresses self-shadow acne.  The default is deliberately
// conservative; the Witness angle factors below add bias primarily at grazing
// angles instead of peter-panning front-facing surfaces.

//the main bias that stops surfaces from casting false shadows onto themselves, aka shadow acne (dark stripes or dots)
//HIGHER VALUES: reduced acne, but shadows can appear less grounded
//LOWER VALUES: keeps shadows grounded, but potentially more acne
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.2
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_RECEIVER_BIAS_SCALE 0.2

// Add a fraction of one packed-depth quantization step.  The comparison below
// already contains one quantization step for the visibility transition; this
// optional term is useful for tiles whose depth range is especially coarse.

//extra bias for areas where the static shadows are stored with really low precision
//HIGHER VALUES: reduced acne in those areas, but shadows can appear less grounded
//LOWER VALUES: less bias
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.25
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_QUANTIZATION_BIAS_SCALE 0.25

// Additional legacy slope bias.  The Witness-scaled slope term below is
// preferred because it follows the actual N/L angle.

//extra bias on slopes, you usually don't need this (0) because STATIC_SHADOW_WITNESS_SLOPE_BIAS_SCALE does a better job
//HIGHER VALUES: reduced acne on slopes, but shadows can appear less grounded
//LOWER VALUES: less bias
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_SLOPE_BIAS_SCALE 0.0

// Witness-style angular scaling.  Normal bias follows sin(alpha), while the
// slope term follows tan(alpha), capped at two to avoid an infinite bias at a
// grazing light angle.

//how much the main bias grows when light hits a surface at a low angle
//HIGHER VALUES: reduced acne at low angles, but shadows can appear less grounded
//LOWER VALUES: less bias
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_WITNESS_NORMAL_BIAS_SCALE 1.0

//bias for slopes that automatically adapts to the angle of the light
//HIGHER VALUES: reduced acne on slopes, but shadows can appear less grounded
//LOWER VALUES: less bias
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.15
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_WITNESS_SLOPE_BIAS_SCALE 0.15

// Prevent division by zero when N and L are nearly perpendicular.

//safety limit that keeps the slope bias from going crazy when light barely touches a surface, there is really no reason to touch this
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.05
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define STATIC_SHADOW_WITNESS_MIN_COSINE 0.05

//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||

//this changes the noise pattern every frame, which with Temporal Anti-Aliasing (or DLSS or anything related) you want to do
//that way samples change every frame and results get blended together over time for a better final appearance (recommend leaving this on)
//OFF: the noise stands still, and stays visible
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define RANDOM_ANIMATE_NOISE

//pure random noise pattern (looks the noisiest)
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
// #define RANDOM_WHITE_NOISE

//random noise pattern that has better distribution than white noise, so it looks finer and smoother
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define RANDOM_BLUE_NOISE

//more deterministic (less random) noise pattern, works really well with TAA but you can sometimes see the pattern
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
// #define RANDOM_INTERLEAVED_GRADIENT_NOISE

//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
//here are parameters that are wired up for easy tweakin...

//the main attraction, contact shadows!
//in short it raymarches against the scene depth buffer to estimate shadows
//significantly improves overall shadow quality

//contact shadows for scenery far away, past where the detailed shadows near you end
//in short it raymarches against the scene depth buffer to estimate shadows from sunlight
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Static Shadowmaps
// #define ENABLE_CONTACT_SHADOWS

//(ENABLE_CONTACT_SHADOWS ONLY)
//this directly controls the quality of the contact shadows, the more the better!
//HIGHER VALUES: better quality shadows, less noise (more stable), and denser but expensive performance
//LOWER VALUES: lower quality shadows, more noise (less stable), and lighter but cheaper performance
//
//PERFORMANCE IMPACT: High
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 8
// [CONFIG RANGE]: [4, 128]
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Static Shadowmaps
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
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Static Shadowmaps
#define CONTACT_SHADOWS_RAY_LENGTH 4096.0

//maximum assumed view-space thickness of an occluder. 
//with the improved path, the actual thickness starts at CONTACT_SHADOWS_MIN_THICKNESS and grows with the projected pixel footprint up to this cap. 
//with the legacy path this is the constant thickness used for every sample.

//(ENABLE_CONTACT_SHADOWS ONLY)
//max thickness we assume objects have, in cm units (we only see the front of things, so we have to guess)
//HIGHER VALUES: fuller shadows, but thin objects can cast shadows that are way too wide
//LOWER VALUES: thinner shadows, but light can leak through
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.325
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Static Shadowmaps
#define CONTACT_SHADOWS_THICKNESS 1024.0

//minimum thickness value of an occluder

//(ENABLE_CONTACT_SHADOWS AND CONTACT_SHADOWS_IMPROVED_THICKNESS ONLY)
//minimum thickness we assume objects have, in cm units
//HIGHER VALUES: thin things like grass cast fuller shadows
//LOWER VALUES: finer shadows, but you can get gaps
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.065
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Static Shadowmaps
#define CONTACT_SHADOWS_MIN_THICKNESS 100.0

//multiplier for the view-space size of one pixel at the sampled depth.

//(ENABLE_CONTACT_SHADOWS AND CONTACT_SHADOWS_IMPROVED_THICKNESS ONLY)
//how quickly the thickness we assume grows for things in the distance (one pixel covers a bigger area the farther away it is)
//HIGHER VALUES: fuller shadows in the distance
//LOWER VALUES: thinner shadows in the distance
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 25.0
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Static Shadowmaps
#define CONTACT_SHADOWS_PIXEL_THICKNESS_SCALE 50.0

//this is a small bias factor to minimize contact shadow acne on sloped surfaces
//high values = reduced acne but can introduce visual issues where shadows appear less grounded
//low values = potentially increased acne but keeps shadows grounded

//(ENABLE_CONTACT_SHADOWS ONLY)
//this is a small bias factor to minimize contact shadow acne on sloped surfaces (dark dots or stripes)
//HIGHER VALUES: reduced acne, but shadows can appear less grounded
//LOWER VALUES: potentially increased acne, but keeps shadows grounded
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.1
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Static Shadowmaps
#define CONTACT_SHADOWS_BIAS 0.0

//this is a small bias factor to minimize contact shadow acne on sloped surfaces using surface normal
//high values = reduced acne but can introduce visual issues where shadows appear less grounded
//low values = potentially increased acne but keeps shadows grounded

//(ENABLE_CONTACT_SHADOWS ONLY)
//this is a small bias factor to minimize contact shadow acne on sloped surfaces, same idea as CONTACT_SHADOWS_BIAS but it pushes away from the surface instead of towards the light
//HIGHER VALUES: reduced acne, but shadows can appear less grounded
//LOWER VALUES: potentially increased acne, but keeps shadows grounded
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.1
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Static Shadowmaps
#define CONTACT_SHADOWS_NORMAL_BIAS 0.0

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
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows | Static Shadowmaps
#define CONTACT_SHADOWS_STRENGTH 1.0

//|||||||||||||||||||||||||||||||||| MACRO HELPERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MACRO HELPERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MACRO HELPERS ||||||||||||||||||||||||||||||||||
//DONT TOUCH THIS!

#if defined(GLOBAL_MODE_TIME_OF_DAY)
	//when time of day is enabled, we cannot sample static shadowmaps because the sun is going to be moving
	//static shadowmaps are "baked" in shadows for a specific orientation of the sun, and this will create false shadow occlusion issues
	//so we need to leave it off!
	//[NO CONFIG]
	#undef SAMPLE_STATIC_SHADOWMAPS

	//now when time of day is enabled, and we disabled the static shadowmaps from before, this unfortunatley will leave things quite naked and ugly in the distance
	//so the best substitution we can do is to do a "contact shadow" trace but with an extended ray length/thickness/distance to simulate distant shadowing
	//this helps significantly making sure that distant objects are reciving atleast some plausible sense of shadowing so things don't look like fallout 3
	//[NO CONFIG]
	//#define ENABLE_CONTACT_SHADOWS
#endif

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointClampedSampler : register(s0);

Texture3D<float4> View_SpatiotemporalBlueNoiseVolumeTexture : register(t0, space0);
Texture2D<float4> SceneTexturesStruct_SceneDepthTexture     : register(t1, space0);

Buffer<uint>   StaticShadowLoadedTileData   : register(t2, space0);
Buffer<int>    StaticShadowDepthTileIndices : register(t3, space0);
Buffer<uint>   StaticShadowDepthTileData    : register(t4, space0);
Buffer<float2> StaticShadowDepthRanges      : register(t5, space0);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//NOTE TO SELF: these global cbuffers are pretty unique for basically all shaders, so these need to remain locally defined
cbuffer _Globals : register(b0) 
{
	float3 SoftTransitionScale : packoffset(c0.x);
	float4 ShadowBufferSize : packoffset(c1.x);
	row_major float4x4 ShadowViewProjectionMatrices : packoffset(c2.x);
	float InvShadowmapResolution : packoffset(c26.x);
	float ShadowFadeFraction : packoffset(c26.y);
	float ShadowSharpen : packoffset(c26.z);
	float4 LightPositionAndInvRadius : packoffset(c27.x);
	float PerObjectShadowFadeStart : packoffset(c28.x);
	float InvPerObjectShadowFadeLength : packoffset(c28.y);
	row_major float4x4 ScreenToShadowMatrix : packoffset(c29.x);
	float4 ProjectionDepthBiasParameters : packoffset(c33.x);
	float4 LightPositionOrDirection : packoffset(c34.x);
	float ShadowReceiverBias : packoffset(c35.x);
	float FadePlaneOffset : packoffset(c35.y);
	float InvFadePlaneLength : packoffset(c35.z);
	float4 ModulatedShadowColor : packoffset(c36.x);
	float4 ShadowTileOffsetAndSize : packoffset(c37.x);
	float4 ShadowmapMinMax : packoffset(c38.x);
	int4 StaticShadowDepthTileSize : packoffset(c39.x);
	int4 StaticShadowDepthTileRange : packoffset(c40.x);
	float3 PointLightDepthBias : packoffset(c41.x);
	float2 PointLightProjParameters : packoffset(c42.x);
};

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

//FIX: have to include the cbuffers manually here, can't include it 
#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

//IMPORTANT NOTE: DO NOT CHANGE THE ORDER OF THE VARIABLES HERE! (we need to match the signature of the original shader!)
struct PixelShaderInput
{
    noperspective float4 SVPosition : SV_Position;
};

//||||||||||||||||||||||||||||||| CONTACT SHADOWS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONTACT SHADOWS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONTACT SHADOWS |||||||||||||||||||||||||||||||

float CalculateContactShadows(int2 vector_uvInt, float3 vector_worldPosition, float3 vector_worldNormal, float3 vector_worldLightDirection, float rawDepth, float random)
{
    //OPTIMIZATION: this avoids calculating contact shadows for sky pixels
    if (rawDepth <= 0.0f)
        return 1.0;

    float contactShadow = 1.0;

    #if defined(CONTACT_SHADOW_CHECKERBOARD)
        bool checkerboardTest = ((vector_uvInt.x + vector_uvInt.y + (int)View_TemporalAAParams.x) & 1) != 0;
        if (checkerboardTest)
    #endif
	{
        contactShadow = ScreenSpaceContactShadows(
            SceneTexturesStruct_SceneDepthTexture,
            View_SharedPointClampedSampler,
            //FIX: apparently we use "pre" translation? seems like there is an extra necessary offset to get an accurate world position vector
            vector_worldPosition + View_PreViewTranslation,
            vector_worldNormal,
            vector_worldLightDirection,
            0.0f,
            0.0f,
            random,
            CONTACT_SHADOWS_BIAS,
            CONTACT_SHADOWS_NORMAL_BIAS,
            CONTACT_SHADOWS_SAMPLES,
            CONTACT_SHADOWS_RAY_LENGTH,
            CONTACT_SHADOWS_THICKNESS,
            CONTACT_SHADOWS_PIXEL_THICKNESS_SCALE,
            CONTACT_SHADOWS_MIN_THICKNESS,
            0.0f,
            false,
            View_BufferSizeAndInvSize,
            View_InvDeviceZToWorldZTransform,
            View_ScreenPositionScaleBias,
            View_ViewToClip,
            View_TranslatedWorldToClip); //View_WorldToClip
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

    return lerp(1.0f, contactShadow, CONTACT_SHADOWS_STRENGTH);
}

//optional approximate normal when the GBuffer normal is unavailable. 
//orient it toward the camera so its sign is stable for visible surfaces.
float3 ReconstructNormalFromPosition(float3 translatedWorldPosition)
{
    float3 positionDx = ddx_fine(translatedWorldPosition);
    float3 positionDy = ddy_fine(translatedWorldPosition);
    float3 normal = cross(positionDx, positionDy);
    float lengthSquared = dot(normal, normal);

    if (lengthSquared < 1.0e-20f)
        return 0.0f;

    normal *= rsqrt(lengthSquared);
    float3 cameraToSurface = translatedWorldPosition - View_TranslatedWorldCameraOrigin;
    return (dot(normal, cameraToSurface) > 0.0f) ? -normal : normal;
}

//|||||||||||||||||||||||||||||||||| STATIC SHADOW ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STATIC SHADOW ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STATIC SHADOW ||||||||||||||||||||||||||||||||||

static const uint  kTileResolution = 256u;
static const float kTileResolutionF = 256.0f;
static const float kInvTileResolution = 1.0f / 256.0f;

//metadata is shared by every tap that lands in the same virtual tile. 
//this is the overwhelmingly common case: a 2x2 footprint crosses a tile edge for less than one percent of receiver positions, and a 4x4 footprint only slightly more.
struct StaticShadowTileMetadata
{
    uint packedTileBase;
    uint valid;
    float depthScale;
    float depthOffset;
    float maximumSlopeCorrection;
    float receiverBias;
};

struct StaticShadowSampleContext
{
    float2 shadowUV;
    float2 receiverTexelPosition;
    float2 depthSlope;
    float receiverDepth;
    float depthSlopeLength;
    float witnessNormalBias;
    float slopeBiasScale;
    int receiverPhysicalTileIndex;
};

int ResolveStaticShadowPhysicalTileInRange(int2 tileCoord)
{
    int2 tileRangeMin = StaticShadowDepthTileRange.xy;
    int2 tileRangeMax = StaticShadowDepthTileRange.zw;
    int tileRangeWidth = tileRangeMax.x - tileRangeMin.x;
    int tileLinearIndex = mad(tileCoord.y - tileRangeMin.y, tileRangeWidth, tileCoord.x - tileRangeMin.x);
    uint tileBitIndex = (uint)tileLinearIndex;
    uint residencyWord = StaticShadowLoadedTileData[tileBitIndex >> 5u];

    if ((residencyWord & (1u << (tileBitIndex & 31u))) == 0u)
        return -1;

    int physicalTileIndex = StaticShadowDepthTileIndices[tileLinearIndex];
    return physicalTileIndex;
}

int ResolveStaticShadowPhysicalTile(int2 tileCoord)
{
    int2 tileRangeMin = StaticShadowDepthTileRange.xy;
    int2 tileRangeMax = StaticShadowDepthTileRange.zw;

    if (any(tileCoord < tileRangeMin) || any(tileCoord >= tileRangeMax))
        return -1;

    return ResolveStaticShadowPhysicalTileInRange(tileCoord);
}

StaticShadowTileMetadata LoadStaticShadowTileMetadataFromPhysicalTile(int physicalTileIndex, float depthSlopeLength, float witnessNormalBias, float slopeBiasScale)
{
    StaticShadowTileMetadata tile = (StaticShadowTileMetadata)0;

    if (physicalTileIndex < 0)
        return tile;

    float2 depthRange = StaticShadowDepthRanges[physicalTileIndex];
    float maximumSlopeCorrection = 10.0f * rcp(max(abs(depthRange.y), 1.0e-20f));
    float quantizationBias = max(depthRange.y, 0.0f) * MATH_UINT16_INV_MAX_VALUE * STATIC_SHADOW_QUANTIZATION_BIAS_SCALE;
    float slopeBias = min(depthSlopeLength, maximumSlopeCorrection) * slopeBiasScale;

    tile.packedTileBase = (uint)physicalTileIndex << 16u;
    tile.valid = 1u;
    tile.depthScale = depthRange.y * MATH_UINT16_INV_MAX_VALUE;
    tile.depthOffset = depthRange.x;
    tile.maximumSlopeCorrection = maximumSlopeCorrection;
    tile.receiverBias = witnessNormalBias + quantizationBias + slopeBias;
    return tile;
}

StaticShadowTileMetadata LoadStaticShadowTileMetadata(int2 tileCoord, float depthSlopeLength, float witnessNormalBias, float slopeBiasScale)
{
    return LoadStaticShadowTileMetadataFromPhysicalTile(ResolveStaticShadowPhysicalTile(tileCoord), depthSlopeLength, witnessNormalBias, slopeBiasScale);
}

float SampleLoadedStaticShadowTile(StaticShadowTileMetadata tile, uint2 texelCoord, float receiverDepth, float slopeOffset)
{
    uint packedTexelIndex = tile.packedTileBase | (texelCoord.y << 8u) | texelCoord.x;
    uint packedDepths = StaticShadowDepthTileData[packedTexelIndex >> 1u];
    uint quantizedDepth = (packedDepths >> ((packedTexelIndex & 1u) << 4u)) & 0xffffu;

    //0xffff is the invalid/uncovered sentinel and is always fully visible.
    if (quantizedDepth == 0xffffu)
        return 1.0f;

    float decodedDepth = mad((float)quantizedDepth, tile.depthScale, tile.depthOffset);
    float slopeCorrection = clamp(slopeOffset, -tile.maximumSlopeCorrection, tile.maximumSlopeCorrection);

    //the original expression contributes two units after conversion to the 16-bit comparison domain: one from the quantization step and one explicit.
    return saturate(mad(decodedDepth - receiverDepth + tile.receiverBias + slopeCorrection, MATH_UINT16_MAX_VALUE, 2.0f));
}

float SampleStaticShadowPhysicalTileVisibility(StaticShadowSampleContext context, int physicalTileIndex, uint2 texelCoord, float slopeOffset)
{
    if (physicalTileIndex < 0)
        return 1.0f;

    uint packedTexelIndex = ((uint)physicalTileIndex << 16u) | (texelCoord.y << 8u) | texelCoord.x;
    uint packedDepths = StaticShadowDepthTileData[packedTexelIndex >> 1u];
    uint quantizedDepth = (packedDepths >> ((packedTexelIndex & 1u) << 4u)) & 0xffffu;

    //keep the depth-range fetch behind the uncovered-depth sentinel.
    if (quantizedDepth == 0xffffu)
        return 1.0f;

    float2 depthRange = StaticShadowDepthRanges[physicalTileIndex];
    float maximumSlopeCorrection = 10.0f * rcp(max(abs(depthRange.y), 1.0e-20f));
    float receiverBias = context.witnessNormalBias + max(depthRange.y, 0.0f) * MATH_UINT16_INV_MAX_VALUE * STATIC_SHADOW_QUANTIZATION_BIAS_SCALE + min(context.depthSlopeLength, maximumSlopeCorrection) * context.slopeBiasScale;
    float decodedDepth = mad((float)quantizedDepth, depthRange.y * MATH_UINT16_INV_MAX_VALUE, depthRange.x);
    float slopeCorrection = clamp(slopeOffset, -maximumSlopeCorrection, maximumSlopeCorrection);

    return saturate(mad(decodedDepth - context.receiverDepth + receiverBias + slopeCorrection, MATH_UINT16_MAX_VALUE, 2.0f));
}

//slow border/residency path. 
//interior deterministic kernels bypass this and load tile metadata only once for their entire 2x2 or 4x4 footprint.
float SampleStaticShadowVisibilityGeneral(StaticShadowSampleContext context, float2 sampleOffsetTexels, float slopeOffset)
{
    float2 sampleShadowUV = mad(sampleOffsetTexels, kInvTileResolution, context.shadowUV);
    float2 tileFloor = floor(sampleShadowUV);
    int2 tileCoord = int2((int)tileFloor.x, (int)-tileFloor.y);
    uint2 texelCoord = (uint2)floor(frac(sampleShadowUV) * kTileResolutionF);

    return SampleStaticShadowPhysicalTileVisibility(context, ResolveStaticShadowPhysicalTile(tileCoord), texelCoord, slopeOffset);
}

float2 ComputeBlueNoiseJitter(float2 direction, float2 noise)
{
    float centeredNoiseY = noise.y - 0.5f;
    float2 rotatedNoise = float2(direction.x * noise.x + direction.y * centeredNoiseY, direction.y * noise.x + direction.x * centeredNoiseY);
    return 2.0f * rotatedNoise + 0.5f * direction;
}

//the witness bias scales the normal component by sin(alpha) and the slope/light component by tan(alpha), where alpha is the angle between the receiver normal and the direction toward the light.
float2 GetStaticShadowWitnessOffsets(float3 normal, float3 lightDirection)
{
    float cosAlpha = saturate(dot(normal, lightDirection));
    float offsetScaleN = sqrt(saturate(1.0f - cosAlpha * cosAlpha));
    float offsetScaleL = offsetScaleN * rcp(max(cosAlpha, STATIC_SHADOW_WITNESS_MIN_COSINE));
    return float2(offsetScaleN, min(2.0f, offsetScaleL));
}

//||||||||||||||||||||||||||||||| STATIC SHADOW STOHASTIC |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STATIC SHADOW STOHASTIC |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STATIC SHADOW STOHASTIC |||||||||||||||||||||||||||||||
//(GAME DEFAULT)

//original stochastic static-shadow mode, retained as the fallback when STATIC_SHADOW_BILINEAR is not defined.
float CalculateJitteredStaticShadowVisibility(StaticShadowSampleContext context, float3 shadowNormal, float2 random)
{
    float normalXYLengthSq = dot(shadowNormal.xy, shadowNormal.xy);
    float2 jitterDirection = -shadowNormal.xy * rsqrt(max(normalXYLengthSq, 1.0e-24f));
    float2 jitter = ComputeBlueNoiseJitter(jitterDirection, random);
    float2 sampledTexelPosition = context.receiverTexelPosition + jitter;
    float slopeOffset = dot(0.5f - frac(sampledTexelPosition), context.depthSlope);

    //jitter spans only a few texels, so nearly every receiver remains in its current 256x256 tile. 
	//avoid rebuilding normalized virtual coordinates and repeating range/residency/index work for that common path.
    bool sampleInsideReceiverTile = all(sampledTexelPosition >= 0.0f) && all(sampledTexelPosition < kTileResolutionF);

    [branch]
    if (sampleInsideReceiverTile)
    {
        return SampleStaticShadowPhysicalTileVisibility(context, context.receiverPhysicalTileIndex, (uint2)floor(sampledTexelPosition), slopeOffset);
    }

    return SampleStaticShadowVisibilityGeneral(context, jitter, slopeOffset);
}

//||||||||||||||||||||||||||||||| STATIC SHADOW BILINEAR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STATIC SHADOW BILINEAR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STATIC SHADOW BILINEAR |||||||||||||||||||||||||||||||

//manual bilinear PCF for the packed static shadowmap. 
//ShadowUV is expressed in virtual-tile units, so multiplying by kTileResolution produces one continuous texel coordinate across tile boundaries. 
//subtracting half a texel changes the coordinate convention from texel edges to texel centers, matching hardware bilinear sampling. 
//filterOffsetTexels moves the bilinear footprint while all receiver-plane slope corrections remain anchored to the original receiver.
float SampleStaticShadowVisibility_Bilinear(StaticShadowSampleContext context, float2 filterOffsetTexels)
{
    float2 filterTexelPosition = context.receiverTexelPosition + filterOffsetTexels;
    float2 bilinearPosition = filterTexelPosition - 0.5f;
    int2 baseTexelIndex = int2(floor(bilinearPosition));
    float2 bilinearWeight = bilinearPosition - (float2)baseTexelIndex;
    float2 baseSampleOffset = (float2)baseTexelIndex + 0.5f - context.receiverTexelPosition;

    float slope00 = dot(baseSampleOffset, context.depthSlope);
    float slope10 = slope00 + context.depthSlope.x;
    float slope01 = slope00 + context.depthSlope.y;
    float slope11 = slope10 + context.depthSlope.y;

    float visibility00;
    float visibility10;
    float visibility01;
    float visibility11;

    bool footprintInsideTile = all(baseTexelIndex >= int2(0, 0)) && all(baseTexelIndex <= int2(254, 254));

    [branch]
    if (footprintInsideTile)
    {
        StaticShadowTileMetadata tile = LoadStaticShadowTileMetadataFromPhysicalTile(context.receiverPhysicalTileIndex, context.depthSlopeLength, context.witnessNormalBias, context.slopeBiasScale);

        if (tile.valid == 0u)
            return 1.0f;

        uint2 baseCoord = (uint2)baseTexelIndex;
        visibility00 = SampleLoadedStaticShadowTile(tile, baseCoord, context.receiverDepth, slope00);
        visibility10 = SampleLoadedStaticShadowTile(tile, baseCoord + uint2(1, 0), context.receiverDepth, slope10);
        visibility01 = SampleLoadedStaticShadowTile(tile, baseCoord + uint2(0, 1), context.receiverDepth, slope01);
        visibility11 = SampleLoadedStaticShadowTile(tile, baseCoord + uint2(1, 1), context.receiverDepth, slope11);
    }
    else
    {
        visibility00 = SampleStaticShadowVisibilityGeneral(context, baseSampleOffset, slope00);
        visibility10 = SampleStaticShadowVisibilityGeneral(context, baseSampleOffset + float2(1.0f, 0.0f), slope10);
        visibility01 = SampleStaticShadowVisibilityGeneral(context, baseSampleOffset + float2(0.0f, 1.0f), slope01);
        visibility11 = SampleStaticShadowVisibilityGeneral(context, baseSampleOffset + 1.0f, slope11);
    }

    float visibility0 = mad(visibility10 - visibility00, bilinearWeight.x, visibility00);
    float visibility1 = mad(visibility11 - visibility01, bilinearWeight.x, visibility01);
    return mad(visibility1 - visibility0, bilinearWeight.y, visibility0);
}

//||||||||||||||||||||||||||||||| STATIC SHADOW BSPLINE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STATIC SHADOW BSPLINE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STATIC SHADOW BSPLINE |||||||||||||||||||||||||||||||

float4 GetStaticShadowCubicBSplineWeights(float fraction)
{
    float fractionSquared = fraction * fraction;
    float fractionCubed = fractionSquared * fraction;
    float oneMinusFraction = 1.0f - fraction;

    return float4(
        oneMinusFraction * oneMinusFraction * oneMinusFraction,
        mad(3.0f, fractionCubed, mad(-6.0f, fractionSquared, 4.0f)),
        mad(-3.0f, fractionCubed, mad(3.0f, fractionSquared + fraction, 1.0f)),
        fractionCubed) * 0.16666666;// (1.0f / 6.0f);
}

//adds the part of the 4x4 footprint that lies in one tile. Texels of the footprint that belong to another tile weigh
//nothing here and their reads are discarded.
float SampleStaticShadowBSplineTile(StaticShadowSampleContext context, int physicalTileIndex, int2 firstTexel, float4 weightX, float4 weightY, float4 offsetX, float4 offsetY)
{
    const float4 texelCenters = float4(0.5f, 1.5f, 2.5f, 3.5f);
    const float halfTile = kTileResolutionF * 0.5f;
    weightX *= (float4)(abs((float)firstTexel.x + (texelCenters - halfTile)) < halfTile);
    weightY *= (float4)(abs((float)firstTexel.y + (texelCenters - halfTile)) < halfTile);

    //unloaded tiles are lit.
    if (physicalTileIndex < 0)
        return dot(weightX, 1.0f) * dot(weightY, 1.0f);

    StaticShadowTileMetadata tile = LoadStaticShadowTileMetadataFromPhysicalTile(physicalTileIndex, context.depthSlopeLength, context.witnessNormalBias, context.slopeBiasScale);
    //signed on purpose: left of the first tile's first row the index is negative and has to round down to the word before it.
    int firstIndex = (int)tile.packedTileBase + firstTexel.y * (int)kTileResolution + firstTexel.x;
    bool startsInUpperHalf = (firstIndex & 1) != 0;
    float filteredVisibility = 0.0f;
    [unroll]
    for (uint row = 0u; row < 4u; ++row)
    {
        //two depths share a word, so four neighbours need two or three reads instead of four.
        int rowIndex = firstIndex + (int)(row * kTileResolution);
        uint word0 = StaticShadowDepthTileData[rowIndex >> 1];
        uint word1 = StaticShadowDepthTileData[(rowIndex >> 1) + 1];
        uint word2 = StaticShadowDepthTileData[(rowIndex + 3) >> 1];
        uint2 pairs = uint2(word0, word1);

        if (startsInUpperHalf)
            pairs = uint2((word0 >> 16u) | (word1 << 16u), (word1 >> 16u) | (word2 << 16u));

        uint4 depths = uint4(pairs.x & 0xffffu, pairs.x >> 16u, pairs.y & 0xffffu, pairs.y >> 16u);
        //on steep receivers the two products nearly cancel, so keep one dot per tap: summing them separately rounds differently.
        float4 slopeOffsets = float4(
            dot(float2(offsetX.x, offsetY[row]), context.depthSlope),
            dot(float2(offsetX.y, offsetY[row]), context.depthSlope),
            dot(float2(offsetX.z, offsetY[row]), context.depthSlope),
            dot(float2(offsetX.w, offsetY[row]), context.depthSlope));
        float4 slopeCorrection = clamp(slopeOffsets, -tile.maximumSlopeCorrection, tile.maximumSlopeCorrection);
        //on edge-on receivers the bias and the slope term reach the same limit, which can be thousands, and cancel. They are
        //added to each other first (and kept that way): added one by one to the depth difference they round it away.
        precise float4 biasAndSlope = tile.receiverBias + slopeCorrection;
        precise float4 depthDifferences = mad((float4)depths, tile.depthScale, tile.depthOffset) - context.receiverDepth;
        precise float4 comparedDepths = depthDifferences + biasAndSlope;
        float4 visibility = saturate(mad(comparedDepths, MATH_UINT16_MAX_VALUE, 2.0f));
        //0xffff marks an uncovered texel, which is always lit.
        visibility = select(depths == 0xffffu, 1.0f.xxxx, visibility);
        filteredVisibility = mad(dot(visibility, weightX), weightY[row], filteredVisibility);
    }

    return filteredVisibility;
}

float SampleStaticShadowVisibility_BSpline(StaticShadowSampleContext context)
{
    //a buffer lookup cannot use hardware bilinear filtering, so the 4x4 kernel is evaluated directly.
    float2 centeredPosition = context.receiverTexelPosition - 0.5f;
    float2 basePosition = floor(centeredPosition);
    float2 fraction = centeredPosition - basePosition;
    int2 firstTexel = int2(basePosition) - 1;
    float4 weightX = GetStaticShadowCubicBSplineWeights(fraction.x);
    float4 weightY = GetStaticShadowCubicBSplineWeights(fraction.y);
    float4 offsetX = (float4)(firstTexel.x + int4(0, 1, 2, 3)) + 0.5f - context.receiverTexelPosition.x;
    float4 offsetY = (float4)(firstTexel.y + int4(0, 1, 2, 3)) + 0.5f - context.receiverTexelPosition.y;
    float filteredVisibility = SampleStaticShadowBSplineTile(context, context.receiverPhysicalTileIndex, firstTexel, weightX, weightY, offsetX, offsetY);

    //the footprint reaches at most one tile over in each direction. One pass per extra tile, almost always none:
    //looking the tile up per tap instead made every wave with an edge pixel pay for 16 lookups.
    int2 neighbourTile = int2(firstTexel > int2(252, 252)) - int2(firstTexel < int2(0, 0));
    uint touchedTiles = (neighbourTile.x != 0 ? 1u : 0u) | (neighbourTile.y != 0 ? 2u : 0u);

    [loop]
    for (uint tilePass = 1u; tilePass <= touchedTiles; ++tilePass)
    {
        [branch]
        if ((tilePass & ~touchedTiles) == 0u)
        {
            int2 tileOffset = int2((tilePass & 1u) != 0u ? neighbourTile.x : 0, (tilePass & 2u) != 0u ? neighbourTile.y : 0);
            int2 tile = int2(floor(context.shadowUV)) + tileOffset;
            filteredVisibility += SampleStaticShadowBSplineTile(context, ResolveStaticShadowPhysicalTile(int2(tile.x, -tile.y)), firstTexel - tileOffset * (int)kTileResolution, weightX, weightY, offsetX, offsetY);
        }
    }

    return filteredVisibility;
}

//|||||||||||||||||||||||||| STATIC SHADOW CONTACT HARDENING ||||||||||||||||||||||||||

#if defined(STATIC_SHADOW_CONTACT_HARDENING)

struct StaticShadowContactScale
{
    float2 shadowUVPerCm;
    float shadowDepthPerCm;
};

// ScreenToShadowMatrix maps the reconstructed view-space position to this
// virtual shadowmap. Differentiate it with respect to view-space centimeters
// so a physical filter radius spans the correct number of texels.
StaticShadowContactScale GetStaticShadowContactScale(float2 shadowUV, float shadowW)
{
    float4 dx = mul(float4(View_ViewToClip[0][0], View_ViewToClip[0][1], 0.0f, 0.0f), ScreenToShadowMatrix);
    float4 dy = mul(float4(View_ViewToClip[1][0], View_ViewToClip[1][1], 0.0f, 0.0f), ScreenToShadowMatrix);
    float4 dz = mul(float4(View_ViewToClip[2][0], View_ViewToClip[2][1], 1.0f, 0.0f), ScreenToShadowMatrix);
    float safeW = (abs(shadowW) > 1.0e-6f) ? shadowW : ((shadowW < 0.0f) ? -1.0e-6f : 1.0e-6f);
    float2 uvDx = (dx.xy - shadowUV * dx.w) / safeW;
    float2 uvDy = (dy.xy - shadowUV * dy.w) / safeW;
    float2 uvDz = (dz.xy - shadowUV * dz.w) / safeW;

    StaticShadowContactScale scale;
    scale.shadowUVPerCm = max(float2(
        length(float3(uvDx.x, uvDy.x, uvDz.x)),
        length(float3(uvDx.y, uvDy.y, uvDz.y))), float2(1.0e-8f, 1.0e-8f));
    // The static comparison uses shadowPosition.z without dividing by w.
    scale.shadowDepthPerCm = max(length(float3(dx.z, dy.z, dz.z)), 1.0e-8f);
    return scale;
}

float2 StaticShadowContactDiskSample(uint sampleIndex, uint sampleCount)
{
    float radius = sqrt((float(sampleIndex) + 0.5f) / float(sampleCount));
    float angle = float(sampleIndex) * 2.39996323f;
    float sine, cosine;
    sincos(angle, sine, cosine);
    return radius * float2(cosine, sine);
}

float2 StaticShadowContactRotate(float2 diskSample, float sine, float cosine)
{
    return float2(cosine * diskSample.x - sine * diskSample.y,
                  sine * diskSample.x + cosine * diskSample.y);
}

// Blocker search must read depth, not visibility. Decode each sample using
// its own physical tile's range, then apply exactly the bias and receiver-plane
// correction used by the ordinary static-shadow comparison. A missing tile or
// the 0xffff uncovered sentinel contains no blocker.
bool SampleStaticShadowCorrectedDepth(StaticShadowSampleContext context, float2 sampleOffsetTexels, out float correctedDepth)
{
    correctedDepth = 0.0f;
    float2 sampleShadowUV = mad(sampleOffsetTexels, kInvTileResolution, context.shadowUV);
    float2 tileFloor = floor(sampleShadowUV);
    int2 tileCoord = int2((int)tileFloor.x, (int)-tileFloor.y);
    int physicalTileIndex = ResolveStaticShadowPhysicalTile(tileCoord);

    if (physicalTileIndex < 0)
        return false;

    uint2 texelCoord = (uint2)floor(frac(sampleShadowUV) * kTileResolutionF);
    uint packedTexelIndex = ((uint)physicalTileIndex << 16u) | (texelCoord.y << 8u) | texelCoord.x;
    uint packedDepths = StaticShadowDepthTileData[packedTexelIndex >> 1u];
    uint quantizedDepth = (packedDepths >> ((packedTexelIndex & 1u) << 4u)) & 0xffffu;

    if (quantizedDepth == 0xffffu)
        return false;

    float2 depthRange = StaticShadowDepthRanges[physicalTileIndex];
    float maximumSlopeCorrection = 10.0f * rcp(max(abs(depthRange.y), 1.0e-20f));
    float receiverBias = context.witnessNormalBias
        + max(depthRange.y, 0.0f) * MATH_UINT16_INV_MAX_VALUE * STATIC_SHADOW_QUANTIZATION_BIAS_SCALE
        + min(context.depthSlopeLength, maximumSlopeCorrection) * context.slopeBiasScale;

    // The point lookup selects the texel center, including across tile edges.
    float2 selectedCenterOffset = floor(context.receiverTexelPosition + sampleOffsetTexels)
                                + 0.5f - context.receiverTexelPosition;
    float slopeOffset = dot(selectedCenterOffset, context.depthSlope);
    float decodedDepth = mad((float)quantizedDepth, depthRange.y * MATH_UINT16_INV_MAX_VALUE, depthRange.x);
    correctedDepth = decodedDepth + receiverBias
                   + clamp(slopeOffset, -maximumSlopeCorrection, maximumSlopeCorrection);
    return true;
}

// Taps inside the receiver's own tile: the tile lookup, residency test and depth range are loaded once per receiver
// (StaticShadowTileMetadata), so a tap costs one packed-depth read. 0xffff marks an uncovered texel.
uint LoadStaticShadowQuantizedDepth(StaticShadowTileMetadata tile, uint2 texelCoord)
{
    uint packedTexelIndex = tile.packedTileBase | (texelCoord.y << 8u) | texelCoord.x;
    uint packedDepths = StaticShadowDepthTileData[packedTexelIndex >> 1u];
    return (packedDepths >> ((packedTexelIndex & 1u) << 4u)) & 0xffffu;
}

float DecodeStaticShadowCorrectedDepth(StaticShadowTileMetadata tile, StaticShadowSampleContext context, uint2 texelCoord, uint quantizedDepth)
{
    float slopeOffset = dot((float2)texelCoord + 0.5f - context.receiverTexelPosition, context.depthSlope);

    return mad((float)quantizedDepth, tile.depthScale, tile.depthOffset) + tile.receiverBias
         + clamp(slopeOffset, -tile.maximumSlopeCorrection, tile.maximumSlopeCorrection);
}

float SampleStaticShadowVisibility_ContactHardening(StaticShadowSampleContext context, float shadowW, float2 random)
{
    StaticShadowContactScale scale = GetStaticShadowContactScale(context.shadowUV, shadowW);
    float2 texelsPerCm = scale.shadowUVPerCm * kTileResolutionF;
    float minimumTexelsPerCm = max(min(texelsPerCm.x, texelsPerCm.y), 1.0e-6f);
    float minimumRadiusCm = max(STATIC_SHADOW_CONTACT_HARDENING_MIN_FILTER_RADIUS_CM,
                                STATIC_SHADOW_CONTACT_HARDENING_MIN_FILTER_RADIUS_TEXELS / minimumTexelsPerCm);
    float maximumRadiusCm = max(STATIC_SHADOW_CONTACT_HARDENING_MAX_FILTER_RADIUS_CM, minimumRadiusCm);
    float searchRadiusCm = max(STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SEARCH_RADIUS_CM, maximumRadiusCm);
    float2 searchRadiusTexels = searchRadiusCm * texelsPerCm;
    float blockerBias = STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_BIAS_CM * scale.shadowDepthPerCm;
    float blockerSoftness = max(STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SOFTNESS_CM * scale.shadowDepthPerCm,
                                1.0f / 65535.0f);

    float rotationAngle = random.x * 6.283185307f;
    float rotationSine, rotationCosine;
    sincos(rotationAngle, rotationSine, rotationCosine);

    float blockerDepthSum = 0.0f;
    float blockerWeightSum = 0.0f;

    // Neither disk reaches farther than the search radius (it is at least the maximum filter radius), plus half a texel of
    // jitter for the filter. When that box stays inside the receiver's 256x256 tile, both loops share one tile lookup.
    float2 maximumOffsetTexels = searchRadiusTexels + 0.5f;
    bool diskInsideReceiverTile = all(context.receiverTexelPosition - maximumOffsetTexels >= 0.0f) &&
                                  all(context.receiverTexelPosition + maximumOffsetTexels < kTileResolutionF);
    StaticShadowTileMetadata receiverTile = (StaticShadowTileMetadata)0;

    if (diskInsideReceiverTile)
    {
        receiverTile = LoadStaticShadowTileMetadataFromPhysicalTile(context.receiverPhysicalTileIndex,
            context.depthSlopeLength, context.witnessNormalBias, context.slopeBiasScale);

        //an unloaded tile holds no blockers and every tap in it counts as lit.
        if (receiverTile.valid == 0u)
            return 1.0f;
    }

    [branch]
    if (diskInsideReceiverTile)
    {
        uint2 blockerTexels[STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES];
        uint blockerDepths[STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES];

        //all reads first, so they are in flight together.
        [unroll]
        for (uint fetchIndex = 0u; fetchIndex < STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES; ++fetchIndex)
        {
            float2 disk = StaticShadowContactRotate(
                StaticShadowContactDiskSample(fetchIndex, STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES),
                rotationSine, rotationCosine);

            blockerTexels[fetchIndex] = (uint2)(context.receiverTexelPosition + disk * searchRadiusTexels);
            blockerDepths[fetchIndex] = LoadStaticShadowQuantizedDepth(receiverTile, blockerTexels[fetchIndex]);
        }

        [unroll]
        for (uint sampleIndex = 0u; sampleIndex < STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES; ++sampleIndex)
        {
            float correctedDepth = DecodeStaticShadowCorrectedDepth(receiverTile, context, blockerTexels[sampleIndex], blockerDepths[sampleIndex]);
            float blockerWeight = saturate((context.receiverDepth - correctedDepth - blockerBias) / blockerSoftness);
            blockerWeight = blockerWeight * blockerWeight * (3.0f - 2.0f * blockerWeight);
            blockerWeight = blockerDepths[sampleIndex] == 0xffffu ? 0.0f : blockerWeight;

            blockerDepthSum += correctedDepth * blockerWeight;
            blockerWeightSum += blockerWeight;
        }
    }
    else
    {
        [unroll]
        for (uint sampleIndex = 0u; sampleIndex < STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES; ++sampleIndex)
        {
            float2 disk = StaticShadowContactRotate(
                StaticShadowContactDiskSample(sampleIndex, STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES),
                rotationSine, rotationCosine);
            float correctedDepth;
            bool hasDepth = SampleStaticShadowCorrectedDepth(context, disk * searchRadiusTexels, correctedDepth);

            if (hasDepth)
            {
                float blockerDelta = context.receiverDepth - correctedDepth;
                float blockerWeight = saturate((blockerDelta - blockerBias) / blockerSoftness);
                blockerWeight = blockerWeight * blockerWeight * (3.0f - 2.0f * blockerWeight);
                blockerDepthSum += correctedDepth * blockerWeight;
                blockerWeightSum += blockerWeight;
            }
        }
    }

    float filterRadiusCm = minimumRadiusCm;

    if (blockerWeightSum > 1.0e-5f)
    {
        float averageBlockerDepth = blockerDepthSum / blockerWeightSum;
        float blockerSeparationCm = max(context.receiverDepth - averageBlockerDepth, 0.0f) / scale.shadowDepthPerCm;
        float penumbraRadiusCm = clamp(
            STATIC_SHADOW_CONTACT_HARDENING_ANGULAR_RADIUS * blockerSeparationCm,
            minimumRadiusCm, maximumRadiusCm);
        float coverage = saturate(blockerWeightSum / float(STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES)
                                * STATIC_SHADOW_CONTACT_HARDENING_BLOCKER_COVERAGE_GAIN);
        coverage = coverage * coverage * (3.0f - 2.0f * coverage);
        filterRadiusCm = lerp(minimumRadiusCm, penumbraRadiusCm, coverage);
    }

    float2 filterRadiusTexels = filterRadiusCm * texelsPerCm;
    float visibility = 0.0f;

    [branch]
    if (diskInsideReceiverTile)
    {
        uint2 filterTexels[STATIC_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES];
        uint filterDepths[STATIC_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES];

        [unroll]
        for (uint fetchIndex = 0u; fetchIndex < STATIC_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES; ++fetchIndex)
        {
            float2 disk = StaticShadowContactRotate(
                StaticShadowContactDiskSample(fetchIndex, STATIC_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES),
                rotationSine, rotationCosine);
            float2 subTexelJitter = frac(random.yx + float(fetchIndex) * float2(0.754877666f, 0.569840296f)) - 0.5f;

            filterTexels[fetchIndex] = (uint2)(context.receiverTexelPosition + disk * filterRadiusTexels + subTexelJitter);
            filterDepths[fetchIndex] = LoadStaticShadowQuantizedDepth(receiverTile, filterTexels[fetchIndex]);
        }

        [unroll]
        for (uint sampleIndex = 0u; sampleIndex < STATIC_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES; ++sampleIndex)
        {
            //the same comparison as SampleLoadedStaticShadowTile; uncovered texels are lit.
            float correctedDepth = DecodeStaticShadowCorrectedDepth(receiverTile, context, filterTexels[sampleIndex], filterDepths[sampleIndex]);
            float lit = saturate(mad(correctedDepth - context.receiverDepth, MATH_UINT16_MAX_VALUE, 2.0f));
            visibility += filterDepths[sampleIndex] == 0xffffu ? 1.0f : lit;
        }
    }
    else
    {
        [unroll]
        for (uint sampleIndex = 0u; sampleIndex < STATIC_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES; ++sampleIndex)
        {
            float2 disk = StaticShadowContactRotate(
                StaticShadowContactDiskSample(sampleIndex, STATIC_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES),
                rotationSine, rotationCosine);
            float2 subTexelJitter = frac(random.yx + float(sampleIndex)
                                       * float2(0.754877666f, 0.569840296f)) - 0.5f;
            float2 sampleOffsetTexels = disk * filterRadiusTexels + subTexelJitter;
            float2 selectedCenterOffset = floor(context.receiverTexelPosition + sampleOffsetTexels)
                                        + 0.5f - context.receiverTexelPosition;
            float slopeOffset = dot(selectedCenterOffset, context.depthSlope);

            // One packed-depth lookup per stochastic filter tap. The general path
            // resolves tile boundaries and treats unloaded or uncovered texels as lit.
            visibility += SampleStaticShadowVisibilityGeneral(context, sampleOffsetTexels, slopeOffset);
        }
    }

    return visibility / float(STATIC_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES);
}

#endif

//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

float4 main(PixelShaderInput input) : SV_Target0
{
	float finalVisibility = 1.0f;

	float2 vector_pixelPosition = input.SVPosition.xy;
	int2 vector_pixelPositionInt = (int2)vector_pixelPosition;

	float deviceZ = SceneTexturesStruct_SceneDepthTexture.Load(int3(vector_pixelPositionInt, 0)).x;

	//FIX: for the normal biasing we use DDX/DDY for a quick normal approximation since we don't have the GBuffer Normals passed to us
	//however this created issues with pixels bordering the sky creating a black/grey outline 
	//if it contains both geometry and reverse-Z clear depth, the receiver-plane slope is undefined across that silhouette and must not drive per-tap correction.
	#if defined(STATIC_SHADOW_SKY_DERIVATIVE_FIX)
		//read the same 2x2 quad from which ddx/ddy are formed. 
		//if it contains both geometry and reverse-Z clear depth, the receiver-plane slope is undefined across that silhouette and must not drive per-tap correction.
		float quadMinimumDeviceZ = min(min(QuadReadLaneAt(deviceZ, 0), QuadReadLaneAt(deviceZ, 1)), min(QuadReadLaneAt(deviceZ, 2), QuadReadLaneAt(deviceZ, 3)));
		float quadMaximumDeviceZ = max(max(QuadReadLaneAt(deviceZ, 0), QuadReadLaneAt(deviceZ, 1)), max(QuadReadLaneAt(deviceZ, 2), QuadReadLaneAt(deviceZ, 3)));
		bool receiverQuadCrossesSky = quadMinimumDeviceZ <= 0.0f && quadMaximumDeviceZ > 0.0f;

		if (deviceZ <= 0.0f)
			return 1.0f.xxxx;
	#endif

	float worldZ = DeviceDepthToWorldDepth(deviceZ, View_InvDeviceZToWorldZTransform);
	float2 viewPixel = vector_pixelPosition - View_ViewRectMin.xy;
	float2 screenPosition = mad(viewPixel, float2(2.0f * View_ViewSizeAndInvSize.z, -2.0f * View_ViewSizeAndInvSize.w), float2(-1.0f, 1.0f));

	#if defined(ENABLE_CONTACT_SHADOWS)
		//only contact shadows and the legacy world-normal bias require this reconstruction. 
		//the fast static path derives its angular factors from the shadow-space receiver plane below.
		float zScale = (View_ViewToClip[3].w < 1.0f) ? worldZ : 1.0f;
		float3 vector_worldPosition =
			(zScale * screenPosition.x) * View_ScreenToWorld[0].xyz +
			(zScale * screenPosition.y) * View_ScreenToWorld[1].xyz +
			worldZ * View_ScreenToWorld[2].xyz +
			View_ScreenToWorld[3].xyz;
		float3 vector_worldNormal = ReconstructNormalFromPosition(vector_worldPosition + View_PreViewTranslation);
	#endif

	//|||||||||||||||||||||||||||||||||| RANDOM ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| RANDOM ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| RANDOM ||||||||||||||||||||||||||||||||||

	//avoid even requesting a random source when the only enabled consumer is the deterministic static-shadow filter.
	//contact shadows remain stochastic.
	#if defined(ENABLE_CONTACT_SHADOWS) || (defined(SAMPLE_STATIC_SHADOWMAPS) && (defined(STATIC_SHADOW_CONTACT_HARDENING) || (!defined(STATIC_SHADOW_BILINEAR) && !defined(STATIC_SHADOW_BSPLINE))))
		#if defined(RANDOM_WHITE_NOISE)
			#if defined(RANDOM_ANIMATE_NOISE)
				float2 random = float2(
					GenerateHashedRandomFloat(int4(vector_pixelPositionInt, View_StateFrameIndex, 214135)), 
					GenerateHashedRandomFloat(int4(vector_pixelPositionInt, View_StateFrameIndex, 127331)));
			#else
				float2 random = float2(
					GenerateHashedRandomFloat(int3(vector_pixelPositionInt, 214135)), 
					GenerateHashedRandomFloat(int3(vector_pixelPositionInt, 127331)));
			#endif
		#elif defined(RANDOM_BLUE_NOISE)
			#if defined(RANDOM_ANIMATE_NOISE)
				float2 random = SpatiotemporalBlueNoise(View_SpatiotemporalBlueNoiseVolumeTexture, vector_pixelPositionInt, View_StateFrameIndex).xy;
			#else
				float2 random = SpatiotemporalBlueNoise(View_SpatiotemporalBlueNoiseVolumeTexture, vector_pixelPositionInt).xy;
			#endif
		#elif defined(RANDOM_INTERLEAVED_GRADIENT_NOISE)
			#if defined(RANDOM_ANIMATE_NOISE)
				float2 random = float2(
					InterleavedGradientNoise(vector_pixelPositionInt, View_StateFrameIndex),
					InterleavedGradientNoise(vector_pixelPositionInt, View_StateFrameIndex + 1));
			#else
				float2 random = float2(
					InterleavedGradientNoise(vector_pixelPositionInt, 0),
					InterleavedGradientNoise(vector_pixelPositionInt, 1));
			#endif
		#else
			float2 random = float2(1.0f, 1.0f);
		#endif
	#else
		float2 random = 0.0f.xx;
	#endif

	//|||||||||||||||||||||||||||||||||| CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| CONTACT SHADOWS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| CONTACT SHADOWS ||||||||||||||||||||||||||||||||||

	#if defined(ENABLE_CONTACT_SHADOWS)
        float contactShadow = CalculateContactShadows(
            vector_pixelPositionInt, 
            vector_worldPosition,
            vector_worldNormal, 
            View_DirectionalLightDirection, 
            deviceZ, 
            random.x);

		finalVisibility *= contactShadow;
	#endif

	//|||||||||||||||||||||||||||||||||| STATIC SHADOWS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| STATIC SHADOWS ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| STATIC SHADOWS ||||||||||||||||||||||||||||||||||

	#if defined(SAMPLE_STATIC_SHADOWMAPS)
		float4 shadowPosition = mul(float4(screenPosition * worldZ, worldZ, 1.0f), ScreenToShadowMatrix);
		float2 shadowUV = shadowPosition.xy / shadowPosition.w;
		float receiverDepth = shadowPosition.z;

		float2 receiverTileFloor = floor(shadowUV);
		int2 initialTileCoord = int2((int)receiverTileFloor.x, (int)-receiverTileFloor.y);
		int2 tileRangeMin = StaticShadowDepthTileRange.xy;
		int2 tileRangeMax = StaticShadowDepthTileRange.zw;

		if (any(initialTileCoord < tileRangeMin) || any(initialTileCoord >= tileRangeMax))
			return finalVisibility.xxxx;

		//surface normal in (shadow U, shadow V, shadow depth) space.
		//the explicit form exposes three fused multiply-adds to the compiler.
		float2 shadowDx = ddx_fine(shadowUV);
		float2 shadowDy = ddy_fine(shadowUV);
		float receiverDx = ddx_fine(receiverDepth);
		float receiverDy = ddy_fine(receiverDepth);
		float3 shadowNormal = float3(
			mad(shadowDx.y, receiverDy, -receiverDx * shadowDy.y),
			mad(receiverDx, shadowDy.x, -shadowDx.x * receiverDy),
			mad(shadowDx.x, shadowDy.y, -shadowDx.y * shadowDy.x));

		#if defined(STATIC_SHADOW_SKY_DERIVATIVE_FIX)
			//the center receiver remains valid. 
			//only discard the cross-silhouette gradient so B-spline/PCF taps cannot receive saturated signed offsets.
			if (receiverQuadCrossesSky)
				shadowNormal = float3(0.0f, 0.0f, 1.0f);
		#endif

		float2 absShadowNormalXY = abs(shadowNormal.xy);
		float normalDenominator = max(abs(shadowNormal.z), max(absShadowNormalXY.x, absShadowNormalXY.y) * 0.1f);

		float normalSign = (shadowNormal.z < 0.0f) ? -1.0f : 1.0f;
		float2 depthSlope = shadowNormal.xy * (normalSign * rcp(normalDenominator)) * kTileResolutionF;
		float2 absoluteDepthSlope = abs(depthSlope);
		float slopeMajor = max(absoluteDepthSlope.x, absoluteDepthSlope.y);
		float slopeMinor = min(absoluteDepthSlope.x, absoluteDepthSlope.y);
		float depthSlopeLength = mad(slopeMinor, 0.375f, slopeMajor);

		//depthSlopeLength is depth change per texel. 
		//dividing by the tile resolution recovers the receiver-plane tangent in shadow space.
		//sin(alpha) then follows from tan(alpha) with one reciprocal square root, while the slope term is the same tangent capped at two.
		float witnessTangent = depthSlopeLength * kInvTileResolution;
		float witnessSine = witnessTangent * rsqrt(mad(witnessTangent, witnessTangent, 1.0f));
		float2 witnessShadowOffsets = float2(witnessSine, min(2.0f, witnessTangent));

		//apply the shared angular bias in the same light-space depth units as the decoded virtual-shadow depth.
		//per-tap terms are added in the helper.
		float baseReceiverBias = ShadowReceiverBias * STATIC_SHADOW_RECEIVER_BIAS_SCALE;
		float witnessNormalBias = baseReceiverBias * witnessShadowOffsets.x * STATIC_SHADOW_WITNESS_NORMAL_BIAS_SCALE;
		float witnessSlopeBiasScale = witnessShadowOffsets.y * STATIC_SHADOW_WITNESS_SLOPE_BIAS_SCALE;

		StaticShadowSampleContext staticShadowContext;
		staticShadowContext.shadowUV = shadowUV;
		staticShadowContext.receiverTexelPosition = (shadowUV - receiverTileFloor) * kTileResolutionF;
		staticShadowContext.depthSlope = depthSlope;
		staticShadowContext.receiverDepth = receiverDepth;
		staticShadowContext.depthSlopeLength = depthSlopeLength;
		staticShadowContext.witnessNormalBias = witnessNormalBias;
		staticShadowContext.slopeBiasScale = STATIC_SHADOW_SLOPE_BIAS_SCALE + witnessSlopeBiasScale;
		staticShadowContext.receiverPhysicalTileIndex = ResolveStaticShadowPhysicalTileInRange(initialTileCoord);

		#if defined(STATIC_SHADOW_CONTACT_HARDENING)
			float staticShadowVisibility = SampleStaticShadowVisibility_ContactHardening(staticShadowContext, shadowPosition.w, random);
		#elif defined(STATIC_SHADOW_BILINEAR)
			float staticShadowVisibility = SampleStaticShadowVisibility_Bilinear(staticShadowContext, 0.0f.xx);
		#elif defined(STATIC_SHADOW_BSPLINE)
			float staticShadowVisibility = SampleStaticShadowVisibility_BSpline(staticShadowContext);
		#else
			float staticShadowVisibility = CalculateJitteredStaticShadowVisibility(staticShadowContext, shadowNormal, random);
		#endif

		finalVisibility *= staticShadowVisibility;
	#endif

	return finalVisibility.xxxx;
}
