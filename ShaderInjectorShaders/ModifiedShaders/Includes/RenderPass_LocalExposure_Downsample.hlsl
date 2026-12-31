//RenderPass_LocalExposure_Downsample.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

Texture2D<float> LocalExposureLuminanceInput : register(t0);
SamplerState LocalExposureLinearClampSampler : register(s0);

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

struct FullscreenVertexOutput
{
    float4 position : SV_Position;
    float2 uv : TEXCOORD0;
};

//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

float main(FullscreenVertexOutput input) : SV_Target0
{
    uint sourceWidth;
    uint sourceHeight;
    LocalExposureLuminanceInput.GetDimensions(sourceWidth, sourceHeight);

    float2 texelSize = 1.0f / float2(sourceWidth, sourceHeight);
    float2 sampleUV = input.uv;
    float luminance = 0.0f;

    //the 13 taps form a normalized bloom-style low-pass kernel.
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV + texelSize * float2(-2.0f, -2.0f), 0.0f) * 0.03125f;
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV + texelSize * float2( 0.0f, -2.0f), 0.0f) * 0.0625f;
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV + texelSize * float2( 2.0f, -2.0f), 0.0f) * 0.03125f;
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV + texelSize * float2(-2.0f,  0.0f), 0.0f) * 0.0625f;
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV, 0.0f) * 0.125f;
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV + texelSize * float2( 2.0f,  0.0f), 0.0f) * 0.0625f;
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV + texelSize * float2(-2.0f,  2.0f), 0.0f) * 0.03125f;
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV + texelSize * float2( 0.0f,  2.0f), 0.0f) * 0.0625f;
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV + texelSize * float2( 2.0f,  2.0f), 0.0f) * 0.03125f;
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV + texelSize * float2(-1.0f, -1.0f), 0.0f) * 0.125f;
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV + texelSize * float2( 1.0f, -1.0f), 0.0f) * 0.125f;
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV + texelSize * float2(-1.0f,  1.0f), 0.0f) * 0.125f;
    luminance += LocalExposureLuminanceInput.SampleLevel(LocalExposureLinearClampSampler, sampleUV + texelSize * float2( 1.0f,  1.0f), 0.0f) * 0.125f;

    return luminance;
}
