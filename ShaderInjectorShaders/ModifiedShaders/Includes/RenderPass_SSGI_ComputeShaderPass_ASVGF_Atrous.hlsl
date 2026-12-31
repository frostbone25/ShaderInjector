//RenderPass_SSGI_ComputeShaderPass_ASVGF_Atrous.hlsl

//|||||||||||||||||||||||||||||||||| SSGI - ASVGF ATROUS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - ASVGF ATROUS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - ASVGF ATROUS ||||||||||||||||||||||||||||||||||

//this is the second stage spatial filtering that we do on the SSGI, which is applying an atrous filter to smooth out results across space.
//the ReSTIR that we do shortly after is helping us significantly with reducing and stabilizing the noise from the SSGI.
//however ReSTIR alone is not enough to retain smooth and clean results, so we need to do additional filtering which is what this ASVGF is here for.
//this performs a sptial "blur" that is applied in multiple stages, the level of blurring that happens is determined by...
// - depth/positional differences
// - normal differences
// - variance
// - luminance (biased towards bright pixels)
//NOTE: occlusion or "visibility" is treated a bit differently, so as to preserve it's look

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//------------------------------ ATROUS TUNING GUIDE ------------------------------
//Each pass uses a 5x5 B3-spline kernel without its four corners (1.6 % of its weight). ASVGF_ATROUS_STEP_SIZE is supplied by
//the five pass wrappers as 1, 2, 4, 8, and 16 pixels, so later passes cover a
//larger area without increasing the 20-tap count. Bridge samples prevent those
//large sparse steps from jumping across thin geometry.
//
//Recommended tuning order:
//  1. Set the depth and normal controls so geometry edges remain stable.
//  2. Adjust COLOR_PHI and VISIBILITY_PHI for the desired noise/detail balance.
//  3. Change the luminance/variance floors only to solve a specific instability.

//skips the blur that cleans up the noise in the bounce light
//ON: faster, but you will definitely see the noise
//OFF: blur is on (recommended)
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
#define ASVGF_ATROUS_DISABLE

//filter with 13 taps in a diamond instead of 21 in a rounded square. the outer taps weigh more, so the blur is as wide as before.
//faster, with slightly less noise removed per pass.

//OPTIMIZATION: uses less samples for the blur, but spread just as wide
//ON: faster, but slightly more noise can stay
//OFF: full quality blur
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
//#define ASVGF_ATROUS_SMALL_KERNEL

//Minimum world-depth scale accepted by the bilateral geometry weight. Depth
//tolerance is max(this value, relative tolerance below), and depth weight is
//exp(-depthDifference / tolerance). Units match reconstructed scene depth
//(normally Unreal world units/centimeters).
//Increase: more smoothing across nearby depth layers; fewer holes around noisy depth.
//Decrease: sharper depth separation; may leave noise or halos at grazing surfaces.
//Too high can leak GI across contact edges and thin objects.

//how far apart in distance two pixels can be and still get blurred together, in cm units
//HIGHER VALUES: smoother, but light can leak between objects
//LOWER VALUES: sharper edges, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
#define ASVGF_ATROUS_DEPTH_ABSOLUTE_SIGMA 1.0

//Depth tolerance as a fraction of scene depth, additionally scaled by tap
//distance. This keeps the filter usable at long viewing distances, where a fixed
//absolute tolerance would become excessively strict.
//Increase: permits more distant/later-pass taps and produces a smoother result.
//Decrease: preserves depth edges and small distant geometry more aggressively.
//Too high causes foreground/background bleeding; too low makes distant noise persist.

//same as the absolute one, but this one grows with distance (0.01 = 1% of the distance), so it matters more for things far away
//HIGHER VALUES: smoother in the distance, but light can leak between objects
//LOWER VALUES: sharper edges, but more noise in the distance
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
#define ASVGF_ATROUS_DEPTH_RELATIVE_SIGMA 0.15

//Exponent applied to saturate(dot(centerNormal, candidateNormal)).
//Increase: rejects differently oriented surfaces more strongly and preserves corners.
//Decrease: smooths more freely across curved surfaces and noisy/filtered normals.
//1 is permissive; 4 is moderate; 16-64 is very strict. Excessively high values
//can break the filter into visible normal facets.

