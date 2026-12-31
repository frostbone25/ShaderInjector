//RenderPass_AutoExposure_Temporal.hlsl
//last stage of the automatic exposure meter (pass GameVersion1005_AutoExposure_Temporal, RenderPass_100), run right
//after the ReflectionEnvironment dispatch. it meters the ground-only diffuse luminance pyramid (RenderPass_149, built
//from RenderPass_148) with Watson center weighting, adapts it temporally in log2 space and writes the 1x1
//(log2 luminance, valid) history that the PostProcessFinal replacement turns into an exposure.
//
//the sky has no lighting yet at ReflectionEnvironment, so it is either left out of the meter or (default) metered as a
//neutral middle gray: AUTO_EXPOSURE_MIDDLE_GRAY is exactly the luminance the final exposure maps to 0 EV, so sky pixels
//neither raise nor lower the exposure and dark ground framed against a bright sky can no longer drive it up.
//
//one 16x16 group: every thread meters a strided slice of the grid and a groupshared tree sums the slices.
#include "ShaderIncludes.hlsl"
#include "LibraryAutoExposureWatsonMetering.hlsl"

//AUTO_EXPOSURE_MIDDLE_GRAY, shared with PostProcessFinal so the sky's neutral reading matches the final exposure.
#include "LibraryAutoExposure.hlsl"

//ReflectionEnvironment binds the camera view buffer at b1; this pass inherits that binding.
//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| CONFIGURATION - AUTO EXPOSURE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - AUTO EXPOSURE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - AUTO EXPOSURE ||||||||||||||||||||||||||||||||||

//rate used when the scene becomes brighter and exposure must darken, in exponential response per second.

//(AUTO_EXPOSURE ONLY)
//how fast the image gets darker when you walk into a bright place
//HIGHER VALUES: adapts quickly
//LOWER VALUES: adapts slowly, like your eyes would
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 3.0
//[CONFIG RANGE]: [0.0, 20.0]
// [CONFIG CATEGORY]: Post Processing | Automatic Exposure
#define AUTO_EXPOSURE_TEMPORAL_BRIGHT_SCENE_SPEED 3.0

//rate used when the scene becomes darker and exposure must brighten, in exponential response per second.

//(AUTO_EXPOSURE ONLY)
//how fast the image gets brighter when you walk into a dark place
//HIGHER VALUES: adapts quickly
//LOWER VALUES: adapts slowly, like your eyes would
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 3.0
//[CONFIG RANGE]: [0.0, 20.0]
// [CONFIG CATEGORY]: Post Processing | Automatic Exposure
#define AUTO_EXPOSURE_TEMPORAL_DARK_SCENE_SPEED 3.0

//blend between the uniform full-frame average at 0 and the watson meter at 1.
//use 1 for the supplied center weighting; lowering this includes more of the full-frame average.

//(AUTO_EXPOSURE ONLY)
//what part of the screen decides the exposure, 0 is the whole screen equally and 1 is mostly the center
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
//[CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Post Processing | Automatic Exposure
#define AUTO_EXPOSURE_TEMPORAL_CENTER_FOCUS 1.0

//maximum width or height (over the view) of the sampled luminance mip; higher values resolve the central weighting
//more finely. the luminance pyramid starts at 1/8 resolution, so 64 meters 1080p at its third level (60x34).

//(AUTO_EXPOSURE ONLY)
//size of the small image that is used to measure brightness
//HIGHER VALUES: more precise about the center of the screen
//LOWER VALUES: rougher, but slightly faster
//
//PERFORMANCE IMPACT: Low
//[CONFIG TYPE]: int
//[CONFIG DEFAULT]: 64
//[CONFIG RANGE]: [16, 128]
// [CONFIG CATEGORY]: Post Processing | Automatic Exposure
#define AUTO_EXPOSURE_WATSON_METER_MAX_DIMENSION 64

//meters sky pixels (no depth) as a neutral brightness: one that, by itself, neither raises nor lowers the exposure.
//this keeps shadowed objects seen against a bright sky (looking towards the sun) from pushing the exposure up and
//over-exposing the image, and looking at the sky settles towards the neutral exposure.
//OFF: the sky is left out of the meter, the exposure follows the ground alone and holds while looking at the sky.

