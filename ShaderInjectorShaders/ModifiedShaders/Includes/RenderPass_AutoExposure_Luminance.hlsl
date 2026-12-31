//RenderPass_AutoExposure_Luminance.hlsl
//first stage of the automatic exposure meter (pass GameVersion1005_AutoExposure_Luminance, RenderPass_148).
//the chain runs right AFTER the ReflectionEnvironment compute dispatch. at that point the scene color holds
//RGB = combined diffuse + specular lighting and A = luminance of the combined (direct + indirect) diffuse lighting,
//pre-exposed, with no sky, fog, particles or other translucency in it yet. metering only that diffuse luminance keeps
//alpha effects and bright speculars from yanking the exposure around.
//
//the dispatch is inherited from ReflectionEnvironment (8x8 groups over the view), so one group = one 8x8 block of view
//pixels, reduced to one texel of the 1/8 resolution output: x = mean ground diffuse luminance over the block's view
//pixels, y = share of the block's view pixels that are ground (not sky). both are per-pixel averages, so the mip chain
//(RenderPass_149) can box filter them and x / y stays the ground-only mean at every level.
//the sky is metered (or left out) later, in RenderPass_AutoExposure_Temporal.hlsl, from the sky share 1 - y.
#include "ShaderIncludes.hlsl"

//ReflectionEnvironment binds the camera view buffer at b1; this pass inherits that binding.
//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//block edge in pixels; must match numthreads below and the pass output's DownscalePowerOfTwo factor (8).
//[NO CONFIG]
#define AUTO_EXPOSURE_LUMINANCE_BLOCK_SIZE 8

//keeps one broken pixel from poisoning the block (fp16 maximum, the scene color's own range).
//[NO CONFIG]
#define AUTO_EXPOSURE_LUMINANCE_MAXIMUM 65504.0f

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||

//ReflectionEnvironment's own scene depth (inherited game binding, D32S8: device depth in R, reversed Z, 0 = sky).
Texture2D<float4> SceneDepthTexture : register(t8, space0);

//ReflectionEnvironment's output, copied by RenderPass_147 (the game's u0 cannot be read directly).
//t24 stays clear of the game's t0-t14 and the SSGI replacement's t15-t18.
Texture2D<float4> ReflectionEnvironmentColor : register(t24, space0);

RWTexture2D<float2> LuminanceOutput : register(u0, space0);

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||

//[NO CONFIG]
#define AUTO_EXPOSURE_LUMINANCE_GROUP_SIZE (AUTO_EXPOSURE_LUMINANCE_BLOCK_SIZE * AUTO_EXPOSURE_LUMINANCE_BLOCK_SIZE)

//x = ground diffuse luminance, y = ground pixels, z = view pixels.
groupshared float3 gAutoExposureBlockSums[AUTO_EXPOSURE_LUMINANCE_GROUP_SIZE];

[numthreads(AUTO_EXPOSURE_LUMINANCE_BLOCK_SIZE, AUTO_EXPOSURE_LUMINANCE_BLOCK_SIZE, 1)]
void main(uint3 dispatchThreadId : SV_DispatchThreadID, uint3 groupId : SV_GroupID, uint groupIndex : SV_GroupIndex)
{
    //same addressing as ReflectionEnvironment: thread ids are view pixels, offset by the view rectangle into the buffer.
    bool pixelInView = all(dispatchThreadId.xy < (uint2)View_ViewSizeAndInvSize.xy);
    int3 bufferPixel = int3(dispatchThreadId.xy + (uint2)View_ViewRectMin.xy, 0);

    float3 pixelSum = 0.0f;

    if (pixelInView)
    {
        pixelSum.z = 1.0f;

        //ReflectionEnvironment writes zero for sky, which would read as "very dark"; keep it out of x (y marks it instead).
        float deviceDepth = SceneDepthTexture.Load(bufferPixel).r;

        if (deviceDepth > 0.0f)
        {
            float diffuseLuminance = ReflectionEnvironmentColor.Load(bufferPixel).a;
            diffuseLuminance = isfinite(diffuseLuminance) ? clamp(diffuseLuminance, 0.0f, AUTO_EXPOSURE_LUMINANCE_MAXIMUM) : 0.0f;
            pixelSum.xy = float2(diffuseLuminance, 1.0f);
        }
    }

    gAutoExposureBlockSums[groupIndex] = pixelSum;
    GroupMemoryBarrierWithGroupSync();

    [unroll]
    for (uint stride = AUTO_EXPOSURE_LUMINANCE_GROUP_SIZE / 2u; stride > 0u; stride >>= 1u)
    {
        if (groupIndex < stride)
            gAutoExposureBlockSums[groupIndex] += gAutoExposureBlockSums[groupIndex + stride];

        GroupMemoryBarrierWithGroupSync();
    }

    if (groupIndex == 0u)
    {
        float3 blockSum = gAutoExposureBlockSums[0];

        //blocks straddling the view edge average only their view pixels; blocks fully outside write nothing useful
        //(the inherited dispatch does not reach them, and consumers clamp to the view rectangle).
        float2 blockAverage = blockSum.z > 0.0f ? blockSum.xy / blockSum.z : 0.0f.xx;

        uint2 outputTexel = (uint2)View_ViewRectMin.xy / AUTO_EXPOSURE_LUMINANCE_BLOCK_SIZE + groupId.xy;
        LuminanceOutput[outputTexel] = blockAverage;
    }
}
