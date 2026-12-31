//RenderPass_SSGI_ComputeShaderPass_ASVGF_Temporal.hlsl

//|||||||||||||||||||||||||||||||||| SSGI - ASVGF TEMPORAL ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - ASVGF TEMPORAL ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - ASVGF TEMPORAL ||||||||||||||||||||||||||||||||||

//this is the second stage temporal filtering that we do on the SSGI, which is applying a temporal filter after ReSTIR to smooth out results across time.
//the ReSTIR that we do shortly after is helping us significantly with reducing and stabilizing the noise from the SSGI.
//however ReSTIR alone is not enough to retain smooth and clean results, so we need to do additional filtering which is what this ASVGF is here for.
//this performs accumulation and smoothing across time, it's determined by...
// - depth/positional differences
// - normal differences
// - variance and temporal gradients
// - luminance (biased towards bright pixels)

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"
#include "LibraryPrePassVelocity.hlsl"

//stops the bounce light from being smoothed out over multiple frames
//ON: VERY noisy
//OFF: smoothing is on (recommended)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_DISABLE

//----------------------------- TEMPORAL TUNING GUIDE -----------------------------
//The final SH blend is lerp(history, current, alpha): a SMALLER alpha retains
//more history and removes more noise, while a LARGER alpha responds faster and
//reduces ghosting. Radiance and visibility have independent alpha values.
//
//Recommended tuning order:
//  1. MAX_HISTORY and MIN_ALPHA set the basic stability/responsiveness balance.
//  2. The GRADIENT controls decide when real lighting changes should raise alpha.
//  3. Reprojection depth/motion controls decide when history is rejected entirely.
//  4. Firefly controls should be adjusted only after ordinary temporal behavior.

//Maximum accumulated history length in frames. With valid history, the nominal
//current-frame weight approaches 1/MAX_HISTORY (subject to MIN_ALPHA and ReSTIR
//trust). Increase for cleaner steady-state GI but slower convergence and longer
//trails; decrease for quicker response but more temporal noise. Values around
//8-32 are practical. This also caps the history counter stored in metadata.

//how many past frames get averaged together to clean up the bounce light (8 to 32 works well)
//HIGHER VALUES: cleaner, but light changes slower and can leave trails
//LOWER VALUES: reacts faster, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_MAX_HISTORY 16.0

//Hard lower bound on the current-frame blend weight for both radiance and
//visibility. For example, 0.01 guarantees at least 1% current data per frame.
//Increase to clear stale lighting/ghosting faster, at the cost of more noise.
//Decrease for stronger smoothing; very small values can make valid but incorrect
//history linger. It only dominates when it exceeds the history-derived alpha.

//minimum amount of the newest frame that goes into the average (0.01 = 1%)
//HIGHER VALUES: old light goes away faster, but more noise
//LOWER VALUES: smoother, but old light can hang around
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_MIN_ALPHA 0.01

//Minimum current-frame weight used to update luminance and visibility moments.
//Moments drive variance and change detection, and normally should adapt faster
//than the filtered SH signal. Increase for faster variance response (potentially
//more reactive/noisy filtering); decrease for steadier but more stale variance.
//This does not directly change the SH blend alpha.

//how quickly the noise estimate adapts (this tells the blur how much work it has to do)
//HIGHER VALUES: adapts faster, but a bit restless
//LOWER VALUES: steadier, but can be out of date
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_MOMENTS_MIN_ALPHA 0.05

//Number of historical standard deviations ignored when measuring a temporal
//change. The detector removes this*sqrt(historyVariance) from the absolute
//current/history difference before generating a gradient.
//Increase: classify more changes as sampling noise, yielding stability but ghosting.
//Decrease: react to smaller changes, reducing lag but increasing temporal shimmer.

//how big a brightness change has to be before we treat it as an actual light change, and not just noise
//HIGHER VALUES: more stable, but light can trail behind
//LOWER VALUES: reacts to small changes, but more shimmer
//NOTE: only used when ASVGF_TEMPORAL_USE_FILTERED_GRADIENT is off
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_GRADIENT_NOISE_SIGMA 8.0

//Linear gain applied to the normalized temporal gradient before the power curve.
//Increase to drive alpha toward 1 more readily when lighting/visibility changes.
//Decrease to favor history and suppress noisy gradient responses. Affects both
//radiance and visibility change detection.

//how strong the smoothing reacts when the light changes
//HIGHER VALUES: gets rid of old light quickly, but more noise
//LOWER VALUES: smoother, but keeps old light longer
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_GRADIENT_SENSITIVITY 4.0

//Shape of the temporal-gradient response after saturation. For gradients in
//[0,1], values above 1 suppress medium changes but retain strong changes; values
//below 1 make the filter react aggressively to small changes. Increase for steadier
//history, decrease toward 1 (or below) to reduce lag. This is not a simple gain.

//controls if medium sized light changes count or not
//HIGHER VALUES: only strong changes are followed quickly, steadier image
//LOWER VALUES: even small changes are followed quickly, less trailing
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_GRADIENT_POWER 4.0

//History length required before gradient-based history rejection begins. Early
//frames use ordinary running-average accumulation while moments become meaningful.
//Increase if startup variance falsely identifies changes; decrease if newly exposed
//pixels take too long to react. This does not prevent accumulation itself.

//how many frames a pixel that just came into view collects before old light can be thrown away
//HIGHER VALUES: calmer start for new areas
//LOWER VALUES: new areas react sooner
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_BOOTSTRAP_FRAMES 4.0

//Upper bound used only when recording/comparing temporal luminance moments.
//It prevents extreme radiance from overwhelming variance and gradient detection;
//it does NOT directly clamp the output SH radiance (the firefly hard limit does).
//Increase to preserve change sensitivity above this brightness; decrease to make
//very bright sources temporally steadier. Units are current pre-exposed luminance.

