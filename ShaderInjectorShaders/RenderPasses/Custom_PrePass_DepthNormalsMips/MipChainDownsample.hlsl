// Match the original SSGI 2x2 filter for the shared depth/normal mip chain.
/*
Texture2D<float4> SourceTexture : register(t0);

cbuffer ShaderInjectorMipChainConstants : register(b0)
{
    uint CopyBaseLevel;
    uint SourceWidth;
    uint SourceHeight;
    uint Reserved;
};

struct FullscreenVertexOutput
{
    float4 position : SV_Position;
};

float4 main(FullscreenVertexOutput input) : SV_Target0
{
    int2 destinationPixel = int2(input.position.xy);

    if (CopyBaseLevel != 0)
        return SourceTexture.Load(int3(destinationPixel, 0));

    int2 maximumPixel = int2(max(SourceWidth, 1u) - 1u, max(SourceHeight, 1u) - 1u);
    int2 sourceBase = destinationPixel * 2;
    int2 p00 = clamp(sourceBase, int2(0, 0), maximumPixel);
    int2 p10 = clamp(sourceBase + int2(1, 0), int2(0, 0), maximumPixel);
    int2 p01 = clamp(sourceBase + int2(0, 1), int2(0, 0), maximumPixel);
    int2 p11 = clamp(sourceBase + int2(1, 1), int2(0, 0), maximumPixel);

    return (SourceTexture.Load(int3(p00, 0)) +
            SourceTexture.Load(int3(p10, 0)) +
            SourceTexture.Load(int3(p01, 0)) +
            SourceTexture.Load(int3(p11, 0))) * 0.25f;
}
*/
#include "RenderPass_PixelShaderPass_DownsampleMipChain.hlsl"