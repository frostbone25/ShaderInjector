//RenderPass_SSGI_ComputeShaderPass_ReSTIR_Spatial.hlsl

//|||||||||||||||||||||||||||||||||| SSGI - RESTIR SPATIAL ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - RESTIR SPATIAL ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - RESTIR SPATIAL ||||||||||||||||||||||||||||||||||

#include "ShaderIncludes.hlsl"

//forward the input reservoir without gathering neighbors. both spatial stages share these settings.

//stops pixels from sharing light samples with their neighbors
//ON: faster, but MUCH noisier
//OFF: samples get shared (recommended)
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Spatial
#define RESTIR_SPATIAL_DISABLE

//number of disk positions each stage tries. invalid or incompatible positions are skipped. higher counts cost more per pixel.

//how many neighbors each pixel tries to borrow light samples from (this happens twice per frame)
//HIGHER VALUES: less noise, but slower
//LOWER VALUES: more noise, but faster
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 24
// [CONFIG RANGE]: [1, 64]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Spatial
#define RESTIR_SPATIAL_SAMPLE_COUNT 24

//first stage reach in spatial output texels. smaller values keep this stage focused on local detail.

//how far away neighbors can be in the first sharing pass, in pixels of the bounce light image
//HIGHER VALUES: smoother
//LOWER VALUES: keeps more local detail
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 8.0
// [CONFIG RANGE]: [0.0, 32.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Spatial
#define RESTIR_SPATIAL_FIRST_PASS_RADIUS 8.0

//second stage reach in spatial output texels. this stage spreads the first stage's results over a wider area.

//how far away neighbors can be in the second sharing pass, in pixels of the bounce light image (usually bigger than the first one)
//HIGHER VALUES: smoother over big areas
//LOWER VALUES: keeps more local detail
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 16.0
// [CONFIG RANGE]: [0.0, 64.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Spatial
#define RESTIR_SPATIAL_SECOND_PASS_RADIUS 16.0

//cap the effective sample count from one neighbor before blending it. lower values give the center more influence.

//how much of a say a single neighbor can have
//HIGHER VALUES: smoother, but detail can wash out
//LOWER VALUES: each pixel relies more on its own light
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 64.0
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Spatial
#define RESTIR_SPATIAL_NEIGHBOR_MAX_M 64.0

//cap the combined reservoir's effective sample count during the gather. this controls how much influence it carries into the next stage.

//how much of a say the combined result has in the next pass
//HIGHER VALUES: smoother, but slower to change
//LOWER VALUES: reacts faster, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 256.0
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Spatial
#define RESTIR_SPATIAL_OUTPUT_MAX_M 256.0

//minimum normal agreement. 0.5 allows up to 60 degrees between surfaces. raise it to avoid mixing across sharper bends.

//how similar two surfaces have to face the same way before they can share light (0.5 allows up to 60 degrees, 1 is only the exact same direction)
//HIGHER VALUES: keeps corners clean, but more noise
//LOWER VALUES: smoother, but light can bleed around corners
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Spatial
#define RESTIR_SPATIAL_NORMAL_COSINE_THRESHOLD 0.5

//minimum separation allowed between the center and neighbor surface planes, in Unreal world units (typically cm), before the scale is applied.

//how far apart two surfaces can be and still share light, in cm units
//HIGHER VALUES: smoother, but light can bleed between objects
//LOWER VALUES: cleaner separation, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Spatial
#define RESTIR_SPATIAL_DEPTH_ABSOLUTE_TOLERANCE 1.0

//fraction of scene depth used for the base plane tolerance when it exceeds the absolute tolerance. raise it to accept more distant neighbors.

//same as the absolute tolerance, but this one grows with distance (0.0025 = 0.25% of the distance), so it matters more for things far away
//HIGHER VALUES: smoother in the distance, but light can bleed between objects
//LOWER VALUES: cleaner separation, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0025
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Spatial
#define RESTIR_SPATIAL_DEPTH_RELATIVE_TOLERANCE 0.0025

//use the game's screen-space AO as a guide to preserve contacts. 
//equal AO values get full weight, and AO only changes how much of the neighbor we reuse.

//uses the ambient occlusion as a guide to keep the shading where objects touch, instead of blurring it away
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Spatial
#define RESTIR_SPATIAL_USE_SSAO_GUIDE

//maximum reduction in neighbor weight across an AO edge. 
//0 keeps the original blend and 1 can fade the neighbor to zero.

//(RESTIR_SPATIAL_USE_SSAO_GUIDE ONLY)
//how much those contact areas are protected from getting blurred, 0 is not at all and 1 is fully
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1.0
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Spatial
#define RESTIR_SPATIAL_SSAO_GUIDE_STRENGTH 1.0

//AO difference at which the guide reaches its maximum reduction. 
//smaller values preserve subtler contact edges but can leave more noise.

