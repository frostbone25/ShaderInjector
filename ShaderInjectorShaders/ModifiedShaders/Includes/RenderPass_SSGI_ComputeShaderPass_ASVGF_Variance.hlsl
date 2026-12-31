//RenderPass_SSGI_ComputeShaderPass_ASVGF_Temporal.hlsl

//|||||||||||||||||||||||||||||||||| SSGI - ASVGF VARIANCE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - ASVGF VARIANCE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - ASVGF VARIANCE ||||||||||||||||||||||||||||||||||

//this is the second stage variance calculation that we do on the SSGI, this is used to effectively track "changes" across space and time to inform the temporal and spatial passes later
//the ReSTIR that we do shortly after is helping us significantly with reducing and stabilizing the noise from the SSGI.
//however ReSTIR alone is not enough to retain smooth and clean results, so we need to do additional filtering which is what this ASVGF is here for.
//in here we calculate a "variance" render target that informs the later ASVGF passes whether we should blur/accumulate/smooth alot, or not
//typically in fast moving camera motions, or in situations where there are tons of new fresh pixels variance is very high
//so the filtering needs to be strong and wide so lighting "converges" quickly for those fresh new pixels

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//pixels that have been visible for less frames than this get extra cleaning, because they're still noisy
//HIGHER VALUES: extra cleaning lasts longer
//LOWER VALUES: extra cleaning ends sooner
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Variance
#define ASVGF_VARIANCE_TEMPORAL_HISTORY_THRESHOLD 4.0

//size of the area used to measure noise on pixels that just came into view
//HIGHER VALUES: more reliable, but slower
//LOWER VALUES: faster, but less reliable
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Variance
#define ASVGF_VARIANCE_SPATIAL_RADIUS 3

//how far apart in distance pixels can be and still get measured together, in cm units
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Variance
#define ASVGF_VARIANCE_DEPTH_ABSOLUTE_SIGMA 1.0

//same as the absolute one, but this one grows with distance (0.002 = 0.2% of the distance)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Variance
#define ASVGF_VARIANCE_DEPTH_RELATIVE_SIGMA 0.002

//how similar two surfaces have to face the same way to get measured together
//HIGHER VALUES: only the same surface counts
//LOWER VALUES: curved and bumpy surfaces are included too
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Variance
#define ASVGF_VARIANCE_NORMAL_POWER 16.0

//the smallest amount of noise we always assume is there, tiny safety value so there is really no reason to touch this
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Variance
#define ASVGF_VARIANCE_FLOOR 0.000001

//read geometry from the depth-normal mip that matches the filter resolution, the same prefiltered geometry the trace and ReSTIR use.
//off samples full-resolution mip 0, which aliases on thin geometry at reduced resolution.

//uses depth that is at the same resolution as the bounce light, this avoids flicker on thin objects (recommend leaving this on)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 3. ASVGF | Variance
#define ASVGF_VARIANCE_USE_MATCHING_DEPTH_MIP

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointWrappedSampler : register(s0, space0);
SamplerState View_SharedPointClampedSampler : register(s1, space0);
SamplerState View_SharedBilinearWrappedSampler : register(s2, space0);
SamplerState View_SharedBilinearClampedSampler : register(s3, space0);
SamplerState View_SharedTrilinearClampedSampler : register(s4, space0);

Texture2D<float4> TemporalMoments : register(t1, space0);
Texture2D<float4> TemporalMetadata : register(t2, space0);
Texture2D<float4> DepthNormal : register(t16, space0);

// R: radiance-luminance variance
// G: visibility variance
// B: accepted temporal history length
// A: temporal confidence (0 for reset, approaches 1 with history)
RWTexture2D<float4> OutVariance : register(u0, space0);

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

//set once per thread in main.
static float DepthNormalMipLevel = 0.0f;