//max brightness that counts when we measure noise and light changes (this does not darken the image itself)
//HIGHER VALUES: changes in really bright areas get noticed
//LOWER VALUES: really bright lights stay calmer
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_LUMINANCE_LIMIT 64.0

//Minimum confidence stored in velocity.a for accepting reprojection. Samples below
//this value discard all history and restart accumulation.
//Increase for stricter, safer history with more resets/noise at difficult edges.
//Decrease to retain more history, with greater risk of disocclusion ghosting.

//how sure the motion tracking has to be before old light gets reused
//HIGHER VALUES: safer, but more noise on difficult edges
//LOWER VALUES: less noise, but you can get ghosting
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_MIN_REPROJECTION_CONFIDENCE 0.25

//Maximum allowed reprojected displacement measured in HISTORY pixels. Motion above
//this distance rejects history completely. Increase to accumulate through faster
//motion but risk long trails; decrease for cleaner motion with noisier resets.
//Set to 0 or below to disable this motion-distance rejection test.

//anything moving faster than this (pixels per frame) throws away all of its old light (0 = never)
//HIGHER VALUES: less noise in fast motion, but longer trails
//LOWER VALUES: cleaner in motion, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_REJECT_MOTION_PIXELS 16.0

//Minimum world-depth tolerance used when validating each of the four bilinear
//history taps. A tap is accepted only inside max(absolute, depth*relative).
//Increase to reduce history holes around depth noise, but risk foreground/background
//leaks. Decrease for stricter disocclusion rejection. Units match reconstructed
//scene depth (normally Unreal world units/centimeters).

//how much the distance of a pixel can change and still keep its old light, in cm units
//HIGHER VALUES: less noise, but light can leak between objects
//LOWER VALUES: cleaner edges, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_DEPTH_ABSOLUTE_THRESHOLD 2.0

//Depth tolerance as a fraction of the expected/candidate depth. This lets distant
//surfaces tolerate larger absolute reprojection error.
//Increase for more stable distant history; decrease for sharper distant occlusion
//boundaries. Too high commonly appears as trails around moving silhouettes.

//same as the absolute threshold, but this one grows with distance (0.02 = 2% of the distance)
//HIGHER VALUES: calmer scenery in the distance, but trails can appear around moving objects
//LOWER VALUES: cleaner outlines, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_DEPTH_RELATIVE_THRESHOLD 0.02

//read geometry and the stored history depth from the depth-normal mip that matches the filter resolution.
//the reprojection velocity is already loaded from its matching mip, so this compares like with like in the history depth test.
//off uses full-resolution mip 0 and the game's full-resolution scene depth, which alias on thin geometry at reduced resolution.

//uses depth that is at the same resolution as the bounce light, this avoids flicker on thin objects (recommend leaving this on)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_USE_MATCHING_DEPTH_MIP

//accumulate onto last frame's first atrous output instead of this pass's own unfiltered output, as in the SVGF paper.
//the history starts each frame already lightly denoised, so it converges faster and carries less noise forward.
//moments and the history counter still come from this pass, so variance keeps measuring the unfiltered signal.

//builds on top of last frame's already cleaned up image instead of the noisy one, so everything gets clean faster (recommend leaving this on)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_HISTORY_FROM_ATROUS

//when none of the four bilinear history taps pass the depth test, average the consistent texels in the surrounding 3x3 instead of restarting, as in the SVGF paper.
//this keeps history on thin geometry and silhouettes where sub-pixel motion moves the bilinear footprint off the surface.

//if the old light of a pixel can't be used, look at its neighbors before giving up (keeps thin objects and outlines cleaner)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_USE_FALLBACK_SEARCH

//------------------------------ FILTERED GRADIENT (A-SVGF) ------------------------------

//drive the history rejection from the A-SVGF gradient pass, filtered spatially before use, instead of a per-pixel current/history difference.
//noise averages out across the filter while real lighting changes stay coherent, so alpha reacts to changes without flickering on noise.
//the GRADIENT_SENSITIVITY and GRADIENT_POWER controls above shape the result in both modes; GRADIENT_NOISE_SIGMA only applies when this is off.

//checks for light changes over a small area instead of just a single pixel, so we catch actual changes without reacting to noise (recommend leaving this on)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_TEMPORAL_USE_FILTERED_GRADIENT

//gradient filter half-width in taps. the footprint is (2*radius+1)^2 taps.

//(ASVGF_TEMPORAL_USE_FILTERED_GRADIENT ONLY)
//size of the area that gets checked for light changes
//HIGHER VALUES: steadier, but slower
//LOWER VALUES: more precise, and faster
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG RANGE]: [1, 4]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_GRADIENT_FILTER_RADIUS 2

//spacing between gradient taps in pixels. larger values average over a wider area for the same cost.

//(ASVGF_TEMPORAL_USE_FILTERED_GRADIENT ONLY)
//spacing between the pixels that get checked
//HIGHER VALUES: covers a wider area for the same cost
//LOWER VALUES: more precise
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [1, 4]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_GRADIENT_FILTER_STEP 2

//depth tolerance for gradient taps as a fraction of the center depth, so a change on one surface doesn't spill onto another.

//(ASVGF_TEMPORAL_USE_FILTERED_GRADIENT ONLY)
//keeps a light change on one object from spilling onto things at a different distance
//HIGHER VALUES: changes spread further
//LOWER VALUES: changes stay on the same object
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.001, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_GRADIENT_FILTER_DEPTH_RELATIVE_SIGMA 0.05

