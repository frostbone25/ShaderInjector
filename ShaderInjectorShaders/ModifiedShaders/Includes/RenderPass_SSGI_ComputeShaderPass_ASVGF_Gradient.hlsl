//RenderPass_SSGI_ComputeShaderPass_ASVGF_Gradient.hlsl

//|||||||||||||||||||||||||||||||||| SSGI - ASVGF GRADIENT ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - ASVGF GRADIENT ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - ASVGF GRADIENT ||||||||||||||||||||||||||||||||||

//this is the "adaptive" part of A-SVGF: a temporal gradient that tells the temporal pass where lighting really changed.
//per pixel it stores the signed luminance change between this frame's ReSTIR result and last frame's filtered result,
//plus the larger of the two luminances as a normalizer. the temporal pass filters both spatially before dividing them,
//so zero-mean sampling noise cancels out while a real, spatially coherent change survives and raises the blend weight.
//unlike the paper we can't re-shade last frame's samples with the same random numbers, which is why the filtering matters.

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"
#include "LibraryPrePassVelocity.hlsl"

//luminance ceiling for both sides of the comparison, so a single bright outlier can't dominate the filtered gradient.
//units are current pre-exposed luminance.

//max brightness that counts when we check if the light has changed, so one super bright dot can't fool the check
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.1, 256.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_GRADIENT_LUMINANCE_LIMIT 32.0

//minimum velocity confidence for a pixel to produce a gradient. pixels below it are left out of the filter.

//how sure the motion tracking has to be before a pixel is part of the light change check
//HIGHER VALUES: less false alarms, but some real changes get missed
//LOWER VALUES: more pixels are checked, but less reliable
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_GRADIENT_MIN_REPROJECTION_CONFIDENCE 0.25

//minimum world-depth tolerance for each reprojected history tap, in Unreal units (typically cm).

//how much the distance of a pixel can change and still be part of the light change check, in cm units
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_GRADIENT_DEPTH_ABSOLUTE_THRESHOLD 2.0

//history tap depth tolerance as a fraction of scene depth. use whichever tolerance is larger.

//same as the absolute threshold, but this one grows with distance (0.02 = 2% of the distance)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Temporal
#define ASVGF_GRADIENT_DEPTH_RELATIVE_THRESHOLD 0.02

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointClampedSampler : register(s1, space0);

Texture2D<float4> CurrentSHColor0 : register(t0, space0);
Texture2D<float4> CurrentSHColor1 : register(t1, space0);
Texture2D<float4> PreviousFilteredSHColor0 : register(t16, space0);
Texture2D<float4> PreviousFilteredSHColor1 : register(t17, space0);
Texture2D<float4> PreviousMetadataHistory : register(t18, space0);
Texture2D<float4> ReprojectionVelocityTexture : register(t19, space0);
Texture2D<float4> DepthNormal : register(t20, space0);
//last frame's view rectangle (RenderPass_84:ViewHistory, Previous); dynamic resolution may have rendered it at another size.
Texture2D<float4> PreviousViewHistory : register(t21, space0);

// R: signed luminance change (current - previous filtered)
// G: normalizer, max(current, previous) luminance
// B: world depth, so the temporal filter can stay on one surface without resampling geometry
// A: 1 where a gradient was measured, 0 for sky, disocclusions and failed reprojection
RWTexture2D<float4> OutGradient : register(u0, space0);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||

float ClampedLuminance(SSGISHData value, float3 worldNormal)
{
    return min(LuminanceRec709(max(SSGISHEvaluateColor(value, worldNormal), 0.0f)), ASVGF_GRADIENT_LUMINANCE_LIMIT);
}

