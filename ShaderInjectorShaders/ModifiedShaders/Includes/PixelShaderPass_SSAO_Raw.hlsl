//PixelShaderPass_SSAO_Raw.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||

//the game typically runs SSAO at half resolution, and temporal reprojection is "jittered" to effectively reconstruct the full resolution output
//you are strongly recommended to leave this on
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define TEMPORAL_REPROJECTION

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState BilinearClampSampler : register(s0);

Texture3D<float4> BlueNoiseVolume : register(t0);
Texture2D<float4> SceneDepth      : register(t1);
Texture2D<float4> GBufferA        : register(t2);
Texture2D<float4> GBufferVelocity : register(t3);
Texture2D<float4> HierarchicalZ   : register(t4);
Texture2D<float4> AOHistory       : register(t5);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

cbuffer _Globals : register(b0)
{
    float4 PostprocessInput0Size: packoffset(c0.x); 
    float4 PostprocessInput1Size: packoffset(c1.x); 
    float4 PostprocessInput2Size: packoffset(c2.x); 
    float4 PostprocessInput3Size: packoffset(c3.x); 
    float4 PostprocessInput4Size: packoffset(c4.x); 
    float4 PostprocessInput5Size: packoffset(c5.x); 
    float4 PostprocessInput6Size: packoffset(c6.x); 
    float4 PostprocessInput7Size: packoffset(c7.x); 
    float4 PostprocessInput8Size: packoffset(c8.x); 
    float4 PostprocessInput9Size: packoffset(c9.x); 
    float4 PostprocessInput10Size: packoffset(c10.x); 
    float4 PostprocessInput0MinMax: packoffset(c11.x); 
    float4 PostprocessInput1MinMax: packoffset(c12.x); 
    float4 PostprocessInput2MinMax: packoffset(c13.x); 
    float4 PostprocessInput3MinMax: packoffset(c14.x); 
    float4 PostprocessInput4MinMax: packoffset(c15.x); 
    float4 PostprocessInput5MinMax: packoffset(c16.x); 
    float4 PostprocessInput6MinMax: packoffset(c17.x); 
    float4 PostprocessInput7MinMax: packoffset(c18.x); 
    float4 PostprocessInput8MinMax: packoffset(c19.x); 
    float4 PostprocessInput9MinMax: packoffset(c20.x); 
    float4 PostprocessInput10MinMax: packoffset(c21.x); 
    float4 ViewportSize: packoffset(c22.x); 
    int4 ViewportRect: packoffset(c23.x); 
    float4 ScreenPosToPixel: packoffset(c24.x); 
    float4 SceneColorBufferUVViewport: packoffset(c25.x); 
    float3 MappingPolynomial: packoffset(c26.x); 
    float4 AmbientOcclusionContext: packoffset(c27.x); 
    float4 PixelJitter[2]: packoffset(c28.x); 
    float2 Source_Extent: packoffset(c30.x); 
    float2 Source_ExtentInverse: packoffset(c30.z); 
    float2 Source_ScreenPosToViewportScale: packoffset(c31.x); 
    float2 Source_ScreenPosToViewportBias: packoffset(c31.z); 
    int2 Source_ViewportMin: packoffset(c32.x); 
    int2 Source_ViewportMax: packoffset(c32.z); 
    float2 Source_ViewportSize: packoffset(c33.x); 
    float2 Source_ViewportSizeInverse: packoffset(c33.z); 
    float2 Source_UVViewportMin: packoffset(c34.x); 
    float2 Source_UVViewportMax: packoffset(c34.z); 
    float2 Source_UVViewportSize: packoffset(c35.x); 
    float2 Source_UVViewportSizeInverse: packoffset(c35.z); 
    float2 Source_UVViewportBilinearMin: packoffset(c36.x); 
    float2 Source_UVViewportBilinearMax: packoffset(c36.z); 
    float2 Destination_Extent: packoffset(c37.x); 
    float2 Destination_ExtentInverse: packoffset(c37.z); 
    float2 Destination_ScreenPosToViewportScale: packoffset(c38.x); 
    float2 Destination_ScreenPosToViewportBias: packoffset(c38.z); 
    int2 Destination_ViewportMin: packoffset(c39.x); 
    int2 Destination_ViewportMax: packoffset(c39.z); 
    float2 Destination_ViewportSize: packoffset(c40.x); 
    float2 Destination_ViewportSizeInverse: packoffset(c40.z); 
    float2 Destination_UVViewportMin: packoffset(c41.x); 
    float2 Destination_UVViewportMax: packoffset(c41.z); 
    float2 Destination_UVViewportSize: packoffset(c42.x); 
    float2 Destination_UVViewportSizeInverse: packoffset(c42.z); 
    float2 Destination_UVViewportBilinearMin: packoffset(c43.x); 
    float2 Destination_UVViewportBilinearMax: packoffset(c43.z); 
    float2 Scene_Extent: packoffset(c44.x); 
    float2 Scene_ExtentInverse: packoffset(c44.z); 
    float2 Scene_ScreenPosToViewportScale: packoffset(c45.x); 
    float2 Scene_ScreenPosToViewportBias: packoffset(c45.z); 
    int2 Scene_ViewportMin: packoffset(c46.x); 
    int2 Scene_ViewportMax: packoffset(c46.z); 
    float2 Scene_ViewportSize: packoffset(c47.x); 
    float2 Scene_ViewportSizeInverse: packoffset(c47.z); 
    float2 Scene_UVViewportMin: packoffset(c48.x); 
    float2 Scene_UVViewportMax: packoffset(c48.z); 
    float2 Scene_UVViewportSize: packoffset(c49.x); 
    float2 Scene_UVViewportSizeInverse: packoffset(c49.z); 
    float2 Scene_UVViewportBilinearMin: packoffset(c50.x); 
    float2 Scene_UVViewportBilinearMax: packoffset(c50.z); 
    float2 History_Extent: packoffset(c51.x); 
    float2 History_ExtentInverse: packoffset(c51.z); 
    float2 History_ScreenPosToViewportScale: packoffset(c52.x); 
    float2 History_ScreenPosToViewportBias: packoffset(c52.z); 
    int2 History_ViewportMin: packoffset(c53.x); 
    int2 History_ViewportMax: packoffset(c53.z); 
    float2 History_ViewportSize: packoffset(c54.x); 
    float2 History_ViewportSizeInverse: packoffset(c54.z); 
    float2 History_UVViewportMin: packoffset(c55.x); 
    float2 History_UVViewportMax: packoffset(c55.z); 
    float2 History_UVViewportSize: packoffset(c56.x); 
    float2 History_UVViewportSizeInverse: packoffset(c56.z); 
    float2 History_UVViewportBilinearMin: packoffset(c57.x); 
    float2 History_UVViewportBilinearMax: packoffset(c57.z); 
    float2 HZB_Extent: packoffset(c58.x); 
    float2 HZB_ExtentInverse: packoffset(c58.z); 
    float2 HZB_ScreenPosToViewportScale: packoffset(c59.x); 
    float2 HZB_ScreenPosToViewportBias: packoffset(c59.z); 
    int2 HZB_ViewportMin: packoffset(c60.x); 
    int2 HZB_ViewportMax: packoffset(c60.z); 
    float2 HZB_ViewportSize: packoffset(c61.x); 
    float2 HZB_ViewportSizeInverse: packoffset(c61.z); 
    float2 HZB_UVViewportMin: packoffset(c62.x); 
    float2 HZB_UVViewportMax: packoffset(c62.z); 
    float2 HZB_UVViewportSize: packoffset(c63.x); 
    float2 HZB_UVViewportSizeInverse: packoffset(c63.z); 
    float2 HZB_UVViewportBilinearMin: packoffset(c64.x); 
    float2 HZB_UVViewportBilinearMax: packoffset(c64.z); 
    float2 HZBRemapping_Scale: packoffset(c65.x); 
    float2 HZBRemapping_Bias: packoffset(c65.z); 
    float2 Naked_Extent: packoffset(c66.x); 
    float2 Naked_ExtentInverse: packoffset(c66.z); 
    float2 Naked_ScreenPosToViewportScale: packoffset(c67.x); 
    float2 Naked_ScreenPosToViewportBias: packoffset(c67.z); 
    int2 Naked_ViewportMin: packoffset(c68.x); 
    int2 Naked_ViewportMax: packoffset(c68.z); 
    float2 Naked_ViewportSize: packoffset(c69.x); 
    float2 Naked_ViewportSizeInverse: packoffset(c69.z); 
    float2 Naked_UVViewportMin: packoffset(c70.x); 
    float2 Naked_UVViewportMax: packoffset(c70.z); 
    float2 Naked_UVViewportSize: packoffset(c71.x); 
    float2 Naked_UVViewportSizeInverse: packoffset(c71.z); 
    float2 Naked_UVViewportBilinearMin: packoffset(c72.x); 
    float2 Naked_UVViewportBilinearMax: packoffset(c72.z); 
    float2 Blurred_Extent: packoffset(c73.x); 
    float2 Blurred_ExtentInverse: packoffset(c73.z); 
    float2 Blurred_ScreenPosToViewportScale: packoffset(c74.x); 
    float2 Blurred_ScreenPosToViewportBias: packoffset(c74.z); 
    int2 Blurred_ViewportMin: packoffset(c75.x); 
    int2 Blurred_ViewportMax: packoffset(c75.z); 
    float2 Blurred_ViewportSize: packoffset(c76.x); 
    float2 Blurred_ViewportSizeInverse: packoffset(c76.z); 
    float2 Blurred_UVViewportMin: packoffset(c77.x); 
    float2 Blurred_UVViewportMax: packoffset(c77.z); 
    float2 Blurred_UVViewportSize: packoffset(c78.x); 
    float2 Blurred_UVViewportSizeInverse: packoffset(c78.z); 
    float2 Blurred_UVViewportBilinearMin: packoffset(c79.x); 
    float2 Blurred_UVViewportBilinearMax: packoffset(c79.z); 
};

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

