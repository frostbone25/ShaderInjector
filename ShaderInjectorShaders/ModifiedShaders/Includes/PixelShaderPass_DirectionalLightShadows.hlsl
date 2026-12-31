//DirectionalLightShadows.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//RENDERDOC TIMING NOTES (3840x2160):
// - CASCADED_SHADOW_STOHASTIC_DEFAULT: ~0.113ms
// - CASCADED_SHADOW_STOHASTIC_CHEAP: ~0.071ms (~37% faster)
// - CASCADED_SHADOW_BILINEAR_CHEAP: ~0.075ms (~33% faster)
// - CASCADED_SHADOW_PCF4X4: ~0.113ms (same cost)

//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||

//this changes the blending operation from the default game CSM shadows
//where the original dynamic cascaded shadow maps would essentially "overwrite" the underlying static shadowmaps since they are more "accurate"
//this works just fine for the most part, however there are some situations where the static shadowmaps actually feature shadows from objects
//yet in the dynamic cascaded shadowmap these shadows would vanish when we got close enough with the dynamic cascaded shadowmaps (those objects were excluded from the dynamic shadowmap)
//this changes the behavior so the static shadowmaps are always present even when close to camera to preserve those large scale occlusions
//this does mean some of the quality/biasing issues of the static shadowmaps become much more visible, and potentially over-occlusion but overall much better

//in the original game the detailed shadows near you "overwrite" the static shadows (the ones that are baked for the whole world)
//this works fine for the most part, but some shadows just vanish when you get close to them
//so this keeps the static shadows around even when you're close
//NOTE: static shadows are less precise, so a few places can get too dark, but overall much better
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define PRESERVE_STATIC_SHADOWMAPS

//the far (last) cascade's distance fade-out as a fraction of its depth range (UE ShadowDistanceFadeoutFraction, default 0.1).

//(PRESERVE_STATIC_SHADOWMAPS ONLY)
//how gradually the detailed shadows fade out at their max distance (0.1 = over the last 10%)
//HIGHER VALUES: longer, softer fade
//LOWER VALUES: shorter fade
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define PRESERVE_STATIC_SHADOWMAPS_FAR_FADEOUT_FRACTION 0.1

//the near cascade's fade region as a fraction of its depth range (UE CascadeTransitionFraction, default 0.1).

//(PRESERVE_STATIC_SHADOWMAPS ONLY)
//how gradually the near cascade blends into the next one (0.1 = over the last 10%)
//HIGHER VALUES: longer, softer blend
//LOWER VALUES: shorter blend
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Static Shadow Maps
#define PRESERVE_STATIC_SHADOWMAPS_CASCADE_TRANSITION_FRACTION 0.1

//(GAME DEFAULT) 16-taps blended together in a PCF4X4 like way using jittering/noise

//(GAME DEFAULT) soft shadow edges that are made with jittering/noise, can look grainy
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
// [CONFIG ENUM]: Cascaded Shadow Map Filtering Type
// #define CASCADED_SHADOW_STOHASTIC_DEFAULT

//1-tap bilinear-like using jittering/noise, very cheap

//very cheap, only takes a single noisy sample per pixel, so shadow edges are grainy
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
// [CONFIG ENUM]: Cascaded Shadow Map Filtering Type
// #define CASCADED_SHADOW_STOHASTIC_CHEAP

//4-tap bilinear with no noise/jitter. Very stable, and cheaper than the game default but pixelation is quite visible

//cheap filter with no noise/jitter
//very stable, but the pixelation of the shadows is quite visible
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
// [CONFIG ENUM]: Cascaded Shadow Map Filtering Type
// #define CASCADED_SHADOW_BILINEAR_CHEAP

//16-tap PCF4X4 with no jittering/noise. Stable, costs the same as the default but much cleaner

//clean filter with no noise/jitter
//stable, costs the same as the default but much cleaner
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
// [CONFIG ENUM]: Cascaded Shadow Map Filtering Type
// #define CASCADED_SHADOW_PCF4X4

//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT HARDENING FILTERING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT HARDENING FILTERING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - CONTACT HARDENING FILTERING ||||||||||||||||||||||||||||||||||

//directional-light PCSS-style contact hardening.
//comment out this single switch to restore the selected legacy sampling mode below.

//realistic shadow softness, so sharp where an object touches the ground and softer the farther away it is (just like sunlight does in real life)
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
// [CONFIG ENUM]: Cascaded Shadow Map Filtering Type
#define CASCADED_SHADOW_CONTACT_HARDENING

//UE world units (centimeters): the radius is converted through this draw's shadow transform, so every cascade covers the same physical penumbra.
//light angular radius controls how quickly shadows soften with blocker gap.
//search and filter radii cap cost and softness; counts control texture work.

//(CASCADED_SHADOW_CONTACT_HARDENING ONLY)
//how big the sun is, which controls how quickly shadows get softer with distance
//HIGHER VALUES: softer shadows
//LOWER VALUES: sharper shadows
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_ANGULAR_RADIUS 0.0225

//(CASCADED_SHADOW_CONTACT_HARDENING ONLY)
//how far around each point we look for things that cast a shadow, in centimeters
//NOTE: only matters when it's bigger than CASCADED_SHADOW_CONTACT_HARDENING_MAX_FILTER_RADIUS_CM
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SEARCH_RADIUS_CM 32.0

//(CASCADED_SHADOW_CONTACT_HARDENING ONLY)
//the softest a shadow edge can get, in centimeters
//HIGHER VALUES: really soft shadows from tall objects, but more noise
//LOWER VALUES: shadows stay sharper
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_MAX_FILTER_RADIUS_CM 128.0

//(CASCADED_SHADOW_CONTACT_HARDENING ONLY)
//the sharpest a shadow edge can get, in centimeters
//HIGHER VALUES: softer edges, hides the pixelation
//LOWER VALUES: sharper edges, but you can start to see pixelation
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_MIN_FILTER_RADIUS_CM 5.0

//optional raster floor.
//keep at zero for equal world-space softness across cascades, and increase only if the coarsest map needs extra antialiasing.

//(CASCADED_SHADOW_CONTACT_HARDENING ONLY)
//extra minimum softness, in pixels of the shadow map (0 = off)
//leave it at 0, and only increase it if shadows in the distance look pixelated
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_MIN_FILTER_RADIUS_TEXELS 0.0

//(CASCADED_SHADOW_CONTACT_HARDENING ONLY)
//small bias (in centimeters) so a surface doesn't count as casting a shadow onto itself
//HIGHER VALUES: less false shadows, but softness can be off close to objects
//LOWER VALUES: more precise, but surfaces can shadow themselves
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_BIAS_CM 0.5

//(CASCADED_SHADOW_CONTACT_HARDENING ONLY)
//how gradually something starts to count as casting a shadow, in centimeters
//HIGHER VALUES: smoother change from sharp to soft
//LOWER VALUES: more sudden change
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SOFTNESS_CM 3.0