//how strict the blur is about stopping at corners and bends (1 is loose, 4 is medium, 16 to 64 is very strict)
//HIGHER VALUES: keeps corners crisp, but noise can stay on curved surfaces
//LOWER VALUES: smoother on curves, but corners get softer
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
#define ASVGF_ATROUS_NORMAL_POWER 4.0

//Scales the color-luminance standard deviation used by the edge-stopping term:
//exp(-abs(candidateLuminance-centerLuminance) / tolerance).
//Increase: accepts larger lighting differences, reducing noise but allowing light bleed.
//Decrease: preserves lighting contrast, but can lock in noise and bright speckles.
//This affects radiance SH only; occlusion uses VISIBILITY_PHI independently.

//how different in brightness two pixels can be and still get blurred together
//HIGHER VALUES: smoother, but light and shadow can wash into each other
//LOWER VALUES: keeps the contrast, but noise and bright specks can stay
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
#define ASVGF_ATROUS_COLOR_PHI 1.0

//Minimum color tolerance expressed as a fraction of the center luminance. The
//effective tolerance is max(COLOR_PHI*standardDeviation,
//centerLuminance*this value, epsilon). It stops nearly zero variance from making
//the filter completely reject neighbors in bright, otherwise stable regions.
//Increase: more smoothing in bright/high-contrast areas; may wash lighting boundaries.
//Decrease: tighter bright-region detail; may reveal quantization or temporal shimmer.

//minimum amount of blur in bright calm areas, as a fraction of their brightness (0.02 = 2%)
//HIGHER VALUES: smoother bright areas, but light edges can wash out
//LOWER VALUES: tighter detail, but can shimmer
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
#define ASVGF_ATROUS_LUMINANCE_RELATIVE_FLOOR 0.02

//Numerical floor for color/visibility variance. It is used before square roots
//and is also written as the minimum output variance for the next atrous pass.
//Increase only if zero/tiny variance causes taps to reject everything or flicker.
//A value that is too high reports artificial uncertainty, broadens filtering, and
//can permanently soften the result. Lower values are sharper but less robust.

//the smallest amount of noise the blur always assumes is there
//HIGHER VALUES: always blurs a little, softer image
//LOWER VALUES: sharper, but can flicker
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
#define ASVGF_ATROUS_VARIANCE_FLOOR 0.000001

//read geometry from the depth-normal mip that matches the filter resolution, the same prefiltered geometry the trace and ReSTIR use.
//off samples full-resolution mip 0, which aliases on thin geometry at reduced resolution.

//uses depth that is at the same resolution as the bounce light, this avoids flicker on thin objects (recommend leaving this on)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
#define ASVGF_ATROUS_USE_MATCHING_DEPTH_MIP

//blur the center variance with a 3x3 gaussian before it sets the color tolerance, as in the SVGF paper, so the edge-stopping weight isn't itself noisy.
//the tolerance then comes from the center alone; raise COLOR_PHI by about 1.4 to keep the previous filter width.

//smooths out the noise estimate before the blur uses it, so the blur itself isn't noisy (recommend leaving this on)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
#define ASVGF_ATROUS_USE_VARIANCE_PREFILTER

//use the game's screen-space AO as a guide to preserve contacts.
//equal AO values get full weight, and AO only changes how much of each neighbor we blend in.

//uses the ambient occlusion as a guide to keep the shading where objects touch, instead of blurring it away
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
#define ASVGF_ATROUS_USE_SSAO_GUIDE

//maximum reduction in neighbor weight across an AO edge.
//0 keeps the original blend and 1 can fade the neighbor to zero.

//(ASVGF_ATROUS_USE_SSAO_GUIDE ONLY)
//how much those contact areas are protected from the blur, 0 is not at all and 1 is fully
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
#define ASVGF_ATROUS_SSAO_GUIDE_STRENGTH 1.0

//AO difference at which the guide reaches its maximum reduction.
//smaller values preserve subtler contact edges but can leave more noise.