//FIX: have to include the cbuffers manually here, can't include it 
#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

//IMPORTANT NOTE: DO NOT CHANGE THE ORDER OF THE VARIABLES HERE! (we need to match the signature of the original shader!)

struct InputStruct 
{
	float4 param0 : TEXCOORD;
	float4 Position : SV_Position;
};

//||||||||||||||||||||||||||||||| FUNCTIONS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FUNCTIONS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FUNCTIONS |||||||||||||||||||||||||||||||

// UE's fast inverse-trigonometric approximation used by the captured shader.
float ApproximateHorizonAngle(float cosElevation)
{
    float x2 = cosElevation * cosElevation;
    float x4 = x2 * x2;
    return (-1.00048 - 0.57032 * x4) * cosElevation;
}

// Integrates one side of a horizon slice against the cosine-weighted normal.
float IntegrateHorizonSide(float alongSlice, float normalZ, float negativeHorizon, float positiveHorizon)
{
    float projectedLength = max(length(float2(alongSlice, normalZ)), 1.0e-4);
    float cosElevation = clamp(-normalZ / projectedLength, -1.0, 1.0);
    float sinElevation = sqrt(1.0 - cosElevation * cosElevation) * SignNotZero(alongSlice);

    // The horizon is clamped to the visible hemisphere. gamma is the angle
    // between the normal and the slice plane in the GTAO analytic integral.
    float gamma = (ApproximateHorizonAngle(cosElevation) + 1.57080) * SignNotZero(alongSlice);
    float upper = min(positiveHorizon - gamma, 1.57080);
    float lower = max(-negativeHorizon - gamma, -1.57080);
    
    // The original cosine phase is gamma + 2 * horizon, not horizon + 2 * gamma.
    float integral = sinElevation * (lower + upper + 2.0 * gamma) - 0.5 * (cos(gamma + 2.0 * upper) + cos(gamma + 2.0 * lower));
    return integral * projectedLength;
}

