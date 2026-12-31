//RenderPass_SSGI_ComputeShaderPass_Upsample.hlsl

//this is a depth-normal aware 9-tap gaussian upsample pass
//shader injector uses this pass and depending on how much "downscaling" there is
//this pass gets used multiple times for each power of two (1/4 -> 1/2 -> 1) to upres the final image
//with SSGI_UPSAMPLE_HALF_RESOLUTION it handles one pixel of every 2x2 block per frame and packs them in the top-left quarter
//of its target; SSGI_FullResolutionTemporal puts them back in place

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedBilinearClampedSampler : register(s3, space0);

Texture2D<float4> InputSHColor0 : register(t0, space0);
Texture2D<float4> InputSHColor1 : register(t1, space0);
Texture2D<float4> DepthNormal : register(t16, space0);

RWTexture2D<float4> OutSHColor0 : register(u0, space0);
RWTexture2D<float4> OutSHColor1 : register(u1, space0);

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

static const float UPSAMPLE_NORMAL_POWER = 16.0f;
static const float UPSAMPLE_DEPTH_EPSILON = 1.0e-4f;
static const float UPSAMPLE_MIN_WEIGHT = 1.0e-6f;

groupshared uint2 GroupDestinationSize;
groupshared uint2 GroupSourceSize;
groupshared uint GroupHighGeometryMip;
groupshared uint GroupLowGeometryMip;

//|||||||||||||||||||||||||||||||||| SAMPLING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SAMPLING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SAMPLING ||||||||||||||||||||||||||||||||||

float4 SampleGeometry(float2 uv, uint mipLevel)
{
    float4 packed = DepthNormal.SampleLevel(View_SharedBilinearClampedSampler, uv, (float)mipLevel);
    return float4(packed.rgb, DeviceDepthToWorldDepth(packed.a, View_InvDeviceZToWorldZTransform));
}

SSGISHData SampleSH(float2 uv)
{
    return SSGISHUnpack(
        InputSHColor0.SampleLevel(View_SharedBilinearClampedSampler, uv, 0.0f),
        InputSHColor1.SampleLevel(View_SharedBilinearClampedSampler, uv, 0.0f));
}