//(ASVGF_ATROUS_USE_SSAO_GUIDE ONLY)
//how visible a contact edge has to be before it gets fully protected
//HIGHER VALUES: only strong edges are kept, smoother image
//LOWER VALUES: faint edges are kept too, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.01, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Atrous
#define ASVGF_ATROUS_SSAO_FADE_CONTRAST 0.2

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointWrappedSampler : register(s0, space0);
SamplerState View_SharedPointClampedSampler : register(s1, space0);
SamplerState View_SharedBilinearWrappedSampler : register(s2, space0);
SamplerState View_SharedBilinearClampedSampler : register(s3, space0);
SamplerState View_SharedTrilinearClampedSampler : register(s4, space0);

Texture2D<float4> InputSHColor0 : register(t0, space0);
Texture2D<float4> InputSHColor1 : register(t1, space0);
Texture2D<float4> InputVariance : register(t16, space0);
Texture2D<float4> DepthNormal : register(t17, space0);

RWTexture2D<float4> OutSHColor0 : register(u0, space0);
RWTexture2D<float4> OutSHColor1 : register(u1, space0);
RWTexture2D<float4> OutVariance : register(u4, space0);

#if defined(ASVGF_ATROUS_USE_SSAO_GUIDE)
//inherited from the reflection environment at t10. the R8 channel stores visibility, with 1 meaning unoccluded.
Texture2D<float> AmbientOcclusionTexture : register(t10, space0);
#endif

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| CONSTANTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANTS ||||||||||||||||||||||||||||||||||

static const float ASVGF_ATROUS_KERNEL[5] =
{
    1.0f / 16.0f,
    4.0f / 16.0f,
    6.0f / 16.0f,
    4.0f / 16.0f,
    1.0f / 16.0f
};

//NOTE: 2 Texture Samples
SSGISHData SampleSH(float2 viewUV)
{
    return SSGISHUnpack(
        InputSHColor0.SampleLevel(View_SharedTrilinearClampedSampler, viewUV, 0.0f),
        InputSHColor1.SampleLevel(View_SharedTrilinearClampedSampler, viewUV, 0.0f));
}

//NOTE: 1 Texutre Sample
float4 SampleVariance(float2 viewUV)
{
    return InputVariance.SampleLevel(View_SharedTrilinearClampedSampler, viewUV, 0.0f);
}

void WriteSH(uint2 pixel, SSGISHData value)
{
    float4 color0;
    float4 color1;
    SSGISHPack(value, color0, color1);
    OutSHColor0[pixel] = color0;
    OutSHColor1[pixel] = color1;
}

//set once per thread in main.
static float DepthNormalMipLevel = 0.0f;

//NOTE: 1 Texture Sample
//every texture here follows the scene-buffer layout, so the filter's scene UV addresses the depth-normal mips directly.
float4 SampleGeometry(float2 sceneUV)
{
    return SampleDepthNormalsLevel(DepthNormal, View_SharedTrilinearClampedSampler, sceneUV, DepthNormalMipLevel, View_InvDeviceZToWorldZTransform);
}

#if defined(ASVGF_ATROUS_USE_VARIANCE_PREFILTER)
//NOTE: 9 Texture Loads
float PrefilterCenterVariance(uint2 centerPixel, int2 viewTexelMin, int2 viewTexelMax)
{
    float weightedVariance = 0.0f;
    float weightSum = 0.0f;

    [unroll]
    for (int y = -1; y <= 1; ++y)
    {
        [unroll]
        for (int x = -1; x <= 1; ++x)
        {
            int2 pixel = clamp((int2)centerPixel + int2(x, y), viewTexelMin, viewTexelMax);
            float4 variance = InputVariance.Load(int3(pixel, 0));

            //skip sky and reset pixels so their zero variance doesn't pull silhouettes toward a hard edge stop.
            if (variance.z <= 0.0f || !all(isfinite(variance)))
                continue;

            float weight = (x == 0 ? 2.0f : 1.0f) * (y == 0 ? 2.0f : 1.0f);
            weightedVariance += max(variance.r, 0.0f) * weight;
            weightSum += weight;
        }
    }

    return weightedVariance / max(weightSum, ASVGF_EPSILON);
}
#endif

#if defined(ASVGF_ATROUS_USE_SSAO_GUIDE)
//NOTE: 1 Texture Sample
float SampleAmbientVisibility(float2 sceneUV)
{
    //the game's AO uses the same scene-buffer layout as the filter's textures.

    return AmbientOcclusionTexture.SampleLevel(View_SharedBilinearClampedSampler, sceneUV, 0.0f);
}
#endif