//(RESTIR_SPATIAL_USE_SSAO_GUIDE ONLY)
//how visible a contact edge has to be before it gets fully protected
//HIGHER VALUES: only strong edges are kept, smoother image
//LOWER VALUES: faint edges are kept too, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.2
// [CONFIG RANGE]: [0.01, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Spatial
#define RESTIR_SPATIAL_SSAO_FADE_CONTRAST 0.2

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointWrappedSampler : register(s0, space0);
SamplerState View_SharedPointClampedSampler : register(s1, space0);
SamplerState View_SharedBilinearWrappedSampler : register(s2, space0);
SamplerState View_SharedBilinearClampedSampler : register(s3, space0);
SamplerState View_SharedTrilinearClampedSampler : register(s4, space0);

Texture2D<float4> CurrentSHColor0 : register(t0, space0);
Texture2D<float4> CurrentSHColor1 : register(t1, space0);
Texture2D<float4> CurrentReservoirMetadata : register(t16, space0);
Texture2D<float4> DepthNormal : register(t17, space0);

RWTexture2D<float4> OutSHColor0 : register(u0, space0);
RWTexture2D<float4> OutSHColor1 : register(u1, space0);
RWTexture2D<float4> OutReservoirMetadata : register(u4, space0);

#if defined(RESTIR_SPATIAL_USE_SSAO_GUIDE)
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

groupshared uint2 GroupOutputSize;
groupshared uint GroupDepthNormalMipLevel;

//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||

SSGISHReservoir LoadReservoir(uint2 pixel)
{
    return SSGISHReservoirUnpack(
        CurrentSHColor0.Load(int3(pixel, 0)),
        CurrentSHColor1.Load(int3(pixel, 0)),
        CurrentReservoirMetadata.Load(int3(pixel, 0)));
}

void WriteReservoir(uint2 pixel, SSGISHReservoir reservoir)
{
    float4 color0;
    float4 color1;
    float4 metadata;
    SSGISHReservoirPack(reservoir, color0, color1, metadata);
    OutSHColor0[pixel] = color0;
    OutSHColor1[pixel] = color1;
    OutReservoirMetadata[pixel] = metadata;
}