//standard errors of the filtered gradient treated as noise. the standard error shrinks as more taps agree, so this can stay small.
//increase for steadier history, decrease to react to subtler lighting changes.

//(ASVGF_TEMPORAL_USE_FILTERED_GRADIENT ONLY)
//how much of a light change gets ignored as noise
//HIGHER VALUES: steadier image
//LOWER VALUES: reacts to more subtle light changes
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 16.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_GRADIENT_FILTER_NOISE_SIGMA 2.0

//------------------------------ FIREFLY SUPPRESSION -------------------------------

//Compile-time master switch for both current-neighborhood and history-based
//radiance outlier clamping. Comment out to bypass those adaptive clamps. The hard
//luminance clamp inside SuppressCurrentFrameFirefly remains active because it is
//also a finite-value safety bound outside the conditional block.

//gets rid of "fireflies", those single pixels that are way too bright and flash up in the bounce light
//OFF: bright dots can flicker
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_FIREFLY_FILTER_ENABLE

//Half-width of the current-frame square neighborhood, in pixels. Radius 4 examines
//an up-to-9x9 footprint minus the center (80 candidates), so this is a major cost
//control. Increase for more reliable outlier statistics but substantially more
//texture work and possible cross-feature influence; decrease for speed/locality.

//(ASVGF_FIREFLY_FILTER_ENABLE ONLY)
//how many pixels around get compared to find a firefly
//HIGHER VALUES: more reliable, but MUCH slower
//LOWER VALUES: faster, but misses more
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_FIREFLY_SPATIAL_RADIUS 3

//Multiplier on the spatial neighborhood standard deviation when constructing the
//maximum permitted luminance (mean + allowance). HIGHER values are MORE permissive
//and suppress fewer fireflies; lower values clamp outliers more aggressively.
//Very low values can flatten legitimate small emissives and bright reflections.

//(ASVGF_FIREFLY_FILTER_ENABLE ONLY)
//how much brighter than its neighbors a pixel can be before it counts as a firefly
//HIGHER VALUES: removes less bright dots
//LOWER VALUES: removes more, but small actual lights can get dimmer
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_FIREFLY_SPATIAL_SIGMA 16.0

//Multiplier on historical luminance standard deviation for history-based outlier
//clamping. As above, higher is more permissive and lower is stronger suppression.
//Raise if legitimate lighting changes are being clipped; lower if isolated bright
//samples survive the spatial test and contaminate temporal history.

//(ASVGF_FIREFLY_FILTER_ENABLE ONLY)
//how much brighter than previous frames a pixel can be before it counts as a firefly
//HIGHER VALUES: removes less bright dots
//LOWER VALUES: removes more, but actual light changes can get held back
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_FIREFLY_HISTORY_SIGMA 8.0

//Minimum allowance proportional to the local/history mean luminance. The clamp
//uses max(sigma*stddev, mean*this value, absolute allowance).
//Increase to protect legitimate bright variation (weaker suppression); decrease
//for tighter relative outlier control. 1.0 means a 100%-of-mean allowance.

//(ASVGF_FIREFLY_FILTER_ENABLE ONLY)
//how much brighter than the average around it a pixel is always allowed to be (1 = twice the average is fine)
//HIGHER VALUES: keeps more of the actual bright spots
//LOWER VALUES: removes more bright dots
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_FIREFLY_RELATIVE_ALLOWANCE 4.0

//Absolute minimum luminance allowance used by both firefly tests. It prevents dark
//neighborhoods from clamping every small nonzero sample.
//Increase to preserve dim isolated detail; decrease to remove sparks in dark areas.
//Units are current pre-exposed luminance, so exposure behavior should be checked.

//(ASVGF_FIREFLY_FILTER_ENABLE ONLY)
//brightness difference that is always allowed in dark areas, so we don't remove faint light by mistake
//HIGHER VALUES: keeps more faint light
//LOWER VALUES: removes more sparks in dark places
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_FIREFLY_ABSOLUTE_ALLOWANCE 1.0

//Absolute radiance-luminance safety ceiling. Current SH radiance above this value
//is rescaled, and neighbor statistics are capped to it. Lower values robustly stop
//extreme energy but can crush emissives and cause brightness pumping; higher values
//preserve highlights but allow stronger outliers into temporal history.

//the absolute max brightness for bounce light
//HIGHER VALUES: keeps strong highlights, but bright dots can get through
//LOWER VALUES: very calm, but light from bright sources gets weaker
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_FIREFLY_HARD_LUMINANCE_LIMIT 32.0

//Minimum SUM of geometry-compatible neighbor weights required before applying the
//spatial statistical clamp. It is not a raw neighbor count.
//Increase to avoid unreliable clamping on thin objects/edges (but miss more outliers).
//Decrease to let sparse neighborhoods clamp sooner (with greater false positives).

//(ASVGF_FIREFLY_FILTER_ENABLE ONLY)
//how many matching neighbors we need before we can call a pixel a firefly
//HIGHER VALUES: careful on thin objects, but misses more dots
//LOWER VALUES: removes more dots, but also some actual light
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_FIREFLY_MIN_NEIGHBOR_WEIGHT 0.5

//Minimum world-depth scale for selecting neighbors used by firefly statistics.
//Increase to gather across more nearby depth variation; decrease to isolate depth
//layers. Too high lets unrelated surfaces distort the mean and clamp threshold.

//(ASVGF_FIREFLY_FILTER_ENABLE ONLY)
//how far apart in distance pixels can be and still get compared in the firefly check, in cm units
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_FIREFLY_DEPTH_ABSOLUTE_SIGMA 1.0

//Depth-relative neighbor tolerance for firefly statistics, scaled by sample
//distance. Increase to obtain more samples at distance but risk crossing edges;
//decrease for stricter separation, especially on distant surfaces.

