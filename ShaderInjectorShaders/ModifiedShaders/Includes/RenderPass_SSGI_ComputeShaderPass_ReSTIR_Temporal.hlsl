//RenderPass_SSGI_ComputeShaderPass_ReSTIR_Temporal.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"
#include "LibraryPrePassVelocity.hlsl"

//|||||||||||||||||||||||||||||||||| SSGI - RESTIR TEMPORAL ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - RESTIR TEMPORAL ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - RESTIR TEMPORAL ||||||||||||||||||||||||||||||||||

//disables the temporal component of the ReSTIR filtering pipeline
//(STRONGLY RECOMENDED LEAVING THIS ON)

//stops us from reusing light samples from previous frames (STRONGLY RECOMMEND LEAVING THIS OFF)
//ON: MUCH noisier bounce light
//OFF: samples get reused
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Temporal
#define RESTIR_TEMPORAL_DISABLE

//cap the effective sample count of the reprojected and final reservoirs. a larger cap cleans up noise but preserves older lighting longer.

//how much weight older light samples can build up
//HIGHER VALUES: less noise, but old light hangs around longer
//LOWER VALUES: reacts faster, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Temporal
#define RESTIR_TEMPORAL_MAX_M 64.0

//multiply history by this amount each frame. 1 keeps its full weight, 0 drops it, and 0.95 gives isolated history a half-life of about 13.5 frames.

//how much of the older light gets kept each frame, 1 is all of it and 0 is none (at 0.95 old light is half gone after about 13 frames)
//HIGHER VALUES: less noise, but slower to change
//LOWER VALUES: reacts faster, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Temporal
#define RESTIR_TEMPORAL_HISTORY_GAIN 0.985

//motion vectors

//use the shared camera-velocity texture for reprojection and fade history with screen motion. off uses the camera matrix directly and skips motion fading.

//ON: follows the motion of the image, and fades old light during fast movement
//OFF: only follows the camera position, and never fades old light
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Temporal
#define RESTIR_TEMPORAL_USE_MOTION_VECTORS

//reach the fast-motion retention value at this displacement in previous history texels. increase this to preserve more history during pans.

//(RESTIR_TEMPORAL_USE_MOTION_VECTORS ONLY)
//how fast things have to move (pixels per frame) for old light to be faded down to RESTIR_TEMPORAL_FAST_MOTION_RETENTION
//HIGHER VALUES: keeps more old light when you turn the camera, less noise
//LOWER VALUES: gets rid of old light sooner, less trails
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.1, 128.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Temporal
#define RESTIR_TEMPORAL_MOTION_FADE_PIXELS 16.0

//retain this fraction of history at or above the motion fade distance. 0 fades out history and 1 keeps full weight.

//(RESTIR_TEMPORAL_USE_MOTION_VECTORS ONLY)
//how much old light we still keep during fast movement, 0 is none and 1 is all of it
//
//PERFORMANCE IMPACT: None
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Temporal
#define RESTIR_TEMPORAL_FAST_MOTION_RETENTION 0.0

//depth rejection

//compare each history tap to the expected previous-frame depth. off uses valid bilinear taps regardless of depth mismatch.

//checks that old light actually belongs to the same object before using it
//OFF: less noise, but light can smear behind moving objects
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Temporal
#define RESTIR_TEMPORAL_USE_DEPTH_TOLERANCE

//minimum depth error at which a history tap fades out, in Unreal world units (typically cm).

//(RESTIR_TEMPORAL_USE_DEPTH_TOLERANCE ONLY)
//how much the distance of a pixel can change and still keep its old light, in cm units
//HIGHER VALUES: less noise, but more smearing
//LOWER VALUES: less smearing, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Temporal
#define RESTIR_HISTORY_RESERVOIR_DEPTH_ABSOLUTE_THRESHOLD 5.0

//scale the fade-out distance by the expected previous world depth (0.075 means 7.5%). use whichever tolerance is larger.

//(RESTIR_TEMPORAL_USE_DEPTH_TOLERANCE ONLY)
//same as the absolute threshold, but this one grows with distance (0.075 = 7.5% of the distance), so it matters more for things far away
//HIGHER VALUES: less noise, but more smearing
//LOWER VALUES: less smearing, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 2. ReSTIR | Temporal
#define RESTIR_HISTORY_RESERVOIR_DEPTH_RELATIVE_THRESHOLD 0.075

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointWrappedSampler : register(s0, space0);
SamplerState View_SharedPointClampedSampler : register(s1, space0);
SamplerState View_SharedBilinearWrappedSampler : register(s2, space0);
SamplerState View_SharedBilinearClampedSampler : register(s3, space0);
SamplerState View_SharedTrilinearClampedSampler : register(s4, space0);