void AccumulateSH(
    inout SSGISHData sum,
    SSGISHData candidate,
    float colorWeight)
{
    sum.L0 += candidate.L0 * colorWeight;
    sum.L1X += candidate.L1X * colorWeight;
    sum.L1Y += candidate.L1Y * colorWeight;
    sum.L1Z += candidate.L1Z * colorWeight;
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

    float2 inverseOutputSize = rcp((float2)outputSize);
    float2 centerUV = ((float2)outputPixel + 0.5f) * inverseOutputSize;

    //dynamic resolution renders only the view rectangle; texels beside it hold an older, larger frame.
    ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);

    if (!IsInsideViewUV(ViewRectangleSceneUVToViewUV(currentView, centerUV)))
    {
        WriteSH(outputPixel, (SSGISHData)0);
        OutVariance[outputPixel] = 0.0f;
        return;
    }

    #if defined(ASVGF_ATROUS_USE_MATCHING_DEPTH_MIP)
        DepthNormalMipLevel = SSGIMatchingMipLevel(DepthNormal, outputSize);
    #endif

    //NOTE: 2 Texture Samples
    SSGISHData center = SampleSH(centerUV);

    //NOTE: 1 Texture Sample
    float4 centerVariance = SampleVariance(centerUV);

    //NOTE: 1 Texture Sample
    float4 centerGeometry = SampleGeometry(centerUV);

    #if defined(ASVGF_ATROUS_DISABLE)
        WriteSH(outputPixel, center);
        OutVariance[outputPixel] = centerVariance;
        return;
    #endif

    if (!ASVGFValidGeometry(centerGeometry) || centerVariance.z <= 0.0f)
    {
        WriteSH(outputPixel, center);
        OutVariance[outputPixel] = centerVariance;
        return;
    }

    float3 centerRadiance = max(SSGISHEvaluateColor(center, centerGeometry.xyz), 0.0f);
    float centerLuminance = LuminanceRec709(centerRadiance);

    #if defined(ASVGF_ATROUS_USE_VARIANCE_PREFILTER)
        //the tolerance is constant across the kernel, so compute it once.
        float prefilteredStandardDeviation = sqrt(max(PrefilterCenterVariance(outputPixel, ViewRectangleTexelMin(currentView, outputSize), ViewRectangleTexelMax(currentView, outputSize)), ASVGF_ATROUS_VARIANCE_FLOOR));
    #endif

    SSGISHData coefficientSum = (SSGISHData)0;
    float colorWeightSum = 0.0f;
    float colorVarianceNumerator = 0.0f;

    #if defined(ASVGF_ATROUS_USE_SSAO_GUIDE)
        //NOTE: 1 Texture Sample
        float centerAmbientVisibility = SampleAmbientVisibility(centerUV);
        float guideStrength = saturate(ASVGF_ATROUS_SSAO_GUIDE_STRENGTH);
        float fadeContrast = max(ASVGF_ATROUS_SSAO_FADE_CONTRAST, ASVGF_EPSILON);
    #endif

    //the center tap is already loaded and its color weight is one.
    if (SSGISHIsFinite(center))
    {
        float centerWeight = ASVGF_ATROUS_KERNEL[2] * ASVGF_ATROUS_KERNEL[2]
            * ASVGFGeometryWeight(centerGeometry, centerGeometry, 1.0f, ASVGF_ATROUS_DEPTH_ABSOLUTE_SIGMA, ASVGF_ATROUS_DEPTH_RELATIVE_SIGMA, ASVGF_ATROUS_NORMAL_POWER);

        AccumulateSH(coefficientSum, center, centerWeight);
        colorWeightSum += centerWeight;
        colorVarianceNumerator += centerWeight * centerWeight * max(centerVariance.r, 0.0f);
    }

    [unroll]
    for (int y = -2; y <= 2; ++y) //-2 -> 2 [5 times]
    {
        [unroll]
        for (int x = -2; x <= 2; ++x) //-2 -> 2 [5 times]
        {
            //NOTE: 20 Iterations (12 with ASVGF_ATROUS_SMALL_KERNEL)
            //Total 4 - 5 Texture Samples per iteration depending on the SSAO guide
            #if defined(ASVGF_ATROUS_SMALL_KERNEL)
                if ((x == 0 && y == 0) || abs(x) + abs(y) > 2)
                    continue;
            #else
                if ((x == 0 && y == 0) || abs(x) + abs(y) > 3)
                    continue;
            #endif

            int2 sparseOffset = int2(x, y) * ASVGF_ATROUS_STEP_SIZE;
            float2 candidateUV = ClampSceneUVToViewRectangle(currentView, centerUV + (float2)sparseOffset * inverseOutputSize, outputSize);

            //NOTE: 2 Texture Samples
            SSGISHData candidate = SampleSH(candidateUV);

            //NOTE: 1 Texture Sample
            float4 candidateVariance = SampleVariance(candidateUV);

            //NOTE: 1 Texture Sample
            float4 candidateGeometry = SampleGeometry(candidateUV);

            float kernelWeight = ASVGF_ATROUS_KERNEL[x + 2] * ASVGF_ATROUS_KERNEL[y + 2];

            #if defined(ASVGF_ATROUS_SMALL_KERNEL)
                //the four outer taps stand in for the skipped ones: this weight keeps the variance of the full kernel.
                if (abs(x) == 2 || abs(y) == 2)
                    kernelWeight = 0.082f;
            #endif
            float sampleDistance = max(length((float2)sparseOffset), 1.0f);
            float geometryWeight = ASVGFGeometryWeight(centerGeometry, candidateGeometry, sampleDistance, ASVGF_ATROUS_DEPTH_ABSOLUTE_SIGMA, ASVGF_ATROUS_DEPTH_RELATIVE_SIGMA, ASVGF_ATROUS_NORMAL_POWER);
            float baseWeight = kernelWeight * geometryWeight;

            if (baseWeight <= ASVGF_EPSILON || !SSGISHIsFinite(candidate))
                continue;

            #if defined(ASVGF_ATROUS_USE_SSAO_GUIDE)
                //reduce blending in both directions across an AO edge so bright neighbors can't wash out a dark contact.
                //the wide later steps are where contacts vanish first, and the guide applies at every step size.
                //NOTE: 1 Texture Sample
                float candidateAmbientVisibility = SampleAmbientVisibility(candidateUV);
                float ambientDifference = abs(centerAmbientVisibility - candidateAmbientVisibility);
                baseWeight *= 1.0f - guideStrength * smoothstep(0.0f, fadeContrast, ambientDifference);

                if (baseWeight <= ASVGF_EPSILON)
                    continue;
            #endif

            //evaluate every candidate lobe at the receiving normal. 
            //two nearby pixels can have similar L0 but incompatible incoming directions; this weight keeps those lobes from becoming blobs.
            float candidateLuminance = LuminanceRec709(max(SSGISHEvaluateColor(candidate, centerGeometry.xyz), 0.0f));
            #if defined(ASVGF_ATROUS_USE_VARIANCE_PREFILTER)
                float colorStandardDeviation = prefilteredStandardDeviation;
            #else
                float colorStandardDeviation = sqrt(max(centerVariance.r + candidateVariance.r, ASVGF_ATROUS_VARIANCE_FLOOR));
            #endif
            float colorTolerance = max(ASVGF_ATROUS_COLOR_PHI * colorStandardDeviation, max(centerLuminance * ASVGF_ATROUS_LUMINANCE_RELATIVE_FLOOR, ASVGF_EPSILON));
            float colorWeight = baseWeight * exp(-abs(candidateLuminance - centerLuminance) / colorTolerance);

            AccumulateSH(coefficientSum, candidate, colorWeight);
            colorWeightSum += colorWeight;
            colorVarianceNumerator += colorWeight * colorWeight * max(candidateVariance.r, 0.0f);
        }
    }

    float inverseColorWeight = rcp(max(colorWeightSum, ASVGF_EPSILON));
    SSGISHScaleRadiance(coefficientSum, inverseColorWeight);
    WriteSH(outputPixel, coefficientSum);

    OutVariance[outputPixel] = float4(
        max(colorVarianceNumerator * inverseColorWeight * inverseColorWeight, ASVGF_ATROUS_VARIANCE_FLOOR), 
        0.0f, 
        centerVariance.z, 
        centerVariance.w);
}
