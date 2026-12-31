#include "ShaderIncludes.hlsl"
#include "LibraryVolumetricCloudDepth.hlsl"

Texture2D<float> CloudDepthPyramid : register(t0, space0);

struct CloudTraceDepthPixelInput
{
    float4 position : SV_Position;
    float2 viewUV : TEXCOORD0;
};

float main(CloudTraceDepthPixelInput input) : SV_Target0
{
    uint baseWidth;
    uint baseHeight;
    uint mipCount;
    CloudDepthPyramid.GetDimensions(0u, baseWidth, baseHeight, mipCount);
    uint depthMip = min((uint)CLOUD_TRACE_DEPTH_MIP_LEVEL, mipCount - 1u);

    uint depthWidth;
    uint depthHeight;
    CloudDepthPyramid.GetDimensions(depthMip, depthWidth, depthHeight, mipCount);
    int2 depthSize = int2(depthWidth, depthHeight);

    //the source capture and this guide both cover the active view, including when the game pads its scene buffer.
    int2 centerPixel = int2(SceneUVToTexturePixel(input.viewUV, uint2(depthWidth, depthHeight)));
    float minimumDepth = 1.0;

    //expand valid background samples beyond opaque silhouettes before tracing, rather than blurring missing cloud samples later.
    [unroll]
    for (int verticalOffset = -CLOUD_TRACE_DEPTH_PADDING_RADIUS; verticalOffset <= CLOUD_TRACE_DEPTH_PADDING_RADIUS; verticalOffset++)
    {
        [unroll]
        for (int horizontalOffset = -CLOUD_TRACE_DEPTH_PADDING_RADIUS; horizontalOffset <= CLOUD_TRACE_DEPTH_PADDING_RADIUS; horizontalOffset++)
        {
            int2 sourcePixel = clamp(centerPixel + int2(horizontalOffset, verticalOffset), int2(0, 0), depthSize - 1);
            minimumDepth = min(minimumDepth, CloudDepthPyramid.Load(int3(sourcePixel, depthMip)));
        }
    }

    return minimumDepth;
}
