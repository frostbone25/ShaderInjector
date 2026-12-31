//build the shared full-resolution depth normals before the Sample GI compute dispatch.
#include "Library_FF7Rebirth_GBuffer.hlsl"

//Sample GI binds world normals at t0 and device depth at t3 in its compute root tables.
Texture2D<float4> GBufferATexture : register(t0, space0);
Texture2D<float4> SceneDepthTexture : register(t3, space0);

//the runtime overrides u0 with our own texture, then restores Sample GI's original output.
RWTexture2D<float4> OutTextureColor : register(u0, space0);

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadID : SV_DispatchThreadID)
{
    uint outputWidth;
    uint outputHeight;

    OutTextureColor.GetDimensions(outputWidth, outputHeight);

    //the dispatch rounds up to complete thread groups, so skip pixels outside the output.
    if (dispatchThreadID.x >= outputWidth || dispatchThreadID.y >= outputHeight)
        return;

    int3 texturePixel = int3(dispatchThreadID.xy, 0);

    float3 vector_worldNormal = DecodeGBufferNormal(GBufferATexture.Load(texturePixel).rgb);
    float deviceDepth = SceneDepthTexture.Load(texturePixel).r;

    //keep decoded normals and raw device depth in the same format SSR and SSGI already read.
    OutTextureColor[dispatchThreadID.xy] = float4(vector_worldNormal, deviceDepth);
}