//(ASVGF_FIREFLY_FILTER_ENABLE ONLY)
//same as the absolute one, but this one grows with distance (0.002 = 0.2% of the distance)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_FIREFLY_DEPTH_RELATIVE_SIGMA 0.002

//Exponent on the neighbor-normal dot product for firefly statistics.
//Increase for strict same-surface statistics and better corner preservation.
//Decrease to collect more neighbors on curves/noisy normals. High values can leave
//too little accepted weight for the spatial clamp to activate.

//(ASVGF_FIREFLY_FILTER_ENABLE ONLY)
//how similar two surfaces have to face the same way to get compared in the firefly check
//HIGHER VALUES: only the same surface counts
//LOWER VALUES: curved and bumpy surfaces are compared too
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_FIREFLY_NORMAL_POWER 8.0

//Scales the squared current/history innovation injected into output variance when
//a temporal gradient or firefly suppression is present. This tells later atrous
//passes that a transient region needs more filtering.
//Increase for stronger spatial cleanup after changes, at the cost of blur.
//Decrease to preserve transient detail, with a greater chance of residual sparkle.

//how much extra blur we use right after the light changed or a firefly got removed
//HIGHER VALUES: cleaner, but softer for a moment
//LOWER VALUES: keeps detail, but some sparkle can stay
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_FIREFLY_TRANSIENT_VARIANCE_SCALE 0.25

//---------------------------- RESTIR/TEMPORAL COUPLING ----------------------------

//ReSTIR effective sample count (confidence.x) that maps to full reservoir
//reliability under the logarithmic confidence curve. Increase to demand more
//samples before trusting current radiance, producing smoother but slower response.
//Decrease to trust small reservoirs sooner, producing faster but noisier response.
//This coupling affects radiance only, not occlusion/visibility accumulation.

//how many light samples a pixel has to collect before we fully trust its newest light
//HIGHER VALUES: smoother, but slower to react
//LOWER VALUES: reacts faster, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Temporal
#define HYBRID_RESTIR_REFERENCE_SAMPLE_COUNT 64.0

//Lower bound for current radiance trust when ReSTIR reliability is zero. Trust
//multiplies both the base current-frame alpha and radiance gradient response.
//Increase for faster response and less history dependence with weak reservoirs.
//Decrease for stronger denoising, but potentially longer radiance trails.

//bounce light gets smoothed over a lot of frames, this is the minimum amount we trust the newest frame when its light looks sketchy
//HIGHER VALUES: reacts faster to light changes, but more noise
//LOWER VALUES: smoother, but light can leave trails
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR
#define HYBRID_RESTIR_MIN_CURRENT_TRUST 0.5

//Penalty applied to abs(log2(confidence.y)); confidence.y is expected near 1 when
//reservoir normalization is healthy. Higher values reduce trust more aggressively
//when normalization deviates from 1, favoring temporal history. Lower values make
//the filter less sensitive to normalization error and more responsive/noisy.

//how much sketchy light samples lose their trust in favor of older frames
//HIGHER VALUES: smoother, but slower to react
//LOWER VALUES: reacts faster, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR
#define HYBRID_RESTIR_NORMALIZATION_LOG_PENALTY 0.15

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointClampedSampler : register(s1, space0);

Texture2D<float4> CurrentSHColor0 : register(t0, space0);
Texture2D<float4> CurrentSHColor1 : register(t1, space0);
Texture2D<float4> SceneDepthTexture : register(t8, space0);
Texture2D<float4> PreviousSHColor0 : register(t16, space0);
Texture2D<float4> PreviousSHColor1 : register(t17, space0);
//last frame's ASVGF atrous 1 output (step size 1).
Texture2D<float4> PreviousFilteredSHColor0 : register(t18, space0);
Texture2D<float4> PreviousFilteredSHColor1 : register(t19, space0);
Texture2D<float4> PreviousMomentsHistory : register(t20, space0);
Texture2D<float4> ReprojectionVelocityTexture : register(t21, space0);
Texture2D<float4> PreviousMetadataHistory : register(t22, space0);
Texture2D<float4> CurrentDepthNormal : register(t23, space0);
Texture2D<float4> CurrentReSTIRConfidence : register(t24, space0);

//R: signed luminance change, G: normalizer, B: world depth, A: valid. written by the ASVGF gradient pass.
Texture2D<float4> GradientTexture : register(t25, space0);
//last frame's view rectangle (RenderPass_84:ViewHistory, Previous); dynamic resolution may have rendered it at another size.
Texture2D<float4> PreviousViewHistory : register(t26, space0);

RWTexture2D<float4> OutSHColor0 : register(u0, space0);
RWTexture2D<float4> OutSHColor1 : register(u1, space0);
RWTexture2D<float4> OutMomentsHistory : register(u4, space0);
RWTexture2D<float4> OutMetadataHistory : register(u5, space0);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

struct ASVGFSHHistory
{
    SSGISHData sh;
    float4 moments;
    float4 metadata;
};

SSGISHData LoadCurrentSH(uint2 pixel)
{
    return SSGISHUnpack(
        CurrentSHColor0.Load(int3(pixel, 0)),
        CurrentSHColor1.Load(int3(pixel, 0)));
}

SSGISHData LoadPreviousSH(int2 pixel)
{
    #if defined(ASVGF_TEMPORAL_HISTORY_FROM_ATROUS)
        return SSGISHUnpack(
            PreviousFilteredSHColor0.Load(int3(pixel, 0)),
            PreviousFilteredSHColor1.Load(int3(pixel, 0)));
    #else
        return SSGISHUnpack(
            PreviousSHColor0.Load(int3(pixel, 0)),
            PreviousSHColor1.Load(int3(pixel, 0)));
    #endif
}

