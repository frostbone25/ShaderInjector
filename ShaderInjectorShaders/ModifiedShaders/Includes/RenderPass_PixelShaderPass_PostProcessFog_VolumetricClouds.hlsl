#include "ShaderIncludes.hlsl"
#include "LibraryDynamicSkyOuterAtmosphere.hlsl"
#include "LibraryVolumetricCloudDepth.hlsl"

SamplerState View_SharedBilinearClampedSampler : register(s1, space0);
SamplerState Cloud_NoiseWrappedSampler : register(s0, space0);

Texture2D<float4> CloudTraceDepthTexture : register(t1, space0);
Texture2D<float4> Custom_OuterAtmosphereColor : register(t13, space0);
Texture2D<float4> Custom_SkyTransmittanceLUT : register(t6, space0);
Texture3D<float4> Custom_FastNoise : register(t10, space0);
Texture3D<float4> Custom_CloudShapeNoise : register(t16, space0);
Texture3D<float4> Custom_CloudDetailNoise : register(t17, space0);

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b0, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

struct VolumetricCloudPixelInput
{
    float4 position : SV_Position;
    float2 viewUV : TEXCOORD0;
};

float4 main(VolumetricCloudPixelInput input) : SV_Target0
{
    float4 cloudLayer = float4(0.0, 0.0, 0.0, 1.0);

#if defined(ENABLE_VOLUMETRIC_CLOUDS)
    if (!SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection))
        return cloudLayer;

    //trace one of the 4x4 half-resolution sub-pixels inside this 1/8-resolution pixel; the temporal pass knows the
    //same cycle and accumulates the samples into a half-resolution history.
    float2 traceSize = round(input.position.xy / max(input.viewUV, 1.0e-6));
    float2 traceUV = input.viewUV + GetVolumetricCloudSubpixelOffset(View_FrameNumber) / traceSize;

    uint depthWidth;
    uint depthHeight;
    CloudTraceDepthTexture.GetDimensions(depthWidth, depthHeight);

    //the padded guide is quarter-resolution and view-local; the jittered point loads visit every guide texel.
    uint2 traceDepthPixel = SceneUVToTexturePixel(traceUV, uint2(depthWidth, depthHeight));
    float sceneDeviceDepth = CloudTraceDepthTexture.Load(int3(traceDepthPixel, 0)).r;

    float2 screenPosition = ViewUVToNDC(traceUV);
    float3 worldViewDirection = SafeNormalize(mul(float4(screenPosition, 1.0, 0.0), View_ScreenToTranslatedWorld).xyz);
    float maximumRayDistanceKm = VOLUMETRIC_CLOUD_HORIZON_TRACE_DISTANCE_KM;
    float3 cameraPositionKm = View_WorldCameraOrigin * 1.0e-5;
    VolumetricCloudContext cloudContext = CreateVolumetricCloudContext(cameraPositionKm, View_GameTime, RUNTIME_ATMOSPHERE_BOTTOM_RADIUS_KM, RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-5);

    if (sceneDeviceDepth != 0.0)
    {
        float sceneViewDepthKm = DeviceDepthToWorldDepth(sceneDeviceDepth, View_InvDeviceZToWorldZTransform) * 1.0e-5;
        float sceneRayDistanceKm = CloudViewDepthToRayDistanceKm(sceneViewDepthKm, worldViewDirection, View_TranslatedWorldToView);
        float entryDistanceKm;
        float exitDistanceKm;

        //geometry entirely in front of the cloud layer (signs, trees, characters, nearby terrain) is ignored: the sky
        //composite already hides clouds behind it, and tracing the full sky ray keeps the cloud history valid behind
        //moving foreground objects (otherwise their silhouettes leave empty history that refills one refresh at a time).
        //only geometry that reaches into the cloud layer still ends the ray.
        bool layerHit = IntersectCloudLayer(cameraPositionKm, worldViewDirection, maximumRayDistanceKm, entryDistanceKm, exitDistanceKm, cloudContext);

        if (layerHit && sceneRayDistanceKm > entryDistanceKm)
            maximumRayDistanceKm = min(sceneRayDistanceKm, maximumRayDistanceKm);
    }

    float3 sunDirection = GetSunlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection).xzy;
    float3 lightColor = float3(0.75, 0.85, 1.0);

    if (IsDaylight(View_DirectionalLightColor))
    {
        //direct sunlight keeps its production transmittance lookup.
        lightColor = GetTransmittanceLookup(Custom_SkyTransmittanceLUT, View_SharedBilinearClampedSampler, float3(0.0, 0.0005, 0.0), sunDirection) * VOLUMETRIC_CLOUD_LIGHT_DAY_STRENGTH;
    }
    else
    {
        lightColor *= VOLUMETRIC_CLOUD_LIGHT_NIGHT_STRENGTH;
    }

    float3 skyRadiance = SampleVolumetricCloudSkyRadiance(Custom_OuterAtmosphereColor, View_SharedBilinearClampedSampler);
    VolumetricCloudLighting lighting = CreateVolumetricCloudLighting(View_DirectionalLightDirection, lightColor, skyRadiance);

    float2 fullResolutionPixel = View_ViewRectMin.xy + traceUV * View_ViewSizeAndInvSize.xy;
    float4 cloudBlueNoise = SampleCloudBlueNoise(Custom_FastNoise, fullResolutionPixel, View_FrameNumber, 1u, true);

    //rgb is scene-linear scattering and alpha is transmittance; exposure is still applied once in the final sky composite.
    cloudLayer = ComputeVolumetricClouds(
        cameraPositionKm,
        worldViewDirection,
        lighting,
        maximumRayDistanceKm,
        cloudBlueNoise,
        VOLUMETRIC_CLOUD_VIEW_STEPS,
        cloudContext,
        Custom_CloudShapeNoise,
        Custom_CloudDetailNoise,
        Cloud_NoiseWrappedSampler);
#endif

    return cloudLayer;
}