//(CASCADED_SHADOW_CONTACT_HARDENING ONLY)
//how quickly we get to full softness at the outer edge of a shadow
//HIGHER VALUES: full softness sooner
//LOWER VALUES: shadow edges stay sharper
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_COVERAGE_GAIN 2.0

//(CASCADED_SHADOW_CONTACT_HARDENING ONLY)
//how many samples are used to figure out how soft a shadow should be
//HIGHER VALUES: cleaner, but slower
//LOWER VALUES: faster, but more noise
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES 8

//(CASCADED_SHADOW_CONTACT_HARDENING ONLY)
//how many samples are used for the soft shadow edge itself
//HIGHER VALUES: smoother edges with less noise, but slower
//LOWER VALUES: faster, but more noise
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES 8

// The witness bias below grows with depth slope per shadow texel. The second
// cascade's texels cover much more world space, which can over-bias its
// receiver and make that side of the split visibly lighter. Cap only that
// cascade's contact-hardening witness bias in physical centimeters.

//(CASCADED_SHADOW_CONTACT_HARDENING AND CASCADED_SHADOW_WITNESS_BIAS ONLY)
//limits the shadow bias in the farther cascade, so it doesn't look brighter than the one closer to you
//OFF: you can see a line where the two cascades meet
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_FAR_WITNESS_BIAS_CAP

//(CASCADED_SHADOW_CONTACT_HARDENING_FAR_WITNESS_BIAS_CAP ONLY)
//the most shadow bias that is allowed in the farther cascade, in centimeters
//HIGHER VALUES: less false shadows, but shadows in the distance can look too bright
//LOWER VALUES: fuller shadows in the distance, but you can get acne (dark patterns on surfaces)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_FAR_WITNESS_BIAS_MAX_CM 12.0

//the blocker search only decides how WIDE the penumbra is, and neighbouring pixels search nearly the same disk.
//each pixel of a 2x2 quad takes a different quarter of the blocker samples and the quad shares the sums, so every pixel still
//uses all of the configured samples for a quarter of the texture work. quads that cross a depth edge search on their own.

//(CASCADED_SHADOW_CONTACT_HARDENING ONLY)
//OPTIMIZATION: neighboring pixels split part of the work, looks the same (recommend leaving this on)
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_QUAD_BLOCKER_SEARCH

//when the penumbra only covers a few shadow texels, the random filter taps keep hitting the same texels over and over.
//gather each of those texels once and weight it by how often the taps would have hit it, which is the noise-free average of
//the same filter. it is only used when it takes fewer texture lookups than the configured filter samples.
//below 16 filter samples the plain taps are cheaper, so it is not compiled in.

//(CASCADED_SHADOW_CONTACT_HARDENING ONLY)
//OPTIMIZATION: small shadow edges are done without noise, and with less texture samples
//NOTE: only does something with 16 or more filter samples
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_CONTACT_HARDENING_GATHER_SMALL_FILTERS

//|||||||||||||||||||||||||||||||||| CONFIGURATION - BIAS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - BIAS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - BIAS ||||||||||||||||||||||||||||||||||

//stops surfaces from casting false shadows onto themselves, aka shadow acne (dark stripes or dots)
//OFF: you can get stripes on slopes
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_WITNESS_BIAS

//(CASCADED_SHADOW_WITNESS_BIAS ONLY)
//how strong that bias is
//HIGHER VALUES: reduced acne, but shadows can appear less grounded
//LOWER VALUES: keeps shadows grounded, but potentially more acne
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_WITNESS_BIAS_SCALE 2.0

//(CASCADED_SHADOW_WITNESS_BIAS ONLY)
//limit for that bias, so shadows don't just disappear on steep slopes
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define CASCADED_SHADOW_WITNESS_BIAS_MAX 0.01

//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||

//this changes the noise pattern every frame, which with Temporal Anti-Aliasing (or DLSS or anything related) you want to do
//that way samples change every frame and results get blended together over time for a better final appearance (recommend leaving this on)
//OFF: the noise stands still, and stays visible
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define RANDOM_ANIMATE_NOISE

//pure random noise pattern (looks the noisiest)
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
// #define RANDOM_WHITE_NOISE

//random noise pattern that has better distribution than white noise, so it looks finer and smoother
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
#define RANDOM_BLUE_NOISE

//more deterministic (less random) noise pattern, works really well with TAA but you can sometimes see the pattern
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Cascaded Shadow Maps
// #define RANDOM_INTERLEAVED_GRADIENT_NOISE

//|||||||||||||||||||||||||||||||||| MACRO HELPERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MACRO HELPERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MACRO HELPERS ||||||||||||||||||||||||||||||||||
//DONT TOUCH THIS!

#if defined(GLOBAL_MODE_TIME_OF_DAY)
	//static shadowmaps in global time of day get replaced with a large scale contact shadows setup for it so we can get some semblance of dynamic shadowing
    //problem is that it looks like garbage up close when we have the preserve static shadowmaps upclose, so we need to force this off so that way we priortize the dynamic CSM shadowmaps
	//[NO CONFIG]
	#undef PRESERVE_STATIC_SHADOWMAPS
#endif

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointClampedSampler : register(s0, space0);

