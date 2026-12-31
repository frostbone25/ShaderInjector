#include "ShaderIncludes.hlsl"
#include "LibraryDynamicSkyAerialTransport.hlsl"
#include "LibraryDynamicSkyCloudLayers.hlsl"
#include "LibraryVolumetricCloudDepth.hlsl"

SamplerState View_SharedBilinearClampedSampler : register(s0, space0);
Texture2D<float> AerialSceneDepth : register(t8, space0);
Texture2D<float4> Custom_SkyMultiScatteringLUT : register(t5, space0);
Texture2D<float4> Custom_SkyTransmittanceLUT : register(t6, space0);
Texture3D<float4> Custom_FastNoise : register(t10, space0);
RWTexture2DArray<float4> OutputAerialScattering : register(u0, space0);
RWTexture2DArray<float4> OutputAerialTransmittance : register(u1, space0);

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b0, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadID : SV_DispatchThreadID)
{
    uint outputWidth;
    uint outputHeight;
    uint outputLayers;
    OutputAerialScattering.GetDimensions(outputWidth, outputHeight, outputLayers);

    if (any(dispatchThreadID.xy >= uint2(outputWidth, outputHeight)))
        return;

    uint2 outputPixel = dispatchThreadID.xy;
    float2 viewUV = (float2(outputPixel) + 0.5) / float2(outputWidth, outputHeight);
    uint depthWidth;
    uint depthHeight;
    AerialSceneDepth.GetDimensions(depthWidth, depthHeight);

    //the full-precision fog depth copy already contains the active view, so sample this ray directly in view UVs.
    float sceneDeviceDepth = AerialSceneDepth.Load(int3(SceneUVToTexturePixel(viewUV, uint2(depthWidth, depthHeight)), 0));
    float sceneViewDepthKm = 0.0;

    if (sceneDeviceDepth > 0.0)
        sceneViewDepthKm = DeviceDepthToWorldDepth(sceneDeviceDepth, View_InvDeviceZToWorldZTransform) * 1.0e-5;

    AerialPerspectiveContext context;
    context.worldViewDirection = SafeNormalize(mul(float4(ViewUVToNDC(viewUV), 1.0, 0.0), View_ScreenToTranslatedWorld).xyz);
    context.cameraPositionKm = View_WorldCameraOrigin * 1.0e-5;
    context.maximumRayDistanceKm = 1000000.0;

    if (sceneDeviceDepth > 0.0)
        context.maximumRayDistanceKm = CloudViewDepthToRayDistanceKm(sceneViewDepthKm, context.worldViewDirection, View_TranslatedWorldToView);

    float ignoredAtmosphereDistanceMm;
    GetDynamicSkyOuterAtmosphereRay(View_WorldCameraOrigin.z, context.worldViewDirection.xzy, context.atmosphereOriginMm, ignoredAtmosphereDistanceMm);
    context.sunDirection = SafeNormalize(GetSunlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection));
    context.moonDirection = SafeNormalize(GetMoonlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection));
    context.cloudContext = CreateVolumetricCloudContext(context.cameraPositionKm, View_GameTime, RUNTIME_ATMOSPHERE_BOTTOM_RADIUS_KM, RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-5);
    context.integrateAtmosphere = false;
    context.enableCloudShadows = false;
    float2 fullResolutionPixel = View_ViewRectMin.xy + viewUV * View_ViewSizeAndInvSize.xy;
    context.raymarchJitter = SampleCloudBlueNoise(Custom_FastNoise, fullResolutionPixel, View_FrameNumber, 2u, true).xy * 0.5 + 0.5;

#if defined(ENABLE_INNER_ATMOSTPHERE)
    context.integrateAtmosphere = AERIAL_FOG_DENSITY_MULTIPLIER > 0.0 && SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection);

    #if defined(ENABLE_AERIAL_GAME_FOG_CONTEXTS)
        //sky rays still need clear planetary air for the baked sky and cloud visibility.
        //finite rays receive the game's authored fog in the full-resolution composite.
        context.integrateAtmosphere = sceneDeviceDepth == 0.0 && SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection);
    #endif
#endif

#if defined(ENABLE_INNER_ATMOSTPHERE_CLOUD_SHADOWS)
    context.enableCloudShadows = true;
#endif

    float maximumCloudDistanceKm = min(context.maximumRayDistanceKm, VOLUMETRIC_CLOUD_HORIZON_TRACE_DISTANCE_KM);
    float cloudDistancesKm[3] = { maximumCloudDistanceKm, maximumCloudDistanceKm, maximumCloudDistanceKm };