void WriteSH(uint2 pixel, SSGISHData value)
{
    float4 color0;
    float4 color1;
    SSGISHPack(value, color0, color1);
    OutSHColor0[pixel] = color0;
    OutSHColor1[pixel] = color1;
}

float ReservoirReliability(float4 confidence)
{
    if (!all(isfinite(confidence)) || confidence.x <= 0.0f)
        return 0.0f;

    float sampleReliability = saturate(log2(1.0f + confidence.x) / log2(1.0f + HYBRID_RESTIR_REFERENCE_SAMPLE_COUNT));
    float normalizationReliability = exp(-abs(log2(max(confidence.y, ASVGF_EPSILON))) * HYBRID_RESTIR_NORMALIZATION_LOG_PENALTY);
    return saturate( sampleReliability * normalizationReliability);
}

//set once per thread in main.
static float DepthNormalMipLevel = 0.0f;
//this frame's view rectangle in output texels (also the gradient's); texels beside it hold an older, larger frame.
static int2 ViewTexelMin = 0;
static int2 ViewTexelMax = 0;

//every texture here follows the scene-buffer layout, so a texel's scene UV addresses the depth-normal mips directly.
float4 SampleGeometry(float2 sceneUV)
{

    return SampleDepthNormalsLevel(CurrentDepthNormal, View_SharedPointClampedSampler, sceneUV, DepthNormalMipLevel, View_InvDeviceZToWorldZTransform);
}

float ReconstructedLuminance(SSGISHData value, float3 worldNormal)
{
    return LuminanceRec709(max(SSGISHEvaluateColor(value, worldNormal), 0.0f));
}

void ClampRadianceLuminance(
    inout SSGISHData value,
    float3 worldNormal,
    float maximumLuminance,
    inout float suppression)
{
    float luminance = ReconstructedLuminance(value, worldNormal);

    if (!isfinite(luminance))
    {
        SSGISHScaleRadiance(value, 0.0f);
        suppression = 1.0f;
        return;
    }

    if (maximumLuminance > 0.0f && luminance > maximumLuminance)
    {
        float scale = maximumLuminance / max(luminance, ASVGF_EPSILON);
        SSGISHScaleRadiance(value, scale);
        suppression = max(suppression, 1.0f - scale);
    }
}

SSGISHData SuppressCurrentFrameFirefly(
    uint2 centerPixel,
    uint2 outputSize,
    float4 centerGeometry,
    SSGISHData current,
    out float suppression)
{
    suppression = 0.0f;
    //the caller already validated this pixel's geometry
    //nonnegative neighbor luminance keeps the spatial limit at least as high as the absolute allowance, capped by the hard limit
    float minimumLimit = min(ASVGF_FIREFLY_ABSOLUTE_ALLOWANCE, ASVGF_FIREFLY_HARD_LUMINANCE_LIMIT);
    float centerLuminance = ReconstructedLuminance(current, centerGeometry.xyz);

    //skip the entire neighborhood when neither clamp could affect this sample
    [branch]
    if (isfinite(centerLuminance) && centerLuminance <= minimumLimit)
        return current;

    ClampRadianceLuminance(current, centerGeometry.xyz, ASVGF_FIREFLY_HARD_LUMINANCE_LIMIT, suppression);

#if defined(ASVGF_FIREFLY_FILTER_ENABLE)
    float weightedFirstMoment = 0.0f;
    float weightedSecondMoment = 0.0f;
    float neighborWeight = 0.0f;
    [loop]
    for (int y = -ASVGF_FIREFLY_SPATIAL_RADIUS; y <= ASVGF_FIREFLY_SPATIAL_RADIUS; ++y)
    {
        [loop]
        for (int x = -ASVGF_FIREFLY_SPATIAL_RADIUS; x <= ASVGF_FIREFLY_SPATIAL_RADIUS; ++x)
        {
            if (x == 0 && y == 0)
                continue;

            int2 candidatePixel = clamp((int2)centerPixel + int2(x, y), ViewTexelMin, ViewTexelMax);
            float2 candidateSceneUV = ((float2)candidatePixel + 0.5f) / (float2)outputSize;
            float4 candidateGeometry = SampleGeometry(candidateSceneUV);
            float geometryWeight = ASVGFGeometryWeight(
                centerGeometry,
                candidateGeometry,
                max(length(float2(x, y)), 1.0f),
                ASVGF_FIREFLY_DEPTH_ABSOLUTE_SIGMA,
                ASVGF_FIREFLY_DEPTH_RELATIVE_SIGMA,
                ASVGF_FIREFLY_NORMAL_POWER);

            if (geometryWeight <= ASVGF_EPSILON)
                continue;

            SSGISHData candidate = LoadCurrentSH((uint2)candidatePixel);

            if (!SSGISHIsFinite(candidate))
                continue;

            float luminance = min(ReconstructedLuminance(candidate, candidateGeometry.xyz), ASVGF_FIREFLY_HARD_LUMINANCE_LIMIT);

            weightedFirstMoment += luminance * geometryWeight;
            weightedSecondMoment += luminance * luminance * geometryWeight;
            neighborWeight += geometryWeight;
        }
    }

    if (neighborWeight >= ASVGF_FIREFLY_MIN_NEIGHBOR_WEIGHT)
    {
        float inverseWeight = rcp(neighborWeight);
        float mean = weightedFirstMoment * inverseWeight;
        float variance = max(weightedSecondMoment * inverseWeight - mean * mean, 0.0f);
        float allowance = max(ASVGF_FIREFLY_SPATIAL_SIGMA * sqrt(variance), max(mean * ASVGF_FIREFLY_RELATIVE_ALLOWANCE, ASVGF_FIREFLY_ABSOLUTE_ALLOWANCE));
        ClampRadianceLuminance(current, centerGeometry.xyz, min(mean + allowance, ASVGF_FIREFLY_HARD_LUMINANCE_LIMIT), suppression);
    }
#endif

    return current;
}