//every texture here follows the scene-buffer layout, so a texel's scene UV addresses the depth-normal mips directly.
float4 ASVGFVarianceSampleGeometry(float2 sceneUV)
{

    return SampleDepthNormalsLevel(DepthNormal, View_SharedTrilinearClampedSampler, sceneUV, DepthNormalMipLevel, View_InvDeviceZToWorldZTransform);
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
    OutVariance.GetDimensions(width, height);

    uint2 outputSize = max(uint2(width, height), uint2(1u, 1u));
    uint2 outputPixel = dispatchThreadId.xy;

    if (any(outputPixel >= outputSize))
        return;

    ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
    float2 centerUV = ((float2)outputPixel + 0.5f) / (float2)outputSize;

    //dynamic resolution renders only the view rectangle; texels beside it hold an older, larger frame.
    if (!IsInsideViewUV(ViewRectangleSceneUVToViewUV(currentView, centerUV)))
    {
        OutVariance[outputPixel] = 0.0f;
        return;
    }

    int2 viewTexelMin = ViewRectangleTexelMin(currentView, outputSize);
    int2 viewTexelMax = ViewRectangleTexelMax(currentView, outputSize);

    #if defined(ASVGF_VARIANCE_USE_MATCHING_DEPTH_MIP)
        DepthNormalMipLevel = SSGIMatchingMipLevel(DepthNormal, outputSize);
    #endif

    float4 centerGeometry = ASVGFVarianceSampleGeometry(centerUV);
    float4 metadata = TemporalMetadata.Load(int3(outputPixel, 0));
    float historyLength = max(metadata.x, 0.0f);

    if (!ASVGFValidGeometry(centerGeometry) || historyLength <= 0.0f)
    {
        OutVariance[outputPixel] = 0.0f;
        return;
    }

    float colorVariance = max(metadata.z, 0.0f);

    if (historyLength < ASVGF_VARIANCE_TEMPORAL_HISTORY_THRESHOLD)
    {
        float4 weightedMoments = 0.0f;
        float weightSum = 0.0f;

        [loop]
        for (int y = -ASVGF_VARIANCE_SPATIAL_RADIUS; y <= ASVGF_VARIANCE_SPATIAL_RADIUS; ++y)
        {
            [loop]
            for (int x = -ASVGF_VARIANCE_SPATIAL_RADIUS; x <= ASVGF_VARIANCE_SPATIAL_RADIUS; ++x)
            {
                int2 candidatePixel = clamp((int2)outputPixel + int2(x, y), viewTexelMin, viewTexelMax);
                float2 candidateUV = ((float2)candidatePixel + 0.5f) / (float2)outputSize;
                float4 candidateGeometry = ASVGFVarianceSampleGeometry(candidateUV);
                float sampleDistance = max(length(float2(x, y)), 1.0f);
                float geometryWeight = ASVGFGeometryWeight(centerGeometry, candidateGeometry, sampleDistance, ASVGF_VARIANCE_DEPTH_ABSOLUTE_SIGMA, ASVGF_VARIANCE_DEPTH_RELATIVE_SIGMA, ASVGF_VARIANCE_NORMAL_POWER);
                float spatialWeight = exp(-dot(float2(x, y), float2(x, y)) / 18.0f);
                float weight = geometryWeight * spatialWeight;

                if (weight <= ASVGF_EPSILON)
                    continue;

                weightedMoments += TemporalMoments.Load(int3(candidatePixel, 0)) * weight;
                weightSum += weight;
            }
        }

        if (weightSum > ASVGF_EPSILON)
        {
            float4 spatialMoments = weightedMoments / weightSum;
            colorVariance = max(spatialMoments.y - spatialMoments.x * spatialMoments.x, 0.0f);
        }

        float shortHistoryBoost = ASVGF_VARIANCE_TEMPORAL_HISTORY_THRESHOLD / max(historyLength, 1.0f);
        colorVariance *= shortHistoryBoost;
    }

    OutVariance[outputPixel] = float4(
        max(colorVariance, ASVGF_VARIANCE_FLOOR),
        0.0f,
        historyLength,
        saturate(
            (historyLength - 1.0f) /
            max(ASVGF_VARIANCE_TEMPORAL_HISTORY_THRESHOLD - 1.0f, 1.0f)));
}
