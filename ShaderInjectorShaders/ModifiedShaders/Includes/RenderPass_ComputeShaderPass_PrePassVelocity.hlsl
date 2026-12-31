// Generates an injector-specific camera-motion velocity from current depth,
// View_ClipToPrevClip, and the injector's previous-depth history. It does not
// read or depend on the game's velocity buffer.

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//Previous-depth rejection controls used to produce reprojection confidence.

//this is used by all of the effects that combine multiple frames
//how much the distance of a surface can change between frames before its old data gets thrown away, in cm units
//HIGHER VALUES: smoother effects, but you can get trails behind moving objects
//LOWER VALUES: less trails, but more noise
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
//[CONFIG RANGE]: [0.0, 100.0]
#define VELOCITY_DEPTH_ABSOLUTE_THRESHOLD 1.0

//same as VELOCITY_DEPTH_ABSOLUTE_THRESHOLD, but this one grows with distance from the camera (0.01 = 1% of the distance, whichever one is larger gets used)
//HIGHER VALUES: smoother effects, but you can get trails behind moving objects
//LOWER VALUES: less trails, but more noise
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.01
//[CONFIG RANGE]: [0.0, 0.25]
#define VELOCITY_DEPTH_RELATIVE_THRESHOLD 0.01

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader


Texture2D<float4> previousDepthNormalTexture : register(t15, space0);
Texture2D<float4> depthNormal : register(t16, space0);
//the view rectangle written last frame (see StoreViewRectangle); dynamic resolution may have rendered it at another size.
Texture2D<float4> previousViewHistory : register(t17, space0);

// RG: current scene-buffer UV minus previous scene-buffer UV (each in its own frame's view rectangle).
// B:  expected previous-frame device depth.
// A:  previous-depth confidence; zero means history must be rejected.
RWTexture2D<float4> outReprojectionVelocity : register(u0, space0);
//this frame's view rectangle for every temporal pass that reprojects into last frame's history.
RWTexture2D<float4> outViewHistory : register(u1, space0);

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