//same bilinear, depth-validated reprojection as the temporal pass, so both compare against the same history.
bool GatherPreviousFiltered(float2 previousSceneUV, ViewRectangle previousView, float expectedPreviousDeviceDepth, out SSGISHData history)
{
    history = (SSGISHData)0;

    uint width;
    uint height;
    PreviousFilteredSHColor0.GetDimensions(width, height);

    uint2 size = max(uint2(width, height), uint2(1u, 1u));
    //the history follows the scene-buffer layout; only last frame's view rectangle holds valid texels.
    float2 texelPosition = previousSceneUV * (float2)size - 0.5f;
    int2 previousTexelMin = ViewRectangleTexelMin(previousView, size);
    int2 previousTexelMax = ViewRectangleTexelMax(previousView, size);
    int2 texelBase = (int2)floor(texelPosition);
    float2 fraction = frac(texelPosition);
    float acceptedWeight = 0.0f;

    [unroll]
    for (int y = 0; y <= 1; ++y)
    {
        [unroll]
        for (int x = 0; x <= 1; ++x)
        {
            int2 pixel = clamp(texelBase + int2(x, y), previousTexelMin, previousTexelMax);
            float2 axisWeight = float2(x == 0 ? 1.0f - fraction.x : fraction.x, y == 0 ? 1.0f - fraction.y : fraction.y);
            float4 candidateMetadata = PreviousMetadataHistory.Load(int3(pixel, 0));
            float depthWeight = ASVGFDepthCompatibilityWeight(expectedPreviousDeviceDepth, candidateMetadata.y, View_InvDeviceZToWorldZTransform, ASVGF_GRADIENT_DEPTH_ABSOLUTE_THRESHOLD, ASVGF_GRADIENT_DEPTH_RELATIVE_THRESHOLD);
            float weight = axisWeight.x * axisWeight.y * depthWeight;

            if (candidateMetadata.x <= 0.0f || weight <= 0.0f)
                continue;

            SSGISHData candidate = SSGISHUnpack(PreviousFilteredSHColor0.Load(int3(pixel, 0)), PreviousFilteredSHColor1.Load(int3(pixel, 0)));

            if (!SSGISHIsFinite(candidate))
                continue;

            history = SSGISHWeightedAdd(history, 1.0f, candidate, weight);
            acceptedWeight += weight;
        }
    }

    if (acceptedWeight <= ASVGF_EPSILON)
        return false;

    SSGISHScale(history, rcp(acceptedWeight));

    float exposureRatio = View_PreExposure * View_PreviousOneOverPreExposure;

    if (!isfinite(exposureRatio) || exposureRatio <= 0.0f)
        exposureRatio = 1.0f;

    SSGISHScaleRadiance(history, exposureRatio);
    return SSGISHIsFinite(history);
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
    OutGradient.GetDimensions(width, height);
    uint2 outputSize = max(uint2(width, height), uint2(1u, 1u));
    uint2 outputPixel = dispatchThreadId.xy;

    if (any(outputPixel >= outputSize))
        return;

    //the gradient follows the scene-buffer layout; dynamic resolution renders only the view rectangle inside it.
    ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
    float2 currentSceneUV = ((float2)outputPixel + 0.5f) / (float2)outputSize;
    float2 currentViewUV = ViewRectangleSceneUVToViewUV(currentView, currentSceneUV);

    if (!IsInsideViewUV(currentViewUV))
    {
        OutGradient[outputPixel] = 0.0f;
        return;
    }

    //the same prefiltered geometry the trace, ReSTIR and the temporal pass use at this resolution.
    float depthNormalMip = SSGIMatchingMipLevel(DepthNormal, outputSize);
    float4 currentGeometry = SampleDepthNormalsLevel(DepthNormal, View_SharedPointClampedSampler, currentSceneUV, depthNormalMip, View_InvDeviceZToWorldZTransform);

    if (!ASVGFValidGeometry(currentGeometry))
    {
        OutGradient[outputPixel] = 0.0f;
        return;
    }

    //depth is written even when no gradient is measured, so neighbors can still compare against it.
    OutGradient[outputPixel] = float4(0.0f, 0.0f, currentGeometry.w, 0.0f);

    SSGISHData current = SSGISHUnpack(CurrentSHColor0.Load(int3(outputPixel, 0)), CurrentSHColor1.Load(int3(outputPixel, 0)));

    if (!SSGISHIsFinite(current))
        return;

    float4 velocity = LoadPrePassVelocity(ReprojectionVelocityTexture, currentSceneUV, outputSize);
    float2 previousSceneUV = currentSceneUV - velocity.xy;
    ViewRectangle previousView = LoadViewRectangle(PreviousViewHistory, currentView);
    float2 previousViewUV = ViewRectangleSceneUVToViewUV(previousView, previousSceneUV);

    bool canReproject =
        View_CameraCut < 0.5f &&
        all(isfinite(velocity)) &&
        velocity.z > 0.0f &&
        velocity.z <= 1.0f &&
        velocity.a >= ASVGF_GRADIENT_MIN_REPROJECTION_CONFIDENCE &&
        all(previousSceneUV >= 0.0f) &&
        all(previousSceneUV <= 1.0f) &&
        all(previousViewUV >= 0.0f) &&
        all(previousViewUV <= 1.0f);

    SSGISHData previous;

    if (!canReproject || !GatherPreviousFiltered(previousSceneUV, previousView, velocity.z, previous))
        return;

    //both sides are evaluated at the current normal so a change in SH direction counts the same way the temporal blend sees it.
    float currentLuminance = ClampedLuminance(current, currentGeometry.xyz);
    float previousLuminance = ClampedLuminance(previous, currentGeometry.xyz);

    OutGradient[outputPixel] = float4(
        currentLuminance - previousLuminance,
        max(currentLuminance, previousLuminance),
        currentGeometry.w,
        1.0f);
}