#if defined(ENABLE_CLOUDS_2D)
    float intersectionDistanceKm;

    if (IntersectCloud2DShell(context.cameraPositionKm, context.worldViewDirection, CLOUD_2D_STRATUS_ALTITUDE_KM, maximumCloudDistanceKm, intersectionDistanceKm))
        cloudDistancesKm[0] = intersectionDistanceKm;

    if (IntersectCloud2DShell(context.cameraPositionKm, context.worldViewDirection, CLOUD_2D_ALTOCUMULUS_ALTITUDE_KM, maximumCloudDistanceKm, intersectionDistanceKm))
        cloudDistancesKm[1] = intersectionDistanceKm;
#endif

#if defined(ENABLE_VOLUMETRIC_CLOUDS)
    float cloudEntryDistanceKm;
    float cloudExitDistanceKm;

    if (IntersectCloudLayer(context.cameraPositionKm, context.worldViewDirection, maximumCloudDistanceKm, cloudEntryDistanceKm, cloudExitDistanceKm, context.cloudContext))
        cloudDistancesKm[2] = 0.5 * (cloudEntryDistanceKm + cloudExitDistanceKm);
#endif

    AerialPerspectivePrefixes prefixes = IntegrateDynamicSkyAerialPrefixes(Custom_SkyTransmittanceLUT, Custom_SkyMultiScatteringLUT, View_SharedBilinearClampedSampler, context, cloudDistancesKm);
    float geometryCoverage = 0.0;
    float cloudTopology = 0.0;

    if (sceneDeviceDepth > 0.0)
        geometryCoverage = 1.0;

    if (cloudDistancesKm[0] < cloudDistancesKm[1])
        cloudTopology += 1.0;

    if (cloudDistancesKm[0] < cloudDistancesKm[2])
        cloudTopology += 2.0;

    if (cloudDistancesKm[1] < cloudDistancesKm[2])
        cloudTopology += 4.0;

    //cloud shadows in the haze along this ray, for the sun/moon light of the game's fog (light shafts), and the rain
    //curtains under storms. layer 4 holds x = far fog visibility, y = near-camera (froxel) fog visibility,
    //z = rain sun visibility; layer 5 holds the rain optical depth at four fixed distances.
    float2 shaftVisibility = float2(1.0, 1.0);
    float4 rainSlices = float4(0.0, 0.0, 0.0, 0.0);
    float rainSunVisibility = 1.0;

#if defined(ENABLE_INNER_ATMOSTPHERE) && defined(ENABLE_AERIAL_LIGHT_SHAFTS)
    if (SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection))
    {
        float shaftRayDistanceKm = min(context.maximumRayDistanceKm, VOLUMETRIC_CLOUD_HORIZON_TRACE_DISTANCE_KM);
        //the far fog (and so its cloud-shadow visibility) starts where the far fog itself starts.
        float nearFogDistanceKm = GetAerialFarFogStartDepthCm(View_VolumetricFogMaxDistance) / max(dot(context.worldViewDirection, View_ViewForward), 1.0e-4) * 1.0e-5;
        float3 shaftLightDirection = IsDaylight(View_DirectionalLightColor) ? context.sunDirection : context.moonDirection;
        shaftVisibility = IntegrateAerialLightShaftVisibility(context, shaftLightDirection, shaftRayDistanceKm, nearFogDistanceKm, RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-5);
        rainSlices = IntegrateAerialRain(context, shaftLightDirection, RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-5, rainSunVisibility);
    }
#endif

    if (outputLayers > AERIAL_LIGHT_SHAFT_LAYER)
        OutputAerialScattering[uint3(outputPixel, AERIAL_LIGHT_SHAFT_LAYER)] = float4(shaftVisibility, rainSunVisibility, 0.0);

    if (outputLayers > AERIAL_RAIN_SLICE_LAYER)
        OutputAerialScattering[uint3(outputPixel, AERIAL_RAIN_SLICE_LAYER)] = rainSlices;

    //the alpha channels carry clear-air normalization and history guides, avoiding a separate metadata render pass.
    [unroll]
    for (uint prefixIndex = 0u; prefixIndex < 4u; prefixIndex++)
    {
        float clearScattering = 0.0;
        float historyGuide = geometryCoverage;

        if (prefixIndex < 3u)
            clearScattering = prefixes.unshadowedScattering[prefixIndex];

        if (prefixIndex == 3u)
            clearScattering = cloudTopology;

        if (prefixIndex == 0u)
            historyGuide = float(View_FrameNumber + 1);

        if (prefixIndex == 1u)
            historyGuide = View_GameTime;

        if (prefixIndex == 2u)
            historyGuide = sceneViewDepthKm;

        OutputAerialScattering[uint3(outputPixel, prefixIndex)] = float4(prefixes.scattering[prefixIndex], clearScattering) * AERIAL_PERSPECTIVE_SCATTERING_STORAGE_SCALE;
        OutputAerialTransmittance[uint3(outputPixel, prefixIndex)] = float4(prefixes.transmittance[prefixIndex], historyGuide);
    }
}