Texture2D<float4> CurrentSHColor0 : register(t0, space0);
Texture2D<float4> CurrentSHColor1 : register(t1, space0);
Texture2D<float4> CurrentReservoirMetadata : register(t16, space0);
Texture2D<float4> PreviousSHColor0 : register(t17, space0);
Texture2D<float4> PreviousSHColor1 : register(t18, space0);
Texture2D<float4> PreviousReservoirMetadata : register(t21, space0);
Texture2D<float4> ReprojectionVelocityTexture : register(t22, space0);
Texture2D<float4> DepthNormal : register(t23, space0);
//last frame's view rectangle (RenderPass_84:ViewHistory, Previous); dynamic resolution may have rendered it at another size.
Texture2D<float4> PreviousViewHistory : register(t24, space0);

RWTexture2D<float4> OutSHColor0 : register(u0, space0);
RWTexture2D<float4> OutSHColor1 : register(u1, space0);
RWTexture2D<float4> OutReservoirMetadata : register(u4, space0);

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

groupshared uint2 GroupOutputSize;
groupshared uint GroupDepthNormalMipLevel;

//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||

float4 LoadVelocity(float2 sceneUV, uint2 outputSize)
{
    return LoadPrePassVelocity(ReprojectionVelocityTexture, sceneUV, outputSize);
}

SSGISHReservoir LoadCurrentReservoir(uint2 pixel)
{
    return SSGISHReservoirUnpack(
        CurrentSHColor0.Load(int3(pixel, 0)),
        CurrentSHColor1.Load(int3(pixel, 0)),
        CurrentReservoirMetadata.Load(int3(pixel, 0)));
}

SSGISHReservoir LoadPreviousReservoir(int2 pixel)
{
    return SSGISHReservoirUnpack(
        PreviousSHColor0.Load(int3(pixel, 0)),
        PreviousSHColor1.Load(int3(pixel, 0)),
        PreviousReservoirMetadata.Load(int3(pixel, 0)));
}

void WriteReservoir(uint2 pixel, SSGISHReservoir reservoir)
{
    float4 color0;
    float4 color1;
    float4 metadata;
    SSGISHReservoirPack(reservoir, color0, color1, metadata);
    OutSHColor0[pixel] = color0;
    OutSHColor1[pixel] = color1;
    OutReservoirMetadata[pixel] = metadata;
}

#if defined(RESTIR_TEMPORAL_USE_DEPTH_TOLERANCE)
float ReservoirDepthWeight(float expectedPreviousDepth, float candidateDeviceDepth, float depthTolerance)
{
    if (candidateDeviceDepth <= 0.0f || candidateDeviceDepth > 1.0f)
        return 0.0f;

    float candidateDepth = DeviceDepthToWorldDepth(candidateDeviceDepth, View_InvDeviceZToWorldZTransform);

    if (!isfinite(candidateDepth))
        return 0.0f;

    float depthError = abs(expectedPreviousDepth - candidateDepth);

    return 1.0f - smoothstep(0.0f, depthTolerance, depthError);
}
#endif