Texture3D<float4> View_SpatiotemporalBlueNoiseVolumeTexture : register(t0, space0);
Texture2D<float4> SceneTexturesStruct_SceneDepthTexture     : register(t1, space0);
Texture2D<float4> ShadowDepthTexture                         : register(t2, space0);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//NOTE TO SELF: these global cbuffers are pretty unique for basically all shaders, so these need to remain locally defined
cbuffer _Globals : register(b0) 
{
	float3 SoftTransitionScale : packoffset(c0.x);
	float4 ShadowBufferSize : packoffset(c1.x);
	float4x4 ShadowViewProjectionMatrices : packoffset(c2.x);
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
struct PixelInput
{
    noperspective float4 Position : SV_Position;
};

//|||||||||||||||||||||||||||||||||| SHADOW ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SHADOW ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SHADOW ||||||||||||||||||||||||||||||||||

float2 ComputeBlueNoiseJitter(float2 direction, float2 noise)
{
    float centeredNoiseY = noise.y - 0.5f;
    float2 rotatedNoise = float2(direction.x * noise.x + direction.y * centeredNoiseY, direction.y * noise.x + direction.x * centeredNoiseY);
    return ShadowSharpen * rotatedNoise + 0.5f * direction;
}

//D3D GatherRed component order is:
// x = lower-left, 
// y = lower-right
// z = upper-right
// w = upper-left
//construct the receiver-plane correction in that same component order.
float4 ComputeGatherCorrections(float2 upperLeftOffset, float2 receiverDepthSlope, float constantDepthBias, float maximumSlopeCorrection)
{
    float upperLeftCorrection = dot(upperLeftOffset, receiverDepthSlope) + constantDepthBias;
    float4 corrections = upperLeftCorrection + float4(receiverDepthSlope.y, receiverDepthSlope.x + receiverDepthSlope.y, receiverDepthSlope.x, 0.0f);

    return sign(corrections) * min(abs(corrections), maximumSlopeCorrection);
}

float4 CompareGatheredDepths(float4 shadowDepths, float4 receiverCorrections, float receiverDepth)
{
    return saturate((shadowDepths + MATH_UINT16_INV_MAX_VALUE - receiverDepth + receiverCorrections) * MATH_UINT16_MAX_VALUE + 1.0f);
}

float ApplyCascadedShadowWitnessBias(float receiverDepth, float2 receiverDepthSlope)
{

#if defined(CASCADED_SHADOW_WITNESS_BIAS)
    float fractionalSamplingError = CASCADED_SHADOW_WITNESS_BIAS_SCALE * dot(abs(receiverDepthSlope), float2(1.0f, 1.0f));
    receiverDepth -= min(fractionalSamplingError, CASCADED_SHADOW_WITNESS_BIAS_MAX);
#endif

    return receiverDepth;
}

//|||||||||||||||||||||||||||||||||| DEFAULT SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| DEFAULT SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| DEFAULT SHADOW SAMPLE ||||||||||||||||||||||||||||||||||

//returns a value in [-1, 0]: -1 is fully shadowed and 0 is fully visible.
float EvaluateCascadedShadow_Default(float2 shadowUV, float receiverDepth, int2 pixelCoord, float2 random)
{
    float3 shadowNormal = cross(float3(ddx_fine(shadowUV), ddx_fine(receiverDepth)), float3(ddy_fine(shadowUV), ddy_fine(receiverDepth)));
    float normalDenominator = max(abs(shadowNormal.z), length(shadowNormal) * 0.1f);
    float normalSign = (float)sign(shadowNormal.z);
    float2 receiverDepthSlope = shadowNormal.xy * (normalSign * rcp(normalDenominator)) * ShadowBufferSize.zw;

	float normalXYLengthSq = dot(shadowNormal.xy, shadowNormal.xy);
	float2 jitterDirection = (normalXYLengthSq < 1.0e-24f) ? 0.0f : normalize(-shadowNormal.xy);
	float2 jitter = ComputeBlueNoiseJitter(jitterDirection, random);

    float inverseBiasScale = rcp(ProjectionDepthBiasParameters.w);
    float constantDepthBias = ProjectionDepthBiasParameters.x * inverseBiasScale;
    float maximumSlopeCorrection = ProjectionDepthBiasParameters.z * inverseBiasScale;

    float2 shadowTexelPosition = shadowUV * ShadowBufferSize.xy + jitter;
    float2 centeredTexelPosition = shadowTexelPosition - 0.5f;

	//preserve the supplied game's DXIL behavior for both legacy modes:
	//round_z is truncation toward zero, not floor or round-to-nearest.
	float2 gatherTexel = trunc(centeredTexelPosition);
	float2 gatherFraction = centeredTexelPosition - gatherTexel;
    float2 gatherUV = gatherTexel * ShadowBufferSize.zw;

    //relative position of the upper-left tap returned in GatherRed.w.
    float2 upperLeftOffset = gatherTexel - 0.5f - shadowTexelPosition;

	//16-taps...
    float4 depth00 = ShadowDepthTexture.GatherRed(View_SharedPointClampedSampler, gatherUV, int2(0, 0)); //4-tap
    float4 depth20 = ShadowDepthTexture.GatherRed(View_SharedPointClampedSampler, gatherUV, int2(2, 0)); //4-tap
    float4 depth02 = ShadowDepthTexture.GatherRed(View_SharedPointClampedSampler, gatherUV, int2(0, 2)); //4-tap
    float4 depth22 = ShadowDepthTexture.GatherRed(View_SharedPointClampedSampler, gatherUV, int2(2, 2)); //4-tap

    float4 visibility00 = CompareGatheredDepths(depth00, ComputeGatherCorrections(upperLeftOffset, receiverDepthSlope, constantDepthBias, maximumSlopeCorrection), receiverDepth);
    float4 visibility20 = CompareGatheredDepths(depth20, ComputeGatherCorrections(upperLeftOffset + float2(2.0f, 0.0f), receiverDepthSlope, constantDepthBias, maximumSlopeCorrection), receiverDepth);
    float4 visibility02 = CompareGatheredDepths(depth02, ComputeGatherCorrections(upperLeftOffset + float2(0.0f, 2.0f), receiverDepthSlope, constantDepthBias, maximumSlopeCorrection), receiverDepth);
    float4 visibility22 = CompareGatheredDepths(depth22, ComputeGatherCorrections(upperLeftOffset + float2(2.0f, 2.0f), receiverDepthSlope, constantDepthBias, maximumSlopeCorrection), receiverDepth);
    float4 horizontalRows;

	float inverseFractionX = 1.0f - gatherFraction.x;
	horizontalRows.x = visibility00.w * inverseFractionX + visibility00.z + visibility20.w + visibility20.z * gatherFraction.x;
	horizontalRows.y = visibility00.x * inverseFractionX + visibility00.y + visibility20.x + visibility20.y * gatherFraction.x;
	horizontalRows.z = visibility02.w * inverseFractionX + visibility02.z + visibility22.w + visibility22.z * gatherFraction.x;
	horizontalRows.w = visibility02.x * inverseFractionX + visibility02.y + visibility22.x + visibility22.y * gatherFraction.x;

	float filteredVisibility = dot(horizontalRows, float4(1.0f - gatherFraction.y, 1.0f, 1.0f, gatherFraction.y)) * 0.111111111f; //(1.0f / 9.0f);
    return filteredVisibility - 1.0f;
}

//|||||||||||||||||||||||||||||||||| CHEAP STOHASTIC SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CHEAP STOHASTIC SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CHEAP STOHASTIC SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//this is a "simplification" of the original game shadowing, only 1 single texture sample, bilinear blending/smoothing is achieved with noise

float EvaluateCascadedShadow_StohasticCheap(float2 shadowUV, float receiverDepth, int2 pixelCoord, float2 random)
{
    float3 shadowNormal = cross(float3(ddx_fine(shadowUV), ddx_fine(receiverDepth)), float3(ddy_fine(shadowUV), ddy_fine(receiverDepth)));
    float normalDenominator = max(abs(shadowNormal.z), length(shadowNormal) * 0.1f);
    float normalSign = (float)sign(shadowNormal.z);
    float2 receiverDepthSlope = shadowNormal.xy * (normalSign * rcp(normalDenominator)) * ShadowBufferSize.zw;

    float inverseBiasScale = rcp(max(abs(ProjectionDepthBiasParameters.w), 1.0e-6f));
    float constantDepthBias = ProjectionDepthBiasParameters.x * inverseBiasScale;
    float maximumSlopeCorrection = abs(ProjectionDepthBiasParameters.z * inverseBiasScale);

	float normalXYLengthSq = dot(shadowNormal.xy, shadowNormal.xy);
	float2 jitterDirection = (normalXYLengthSq < 1.0e-24f) ? 0.0f : normalize(-shadowNormal.xy);
	float2 jitter = ComputeBlueNoiseJitter(jitterDirection, random);

	// Keep the blue-noise offset in texel units, then convert back to UVs
	// for the original single point-filtered texture lookup.
	float2 shadowTexelPosition = shadowUV * ShadowBufferSize.xy + jitter;
	float2 sampleUV = shadowTexelPosition * ShadowBufferSize.zw;
	float sampleDepth = ShadowDepthTexture.SampleLevel(View_SharedPointClampedSampler, sampleUV, 0.0f).r; //1-tap

	// The point sampler resolves to the nearest texel center, so use that
	// center's offset from the jittered query for receiver-plane correction.
	float2 selectedTexelCenter = floor(shadowTexelPosition) + 0.5f;
	float2 selectedOffset = selectedTexelCenter - shadowTexelPosition;
	float correction = dot(selectedOffset, receiverDepthSlope) + constantDepthBias;
	correction = sign(correction) * min(abs(correction), maximumSlopeCorrection);

	return CompareGatheredDepths(sampleDepth.xxxx, correction.xxxx, receiverDepth).x - 1.0f;
}

//|||||||||||||||||||||||||||||||||| BILINEAR SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| BILINEAR SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| BILINEAR SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//a "4-tap" shadow sample that samples the shadow in the common bilinear fashion, it's noiseless and stable, but pixelation is quite visible

float SampleCascadedShadowManualBilinear(float2 shadowTexelPosition, float receiverDepth, float2 receiverDepthSlope, float constantDepthBias, float maximumSlopeCorrection)
{
    //convert from the texture's edge-based texel coordinates to coordinates whose integers identify texel centers, matching normal bilinear sampling.
    float2 bilinearPosition = shadowTexelPosition - 0.5f;
    float2 baseTexel = floor(bilinearPosition);
    float2 bilinearWeight = frac(bilinearPosition);

    //gather at (base + 1) returns the four texels whose centers are base + 0.5 and base + 1.5. 
	//component order is w/z on the first row and x/y on the second row, as documented above ComputeGatherCorrections.
    float2 gatherTexel = baseTexel + 1.0f;
    float2 gatherUV = gatherTexel * ShadowBufferSize.zw;
    float4 shadowDepths = ShadowDepthTexture.GatherRed(View_SharedPointClampedSampler, gatherUV, int2(0, 0)); //4-tap

    float2 upperLeftOffset = baseTexel + 0.5f - shadowTexelPosition;
    float4 receiverCorrections = ComputeGatherCorrections(upperLeftOffset, receiverDepthSlope, constantDepthBias, maximumSlopeCorrection);
    float4 visibility = CompareGatheredDepths(shadowDepths, receiverCorrections, receiverDepth);

    float visibilityRow0 = lerp(visibility.w, visibility.z, bilinearWeight.x);
    float visibilityRow1 = lerp(visibility.x, visibility.y, bilinearWeight.x);

    return lerp(visibilityRow0, visibilityRow1, bilinearWeight.y);
}

float EvaluateCascadedShadow_Bilinear(float2 shadowUV, float receiverDepth, int2 pixelCoord)
{
    float3 shadowNormal = cross(float3(ddx_fine(shadowUV), ddx_fine(receiverDepth)), float3(ddy_fine(shadowUV), ddy_fine(receiverDepth)));
    float normalDenominator = max(abs(shadowNormal.z), length(shadowNormal) * 0.1f);
    float normalSign = (float)sign(shadowNormal.z);
    float2 receiverDepthSlope = shadowNormal.xy * (normalSign * rcp(normalDenominator)) * ShadowBufferSize.zw;

    float inverseBiasScale = rcp(max(abs(ProjectionDepthBiasParameters.w), 1.0e-6f));
    float constantDepthBias = ProjectionDepthBiasParameters.x * inverseBiasScale;
    float maximumSlopeCorrection = abs(ProjectionDepthBiasParameters.z * inverseBiasScale);

	float2 shadowTexelPosition = shadowUV * ShadowBufferSize.xy;
	float filteredVisibility = SampleCascadedShadowManualBilinear(shadowTexelPosition, receiverDepth, receiverDepthSlope, constantDepthBias, maximumSlopeCorrection);

	return filteredVisibility - 1.0f;
}

//|||||||||||||||||||||||||||||||||| CONTACT HARDENING STOHASTIC SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONTACT HARDENING STOHASTIC SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONTACT HARDENING STOHASTIC SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//Each contact-hardening filter tap uses one point depth sample. Animated noise
//moves the sub-texel position while the disk radius stays in world units.

struct CSMContactHardeningScale
{
    float2 shadowUVPerCm;
    float shadowDepthPerCm;
};

// This draw supplies the selected cascade's ScreenToShadowMatrix. Derive its
// local Jacobian in camera-view centimeters, including perspective division.
// A world-space radius then becomes a different texel radius in each cascade
// while representing the same physical blur around the receiver.
CSMContactHardeningScale GetCSMContactHardeningScale(float2 shadowUV, float shadowW)
{
    float4 dx = mul(float4(View_ViewToClip[0][0], View_ViewToClip[0][1], 0.0f, 0.0f), ScreenToShadowMatrix);
    float4 dy = mul(float4(View_ViewToClip[1][0], View_ViewToClip[1][1], 0.0f, 0.0f), ScreenToShadowMatrix);
    float4 dz = mul(float4(View_ViewToClip[2][0], View_ViewToClip[2][1], 1.0f, 0.0f), ScreenToShadowMatrix);
    float safeW = (abs(shadowW) > 1.0e-6f) ? shadowW : ((shadowW < 0.0f) ? -1.0e-6f : 1.0e-6f);
    float2 uvDx = (dx.xy - shadowUV * dx.w) / safeW;
    float2 uvDy = (dy.xy - shadowUV * dy.w) / safeW;
    float2 uvDz = (dz.xy - shadowUV * dz.w) / safeW;

    CSMContactHardeningScale scale;
    scale.shadowUVPerCm = float2(
        length(float3(uvDx.x, uvDy.x, uvDz.x)),
        length(float3(uvDx.y, uvDy.y, uvDz.y)));

    //this shader compares shadowPosition.z directly, without dividing by w.
    scale.shadowDepthPerCm = length(float3(dx.z, dy.z, dz.z));
    scale.shadowUVPerCm = max(scale.shadowUVPerCm, float2(1.0e-8f, 1.0e-8f));
    scale.shadowDepthPerCm = max(scale.shadowDepthPerCm, 1.0e-8f);
    return scale;
}

float2 CSMContactDiskSample(uint sampleIndex, uint sampleCount)
{
    float radius = sqrt((float(sampleIndex) + 0.5f) / float(sampleCount));
    float angle = float(sampleIndex) * 2.39996323f;
    float sine, cosine;
    sincos(angle, sine, cosine);
    return radius * float2(cosine, sine);
}

//half width of the soft edge that the sub-texel jitter plus the point lookup add around the filter disk, in texels.
//(fitted against the real tap distribution, see the gather filter below)
//[NO CONFIG]
#define CSM_CONTACT_KERNEL_EDGE_TEXELS 0.88f

//most gathers the small filter may take, a 12x12 texel block.
//[NO CONFIG]
#define CSM_CONTACT_KERNEL_MAX_GATHERS 36

float CSMQuadSum(float value)
{
    value += QuadReadAcrossX(value);
    return value + QuadReadAcrossY(value);
}

float CSMQuadMax(float value)
{
    value = max(value, QuadReadAcrossX(value));
    return max(value, QuadReadAcrossY(value));
}

float CSMQuadMin(float value)
{
    value = min(value, QuadReadAcrossX(value));
    return min(value, QuadReadAcrossY(value));
}

//everything a tap needs, relative to the texel that holds the receiver.
//small numbers keep full precision, and the receiver-plane correction becomes one plane equation of the texel offset.
struct CSMContactReceiver
{
    float2 texelFraction;           //receiver position inside its own texel
    float2 texelUV;                 //uv of the center of that texel
    float2 minimumTexel;            //cascade rectangle, as texel offsets (the shadow texture may be an atlas)
    float2 maximumTexel;
    float2 depthSlope;
    float  planeOffset;
    float  maximumSlopeCorrection;
};

CSMContactReceiver GetCSMContactReceiver(float2 shadowUV, float2 receiverDepthSlope, float constantDepthBias, float maximumSlopeCorrection)
{
    float2 texelPosition = shadowUV * ShadowBufferSize.xy;
    float2 baseTexel = floor(texelPosition);

    CSMContactReceiver receiver;
    receiver.texelFraction = texelPosition - baseTexel;
    receiver.texelUV = (baseTexel + 0.5f) * ShadowBufferSize.zw;

    //point samples need only a half-texel inset from the cascade rectangle.
    receiver.minimumTexel = floor(ShadowmapMinMax.xy * ShadowBufferSize.xy + 0.5f) - baseTexel;
    receiver.maximumTexel = max(floor(ShadowmapMinMax.zw * ShadowBufferSize.xy - 0.5f) - baseTexel, receiver.minimumTexel);
    receiver.depthSlope = receiverDepthSlope;
    receiver.planeOffset = dot(0.5f - receiver.texelFraction, receiverDepthSlope) + constantDepthBias;
    receiver.maximumSlopeCorrection = maximumSlopeCorrection;
    return receiver;
}

//one point sample, corrected by the receiver plane at the center of the texel it selects.
float SampleCSMContactDepth(CSMContactReceiver receiver, float2 tapTexel)
{
    float2 texel = clamp(floor(tapTexel), receiver.minimumTexel, receiver.maximumTexel);
    float sampleDepth = ShadowDepthTexture.SampleLevel(View_SharedPointClampedSampler, mad(texel, ShadowBufferSize.zw, receiver.texelUV), 0.0f).r;
    float correction = mad(texel.x, receiver.depthSlope.x, mad(texel.y, receiver.depthSlope.y, receiver.planeOffset));
    return sampleDepth + clamp(correction, -receiver.maximumSlopeCorrection, receiver.maximumSlopeCorrection);
}

//returns a value in [-1, 0]: -1 is fully shadowed and 0 is fully visible.
float EvaluateCascadedShadow_ContactHardening(float2 shadowUV, float receiverDepth, float shadowW, float worldZ, int2 pixelCoord, float2 random)
{
    float3 shadowNormal = cross(float3(ddx_fine(shadowUV), ddx_fine(receiverDepth)),
                                float3(ddy_fine(shadowUV), ddy_fine(receiverDepth)));
    float normalDenominator = max(abs(shadowNormal.z), length(shadowNormal) * 0.1f);
    float normalSign = float(sign(shadowNormal.z));
    float2 receiverDepthSlope = shadowNormal.xy * (normalSign * rcp(normalDenominator)) * ShadowBufferSize.zw;
    CSMContactHardeningScale scale = GetCSMContactHardeningScale(shadowUV, shadowW);
    float unbiasedReceiverDepth = receiverDepth;
    receiverDepth = ApplyCascadedShadowWitnessBias(receiverDepth, receiverDepthSlope);

    #if defined(CASCADED_SHADOW_CONTACT_HARDENING_FAR_WITNESS_BIAS_CAP)
        if (ShadowmapMinMax.x > 0.5f)
        {
            float maximumPhysicalBias = CASCADED_SHADOW_CONTACT_HARDENING_FAR_WITNESS_BIAS_MAX_CM * scale.shadowDepthPerCm;
            receiverDepth = max(receiverDepth, unbiasedReceiverDepth - maximumPhysicalBias);
        }
    #endif

    float inverseBiasScale = rcp(max(abs(ProjectionDepthBiasParameters.w), 1.0e-6f));
    float constantDepthBias = ProjectionDepthBiasParameters.x * inverseBiasScale;
    float maximumSlopeCorrection = abs(ProjectionDepthBiasParameters.z * inverseBiasScale);
    CSMContactReceiver receiver = GetCSMContactReceiver(shadowUV, receiverDepthSlope, constantDepthBias, maximumSlopeCorrection);
    float2 texelsPerCm = scale.shadowUVPerCm * ShadowBufferSize.xy;

    //|||||||||||||||||||||||||||||||||| BLOCKER SEARCH ||||||||||||||||||||||||||||||||||

    float searchRadiusCm = max(CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SEARCH_RADIUS_CM, CASCADED_SHADOW_CONTACT_HARDENING_MAX_FILTER_RADIUS_CM);
    float2 searchRadiusTexels = searchRadiusCm * texelsPerCm;
    float blockerBias = CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_BIAS_CM * scale.shadowDepthPerCm;
    float inverseBlockerSoftness = rcp(max(CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SOFTNESS_CM * scale.shadowDepthPerCm, 1.0f / 65535.0f));
    float blockerSeparationSum = 0.0f;
    float blockerWeightSum = 0.0f;

    uint firstSample = 0u;
    uint sampleStep = 1u;
    float searchAngle = random.x * 6.283185307f;

    #if defined(CASCADED_SHADOW_CONTACT_HARDENING_QUAD_BLOCKER_SEARCH) && (CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES >= 16) && ((CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES % 4) == 0)
        //the quad must be one surface. a separation error of a few percent of the view depth moves the penumbra radius by
        //the light's angular radius times that, far below the minimum filter radius.
        float quadNearestZ = CSMQuadMin(worldZ);
        bool quadSharesSearch = (CSMQuadMax(worldZ) - quadNearestZ) <= 0.04f * quadNearestZ;

        if (quadSharesSearch)
        {
            //all four pixels use one rotation, so together they place exactly the full disk pattern.
            searchAngle = QuadReadLaneAt(searchAngle, 0u);
            firstSample = uint(pixelCoord.x & 1) + 2u * uint(pixelCoord.y & 1);
            sampleStep = 4u;
        }
    #endif

    //walk the golden-angle disk by rotating the direction instead of evaluating a sine and cosine for every tap.
    float2 searchDirection, searchRotation;
    sincos(searchAngle + float(firstSample) * 2.39996323f, searchDirection.y, searchDirection.x);
    sincos(float(sampleStep) * 2.39996323f, searchRotation.y, searchRotation.x);

    //few samples: unroll, so that all fetches are in flight together. many samples: the loop costs less.
    #if CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES >= 16
    [loop]
    #else
    [unroll]
    #endif
    for (uint sampleIndex = firstSample; sampleIndex < CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES; sampleIndex += sampleStep)
    {
        float diskRadius = sqrt((float(sampleIndex) + 0.5f) * (1.0f / float(CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES)));
        float correctedDepth = SampleCSMContactDepth(receiver, mad(searchDirection, diskRadius * searchRadiusTexels, receiver.texelFraction));
        float blockerDelta = receiverDepth - correctedDepth;
        float blockerWeight = saturate((blockerDelta - blockerBias) * inverseBlockerSoftness);
        blockerWeight = blockerWeight * blockerWeight * (3.0f - 2.0f * blockerWeight);
        blockerSeparationSum += blockerDelta * blockerWeight;
        blockerWeightSum += blockerWeight;
        searchDirection = float2(searchDirection.x * searchRotation.x - searchDirection.y * searchRotation.y,
                                 searchDirection.x * searchRotation.y + searchDirection.y * searchRotation.x);
    }

    #if defined(CASCADED_SHADOW_CONTACT_HARDENING_QUAD_BLOCKER_SEARCH) && (CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES >= 16) && ((CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES % 4) == 0)
        //the reads stay outside the branch so that all four lanes take part.
        float quadSeparationSum = CSMQuadSum(blockerSeparationSum);
        float quadWeightSum = CSMQuadSum(blockerWeightSum);

        if (quadSharesSearch)
        {
            blockerSeparationSum = quadSeparationSum;
            blockerWeightSum = quadWeightSum;
        }
    #endif

    //|||||||||||||||||||||||||||||||||| PENUMBRA RADIUS ||||||||||||||||||||||||||||||||||

    float minimumTexelsPerCm = max(min(texelsPerCm.x, texelsPerCm.y), 1.0e-6f);

    // Keep the baseline in world units. The optional texel floor trades exact
    // cross-cascade consistency for stronger smoothing on very coarse maps.
    float minimumRadiusCm = max(CASCADED_SHADOW_CONTACT_HARDENING_MIN_FILTER_RADIUS_CM, CASCADED_SHADOW_CONTACT_HARDENING_MIN_FILTER_RADIUS_TEXELS / minimumTexelsPerCm);
    float maximumRadiusCm = max(CASCADED_SHADOW_CONTACT_HARDENING_MAX_FILTER_RADIUS_CM, minimumRadiusCm);
    float filterRadiusCm = minimumRadiusCm;

    if (blockerWeightSum > 1.0e-5f)
    {
        float blockerSeparationCm = max(blockerSeparationSum / blockerWeightSum, 0.0f) / scale.shadowDepthPerCm;

        // Orthographic directional cascades: sun angular radius times physical
        // receiver-blocker distance. No cascade-dependent depth ratio is used.
        float penumbraRadiusCm = CASCADED_SHADOW_CONTACT_HARDENING_ANGULAR_RADIUS * blockerSeparationCm;
        penumbraRadiusCm = clamp(penumbraRadiusCm, minimumRadiusCm, maximumRadiusCm);
        float coverage = saturate(blockerWeightSum / float(CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_SAMPLES) * CASCADED_SHADOW_CONTACT_HARDENING_BLOCKER_COVERAGE_GAIN);
        coverage = coverage * coverage * (3.0f - 2.0f * coverage);
        filterRadiusCm = lerp(minimumRadiusCm, penumbraRadiusCm, coverage);
    }

    float2 filterRadiusTexels = filterRadiusCm * texelsPerCm;

    //visibility of a corrected depth is saturate((depth + 1/65535 - receiver) * 65535 + 1), with the constant part folded.
    float visibilityOffset = (MATH_UINT16_INV_MAX_VALUE - receiverDepth) * MATH_UINT16_MAX_VALUE + 1.0f;

    //|||||||||||||||||||||||||||||||||| GATHER FILTER ||||||||||||||||||||||||||||||||||
    //a jittered disk tap lands in a texel with the probability "disk convolved with the texel box twice".
    //for the texel at distance d from the receiver that is a disk with a soft edge, smoothstep(radius + edge, radius - edge, d),
    //within 1% visibility for a straight shadow edge from a 1.5 texel radius up, and within 4% below that.

    #if defined(CASCADED_SHADOW_CONTACT_HARDENING_GATHER_SMALL_FILTERS) && (CASCADED_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES >= 16)
        float2 kernelExtent = filterRadiusTexels + CSM_CONTACT_KERNEL_EDGE_TEXELS;
        float2 blockMinimum = floor(receiver.texelFraction - kernelExtent);
        float2 blockTexels = floor(receiver.texelFraction + kernelExtent) - blockMinimum + 1.0f;
        float gathersPerSide = ceil(max(blockTexels.x, blockTexels.y) * 0.5f);
        float2 blockMaximum = blockMinimum + 2.0f * gathersPerSide - 1.0f;

        [branch]
        if (gathersPerSide * gathersPerSide <= float(min(CASCADED_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES, CSM_CONTACT_KERNEL_MAX_GATHERS))
            && all(blockMinimum >= receiver.minimumTexel) && all(blockMaximum <= receiver.maximumTexel))
        {
            float kernelAspect = filterRadiusTexels.x / filterRadiusTexels.y;
            float kernelScale = 0.5f / CSM_CONTACT_KERNEL_EDGE_TEXELS;
            float kernelOffset = kernelExtent.x * kernelScale;
            float weightedVisibility = 0.0f;
            float weightSum = 0.0f;

            [loop]
            for (float gatherY = blockMinimum.y; gatherY < blockMaximum.y; gatherY += 2.0f)
            {
                float2 texelY = float2(gatherY, gatherY + 1.0f);
                float2 distanceY = (texelY + 0.5f - receiver.texelFraction.y) * kernelAspect;
                float2 distanceYSquared = distanceY * distanceY;
                float2 correctionY = mad(texelY, receiver.depthSlope.y, receiver.planeOffset);

                [loop]
                for (float gatherX = blockMinimum.x; gatherX < blockMaximum.x; gatherX += 2.0f)
                {
                    float2 texelX = float2(gatherX, gatherX + 1.0f);
                    float2 distanceX = texelX + 0.5f - receiver.texelFraction.x;
                    float2 distanceXSquared = distanceX * distanceX;
                    float2 correctionX = texelX * receiver.depthSlope.x;

                    //sample the corner shared by the four texels. gather order: lower-left, lower-right, upper-right, upper-left.
                    float2 gatherUV = mad(float2(gatherX, gatherY) + 0.5f, ShadowBufferSize.zw, receiver.texelUV);
                    float4 correctedDepths = ShadowDepthTexture.GatherRed(View_SharedPointClampedSampler, gatherUV);
                    correctedDepths += clamp(correctionX.xyyx + correctionY.yyxx, -receiver.maximumSlopeCorrection, receiver.maximumSlopeCorrection);
                    float4 visibilities = saturate(mad(correctedDepths, MATH_UINT16_MAX_VALUE, visibilityOffset));

                    float4 weights = saturate(mad(sqrt(distanceXSquared.xyyx + distanceYSquared.yyxx), -kernelScale, kernelOffset));
                    weights = weights * weights * (3.0f - 2.0f * weights);
                    weightedVisibility += dot(weights, visibilities);
                    weightSum += dot(weights, 1.0f);
                }
            }

            return weightedVisibility / weightSum - 1.0f;
        }
    #endif

    //|||||||||||||||||||||||||||||||||| STOCHASTIC FILTER ||||||||||||||||||||||||||||||||||

    float rotationSine, rotationCosine;
    sincos(random.x * 6.283185307f, rotationSine, rotationCosine);

    //rotation, radius and texel size folded into one matrix.
    float2 filterRowX = float2(rotationCosine, -rotationSine) * filterRadiusTexels.x;
    float2 filterRowY = float2(rotationSine, rotationCosine) * filterRadiusTexels.y;
    float2 filterOrigin = receiver.texelFraction - 0.5f;
    float visibility = 0.0f;

    [unroll]
    for (uint sampleIndex = 0u; sampleIndex < CASCADED_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES; ++sampleIndex)
    {
        float2 disk = CSMContactDiskSample(sampleIndex, CASCADED_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES);
        float2 subTexelJitter = frac(random.yx + frac(float(sampleIndex) * float2(0.754877666f, 0.569840296f)));
        float2 tapTexel = filterOrigin + subTexelJitter + float2(dot(disk, filterRowX), dot(disk, filterRowY));
        visibility += saturate(mad(SampleCSMContactDepth(receiver, tapTexel), MATH_UINT16_MAX_VALUE, visibilityOffset));
    }

    return visibility * (1.0f / float(CASCADED_SHADOW_CONTACT_HARDENING_FILTER_SAMPLES)) - 1.0f;
}

//|||||||||||||||||||||||||||||||||| PCF4X4 SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| PCF4X4 SHADOW SAMPLE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| PCF4X4 SHADOW SAMPLE ||||||||||||||||||||||||||||||||||

float4 GetCascadedShadowGaussianWeights(float fraction)
{
    // Relative positions of the four gathered texel centers.
    float4 distanceFromReceiver = float4(-1.0f, 0.0f, 1.0f, 2.0f) - fraction;

	//hardcoded 0.8 sigma (0.64)
    //const float sigmaSquared = 0.64;
    //float4 weights = exp(-0.5f * distanceFromReceiver * distanceFromReceiver / sigmaSquared);
	float4 weights = exp(-0.5f * distanceFromReceiver * distanceFromReceiver * 1.5625f);

    return weights / max(dot(weights, float4(1.0f, 1.0f, 1.0f, 1.0f)), 1.0e-6f);
}

//returns a value in [-1, 0]: -1 is fully shadowed and 0 is fully visible.
float EvaluateCascadedShadow_PCF4X4(float2 shadowUV, float receiverDepth, int2 pixelCoord)
{
    float3 shadowNormal = cross(float3(ddx_fine(shadowUV), ddx_fine(receiverDepth)), float3(ddy_fine(shadowUV), ddy_fine(receiverDepth)));
    float normalDenominator = max(abs(shadowNormal.z), length(shadowNormal) * 0.1f);
    float normalSign = (float)sign(shadowNormal.z);
    float2 receiverDepthSlope = shadowNormal.xy * (normalSign * rcp(normalDenominator)) * ShadowBufferSize.zw;
	receiverDepth = ApplyCascadedShadowWitnessBias(receiverDepth, receiverDepthSlope);

    float inverseBiasScale = rcp(ProjectionDepthBiasParameters.w);
    float constantDepthBias = ProjectionDepthBiasParameters.x * inverseBiasScale;
    float maximumSlopeCorrection = ProjectionDepthBiasParameters.z * inverseBiasScale;

    float2 shadowTexelPosition = shadowUV * ShadowBufferSize.xy;
    float2 centeredTexelPosition = shadowTexelPosition - 0.5f;

	//cubic basis weights require a conventional [0, 1) fractional part, including at the clamped upper/left texture borders.
	float2 gatherTexel = floor(centeredTexelPosition);
	float2 gatherFraction = frac(centeredTexelPosition);
    float2 gatherUV = gatherTexel * ShadowBufferSize.zw;

    //relative position of the upper-left tap returned in GatherRed.w.
    float2 upperLeftOffset = gatherTexel - 0.5f - shadowTexelPosition;

	//16-taps...
    float4 depth00 = ShadowDepthTexture.GatherRed(View_SharedPointClampedSampler, gatherUV, int2(0, 0)); //4-tap
    float4 depth20 = ShadowDepthTexture.GatherRed(View_SharedPointClampedSampler, gatherUV, int2(2, 0)); //4-tap
    float4 depth02 = ShadowDepthTexture.GatherRed(View_SharedPointClampedSampler, gatherUV, int2(0, 2)); //4-tap
    float4 depth22 = ShadowDepthTexture.GatherRed(View_SharedPointClampedSampler, gatherUV, int2(2, 2)); //4-tap

    float4 visibility00 = CompareGatheredDepths(depth00, ComputeGatherCorrections(upperLeftOffset, receiverDepthSlope, constantDepthBias, maximumSlopeCorrection), receiverDepth);
    float4 visibility20 = CompareGatheredDepths(depth20, ComputeGatherCorrections(upperLeftOffset + float2(2.0f, 0.0f), receiverDepthSlope, constantDepthBias, maximumSlopeCorrection), receiverDepth);
    float4 visibility02 = CompareGatheredDepths(depth02, ComputeGatherCorrections(upperLeftOffset + float2(0.0f, 2.0f), receiverDepthSlope, constantDepthBias, maximumSlopeCorrection), receiverDepth);
    float4 visibility22 = CompareGatheredDepths(depth22, ComputeGatherCorrections(upperLeftOffset + float2(2.0f, 2.0f), receiverDepthSlope, constantDepthBias, maximumSlopeCorrection), receiverDepth);
    float4 horizontalRows;

	float4 weightX = GetCascadedShadowGaussianWeights(gatherFraction.x);
	float4 weightY = GetCascadedShadowGaussianWeights(gatherFraction.y);

	//apply the positive cubic basis to comparison results, never to raw depths.
	//this is a true separable 4x4 B-spline PCF footprint.
	horizontalRows.x = dot(float4(visibility00.w, visibility00.z, visibility20.w, visibility20.z), weightX);
	horizontalRows.y = dot(float4(visibility00.x, visibility00.y, visibility20.x, visibility20.y), weightX);
	horizontalRows.z = dot(float4(visibility02.w, visibility02.z, visibility22.w, visibility22.z), weightX);
	horizontalRows.w = dot(float4(visibility02.x, visibility02.y, visibility22.x, visibility22.y), weightX);

	float filteredVisibility = dot(horizontalRows, weightY);

    return filteredVisibility - 1.0f;
}

//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

float4 main(PixelInput input) : SV_Target0
{
	#if defined(DISABLE_CSM)
		return float4(0.0f, 0.0f, 0.0f, 0.0f);
	#endif

    float2 vector_pixelPosition = input.Position.xy;
    int2 vector_pixelPositionInt = (int2)vector_pixelPosition;

	//|||||||||||||||||||||||||||||||||| GET RANDOM ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| GET RANDOM ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| GET RANDOM ||||||||||||||||||||||||||||||||||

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

	//|||||||||||||||||||||||||||||||||| CSM ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| CSM ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| CSM ||||||||||||||||||||||||||||||||||

    float deviceZ = SceneTexturesStruct_SceneDepthTexture.Load(int3(vector_pixelPositionInt, 0)).x;
    float worldZ = DeviceDepthToWorldDepth(deviceZ, View_InvDeviceZToWorldZTransform);

    float2 viewPixel = vector_pixelPosition - View_ViewRectMin.xy;
    float2 screenPosition;
    screenPosition.x = 2.0f * View_ViewSizeAndInvSize.z * viewPixel.x - 1.0f;
    screenPosition.y = 1.0f - 2.0f * View_ViewSizeAndInvSize.w * viewPixel.y;

    float4 shadowPosition = mul(float4(screenPosition * worldZ, worldZ, 1.0f), ScreenToShadowMatrix);
    float2 shadowUV = shadowPosition.xy / shadowPosition.w;
    float receiverDepth = shadowPosition.z;

    float distanceFade = 1.0f - saturate((worldZ - FadePlaneOffset) * InvFadePlaneLength);

	#if defined(PRESERVE_STATIC_SHADOWMAPS)
		float cascadeFadeIn = 1.0f;

        //the far cascade sits in the right half of the atlas (same test as the far witness bias cap).
        bool isFarCascade = (LightPositionOrDirection.w == 0.0f) && (ShadowmapMinMax.x > 0.5f);
        float farFadeLength = rcp(max(InvFadePlaneLength, 1.0e-8f));

        //skip when the far draw has no usable fade plane (zero length), otherwise the estimate collapses onto its far end.
        [branch]
        if (isFarCascade && farFadeLength > 1.0f)
        {
            //far cascade: fade starts at FadePlaneOffset and is FADEOUT_FRACTION of its range, which recovers its split near.
            float farSplitNear = FadePlaneOffset - farFadeLength * (rcp(PRESERVE_STATIC_SHADOWMAPS_FAR_FADEOUT_FRACTION) - 1.0f);

            //near cascade spans [~0, farSplitNear] and fades out over the next TRANSITION_FRACTION of that range.
            float nearFadeLength = max(farSplitNear * PRESERVE_STATIC_SHADOWMAPS_CASCADE_TRANSITION_FRACTION, 1.0f);

            //exact complement of the near cascade's distanceFade over the overlap.
            cascadeFadeIn = saturate((worldZ - farSplitNear) / nearFadeLength);
        }

		//the opacity below is distanceFade * (a term scaled by cascadeFadeIn * ShadowFadeFraction), so where one of them is zero this cascade
		//leaves the shadow mask as it is: sky, everything past the fade plane, and the near part of the far cascade.
		//decide per quad, the filter needs the derivatives and the shared samples of all four pixels.
		bool cascadeContributes = distanceFade > 0.0f && cascadeFadeIn > 0.0f && ShadowFadeFraction != 0.0f;

		[branch]
		if (CSMQuadMax(cascadeContributes ? 1.0f : 0.0f) == 0.0f)
			return float4(0.0f, 0.0f, 0.0f, 0.0f);
	#endif

    float shadowOcclusion = 0.0f;
    bool evaluateShadow = true;

    if (LightPositionOrDirection.w == 0.0f)
    {
        //directional-light cascades clamp at the valid shadow-map rectangle.
        shadowUV = clamp(shadowUV, ShadowmapMinMax.xy, ShadowmapMinMax.zw);
    }
    else
    {
        bool insideShadowMap = all(shadowUV >= ShadowmapMinMax.xy) && all(shadowUV <= ShadowmapMinMax.zw);

        [branch]
        if (!insideShadowMap)
            evaluateShadow = false;
    }

    if (evaluateShadow)
	{
		#if defined(CASCADED_SHADOW_CONTACT_HARDENING)
			//the physical penumbra model applies to directional cascades only.
			if (LightPositionOrDirection.w == 0.0f)
			{
				shadowOcclusion = EvaluateCascadedShadow_ContactHardening(shadowUV, receiverDepth, shadowPosition.w, worldZ, vector_pixelPositionInt, random);
			}
			else
		#endif
		{
		#if defined(CASCADED_SHADOW_STOHASTIC_DEFAULT)
			shadowOcclusion = EvaluateCascadedShadow_Default(shadowUV, receiverDepth, vector_pixelPositionInt, random);
		#elif defined(CASCADED_SHADOW_STOHASTIC_CHEAP)
			shadowOcclusion = EvaluateCascadedShadow_StohasticCheap(shadowUV, receiverDepth, vector_pixelPositionInt, random);
		#elif defined(CASCADED_SHADOW_BILINEAR_CHEAP)
			shadowOcclusion = EvaluateCascadedShadow_Bilinear(shadowUV, receiverDepth, vector_pixelPositionInt);
		#elif defined(CASCADED_SHADOW_PCF4X4)
			shadowOcclusion = EvaluateCascadedShadow_PCF4X4(shadowUV, receiverDepth, vector_pixelPositionInt);
		#else
			shadowOcclusion = 1.0f;
		#endif
		}
	}

    float shadowMask = ShadowFadeFraction * shadowOcclusion + 1.0f;

	#if defined(PRESERVE_STATIC_SHADOWMAPS)
		float cascadeOcclusion = 1.0f - shadowMask;

		//the near cascade later multiplies by (1 - f * occN), f = 1 - cascadeFadeIn. scaling the far cascade linearly by
		//cascadeFadeIn leaks light mid-overlap: two half-faded umbras give (1 - 0.5)(1 - 0.5) = 0.25 visibility.
		//instead pick the far opacity so the product equals the true crossfade 1 - lerp(occF, occN, f) when the cascades
		//agree (occN = occF = o):  (1 - f*o)(1 - farOpacity) = 1 - o  =>  farOpacity = o * (1 - f) / (1 - f*o).
		//umbra stays at full opacity through the whole overlap (no leak), and occluders only the far cascade has
		//(the reason static/far shadows are preserved) are not faded away either; partial penumbras still crossfade.
		float fadeOutFraction = 1.0f - cascadeFadeIn;
		float crossfadeDenominator = max(1.0f - fadeOutFraction * cascadeOcclusion, 1.0e-5f);
		float crossfadedOcclusion = cascadeOcclusion * cascadeFadeIn / crossfadeDenominator;

        float preservedShadowOpacity = saturate(distanceFade) * saturate(crossfadedOcclusion);
		return float4(0.0f.xxx, preservedShadowOpacity);
	#else
		return float4(shadowMask.xxx, saturate(distanceFade));
	#endif
}