//(AUTO_EXPOSURE ONLY)
//treats the sky as if it had a normal brightness when measuring, so a super bright sky doesn't throw off the exposure of everything else
//OFF: the sky is ignored, only the ground counts
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Post Processing | Automatic Exposure
#define AUTO_EXPOSURE_SKY_NEUTRAL_METERING

//(AUTO_EXPOSURE_SKY_NEUTRAL_METERING) shifts how bright the sky is metered, in EV (stops) away from neutral.
//0 = neutral. POSITIVE VALUES: the sky reads darker, so scenes with sky in view are exposed brighter.
//NEGATIVE VALUES: the sky reads brighter, so scenes with sky in view are exposed darker.

//(AUTO_EXPOSURE_SKY_NEUTRAL_METERING ONLY)
//how bright we pretend the sky is when measuring, in EV (0 = neutral)
//HIGHER VALUES: scenes with sky in view get brighter
//LOWER VALUES: scenes with sky in view get darker
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0
// [CONFIG RANGE]: [-4.0, 4.0]
// [CONFIG CATEGORY]: Post Processing | Automatic Exposure
#define AUTO_EXPOSURE_SKY_METERING_EV 0.0

//with the sky left out of the meter (AUTO_EXPOSURE_SKY_NEUTRAL_METERING off), when the meter's ground share drops below
//this (looking almost straight at the sky) the new reading is trusted proportionally less and the exposure holds.
//[NO CONFIG]
#define AUTO_EXPOSURE_MINIMUM_GROUND_SHARE 0.05

//keep the existing temporal reference period; the view projection is used only for metering angles.
//[NO CONFIG]
#define AUTO_EXPOSURE_TEMPORAL_REFERENCE_DELTA_TIME (1.0f / 60.0f)

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//t24+ stays clear of ReflectionEnvironment's t0-t14 and the SSGI replacement's t15-t18.

//RenderPass_149:MipChain, scene-buffer layout at 1/8 resolution: x = mean ground diffuse luminance, y = ground share.
Texture2D<float2> LuminanceMipChain : register(t24, space0);
Texture2D<float2> PreviousExposureHistory : register(t25, space0);

RWTexture2D<float2> ExposureHistoryOutput : register(u0, space0);

//|||||||||||||||||||||||||||||||||| WATSON METER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| WATSON METER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| WATSON METER ||||||||||||||||||||||||||||||||||

float2 AutoExposureWatsonCameraTanHalfFOV()
{
    //perspective projection scales are cotangent of each half FOV, so their reciprocals give tan(half FOV).
    //use the unjittered projection to keep the meter stable under temporal antialiasing.
    float2 projectionScale = abs(float2(View_ViewToClipNoAA[0][0], View_ViewToClipNoAA[1][1]));

    return AutoExposureWatsonValidatedTanHalfFOV(rcp(max(projectionScale, 1.0e-6f.xx)));
}

//the bounded metering grid over the view's part of one pyramid level.
struct AutoExposureMeterGrid
{
    ViewRectangle view;
    uint meterMip;
    uint2 levelSize;
    uint sampleWidth;
    uint sampleHeight;
    float2 inverseSampleDimensions;
    float2 tanHalfFOV;
};

AutoExposureMeterGrid AutoExposureSelectMeterGrid()
{
    AutoExposureMeterGrid grid;
    grid.view = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);

    //dynamic resolution renders only the view rectangle, so size the grid from the view's share of each level.
    float2 viewFraction = saturate(View_ViewSizeAndInvSize.xy * View_BufferSizeAndInvSize.zw);

    uint levelWidth;
    uint levelHeight;
    uint mipCount;
    LuminanceMipChain.GetDimensions(0u, levelWidth, levelHeight, mipCount);

    uint terminalMip = max(mipCount, 1u) - 1u;
    grid.meterMip = 0u;
    grid.levelSize = uint2(max(levelWidth, 1u), max(levelHeight, 1u));
    float2 viewExtent = max(float2(grid.levelSize) * viewFraction, 1.0f.xx);

    [loop]
    while (max(viewExtent.x, viewExtent.y) > (float)max(AUTO_EXPOSURE_WATSON_METER_MAX_DIMENSION, 1u) && grid.meterMip < terminalMip)
    {
        grid.meterMip += 1u;
        grid.levelSize = max(grid.levelSize >> 1u, uint2(1u, 1u));
        viewExtent = max(float2(grid.levelSize) * viewFraction, 1.0f.xx);
    }

    grid.tanHalfFOV = AutoExposureWatsonCameraTanHalfFOV();

    //one sample per covered texel, also bounded if the chain has fewer levels than expected.
    uint2 sampleDimensions = min((uint2)ceil(viewExtent), uint2(max(AUTO_EXPOSURE_WATSON_METER_MAX_DIMENSION, 1u), max(AUTO_EXPOSURE_WATSON_METER_MAX_DIMENSION, 1u)));
    grid.sampleWidth = max(sampleDimensions.x, 1u);
    grid.sampleHeight = max(sampleDimensions.y, 1u);
    grid.inverseSampleDimensions = rcp(float2(grid.sampleWidth, grid.sampleHeight));
    return grid;
}