void SuppressHistoryFirefly(
    inout SSGISHData current,
    float3 worldNormal,
    float historyLuminance,
    float historyVariance,
    inout float suppression)
{
#if defined(ASVGF_FIREFLY_FILTER_ENABLE)
    float allowance = max(ASVGF_FIREFLY_HISTORY_SIGMA * sqrt(max(historyVariance, 0.0f)), max(max(historyLuminance, 0.0f) * ASVGF_FIREFLY_RELATIVE_ALLOWANCE, ASVGF_FIREFLY_ABSOLUTE_ALLOWANCE));

    ClampRadianceLuminance(current, worldNormal, min(max(historyLuminance, 0.0f) + allowance, ASVGF_FIREFLY_HARD_LUMINANCE_LIMIT), suppression);
#endif
}

float LoadCurrentDeviceDepth(float2 sceneUV)
{
    #if defined(ASVGF_TEMPORAL_USE_MATCHING_DEPTH_MIP)
        //the same averaged depth the velocity prepass reprojects, so next frame's velocity.z lines up with what we store.
        return CurrentDepthNormal.SampleLevel(View_SharedPointClampedSampler, saturate(sceneUV), DepthNormalMipLevel).a;
    #endif

    uint width;
    uint height;
    SceneDepthTexture.GetDimensions(width, height);
    uint2 size = max(uint2(width, height), uint2(1u, 1u));
    uint2 pixel = SceneUVToTexturePixel(sceneUV, size);
    return SceneDepthTexture.Load(int3(pixel, 0)).r;
}

float4 LoadVelocity(float2 sceneUV, uint2 outputSize)
{
    return LoadPrePassVelocity(ReprojectionVelocityTexture, sceneUV, outputSize);
}

//adds one history texel if it is valid and on the expected surface. spatialWeight is the bilinear weight, or 1 for the fallback search.
void AccumulateHistoryTap(
    int2 pixel,
    float spatialWeight,
    float expectedPreviousDeviceDepth,
    inout ASVGFSHHistory history,
    inout float acceptedWeight)
{
    float4 candidateMetadata = PreviousMetadataHistory.Load(int3(pixel, 0));
    float depthWeight = ASVGFDepthCompatibilityWeight(expectedPreviousDeviceDepth, candidateMetadata.y, View_InvDeviceZToWorldZTransform, ASVGF_TEMPORAL_DEPTH_ABSOLUTE_THRESHOLD, ASVGF_TEMPORAL_DEPTH_RELATIVE_THRESHOLD);
    float weight = spatialWeight * depthWeight;

    if (candidateMetadata.x <= 0.0f || weight <= 0.0f)
        return;

    history.sh = SSGISHWeightedAdd(history.sh, 1.0f, LoadPreviousSH(pixel), weight);
    history.moments += PreviousMomentsHistory.Load(int3(pixel, 0)) * weight;
    history.metadata += candidateMetadata * weight;
    acceptedWeight += weight;
}

bool GatherHistory(
    float2 previousSceneUV,
    ViewRectangle previousView,
    float expectedPreviousDeviceDepth,
    out ASVGFSHHistory history)
{
    history.sh = (SSGISHData)0;
    history.moments = 0.0f;
    history.metadata = 0.0f;
    uint width;
    uint height;
    PreviousSHColor0.GetDimensions(width, height);

    uint2 size = max(uint2(width, height), uint2(1u, 1u));
    //the history follows the scene-buffer layout; only last frame's view rectangle holds valid texels.
    float2 texelPosition = previousSceneUV * (float2)size - 0.5f;
    int2 texelBase = (int2)floor(texelPosition);
    float2 fraction = frac(texelPosition);
    float acceptedWeight = 0.0f;
    int2 previousTexelMin = ViewRectangleTexelMin(previousView, size);
    int2 previousTexelMax = ViewRectangleTexelMax(previousView, size);

    [unroll]
    for (int y = 0; y <= 1; ++y)
    {
        [unroll]
        for (int x = 0; x <= 1; ++x)
        {
            int2 pixel = clamp(texelBase + int2(x, y), previousTexelMin, previousTexelMax);

            float2 axisWeight = float2(
                x == 0 ? 1.0f - fraction.x : fraction.x,
                y == 0 ? 1.0f - fraction.y : fraction.y);

            AccumulateHistoryTap(pixel, axisWeight.x * axisWeight.y, expectedPreviousDeviceDepth, history, acceptedWeight);
        }
    }

    #if defined(ASVGF_TEMPORAL_USE_FALLBACK_SEARCH)
        //the bilinear footprint missed the surface; average whatever consistent texels surround the reprojected point.
        if (acceptedWeight <= ASVGF_EPSILON)
        {
            int2 nearestPixel = (int2)floor(texelPosition + 0.5f);

            [unroll]
            for (int searchY = -1; searchY <= 1; ++searchY)
            {
                [unroll]
                for (int searchX = -1; searchX <= 1; ++searchX)
                {
                    int2 searchPixel = nearestPixel + int2(searchX, searchY);

                    if (any(searchPixel < previousTexelMin) || any(searchPixel > previousTexelMax))
                        continue;

                    AccumulateHistoryTap(searchPixel, 1.0f, expectedPreviousDeviceDepth, history, acceptedWeight);
                }
            }
        }
    #endif

    if (acceptedWeight <= ASVGF_EPSILON)
        return false;

    float inverseWeight = rcp(acceptedWeight);
    SSGISHScale(history.sh, inverseWeight);
    history.moments *= inverseWeight;
    history.metadata *= inverseWeight;

    float exposureRatio = View_PreExposure * View_PreviousOneOverPreExposure;

    if (!isfinite(exposureRatio) || exposureRatio <= 0.0f)
        exposureRatio = 1.0f;

    SSGISHScaleRadiance(history.sh, exposureRatio);
    history.moments.x *= exposureRatio;
    history.moments.y *= exposureRatio * exposureRatio;
    history.metadata.z *= exposureRatio * exposureRatio;

    return
        SSGISHIsFinite(history.sh) &&
        all(isfinite(history.moments)) &&
        all(isfinite(history.metadata));
}

