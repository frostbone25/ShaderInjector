//RenderPass_SSGI_ComputeShaderPass_ReSTIR_Initial.hlsl

//|||||||||||||||||||||||||||||||||| SSGI - RESTIR INITAL ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - RESTIR INITAL ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - RESTIR INITAL ||||||||||||||||||||||||||||||||||

//this is the first stage of filtering right after our SSGI trace, where we filter using ReSTIR
//we start out by collecting the freshly traced SSGI buffers, and we start tracking sample counts

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//max brightness of a light sample before it gets shared with other pixels
//HIGHER VALUES: strong lights bounce more, but bright dots can appear
//LOWER VALUES: calmer image, but really bright sources bounce less
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR
#define HYBRID_SH_RESTIR_CANDIDATE_HARD_LUMINANCE_LIMIT 64.0

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointClampedSampler : register(s1, space0);

Texture2D<float4> RawSHColor0 : register(t0, space0);
Texture2D<float4> RawSHColor1 : register(t1, space0);
Texture2D<float4> DepthNormal : register(t16, space0);

RWTexture2D<float4> OutSHColor0 : register(u0, space0);
RWTexture2D<float4> OutSHColor1 : register(u1, space0);
RWTexture2D<float4> OutReservoirMetadata : register(u4, space0);

groupshared uint2 GroupOutputSize;
groupshared uint GroupDepthNormalMipLevel;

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

SSGISHData LoadRawSH(uint2 pixel)
{
    return SSGISHUnpack(
        RawSHColor0.Load(int3(pixel, 0)),
        RawSHColor1.Load(int3(pixel, 0)));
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

SSGISHData PrefilterCandidate(
    uint2 centerPixel,
    uint2 outputSize,
    SSGIReSTIRGeometry centerGeometry,
    SSGISHData centerSample)
{
    float3 centerRadiance = max(SSGISHEvaluateColor(centerSample, centerGeometry.worldNormal), 0.0f);
    float centerLuminance = LuminanceRec709(centerRadiance);
    float luminanceLimit = HYBRID_SH_RESTIR_CANDIDATE_HARD_LUMINANCE_LIMIT;

    if (centerLuminance > luminanceLimit && centerLuminance > 0.0f)
        SSGISHScaleRadiance(centerSample, luminanceLimit / centerLuminance);

    return centerSample;
}

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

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

    //the reservoir follows the scene-buffer layout; dynamic resolution renders only the view rectangle inside it.
    ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
    float2 viewUV = ViewRectangleTexturePositionToViewUV(currentView, (float2)outputPixel + 0.5f, outputSize);

    if (!IsInsideViewUV(viewUV))
    {
        SSGISHReservoir outside = (SSGISHReservoir)0;
        outside.selectedTarget = RESTIR_TARGET_EPSILON;
        WriteReservoir(outputPixel, outside);
        return;
    }

    SSGIReSTIRGeometry geometry = SSGIReSTIRSampleGeometry(
        viewUV,
        DepthNormal,
        View_SharedPointClampedSampler,
        GroupDepthNormalMipLevel,
        View_ClipToWorld,
        View_ScreenPositionScaleBias,
        View_InvDeviceZToWorldZTransform);

    SSGISHData initalSample = LoadRawSH(outputPixel);

    if (!SSGIReSTIRIsValidGeometry(geometry) || !SSGISHIsFinite(initalSample))
    {
        SSGISHReservoir empty = (SSGISHReservoir)0;
        empty.deviceDepth = geometry.deviceDepth;
        empty.selectedTarget = RESTIR_TARGET_EPSILON;
        WriteReservoir(outputPixel, empty);
        return;
    }

    initalSample = PrefilterCandidate(outputPixel, outputSize, geometry, initalSample);

    WriteReservoir(outputPixel, SSGISHReservoirInitialize(initalSample, geometry.deviceDepth, geometry.worldNormal));
}
