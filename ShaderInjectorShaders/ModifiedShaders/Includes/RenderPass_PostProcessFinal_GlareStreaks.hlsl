//RenderPass_PostProcessFinal_GlareStreaks.hlsl
//renders the combined glare / starburst streaks at the glare resolution (GLARE_DOWNSCALE_FACTOR).
//reads the PostProcessFinal scene color mip chain (RenderPass_99:MipChain, the same pyramid auto exposure meters),
//so the downsample costs nothing extra. the final pass upsamples and composites the result.

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"
#include "LibraryGlare.hlsl"

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

Texture2D<float4> GlareSourceColorMipChain : register(t0);
SamplerState GlareLinearClampSampler : register(s0);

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

float4 main(FullscreenVertexOutput input) : SV_Target0
{
    #if defined(GLARE_ENABLE)
        return float4(GlareComputeStreaks(GlareSourceColorMipChain, GlareLinearClampSampler, input.position.xy, input.uv), 1.0f);
    #else
        //the pass stays in the chain so the final pass always has its input; with glare off it only clears.
        return 0.0f;
    #endif
}
