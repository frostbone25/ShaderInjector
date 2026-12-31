#include "ShaderIncludes.hlsl"

Texture2D<float> SceneTexturesStruct_SceneDepthTexture : register(t1, space0);

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b0, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

struct CloudDepthSourcePixelInput
{
    float4 position : SV_Position;
    float2 viewUV : TEXCOORD0;
};

float main(CloudDepthSourcePixelInput input) : SV_Target0
{
    uint depthWidth;
    uint depthHeight;
    SceneTexturesStruct_SceneDepthTexture.GetDimensions(depthWidth, depthHeight);

    //capture only the active view so every later depth and cloud texture shares the same UV space.
    float2 sceneUV = ViewUVToSceneUV(input.viewUV, View_ScreenPositionScaleBias);
    uint2 sourcePixel = SceneUVToTexturePixel(sceneUV, uint2(depthWidth, depthHeight));

    return SceneTexturesStruct_SceneDepthTexture.Load(int3(sourcePixel, 0));
}