bool GatherHistory(
    float2 previousSceneUV,
    uint2 previousSize,
    ViewRectangle previousView,
    float expectedPreviousDeviceDepth,
    float3 receiverWorldNormal,
    out SSGISHReservoir history)
{
    history = (SSGISHReservoir)0;
    history.deviceDepth = expectedPreviousDeviceDepth;
    history.selectedTarget = RESTIR_TARGET_EPSILON;

    //the history follows the scene-buffer layout and only last frame's view rectangle holds valid reservoirs.
    float2 texelPosition = previousSceneUV * (float2)previousSize - 0.5f;
    int2 previousTexelMin = ViewRectangleTexelMin(previousView, previousSize);
    int2 previousTexelMax = ViewRectangleTexelMax(previousView, previousSize);
    int2 texelBase = (int2)floor(texelPosition);
    float2 fraction = frac(texelPosition);

    #if defined(RESTIR_TEMPORAL_USE_DEPTH_TOLERANCE)
        float expectedPreviousDepth = DeviceDepthToWorldDepth(expectedPreviousDeviceDepth, View_InvDeviceZToWorldZTransform);

        if (!isfinite(expectedPreviousDepth))
            return false;

        //anchor the relative tolerance to the projected surface so a distant tap can't give itself a wider tolerance.
        float relativeTolerance = abs(expectedPreviousDepth) * RESTIR_HISTORY_RESERVOIR_DEPTH_RELATIVE_THRESHOLD;
        float depthTolerance = max(max(RESTIR_HISTORY_RESERVOIR_DEPTH_ABSOLUTE_THRESHOLD, relativeTolerance), RESTIR_TARGET_EPSILON);
    #endif

    SSGISHReservoir taps[4];
    float weights[4];
    float acceptedWeight = 0.0f;

    [unroll]
    for (int y = 0; y <= 1; ++y)
    {
        [unroll]
        for (int x = 0; x <= 1; ++x)
        {
            int index = x + y * 2;
            weights[index] = 0.0f;

            int2 pixel = clamp(texelBase + int2(x, y), previousTexelMin, previousTexelMax);
            taps[index] = LoadPreviousReservoir(pixel);

            if (!SSGISHReservoirIsValid(taps[index]))
                continue;

            float2 axisWeight = lerp(1.0f - fraction, fraction, float2(x, y));
            float tapWeight = axisWeight.x * axisWeight.y;

            #if defined(RESTIR_TEMPORAL_USE_DEPTH_TOLERANCE)
                tapWeight *= ReservoirDepthWeight(expectedPreviousDepth, taps[index].deviceDepth, depthTolerance);
            #endif

            weights[index] = tapWeight;
            acceptedWeight += tapWeight;
        }
    }

    if (acceptedWeight <= 0.0f)
        return false;

    float inverseAcceptedWeight = rcp(acceptedWeight);
    float exposureRatio = View_PreExposure * View_PreviousOneOverPreExposure;

    [unroll]
    for (int index = 0; index < 4; ++index)
    {
        if (weights[index] <= 0.0f)
            continue;

        SSGISHReservoir candidate = taps[index];
        SSGISHReservoirLimitSampleCount(candidate, RESTIR_TEMPORAL_MAX_M);
        SSGISHReservoirApplyPreExposure(candidate, exposureRatio);
        SSGISHReservoirWeight(candidate, weights[index] * inverseAcceptedWeight);
        SSGISHReservoirCombineAverage(history, candidate, receiverWorldNormal);
    }

    //scale both weight and effective sample count to preserve reservoir normalization.
    SSGISHReservoirWeight(history, max(RESTIR_TEMPORAL_HISTORY_GAIN, 0.0f));
    SSGISHReservoirLimitSampleCount(history, RESTIR_TEMPORAL_MAX_M);

    #if defined(RESTIR_TEMPORAL_USE_DEPTH_TOLERANCE)
        //normalizing the taps chooses their mix. restore the lost coverage so weak depth matches also contribute less history.
        SSGISHReservoirWeight(history, saturate(acceptedWeight));
    #endif

    return SSGISHReservoirIsValid(history);
}