bool FindPreviousDepthMatch(
    float2 projectedPreviousSceneUV,
    float expectedPreviousDeviceDepth,
    ViewRectangle previousView,
    out float2 matchedPreviousSceneUV,
    out float depthConfidence)
{
    matchedPreviousSceneUV = projectedPreviousSceneUV;
    depthConfidence = 0.0f;

    uint previousWidth;
    uint previousHeight;
    previousDepthNormalTexture.GetDimensions(previousWidth, previousHeight);
    uint2 previousSize = max(uint2(previousWidth, previousHeight), uint2(1u, 1u));

    //the previous depth only holds last frame's view rectangle; texels beside it are older, larger frames.
    int2 rectangleMin = ViewRectangleTexelMin(previousView, previousSize);
    int2 rectangleMax = ViewRectangleTexelMax(previousView, previousSize);

    if (any(rectangleMax < rectangleMin))
        return false;

    float2 previousPixelPosition = projectedPreviousSceneUV * (float2)previousSize - 0.5f;
    int2 previousPixelBase = (int2)floor(previousPixelPosition);
    float expectedLinearDepth = DeviceDepthToWorldDepth( expectedPreviousDeviceDepth, View_InvDeviceZToWorldZTransform);
    float bestDepthDifference = 3.402823466e+38f;
    float bestDepthTolerance = 0.0f;


    //a 2x2 depth footprint keeps subpixel reprojection from failing at a single raster edge while the strict tolerance still rejects disocclusion.
    [unroll]
    for (int y = 0; y <= 1; ++y)
    {
        [unroll]
        for (int x = 0; x <= 1; ++x)
        {
            int2 previousPixel = clamp(previousPixelBase + int2(x, y), rectangleMin, rectangleMax);
            float sampledPreviousDeviceDepth = previousDepthNormalTexture.Load(int3(previousPixel, 0)).a;

            if (sampledPreviousDeviceDepth <= 0.0f)
                continue;

            float sampledLinearDepth = DeviceDepthToWorldDepth(sampledPreviousDeviceDepth, View_InvDeviceZToWorldZTransform);
            float depthTolerance = max(VELOCITY_DEPTH_ABSOLUTE_THRESHOLD, max(abs(expectedLinearDepth), abs(sampledLinearDepth)) * VELOCITY_DEPTH_RELATIVE_THRESHOLD);
            float depthDifference = abs(sampledLinearDepth - expectedLinearDepth);

            if (depthDifference < bestDepthDifference)
            {
                bestDepthDifference = depthDifference;
                bestDepthTolerance = depthTolerance;

            }
        }
    }

    if (bestDepthDifference > bestDepthTolerance || bestDepthTolerance <= 0.0f)
        return false;

    //previous depth determines confidence while motion retains its continuous subpixel matrix projection.
    matchedPreviousSceneUV = projectedPreviousSceneUV;
    depthConfidence = max(0.05f, saturate(1.0f - bestDepthDifference / bestDepthTolerance));

    return true;
}

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadID : SV_DispatchThreadID)
{
    uint outputWidth;
    uint outputHeight;
    outReprojectionVelocity.GetDimensions(outputWidth, outputHeight);

    uint2 outputSize = max(uint2(outputWidth, outputHeight), uint2(1u, 1u));
    uint2 outputPixel = dispatchThreadID.xy;

    if (any(outputPixel >= outputSize))
        return;

    outReprojectionVelocity[outputPixel] = 0.0f;

    ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
    ViewRectangle previousView = LoadViewRectangle(previousViewHistory, currentView);

    if (all(outputPixel == uint2(0u, 0u)))
        StoreViewRectangle(outViewHistory, currentView);

    if (View_CameraCut >= 0.5f)
        return;

    //the output follows the scene-buffer layout of the depth-normal prepass: texel / size is a scene UV, and the
    //view rectangle inside it shrinks under dynamic resolution.
    float2 currentSceneUV = ((float2)outputPixel + 0.5f) / (float2)outputSize;
    float2 currentViewUV = ViewRectangleSceneUVToViewUV(currentView, currentSceneUV);

    if (any(currentViewUV < 0.0f) || any(currentViewUV > 1.0f))
        return;

    float currentDeviceDepth = depthNormal.Load(int3(outputPixel, 0)).a;

    if (currentDeviceDepth <= 0.0f || currentDeviceDepth > 1.0f)
        return;

    float2 currentNDC = ViewUVToNDC(currentViewUV);
    float4 previousClip = mul(float4(currentNDC, currentDeviceDepth, 1.0f), View_ClipToPrevClip);

    if (!all(isfinite(previousClip)) || previousClip.w <= RESTIR_CLIP_EPSILON)
        return;

    float inversePreviousW = rcp(previousClip.w);
    float2 previousNDC = previousClip.xy * inversePreviousW;
    float expectedPreviousDeviceDepth = previousClip.z * inversePreviousW;

    if (any(previousNDC < -1.0f) || any(previousNDC > 1.0f) || expectedPreviousDeviceDepth <= 0.0f || expectedPreviousDeviceDepth > 1.0f)
        return;

    float2 previousViewUV = previousNDC * float2(0.5f, -0.5f) + 0.5f;
    //last frame's history occupies last frame's rectangle, which differs from this one whenever dynamic resolution moves.
    float2 projectedPreviousSceneUV = ViewRectangleViewUVToSceneUV(previousView, previousViewUV);

    if (any(projectedPreviousSceneUV < 0.0f) || any(projectedPreviousSceneUV > 1.0f))
        return;

    float2 matchedPreviousSceneUV;
    float depthConfidence;

    //keep valid geometric motion even without depth history; consumers can choose their own history validation.
    outReprojectionVelocity[outputPixel] = float4(currentSceneUV - projectedPreviousSceneUV, expectedPreviousDeviceDepth, 0.0f);

    if (!FindPreviousDepthMatch(projectedPreviousSceneUV, expectedPreviousDeviceDepth, previousView, matchedPreviousSceneUV, depthConfidence))
        return;

    float2 bufferVelocity = currentSceneUV - matchedPreviousSceneUV;

    if (!all(isfinite(bufferVelocity)))
        return;

    outReprojectionVelocity[outputPixel] = float4(bufferVelocity, expectedPreviousDeviceDepth, depthConfidence);
}