float2 ClampAndReflectNdcOffset(float2 offset, out bool touchedScreenEdge)
{
    // Reflect the ray at the viewport edge (the DXIL sign/overshoot sequence).
    float2 signs = float2(SignNotZero(offset.x), SignNotZero(offset.y));
    float2 reflected = offset - 2.0 * signs * max(abs(offset) - 1.0, 0.0);
    float2 clamped = clamp(reflected, -1.0, 1.0);
    touchedScreenEdge = any(clamped != offset);
    return clamped;
}

//|||||||||||||||||||||||||||||||||| ORIGINAL GAME SSAO ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| ORIGINAL GAME SSAO ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| ORIGINAL GAME SSAO ||||||||||||||||||||||||||||||||||

float CalculateSSAO(float4 noise, float centerZ, float2 viewNdc, float2 rasterNdc, float3 viewNormal)
{
    float ao = 1.0f;

    float rotation = noise.z * 1.57080;
    float sinRotation;
    float cosRotation;
    sincos(rotation, sinRotation, cosRotation);

    float projectedRadiusPixels = Scene_ViewportSize.x * 0.125;
    float pixelFootprint = HZB_ViewportSizeInverse.x * 1.41421 / HZBRemapping_Scale.x;
    float projectedRadius = min(AmbientOcclusionContext.y * 500.0 / centerZ, 4.0);
    float2 centerViewXY = centerZ * float2(viewNdc.x, viewNdc.y * AmbientOcclusionContext.z);

        float horizons[4] = { MATH_PI, MATH_PI, MATH_PI, MATH_PI };
        float2 directions[4] = 
        {
            float2(cosRotation,  sinRotation),
            float2(sinRotation, -cosRotation),
            float2(-cosRotation, -sinRotation),
            float2(-sinRotation,  cosRotation)
        };

        // Four increasing radii, with four directions at every radius: 16 depth
        // samples. The original DXIL has an outer radial loop and inner direction loop.
        [unroll]
        for (uint radialIndex = 0; radialIndex < 4; ++radialIndex)
        {
            float radial = (float(radialIndex) + noise.y) * 0.25;
            float stepRadius = max(pixelFootprint, radial * radial * projectedRadius);
            float mip = clamp(log2(max(projectedRadiusPixels * stepRadius, 1.0e-8)), 0.0, 3.0);

            [unroll]
            for (uint directionIndex = 0; directionIndex < 4; ++directionIndex)
            {
                float2 ray = directions[directionIndex] * stepRadius;
                float2 sampleNdc = rasterNdc + float2(ray.x, 0.0);
                sampleNdc.y = ray.y * AmbientOcclusionContext.w - rasterNdc.y;

                bool hitScreenEdge;
                float2 hzbNdc = ClampAndReflectNdcOffset(sampleNdc, hitScreenEdge);
                float2 hzbUV = hzbNdc * HZBRemapping_Scale + HZBRemapping_Bias;
                float sampleDeviceZ = HierarchicalZ.SampleLevel(BilinearClampSampler, hzbUV, mip).x;
                float sampleZ = DeviceDepthToWorldDepth(sampleDeviceZ, View_InvDeviceZToWorldZTransform);

                float3 delta = float3(
                    sampleZ * sampleNdc.x - centerViewXY.x,
                    sampleZ * sampleNdc.y * AmbientOcclusionContext.z - centerViewXY.y,
                    sampleZ - centerZ);
                delta.xy *= AmbientOcclusionContext.x;
                float distanceToSample = max(length(delta), 1.0e-4);
                float cosElevation = clamp(-delta.z / distanceToSample, -1.0, 1.0);
                float candidateHorizon = ApproximateHorizonAngle(cosElevation) - 1.57079;

                // Fade distant samples and samples far in front of the surface.
                float distanceFade = saturate((distanceToSample - 500.0) * -0.01);
                float frontFade = saturate((250.0 + delta.z) * 0.004);
                float fadedHorizon = MATH_PI + candidateHorizon * distanceFade;
                float updatedHorizon = lerp(horizons[directionIndex], min(fadedHorizon, horizons[directionIndex]), frontFade);
                horizons[directionIndex] = hitScreenEdge ? horizons[directionIndex] : updatedHorizon;
            }
        }

        // The DXIL pairs direction 0 with 2 for the first slice, and 1 with 3
        // for the perpendicular slice. Keep the positive/negative sides paired.
        float along = cosRotation * viewNormal.x + sinRotation * viewNormal.y;
        float across = cosRotation * viewNormal.y - sinRotation * viewNormal.x;
        float integratedVisibility = IntegrateHorizonSide(along, viewNormal.z, horizons[2], horizons[0]) + IntegrateHorizonSide(across, viewNormal.z, horizons[1], horizons[3]);
        return max(0.0, 0.25 * integratedVisibility - 0.5 * viewNormal.z);
}