void AccumulateHistory(inout SSGISHReservoir current, float2 currentViewUV, uint2 outputSize, ViewRectangle currentView, float3 receiverWorldNormal)
{
    if (!SSGISHReservoirIsValid(current) || View_CameraCut >= 0.5f)
        return;

    //previous view UVs map through last frame's rectangle, which dynamic resolution can change every frame.
    ViewRectangle previousView = LoadViewRectangle(PreviousViewHistory, currentView);
    float2 previousViewUV;
    float2 previousSceneUV;
    float expectedPreviousDeviceDepth;

    #if defined(RESTIR_TEMPORAL_USE_MOTION_VECTORS)
        float2 currentSceneUV = ViewRectangleViewUVToSceneUV(currentView, currentViewUV);
        float3 velocity = LoadVelocity(currentSceneUV, outputSize).xyz;

        //the prepass writes zero depth when it couldn't project the pixel. its alpha is a separate depth test, so use our tap weights instead.
        if (!all(isfinite(velocity)) || velocity.z <= 0.0f || velocity.z > 1.0f)
            return;

        //the velocity already spans both frames' rectangles: current scene UV minus last frame's scene UV.
        previousSceneUV = currentSceneUV - velocity.xy;

        if (any(previousSceneUV < 0.0f) || any(previousSceneUV > 1.0f))
            return;

        previousViewUV = ViewRectangleSceneUVToViewUV(previousView, previousSceneUV);
        expectedPreviousDeviceDepth = velocity.z;

        if (!all(isfinite(previousViewUV)) || any(previousViewUV < 0.0f) || any(previousViewUV > 1.0f))
            return;
    #else
        //without the velocity texture, reproject the receiver's own depth using the camera transform.
        if (!SSGIReSTIRReprojectToPreviousView(currentViewUV, current.deviceDepth, View_ClipToPrevClip, previousViewUV, expectedPreviousDeviceDepth))
            return;

        previousSceneUV = ViewRectangleViewUVToSceneUV(previousView, previousViewUV);
    #endif

    uint previousWidth;
    uint previousHeight;
    PreviousSHColor0.GetDimensions(previousWidth, previousHeight);
    uint2 previousSize = max(uint2(previousWidth, previousHeight), uint2(1u, 1u));

    #if defined(RESTIR_TEMPORAL_USE_MOTION_VECTORS)
        float motionPixels = ViewRectangleMotionTexels(currentView, currentViewUV, previousViewUV, outputSize);
        float motionFactor = smoothstep(0.0f, max(RESTIR_TEMPORAL_MOTION_FADE_PIXELS, RESTIR_TARGET_EPSILON), motionPixels);
        float motionHistoryWeight = lerp(1.0f, saturate(RESTIR_TEMPORAL_FAST_MOTION_RETENTION), motionFactor);

        if (motionHistoryWeight <= 0.0f)
            return;
    #endif

    SSGISHReservoir history;

    if (!GatherHistory(previousSceneUV, previousSize, previousView, expectedPreviousDeviceDepth, receiverWorldNormal, history))
        return;

    #if defined(RESTIR_TEMPORAL_USE_MOTION_VECTORS)
        SSGISHReservoirWeight(history, motionHistoryWeight);
    #endif

    SSGISHReservoirCombineAverage(current, history, receiverWorldNormal);
    SSGISHReservoirLimitSampleCount(current, RESTIR_TEMPORAL_MAX_M);
}

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadId : SV_DispatchThreadID, uint3 groupThreadId : SV_GroupThreadID)
{
    if (all(groupThreadId.xy == uint2(0u, 0u)))
    {
        uint outputWidth;
        uint outputHeight;
        OutSHColor0.GetDimensions(outputWidth, outputHeight);
        GroupOutputSize = max(uint2(outputWidth, outputHeight), uint2(1u, 1u));

        uint depthNormalWidth;
        uint depthNormalHeight;
        uint depthNormalMipCount;
        DepthNormal.GetDimensions(0u, depthNormalWidth, depthNormalHeight, depthNormalMipCount);

        GroupDepthNormalMipLevel = FindClosestMip(
            max(uint2(depthNormalWidth, depthNormalHeight), uint2(1u, 1u)),
            max(depthNormalMipCount, 1u),
            GroupOutputSize);
    }
    GroupMemoryBarrierWithGroupSync();

    uint2 outputSize = GroupOutputSize;
    uint2 outputPixel = dispatchThreadId.xy;

    if (any(outputPixel >= outputSize))
        return;

    //reservoirs follow the scene-buffer layout; dynamic resolution renders only the view rectangle inside them.
    ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
    float2 currentViewUV = ViewRectangleTexturePositionToViewUV(currentView, (float2)outputPixel + 0.5f, outputSize);

    if (!IsInsideViewUV(currentViewUV))
    {
        SSGISHReservoir outside = (SSGISHReservoir)0;
        outside.selectedTarget = RESTIR_TARGET_EPSILON;
        WriteReservoir(outputPixel, outside);
        return;
    }

    SSGIReSTIRGeometry geometry = SSGIReSTIRSampleGeometry(
        currentViewUV,
        DepthNormal,
        View_SharedTrilinearClampedSampler,
        GroupDepthNormalMipLevel,
        View_ClipToWorld,
        View_ScreenPositionScaleBias,
        View_InvDeviceZToWorldZTransform);

    SSGISHReservoir current = LoadCurrentReservoir(outputPixel);
    current.deviceDepth = geometry.deviceDepth;

    if (!SSGIReSTIRIsValidGeometry(geometry))
    {
        SSGISHReservoir empty = (SSGISHReservoir)0;
        empty.deviceDepth = geometry.deviceDepth;
        empty.selectedTarget = RESTIR_TARGET_EPSILON;
        WriteReservoir(outputPixel, empty);
        return;
    }

    #if !defined(RESTIR_TEMPORAL_DISABLE)
        AccumulateHistory(current, currentViewUV, outputSize, currentView, geometry.worldNormal);
    #endif

    current.deviceDepth = geometry.deviceDepth;
    current.selectedTarget = SSGISHReservoirTarget(current.selected, geometry.worldNormal);

    WriteReservoir(outputPixel, current);
}