//one grid sample: watson.x = weight * ground luminance, watson.y = weight * ground share, uniform = the same without
//the Watson weight, weight = the Watson weight alone (for the meter's ground share).
struct AutoExposureMeterSample
{
    float4 sums;  //x = watson luminance, y = watson ground, z = uniform luminance, w = uniform ground
    float weight;
};

AutoExposureMeterSample AutoExposureMeterSampleZero()
{
    AutoExposureMeterSample result;
    result.sums = 0.0f.xxxx;
    result.weight = 0.0f;
    return result;
}

//x is the ground luminance averaged over ALL view pixels with the sky as 0, and y the ground share, so
//x + (1 - y) * skyLuminance is exactly the per-pixel mean with every sky pixel read as skyLuminance (this holds at every
//pyramid level, since both are plain averages). the whole view then counts as metered.
//skyLuminance defaults to AUTO_EXPOSURE_MIDDLE_GRAY, the luminance PostProcessFinal maps to 0 EV (log2(middle gray /
//luminance) = 0), so the sky alone neither raises nor lowers the exposure at any AUTO_EXPOSURE_STRENGTH.
float2 AutoExposureMeterSkyAsNeutral(float2 levelSample)
{
    float skyLuminance = AUTO_EXPOSURE_MIDDLE_GRAY * exp2(-AUTO_EXPOSURE_SKY_METERING_EV);
    float skyShare = saturate(1.0f - levelSample.y);

    return float2(levelSample.x + skyShare * max(skyLuminance, 0.0f), 1.0f);
}

AutoExposureMeterSample AutoExposureWatsonGridSample(AutoExposureMeterGrid grid, uint sampleX, uint sampleY)
{
    float2 viewUV = (float2(sampleX, sampleY) + 0.5f) * grid.inverseSampleDimensions;
    float2 sceneUV = ViewRectangleViewUVToSceneUV(grid.view, viewUV);
    uint2 samplePixel = min((uint2)(sceneUV * float2(grid.levelSize)), grid.levelSize - 1u);

    //texture y points down; the model's upper visual field is positive y.
    float2 meterNDC = float2(viewUV.x * 2.0f - 1.0f, 1.0f - viewUV.y * 2.0f);
    float sampleWeight = (float)AutoExposureWatsonSampleWeight(meterNDC, grid.tanHalfFOV);

    //x is already ground luminance averaged over all pixels (sky contributes 0), y the ground share.
    float2 levelSample = LuminanceMipChain.Load(int3(samplePixel, grid.meterMip));
    levelSample = all(isfinite(levelSample)) ? max(levelSample, 0.0f.xx) : 0.0f.xx;

#if defined(AUTO_EXPOSURE_SKY_NEUTRAL_METERING)
    levelSample = AutoExposureMeterSkyAsNeutral(levelSample);
#endif

    AutoExposureMeterSample result;
    result.sums = float4(levelSample * sampleWeight, levelSample);
    result.weight = sampleWeight;
    return result;
}

//total sums -> (log2 luminance, trust). trust 0 = no ground in view, keep the previous exposure.
float2 AutoExposureMeterLogLuminance(AutoExposureMeterSample total, uint sampleCount)
{
    float focus = saturate(AUTO_EXPOSURE_TEMPORAL_CENTER_FOCUS);

    float watsonLuminance = total.sums.x / max(total.sums.y, 1.0e-6f);
    float uniformLuminance = total.sums.z / max(total.sums.w, 1.0e-6f);
    float watsonGroundShare = total.sums.y / max(total.weight, 1.0e-6f);
    float uniformGroundShare = total.sums.w / max((float)sampleCount, 1.0f);

    float logLuminance = lerp(log2(max(uniformLuminance, 1.0e-5f)), log2(max(watsonLuminance, 1.0e-5f)), focus);
    float groundShare = lerp(uniformGroundShare, watsonGroundShare, focus);
    float trust = saturate(groundShare / AUTO_EXPOSURE_MINIMUM_GROUND_SHARE);

    if (!isfinite(logLuminance))
        trust = 0.0f;

    return float2(logLuminance, trust);
}