void WriteSH(uint2 pixel, SSGISHData value)
{
    float4 color0;
    float4 color1;
    SSGISHPack(value, color0, color1);
    OutSHColor0[pixel] = color0;
    OutSHColor1[pixel] = color1;
}

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadId : SV_DispatchThreadID, uint3 groupThreadId : SV_GroupThreadID)
{
    #if defined(SSGI_UPSAMPLE_HALF_RESOLUTION)
        //whole groups past the first quarter have nothing to do. the test is the same for every thread of a group,
        //so none of them can miss the barrier below.
        uint2 targetSize;
        OutSHColor0.GetDimensions(targetSize.x, targetSize.y);

        if (any((dispatchThreadId.xy - groupThreadId.xy) * SSGI_UPSAMPLE_SCALE >= targetSize))
            return;
    #endif

    if (all(groupThreadId.xy == uint2(0u, 0u)))
    {
        uint destinationWidth;
        uint destinationHeight;
        OutSHColor0.GetDimensions(destinationWidth, destinationHeight);

        uint sourceWidth;
        uint sourceHeight;
        InputSHColor0.GetDimensions(sourceWidth, sourceHeight);

        uint depthWidth;
        uint depthHeight;
        uint mipCount;
        DepthNormal.GetDimensions(0u, depthWidth, depthHeight, mipCount);

        GroupDestinationSize = max(uint2(destinationWidth, destinationHeight), uint2(1u, 1u));
        GroupSourceSize = max(uint2(sourceWidth, sourceHeight), uint2(1u, 1u));
        uint2 depthSize = max(uint2(depthWidth, depthHeight), uint2(1u, 1u));
        uint validMipCount = max(mipCount, 1u);
        GroupHighGeometryMip = FindClosestMip(depthSize, validMipCount, GroupDestinationSize);
        GroupLowGeometryMip = FindClosestMip(depthSize, validMipCount, GroupSourceSize);
        GroupLowGeometryMip = max(GroupLowGeometryMip, min(GroupHighGeometryMip + 1u, validMipCount - 1u));
    }

    GroupMemoryBarrierWithGroupSync();

    if (any(dispatchThreadId.xy >= GroupDestinationSize))
        return;

    float2 destinationSize = (float2)GroupDestinationSize;
    float2 sourceSize = (float2)GroupSourceSize;
    //source, destination and geometry share the scene-buffer layout, so one scene UV addresses all of them.
    //dynamic resolution renders only the view rectangle; texels beside it hold an older, larger frame.
    #if defined(SSGI_UPSAMPLE_HALF_RESOLUTION)
        //this output texel holds another scene pixel every frame. everything past the first quarter leaves right away,
        //and the temporal filter never reads it.
        ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
        int2 rectangleMax = ViewRectangleTexelMax(currentView, GroupDestinationSize);
        int2 scenePixel = ViewRectangleTexelMin(currentView, GroupDestinationSize) + (int2)dispatchThreadId.xy * SSGI_UPSAMPLE_SCALE;

        if (any(scenePixel > rectangleMax))
            return;

        scenePixel = min(scenePixel + SSGIUpsampleJitter(View_StateFrameIndex), rectangleMax);
        float2 uv = ((float2)scenePixel + 0.5f) / destinationSize;
        float2 sourceTexelSize = rcp(sourceSize);
    #else
        float2 uv = ((float2)dispatchThreadId.xy + 0.5f) / destinationSize;
        float2 sourceTexelSize = rcp(sourceSize);
        ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
    #endif

    if (!IsInsideViewUV(ViewRectangleSceneUVToViewUV(currentView, uv)))
    {
        WriteSH(dispatchThreadId.xy, (SSGISHData)0);
        return;
    }
    float4 highGeometry = SampleGeometry(uv, GroupHighGeometryMip);

    //debug
    //SSGISHData center = SampleSH(uv);
    //WriteSH(dispatchThreadId.xy, center);
    //return;

    float2 uv0 = uv + float2(-sourceTexelSize.x, -sourceTexelSize.y); //top left
    float2 uv1 = uv + float2( 0.0,               -sourceTexelSize.y); //top
    float2 uv2 = uv + float2( sourceTexelSize.x, -sourceTexelSize.y); //top right
    float2 uv3 = uv + float2(-sourceTexelSize.x,                0.0); //left
    float2 uv5 = uv + float2( sourceTexelSize.x,                0.0); //right
    float2 uv6 = uv + float2(-sourceTexelSize.x,  sourceTexelSize.y); //bottom left
    float2 uv7 = uv + float2( 0.0,                sourceTexelSize.y); //bottom
    float2 uv8 = uv + float2( sourceTexelSize.x,  sourceTexelSize.y); //bottom right

    //keep the low-resolution footprint inside the rendered part of the source.
    uv0 = ClampSceneUVToViewRectangle(currentView, uv0, GroupSourceSize);
    uv1 = ClampSceneUVToViewRectangle(currentView, uv1, GroupSourceSize);
    uv2 = ClampSceneUVToViewRectangle(currentView, uv2, GroupSourceSize);
    uv3 = ClampSceneUVToViewRectangle(currentView, uv3, GroupSourceSize);
    uv5 = ClampSceneUVToViewRectangle(currentView, uv5, GroupSourceSize);
    uv6 = ClampSceneUVToViewRectangle(currentView, uv6, GroupSourceSize);
    uv7 = ClampSceneUVToViewRectangle(currentView, uv7, GroupSourceSize);
    uv8 = ClampSceneUVToViewRectangle(currentView, uv8, GroupSourceSize);

    float4 lowGeometry0 = SampleGeometry(uv0, GroupLowGeometryMip);
    float4 lowGeometry1 = SampleGeometry(uv1, GroupLowGeometryMip);
    float4 lowGeometry2 = SampleGeometry(uv2, GroupLowGeometryMip);
    float4 lowGeometry3 = SampleGeometry(uv3, GroupLowGeometryMip);
    float4 lowGeometry4 = SampleGeometry(uv , GroupLowGeometryMip);
    float4 lowGeometry5 = SampleGeometry(uv5, GroupLowGeometryMip);
    float4 lowGeometry6 = SampleGeometry(uv6, GroupLowGeometryMip);
    float4 lowGeometry7 = SampleGeometry(uv7, GroupLowGeometryMip);
    float4 lowGeometry8 = SampleGeometry(uv8, GroupLowGeometryMip);

    float depthWeight0 =       rcp(abs(highGeometry.a - lowGeometry0.a) + UPSAMPLE_DEPTH_EPSILON);
    float depthWeight1 = 2.0 * rcp(abs(highGeometry.a - lowGeometry1.a) + UPSAMPLE_DEPTH_EPSILON);
    float depthWeight2 =       rcp(abs(highGeometry.a - lowGeometry2.a) + UPSAMPLE_DEPTH_EPSILON);
    float depthWeight3 = 2.0 * rcp(abs(highGeometry.a - lowGeometry3.a) + UPSAMPLE_DEPTH_EPSILON);
    float depthWeight4 = 4.0 * rcp(abs(highGeometry.a - lowGeometry4.a) + UPSAMPLE_DEPTH_EPSILON);
    float depthWeight5 = 2.0 * rcp(abs(highGeometry.a - lowGeometry5.a) + UPSAMPLE_DEPTH_EPSILON);
    float depthWeight6 =       rcp(abs(highGeometry.a - lowGeometry6.a) + UPSAMPLE_DEPTH_EPSILON);
    float depthWeight7 = 2.0 * rcp(abs(highGeometry.a - lowGeometry7.a) + UPSAMPLE_DEPTH_EPSILON);
    float depthWeight8 =       rcp(abs(highGeometry.a - lowGeometry8.a) + UPSAMPLE_DEPTH_EPSILON);

    float normalWeight0 = pow(saturate(dot(highGeometry.rgb, lowGeometry0.rgb)), UPSAMPLE_NORMAL_POWER);
    float normalWeight1 = pow(saturate(dot(highGeometry.rgb, lowGeometry1.rgb)), UPSAMPLE_NORMAL_POWER);
    float normalWeight2 = pow(saturate(dot(highGeometry.rgb, lowGeometry2.rgb)), UPSAMPLE_NORMAL_POWER);
    float normalWeight3 = pow(saturate(dot(highGeometry.rgb, lowGeometry3.rgb)), UPSAMPLE_NORMAL_POWER);
    float normalWeight4 = pow(saturate(dot(highGeometry.rgb, lowGeometry4.rgb)), UPSAMPLE_NORMAL_POWER);
    float normalWeight5 = pow(saturate(dot(highGeometry.rgb, lowGeometry5.rgb)), UPSAMPLE_NORMAL_POWER);
    float normalWeight6 = pow(saturate(dot(highGeometry.rgb, lowGeometry6.rgb)), UPSAMPLE_NORMAL_POWER);
    float normalWeight7 = pow(saturate(dot(highGeometry.rgb, lowGeometry7.rgb)), UPSAMPLE_NORMAL_POWER);
    float normalWeight8 = pow(saturate(dot(highGeometry.rgb, lowGeometry8.rgb)), UPSAMPLE_NORMAL_POWER);

    SSGISHData color0 = SampleSH(uv0);
    SSGISHData color1 = SampleSH(uv1);
    SSGISHData color2 = SampleSH(uv2);
    SSGISHData color3 = SampleSH(uv3);
    SSGISHData color4 = SampleSH(uv);
    SSGISHData color5 = SampleSH(uv5);
    SSGISHData color6 = SampleSH(uv6);
    SSGISHData color7 = SampleSH(uv7);
    SSGISHData color8 = SampleSH(uv8);

    //combined weights
    float w0 = depthWeight0 * normalWeight0;
    float w1 = depthWeight1 * normalWeight1;
    float w2 = depthWeight2 * normalWeight2;
    float w3 = depthWeight3 * normalWeight3;
    float w4 = depthWeight4 * normalWeight4;
    float w5 = depthWeight5 * normalWeight5;
    float w6 = depthWeight6 * normalWeight6;
    float w7 = depthWeight7 * normalWeight7;
    float w8 = depthWeight8 * normalWeight8;

    //weighted accumulation
    SSGISHData sum = (SSGISHData)0;
    sum = SSGISHWeightedAdd(sum, 1.0f, color0, w0);
    sum = SSGISHWeightedAdd(sum, 1.0f, color1, w1);
    sum = SSGISHWeightedAdd(sum, 1.0f, color2, w2);
    sum = SSGISHWeightedAdd(sum, 1.0f, color3, w3);
    sum = SSGISHWeightedAdd(sum, 1.0f, color4, w4);
    sum = SSGISHWeightedAdd(sum, 1.0f, color5, w5);
    sum = SSGISHWeightedAdd(sum, 1.0f, color6, w6);
    sum = SSGISHWeightedAdd(sum, 1.0f, color7, w7);
    sum = SSGISHWeightedAdd(sum, 1.0f, color8, w8);

    float totalWeight = w0 + w1 + w2 + w3 + w4 + w5 + w6 + w7 + w8;

    SSGISHScale(sum, rcp(max(totalWeight, UPSAMPLE_MIN_WEIGHT)));
    WriteSH(dispatchThreadId.xy, sum);
}