//|||||||||||||||||||||||||||||||||| SSAO PACKING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSAO PACKING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSAO PACKING ||||||||||||||||||||||||||||||||||

float4 Pack(
    float centerZ,
    float ao,
    float historyAO,
    bool hasVelocity,
    float historyWeight)
{
    // R is the raw current-frame AO. History does not feed back into it;
    // G is the temporally selected AO, B packs velocity/history metadata, and
    // A stores view depth. The target is RGBA16_UNORM carrying half-bit payloads.
    uint packedWeight = (uint)round(saturate(historyWeight) * 63.0) & 63u;
    uint packedValidity = (hasVelocity ? 1u : 0u) << 6;
    uint aoHalfBits = f32tof16(ao) & 0xffffu;
    uint historyHalfBits = f32tof16(historyAO) & 0xffffu;
    uint viewZHalfBits = f32tof16(centerZ) & 0xffffu;
    return float4(aoHalfBits, historyHalfBits, packedWeight | packedValidity, viewZHalfBits) * (1.0 / 65535.0);
}

//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

float4 main(in InputStruct IN) : SV_Target0
{
    int2 pixel = int2(IN.Position.xy);
    float2 pixelCenter = float2(pixel) + 0.5;
    float2 viewportPixel = pixelCenter - float2(Scene_ViewportMin);
    float2 ndcScale = Scene_ViewportSizeInverse * 2.0;
    float2 rasterNdc = ndcScale * viewportPixel - 1.0;
    float2 viewNdc = float2(rasterNdc.x, -rasterNdc.y);

    float deviceZ = SceneDepth.Load(int3(pixel, 0)).x;
    float centerZ = DeviceDepthToWorldDepth(deviceZ, View_InvDeviceZToWorldZTransform);

    #if defined(GLOBAL_DISABLE_SSAO)
        return Pack(centerZ, 1.0f, 1.0f, false, 0.0f);
    #endif

    uint noiseSlice = uint(View_StateFrameIndex) & 63u;

    //GTVBAO_TRACE_IN_SSAO_PASS comes from LibraryGTVBGI.hlsl: GT_VBAO on and GTVBAO_FULL_RES off.
    //with GTVBAO_FULL_RES the reflection environment pass traces GT-VBAO at full resolution, and this pass is the original game SSAO.
    #if defined(GTVBAO_TRACE_IN_SSAO_PASS)
        float4 noise = BlueNoiseVolume.Load(int4(uint2(viewportPixel) & 127u, noiseSlice, 0));
    #else
        float4 noise = BlueNoiseVolume.Load(int4(uint2(pixel) & 127u, noiseSlice, 0));
    #endif

    float3 encodedNormal = GBufferA.Load(int3(pixel, 0)).xyz * 2.0 - 1.0;
    float3 worldNormal = normalize(encodedNormal);
    float3 viewNormal = mul(worldNormal, (float3x3)View_TranslatedWorldToView);

    float ao = 1.0f;

    #if defined(GTVBAO_TRACE_IN_SSAO_PASS)
        uint gtFrame = uint(max(int(View_StateFrameIndex), 0));
        float3 gtRandom = GTVBGIRandom(noise.xyz, int2(viewportPixel), gtFrame);

        //the radius is tuned in full resolution pixels; this pass usually runs at half the view's resolution.
        float gtResolutionScale = (View_ViewSizeAndInvSize.z > 0.0f) ? saturate(Scene_ViewportSize.x * View_ViewSizeAndInvSize.z) : 0.5f;
        GTVBAOSettings gtSettings = GetGTVBAOSettings(gtResolutionScale);

        GTVBAOFarTaps gtFarTaps = GTVBAONoFarTaps();

        #if defined(GT_VBAO_HZB_FAR_TAPS)
            //the game's own SSAO maps y-up NDC into the HZB with HZBRemapping (see CalculateSSAO)
            uint hzbWidth, hzbHeight, hzbMips;
            HierarchicalZ.GetDimensions(0, hzbWidth, hzbHeight, hzbMips);
            gtFarTaps.Enabled = true;
            gtFarTaps.StartPixels = GT_VBAO_HZB_FAR_TAP_START_PIXELS * gtResolutionScale;
            gtFarTaps.UVScale = HZBRemapping_Scale;
            gtFarTaps.UVBias = HZBRemapping_Bias;
            gtFarTaps.Size = float2(hzbWidth, hzbHeight);
        #endif

        if (deviceZ > 0.0f)
        {
            ao = ComputeGTVBGIVisibilityWithFarTaps(
                SceneDepth,
                HierarchicalZ,
                gtFarTaps,
                viewportPixel,
                Scene_ViewportSize,
                int2(Scene_ViewportMin),
                centerZ,
                deviceZ,
                viewNormal,
                gtRandom,
                View_ClipToView,
                View_InvDeviceZToWorldZTransform,
                gtSettings);
        }
    #else
        if (deviceZ > 0.0f)
            ao = CalculateSSAO(noise, centerZ, viewNdc, rasterNdc, viewNormal);
    #endif

    //|||||||||||||||||||||||||||||||||| TEMPORAL REPROJECTION ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| TEMPORAL REPROJECTION ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| TEMPORAL REPROJECTION ||||||||||||||||||||||||||||||||||

    #if defined(TEMPORAL_REPROJECTION)
        //temporal reprojection. 
        //A nonzero velocity R marks the packed velocity path.
        //otherwise use the current-to-previous clip transform.
        float2 previousNdc;
        bool hasVelocity = GBufferVelocity.Load(int3(pixel, 0)).x != 0.0;

        if (hasVelocity)
        {
            float2 packedVelocity = GBufferVelocity.Load(int3(pixel, 0)).xy;
            previousNdc = clamp((packedVelocity - 0.500008) * 4.00018, -2.0, 2.0);
        }
        else
        {
            float4 previousClip = mul(float4(viewNdc, deviceZ, 1.0), View_ClipToPrevClip);
            previousNdc = viewNdc - previousClip.xy / previousClip.w;
        }

        float2 reprojectionDelta = viewNdc - previousNdc;
        bool inHistoryBounds = max(abs(reprojectionDelta.x), abs(reprojectionDelta.y)) < 1.0;
        float historyAO = ao;
        float historyWeight = 0.0;

        if (inHistoryBounds)
        {
            float2 historyNdc = reprojectionDelta * float2(0.5, -0.5) + 0.5;
            float2 historyUV = History_UVViewportMin + historyNdc * History_UVViewportSize;
            historyUV = clamp(historyUV, History_UVViewportBilinearMin, History_UVViewportBilinearMax);
            float4 previous = AOHistory.SampleLevel(BilinearClampSampler, historyUV, 0.0);
            bool historyValid = previous.a != 0.0;
            bool rejectHistory = !hasVelocity && historyValid;
            historyAO = rejectHistory ? ao : previous.x;
            historyWeight = rejectHistory ? 0.0 : previous.z * (1.0 / 63.0);
        }
    #else
        bool hasVelocity = false;
        float historyAO = ao;
        float historyWeight = 0.0;
    #endif

    //|||||||||||||||||||||||||||||||||| PACKING ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| PACKING ||||||||||||||||||||||||||||||||||
	//|||||||||||||||||||||||||||||||||| PACKING ||||||||||||||||||||||||||||||||||

    return Pack(centerZ, ao, historyAO, hasVelocity, historyWeight);
}