//metered log luminance -> temporally adapted log luminance, written as (logLuminance, valid).
float2 AutoExposureResolveTemporalState(float2 meter)
{
    float2 previousState = PreviousExposureHistory.Load(int3(0, 0, 0));
    bool historyValid = previousState.y > 0.5f && all(isfinite(previousState));

    if (!historyValid)
    {
        //no history and nothing but (unmetered) sky: stay invalid (PostProcessFinal then uses an exposure of 1) until ground shows.
        if (meter.y <= 0.0f)
            return 0.0f.xx;

        return float2(clamp(meter.x, -16.0f, 16.0f), 1.0f);
    }

    //with little ground in view the reading is mostly noise; lean on the history instead.
    float currentLogLuminance = lerp(previousState.x, meter.x, meter.y);

    float adaptationSpeed = AUTO_EXPOSURE_TEMPORAL_DARK_SCENE_SPEED;

    if (currentLogLuminance > previousState.x)
        adaptationSpeed = AUTO_EXPOSURE_TEMPORAL_BRIGHT_SCENE_SPEED;

    //exponential adaptation in log-luminance/exposure-stop space.
    float deltaTime = AUTO_EXPOSURE_TEMPORAL_REFERENCE_DELTA_TIME;
    float historyBlend = 1.0f - exp(-max(adaptationSpeed, 0.0f) * deltaTime);
    float adaptedLogLuminance = lerp(previousState.x, currentLogLuminance, saturate(historyBlend));

    return float2(clamp(adaptedLogLuminance, -16.0f, 16.0f), 1.0f);
}

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//dispatch exactly one group.

//[NO CONFIG]
#define AUTO_EXPOSURE_COMPUTE_GROUP_SIZE 256

groupshared float4 gAutoExposurePartialSums[AUTO_EXPOSURE_COMPUTE_GROUP_SIZE];
groupshared float gAutoExposurePartialWeights[AUTO_EXPOSURE_COMPUTE_GROUP_SIZE];

[numthreads(16, 16, 1)]
void main(uint groupIndex : SV_GroupIndex)
{
    AutoExposureMeterGrid grid = AutoExposureSelectMeterGrid();
    uint sampleCount = grid.sampleWidth * grid.sampleHeight;

    AutoExposureMeterSample partialSum = AutoExposureMeterSampleZero();

    [loop]
    for (uint sampleIndex = groupIndex; sampleIndex < sampleCount; sampleIndex += AUTO_EXPOSURE_COMPUTE_GROUP_SIZE)
    {
        AutoExposureMeterSample value = AutoExposureWatsonGridSample(grid, sampleIndex % grid.sampleWidth, sampleIndex / grid.sampleWidth);
        partialSum.sums += value.sums;
        partialSum.weight += value.weight;
    }

    gAutoExposurePartialSums[groupIndex] = partialSum.sums;
    gAutoExposurePartialWeights[groupIndex] = partialSum.weight;
    GroupMemoryBarrierWithGroupSync();

    [unroll]
    for (uint stride = AUTO_EXPOSURE_COMPUTE_GROUP_SIZE / 2u; stride > 0u; stride >>= 1u)
    {
        if (groupIndex < stride)
        {
            gAutoExposurePartialSums[groupIndex] += gAutoExposurePartialSums[groupIndex + stride];
            gAutoExposurePartialWeights[groupIndex] += gAutoExposurePartialWeights[groupIndex + stride];
        }

        GroupMemoryBarrierWithGroupSync();
    }

    if (groupIndex == 0u)
    {
        AutoExposureMeterSample total;
        total.sums = gAutoExposurePartialSums[0];
        total.weight = gAutoExposurePartialWeights[0];

        ExposureHistoryOutput[uint2(0u, 0u)] = AutoExposureResolveTemporalState(AutoExposureMeterLogLuminance(total, sampleCount));
    }
}