float NoiseCompensatedRelativeChange(
    float currentValue,
    float historyValue,
    float historyVariance)
{
    float standardDeviation = sqrt(max(historyVariance, 0.0f));
    float residual = max(abs(currentValue - historyValue) - ASVGF_TEMPORAL_GRADIENT_NOISE_SIGMA * standardDeviation, 0.0f);

    return saturate(residual / max(abs(historyValue) + standardDeviation, ASVGF_EPSILON));
}

#if defined(ASVGF_TEMPORAL_USE_FILTERED_GRADIENT)
//filters the signed change and its normalizer separately, then divides, as A-SVGF does.
//signed averaging lets zero-mean noise cancel; the remaining offset is compared against its standard error before it counts.
float FilteredTemporalGradient(uint2 centerPixel, uint2 outputSize, float centerWorldDepth, float historyVariance)
{
    float deltaSum = 0.0f;
    float normalizerSum = 0.0f;
    float weightSum = 0.0f;
    float squaredWeightSum = 0.0f;
    float depthTolerance = max(abs(centerWorldDepth) * ASVGF_GRADIENT_FILTER_DEPTH_RELATIVE_SIGMA, ASVGF_EPSILON);
    float spatialFalloff = rcp(max((float)(ASVGF_GRADIENT_FILTER_RADIUS * ASVGF_GRADIENT_FILTER_RADIUS), 1.0f));

    [unroll]
    for (int y = -ASVGF_GRADIENT_FILTER_RADIUS; y <= ASVGF_GRADIENT_FILTER_RADIUS; ++y)
    {
        [unroll]
        for (int x = -ASVGF_GRADIENT_FILTER_RADIUS; x <= ASVGF_GRADIENT_FILTER_RADIUS; ++x)
        {
            int2 pixel = clamp((int2)centerPixel + int2(x, y) * ASVGF_GRADIENT_FILTER_STEP, ViewTexelMin, ViewTexelMax);
            float4 gradient = GradientTexture.Load(int3(pixel, 0));

            if (gradient.w <= 0.0f || !all(isfinite(gradient)))
                continue;

            float weight = exp(-abs(gradient.z - centerWorldDepth) / depthTolerance) * exp(-(float)(x * x + y * y) * spatialFalloff);

            deltaSum += gradient.x * weight;
            normalizerSum += gradient.y * weight;
            weightSum += weight;
            squaredWeightSum += weight * weight;
        }
    }

    if (weightSum <= ASVGF_EPSILON)
        return 0.0f;

    float meanDelta = deltaSum / weightSum;
    float meanNormalizer = normalizerSum / weightSum;

    //effective number of independent taps; the noise left in the mean falls with its square root.
    float effectiveTapCount = max(weightSum * weightSum / max(squaredWeightSum, ASVGF_EPSILON), 1.0f);
    float standardError = sqrt(max(historyVariance, 0.0f) / effectiveTapCount);
    float residual = max(abs(meanDelta) - ASVGF_GRADIENT_FILTER_NOISE_SIGMA * standardError, 0.0f);

    return saturate(residual / max(meanNormalizer, ASVGF_EPSILON));
}
#endif