#if defined(RESTIR_SPATIAL_USE_SSAO_GUIDE)
float SampleAmbientVisibility(float2 viewUV)
{
    //map the low-resolution reservoir coordinates to the same game-buffer view as the geometry sample.
    float2 sceneUV = ViewUVToSceneUV(viewUV, View_ScreenPositionScaleBias);

    return AmbientOcclusionTexture.SampleLevel(View_SharedBilinearClampedSampler, sceneUV, 0.0f);
}
#endif

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadId : SV_DispatchThreadID, uint3 groupThreadId : SV_GroupThreadID)
{
    if (all(groupThreadId.xy == uint2(0u, 0u)))
    {
        uint outputWidth;
        uint outputHeight;
        OutSHColor0.GetDimensions(outputWidth, outputHeight);
        GroupOutputSize = max(uint2(outputWidth, outputHeight), uint2(1u, 1u));

        uint depthNormalWidth;
        uint depthNormalHeight;
        uint depthNormalMipCount;
        DepthNormal.GetDimensions(0u, depthNormalWidth, depthNormalHeight, depthNormalMipCount);

        GroupDepthNormalMipLevel = FindClosestMip(
            max(uint2(depthNormalWidth, depthNormalHeight), uint2(1u, 1u)),
            max(depthNormalMipCount, 1u),
            GroupOutputSize);
    }

    GroupMemoryBarrierWithGroupSync();

    uint2 outputSize = GroupOutputSize;
    uint2 outputPixel = dispatchThreadId.xy;

    if (any(outputPixel >= outputSize))
        return;

    SSGISHReservoir current = LoadReservoir(outputPixel);

    #if defined(RESTIR_SPATIAL_DISABLE)
        WriteReservoir(outputPixel, current);
        return;
    #endif

    //reservoirs follow the scene-buffer layout; only the view rectangle holds this frame's samples.
    ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
    float2 centerViewUV = ViewRectangleTexturePositionToViewUV(currentView, (float2)outputPixel + 0.5f, outputSize);

    if (!IsInsideViewUV(centerViewUV))
    {
        WriteReservoir(outputPixel, current);
        return;
    }

    int2 viewTexelMin = ViewRectangleTexelMin(currentView, outputSize);
    int2 viewTexelMax = ViewRectangleTexelMax(currentView, outputSize);

    SSGIReSTIRGeometry centerGeometry = SSGIReSTIRSampleGeometry(
        centerViewUV,
        DepthNormal,
        View_SharedTrilinearClampedSampler,
        GroupDepthNormalMipLevel,
        View_ClipToTranslatedWorld,
        View_ScreenPositionScaleBias,
        View_InvDeviceZToWorldZTransform);

    if (!SSGIReSTIRIsValidGeometry(centerGeometry))
    {
        WriteReservoir(outputPixel, current);
        return;
    }

    current.deviceDepth = centerGeometry.deviceDepth;
    current.selectedTarget = SSGISHReservoirTarget(current.selected, centerGeometry.worldNormal);

    uint frameIndex = (uint)max(View_StateFrameIndex, 0);
    float angularJitter = GenerateHashedRandomFloat(uint4(outputPixel, frameIndex, 0xa511e9b3u + (uint)RESTIR_SPATIAL_PASS_INDEX));

    //each stage uses a separate disk rotation so they don't gather the same offsets.
    uint sampleCount = (uint)max(RESTIR_SPATIAL_SAMPLE_COUNT, 1);

    #if RESTIR_SPATIAL_PASS_INDEX == 2
        float sampleRadius = RESTIR_SPATIAL_SECOND_PASS_RADIUS;
    #else
        float sampleRadius = RESTIR_SPATIAL_FIRST_PASS_RADIUS;
    #endif

    #if defined(RESTIR_SPATIAL_USE_SSAO_GUIDE)
        float centerAmbientVisibility = SampleAmbientVisibility(centerViewUV);
        float guideStrength = saturate(RESTIR_SPATIAL_SSAO_GUIDE_STRENGTH);
        float fadeContrast = max(RESTIR_SPATIAL_SSAO_FADE_CONTRAST, RESTIR_TARGET_EPSILON);
    #endif

    [loop]
    for (uint sampleIndex = 0u; sampleIndex < sampleCount; ++sampleIndex)
    {
        float radiusFraction = ((float)sampleIndex + 1.0f) / (float)sampleCount;
        float angle = MATH_PI_TWO * (radiusFraction * 13.0f + angularJitter);
        float2 diskDirection = float2(cos(angle), sin(angle));
        int2 pixelOffset = (int2)round(sampleRadius * radiusFraction * diskDirection);

        if (all(pixelOffset == int2(0, 0)))
            continue;

        int2 candidatePixelSigned = (int2)outputPixel + pixelOffset;

        //neighbors beside the view rectangle hold an older, larger frame.
        if (any(candidatePixelSigned < viewTexelMin) || any(candidatePixelSigned > viewTexelMax))
            continue;

        uint2 candidatePixel = (uint2)candidatePixelSigned;
        float2 candidateViewUV = saturate(ViewRectangleTexturePositionToViewUV(currentView, (float2)candidatePixel + 0.5f, outputSize));

        SSGIReSTIRGeometry candidateGeometry = SSGIReSTIRSampleGeometry(
            candidateViewUV,
            DepthNormal,
            View_SharedTrilinearClampedSampler,
            GroupDepthNormalMipLevel,
            View_ClipToTranslatedWorld,
            View_ScreenPositionScaleBias,
            View_InvDeviceZToWorldZTransform);

        if (!SSGIReSTIRGeometryCompatible(
                centerGeometry,
                candidateGeometry,
                RESTIR_SPATIAL_NORMAL_COSINE_THRESHOLD,
                RESTIR_SPATIAL_DEPTH_ABSOLUTE_TOLERANCE,
                RESTIR_SPATIAL_DEPTH_RELATIVE_TOLERANCE,
                0.25f, //RESTIR_SPATIAL_NORMAL_DIVERGENCE_TOLERANCE
                4.0f)) //RESTIR_SPATIAL_DEPTH_TOLERANCE_SCALE
            continue;

        #if defined(RESTIR_SPATIAL_USE_SSAO_GUIDE)
            //reduce reuse in both directions across an AO edge so bright neighbors can't wash out a dark contact.
            float candidateAmbientVisibility = SampleAmbientVisibility(candidateViewUV);
            float ambientDifference = abs(centerAmbientVisibility - candidateAmbientVisibility);
            float neighborWeight = 1.0f - guideStrength * smoothstep(0.0f, fadeContrast, ambientDifference);

            if (neighborWeight <= 0.0f)
                continue;
        #endif

        SSGISHReservoir candidate = LoadReservoir(candidatePixel);
        SSGISHReservoirLimitSampleCount(candidate, RESTIR_SPATIAL_NEIGHBOR_MAX_M);

        #if defined(RESTIR_SPATIAL_USE_SSAO_GUIDE)
            //scale both weight and effective sample count so the guide changes reuse without darkening the signal.
            SSGISHReservoirWeight(candidate, neighborWeight);
        #endif

        SSGISHReservoirCombineAverage(current, candidate, centerGeometry.worldNormal);
        SSGISHReservoirLimitSampleCount(current, RESTIR_SPATIAL_OUTPUT_MAX_M);
    }

    current.deviceDepth = centerGeometry.deviceDepth;
    current.selectedTarget = SSGISHReservoirTarget(current.selected, centerGeometry.worldNormal);

    WriteReservoir(outputPixel, current);
}
