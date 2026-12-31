//RenderPass_SSGI_ComputeShaderPass_ReSTIR_Resolve.hlsl

//|||||||||||||||||||||||||||||||||| SSGI - RESTIR RESOLVE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - RESTIR RESOLVE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - RESTIR RESOLVE ||||||||||||||||||||||||||||||||||

//final stage of ReSTIR where we go through and blend our results back to normal, re-normalizing colors

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

Texture2D<float4> CurrentSHColor0 : register(t0, space0);
Texture2D<float4> CurrentSHColor1 : register(t1, space0);
Texture2D<float4> CurrentReservoirMetadata : register(t16, space0);

RWTexture2D<float4> OutSHColor0 : register(u0, space0);
RWTexture2D<float4> OutSHColor1 : register(u1, space0);
RWTexture2D<float4> OutReservoirConfidence : register(u4, space0);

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

    SSGISHReservoir reservoir = SSGISHReservoirUnpack(
        CurrentSHColor0.Load(int3(outputPixel, 0)),
        CurrentSHColor1.Load(int3(outputPixel, 0)),
        CurrentReservoirMetadata.Load(int3(outputPixel, 0)));

    float normalization = SSGISHReservoirNormalization(reservoir);
    SSGISHData resolved = reservoir.selected;

    //ReSTIR normalization is derived from the radiance target. 
    SSGISHScaleRadiance(resolved, normalization);

    if (!SSGISHIsFinite(resolved))
        resolved = (SSGISHData)0;

    float4 color0;
    float4 color1;
    SSGISHPack(resolved, color0, color1);
    OutSHColor0[outputPixel] = color0;
    OutSHColor1[outputPixel] = color1;
    OutReservoirConfidence[outputPixel] = float4(
        max(reservoir.sampleCount, 0.0f),
        normalization,
        max(reservoir.selectedTarget, 0.0f),
        reservoir.deviceDepth);
}