void WriteReset(
    uint2 pixel,
    SSGISHData current,
    float3 worldNormal,
    float currentDeviceDepth)
{
    float luminance = min(ReconstructedLuminance(current, worldNormal), ASVGF_TEMPORAL_LUMINANCE_LIMIT);
    WriteSH(pixel, current);
    OutMomentsHistory[pixel] = float4(luminance, luminance * luminance, 1.0f, 1.0f);
    OutMetadataHistory[pixel] = float4(currentDeviceDepth > 0.0f ? 1.0f : 0.0f, currentDeviceDepth, 0.0f, 0.0f);
}

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadId : SV_DispatchThreadID)
{
    uint width;
    uint height;
    OutSHColor0.GetDimensions(width, height);
    uint2 outputSize = max(uint2(width, height), uint2(1u, 1u));
    uint2 outputPixel = dispatchThreadId.xy;

    if (any(outputPixel >= outputSize))
        return;

    //the output follows the scene-buffer layout; dynamic resolution renders only the view rectangle inside it.
    ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
    float2 currentSceneUV = ((float2)outputPixel + 0.5f) / (float2)outputSize;
    float2 currentViewUV = ViewRectangleSceneUVToViewUV(currentView, currentSceneUV);
    ViewTexelMin = ViewRectangleTexelMin(currentView, outputSize);
    ViewTexelMax = ViewRectangleTexelMax(currentView, outputSize);

    if (!IsInsideViewUV(currentViewUV))
    {
        WriteSH(outputPixel, (SSGISHData)0);
        OutMomentsHistory[outputPixel] = 0.0f;
        OutMetadataHistory[outputPixel] = 0.0f;
        return;
    }

    #if defined(ASVGF_TEMPORAL_USE_MATCHING_DEPTH_MIP)
        DepthNormalMipLevel = SSGIMatchingMipLevel(CurrentDepthNormal, outputSize);
    #endif

    float4 currentGeometry = SampleGeometry(currentSceneUV);
    SSGISHData current = LoadCurrentSH(outputPixel);

    if (!ASVGFValidGeometry(currentGeometry))
    {
        current = (SSGISHData)0;
        WriteSH(outputPixel, current);
        OutMomentsHistory[outputPixel] = 0.0f;
        OutMetadataHistory[outputPixel] = 0.0f;
        return;
    }

    if (!SSGISHIsFinite(current))
        current = (SSGISHData)0;

    float fireflySuppression;
    current = SuppressCurrentFrameFirefly(outputPixel, outputSize, currentGeometry, current, fireflySuppression);

    float4 confidence = CurrentReSTIRConfidence.Load(int3(outputPixel, 0));
    float reservoirReliability = ReservoirReliability(confidence);
    float currentSampleTrust = lerp(HYBRID_RESTIR_MIN_CURRENT_TRUST, 1.0f, reservoirReliability);
    float currentDeviceDepth = LoadCurrentDeviceDepth(currentSceneUV);
    float4 velocity = LoadVelocity(currentSceneUV, outputSize);
    //the velocity spans both frames' rectangles; last frame's view UV maps through last frame's rectangle.
    float2 previousSceneUV = currentSceneUV - velocity.xy;
    ViewRectangle previousView = LoadViewRectangle(PreviousViewHistory, currentView);
    float2 previousViewUV = ViewRectangleSceneUVToViewUV(previousView, previousSceneUV);

    bool validHistory =
        currentDeviceDepth > 0.0f &&
        currentDeviceDepth <= 1.0f &&
        View_CameraCut < 0.5f &&
        velocity.a >= ASVGF_TEMPORAL_MIN_REPROJECTION_CONFIDENCE &&
        all(isfinite(velocity)) &&
        all(previousSceneUV >= 0.0f) &&
        all(previousSceneUV <= 1.0f) &&
        all(previousViewUV >= 0.0f) &&
        all(previousViewUV <= 1.0f);

    float motionPixels = ViewRectangleMotionTexels(currentView, currentViewUV, previousViewUV, outputSize);

    validHistory = validHistory && (ASVGF_TEMPORAL_REJECT_MOTION_PIXELS <= 0.0f || motionPixels <= ASVGF_TEMPORAL_REJECT_MOTION_PIXELS);

    #if defined(ASVGF_TEMPORAL_DISABLE)
        validHistory = false;
    #endif

    ASVGFSHHistory history;

    if (!validHistory || !GatherHistory(previousSceneUV, previousView, velocity.z, history))
    {
        WriteReset(outputPixel, current, currentGeometry.xyz, currentDeviceDepth);
        return;
    }

    float historyLength = clamp(history.metadata.x, 1.0f, ASVGF_TEMPORAL_MAX_HISTORY);
    float previousColorVariance = max(max(history.moments.y - history.moments.x * history.moments.x, 0.0f), max(history.metadata.z, 0.0f));

    SuppressHistoryFirefly(current, currentGeometry.xyz, history.moments.x, previousColorVariance, fireflySuppression);

    float currentLuminance = min(ReconstructedLuminance(current, currentGeometry.xyz), ASVGF_TEMPORAL_LUMINANCE_LIMIT);

    float colorGradient = 0.0f;

    if (historyLength >= ASVGF_TEMPORAL_BOOTSTRAP_FRAMES)
    {
        #if defined(ASVGF_TEMPORAL_USE_FILTERED_GRADIENT)
            colorGradient = FilteredTemporalGradient(outputPixel, outputSize, currentGeometry.w, previousColorVariance);
        #else
            colorGradient = NoiseCompensatedRelativeChange(currentLuminance, history.moments.x, previousColorVariance);
        #endif
        colorGradient *= (1.0f - fireflySuppression) * currentSampleTrust;
        colorGradient = pow(saturate(colorGradient * ASVGF_TEMPORAL_GRADIENT_SENSITIVITY), ASVGF_TEMPORAL_GRADIENT_POWER);
    }

    float accumulationAlpha = rcp(min(historyLength, ASVGF_TEMPORAL_MAX_HISTORY - 1.0f) + 1.0f);
    float baseColorAlpha = max(ASVGF_TEMPORAL_MIN_ALPHA, accumulationAlpha * currentSampleTrust);

    float colorAlpha = lerp(baseColorAlpha, 1.0f, colorGradient);
    SSGISHData filtered = SSGISHLerpSeparate(history.sh, current, colorAlpha);

    float colorMomentsAlpha = max(colorAlpha, ASVGF_TEMPORAL_MOMENTS_MIN_ALPHA);
    float4 currentMoments = float4(currentLuminance, currentLuminance * currentLuminance, 1.0f, 1.0f);
    float4 filteredMoments;
    filteredMoments.xy = lerp(history.moments.xy, currentMoments.xy, colorMomentsAlpha);
    filteredMoments.zw = lerp(history.moments.zw, currentMoments.zw, 0.0f);
    float colorVariance = max(filteredMoments.y - filteredMoments.x * filteredMoments.x, 0.0f);
    float colorInnovation = currentLuminance - history.moments.x;
    colorVariance = max(colorVariance, max(colorGradient, fireflySuppression) * ASVGF_FIREFLY_TRANSIENT_VARIANCE_SCALE * colorInnovation * colorInnovation);

    WriteSH(outputPixel, filtered);
    OutMomentsHistory[outputPixel] = max(filteredMoments, 0.0f);
    OutMetadataHistory[outputPixel] = float4(min(historyLength + 1.0f, ASVGF_TEMPORAL_MAX_HISTORY), currentDeviceDepth, colorVariance, 0.0f);
}
