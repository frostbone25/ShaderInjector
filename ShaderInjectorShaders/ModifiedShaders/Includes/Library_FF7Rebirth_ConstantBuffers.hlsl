//Library_FF7Rebirth_ConstantBuffers.hlsl

#ifndef LIBRARY_FF7_REBIRTH_CONSTANT_BUFFERS
//[NO CONFIG]
#define LIBRARY_FF7_REBIRTH_CONSTANT_BUFFERS

//|||||||||||||||||||||||||||||||||| SETUP NOTES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SETUP NOTES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SETUP NOTES ||||||||||||||||||||||||||||||||||

//how to declare...

//[NO CONFIG]
//#define FF7REBIRTH_CBUFFER_PLE_SCENE_INFO_BINDING b2, space0

//[NO CONFIG]
//#define FF7REBIRTH_CBUFFER_PLE_SCENE_INFO

//after all cbuffers are declared with macros, then you need to actually include the hlsl library itself

//#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| CBUFFER - VIEW ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CBUFFER - VIEW ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CBUFFER - VIEW ||||||||||||||||||||||||||||||||||

#if defined(FF7REBIRTH_CBUFFER_VIEW)

    //NOTE TO SELF:
    //by default matricies are stored in column_major
    // - mul(matrix, vector)
    //the game tends to use row_major when checking renderdoc
    // - mul(vector, matrix)

    //cbuffer View : register(b1) 
    cbuffer View : register(FF7REBIRTH_CBUFFER_VIEW_BINDING)
    {
        row_major float4x4 View_TranslatedWorldToClip : packoffset(c0.x);
        row_major float4x4 View_WorldToOrthographicClip : packoffset(c4.x);
        row_major float4x4 View_TranslatedWorldToOrthographicClip : packoffset(c8.x);
        row_major float4x4 View_WorldToClip : packoffset(c12.x);
        row_major float4x4 View_ClipToWorld : packoffset(c16.x);
        row_major float4x4 View_TranslatedWorldToView : packoffset(c20.x);
        row_major float4x4 View_ViewToTranslatedWorld : packoffset(c24.x);
        row_major float4x4 View_TranslatedWorldToCameraView : packoffset(c28.x);
        row_major float4x4 View_CameraViewToTranslatedWorld : packoffset(c32.x);
        row_major float4x4 View_ViewToClip : packoffset(c36.x);
        row_major float4x4 View_ViewToClipNoAA : packoffset(c40.x);
        row_major float4x4 View_ClipToView : packoffset(c44.x);
        row_major float4x4 View_ClipToTranslatedWorld : packoffset(c48.x);
        row_major float4x4 View_SVPositionToTranslatedWorld : packoffset(c52.x);
        row_major float4x4 View_ScreenToWorld : packoffset(c56.x);
        row_major float4x4 View_ScreenToTranslatedWorld : packoffset(c60.x);
        row_major float4x4 View_MobileMultiviewShadowTransform : packoffset(c64.x);
        float3 View_ViewForward : packoffset(c68.x);
        float PrePadding_View_1100 : packoffset(c68.w);
        float3 View_ViewUp : packoffset(c69.x);
        float PrePadding_View_1116 : packoffset(c69.w);
        float3 View_ViewRight : packoffset(c70.x);
        float PrePadding_View_1132 : packoffset(c70.w);
        float3 View_HMDViewNoRollUp : packoffset(c71.x);
        float PrePadding_View_1148 : packoffset(c71.w);
        float3 View_HMDViewNoRollRight : packoffset(c72.x);
        float PrePadding_View_1164 : packoffset(c72.w);
        float4 View_InvDeviceZToWorldZTransform : packoffset(c73.x);
        float4 View_ScreenPositionScaleBias : packoffset(c74.x);
        float3 View_WorldCameraOrigin : packoffset(c75.x);
        float PrePadding_View_1212 : packoffset(c75.w);
        float3 View_TranslatedWorldCameraOrigin : packoffset(c76.x);
        float PrePadding_View_1228 : packoffset(c76.w);
        float3 View_WorldViewOrigin : packoffset(c77.x);
        float PrePadding_View_1244 : packoffset(c77.w);
        float3 View_PreViewTranslation : packoffset(c78.x);
        float PrePadding_View_1260 : packoffset(c78.w);
        row_major float4x4 View_PrevProjection : packoffset(c79.x);
        row_major float4x4 View_PrevViewProj : packoffset(c83.x);
        row_major float4x4 View_PrevViewRotationProj : packoffset(c87.x);
        row_major float4x4 View_PrevViewToClip : packoffset(c91.x);
        row_major float4x4 View_PrevClipToView : packoffset(c95.x);
        row_major float4x4 View_PrevTranslatedWorldToClip : packoffset(c99.x);
        row_major float4x4 View_PrevWorldToOrthographicClip : packoffset(c103.x);
        row_major float4x4 View_PrevTranslatedWorldToOrthographicClip : packoffset(c107.x);
        row_major float4x4 View_PrevTranslatedWorldToView : packoffset(c111.x);
        row_major float4x4 View_PrevViewToTranslatedWorld : packoffset(c115.x);
        row_major float4x4 View_PrevTranslatedWorldToCameraView : packoffset(c119.x);
        row_major float4x4 View_PrevCameraViewToTranslatedWorld : packoffset(c123.x);
        float3 View_PrevWorldCameraOrigin : packoffset(c127.x);
        float PrePadding_View_2044 : packoffset(c127.w);
        float3 View_PrevWorldViewOrigin : packoffset(c128.x);
        float PrePadding_View_2060 : packoffset(c128.w);
        float3 View_PrevPreViewTranslation : packoffset(c129.x);
        float PrePadding_View_2076 : packoffset(c129.w);
        row_major float4x4 View_PrevInvViewProj : packoffset(c130.x);
        row_major float4x4 View_PrevScreenToTranslatedWorld : packoffset(c134.x);
        row_major float4x4 View_ClipToPrevClip : packoffset(c138.x);
        row_major float4x4 View_ClipToPrevClipWithoutTranslation : packoffset(c142.x);
        row_major float4x4 View_ProjectionToWorld : packoffset(c146.x);
        row_major float4x4 View_WorldToProjection : packoffset(c150.x);
        float4 View_TemporalAAJitter : packoffset(c154.x);
        float4 View_TemporalSamplerBias : packoffset(c155.x);
        float4 View_GlobalClippingPlane : packoffset(c156.x);
        float2 View_FieldOfViewWideAngles : packoffset(c157.x);
        float2 View_PrevFieldOfViewWideAngles : packoffset(c157.z);
        float4 View_ViewRectMin : packoffset(c158.x);
        float4 View_ViewSizeAndInvSize : packoffset(c159.x);
        float4 View_LightProbeSizeRatioAndInvSizeRatio : packoffset(c160.x);
        float4 View_BufferSizeAndInvSize : packoffset(c161.x);
        float4 View_BufferBilinearUVMinMax : packoffset(c162.x);
        float4 View_ScreenToViewSpace : packoffset(c163.x);
        int View_NumSceneColorMSAASamples : packoffset(c164.x);
        float View_PreExposure : packoffset(c164.y);
        float View_OneOverPreExposure : packoffset(c164.z);
        float View_PreviousPreExposure : packoffset(c164.w);
        float View_PreviousOneOverPreExposure : packoffset(c165.x);
        float PrePadding_View_2644 : packoffset(c165.y);
        float PrePadding_View_2648 : packoffset(c165.z);
        float PrePadding_View_2652 : packoffset(c165.w);
        float4 View_DiffuseOverrideParameter : packoffset(c166.x);
        float4 View_SpecularOverrideParameter : packoffset(c167.x);
        float4 View_NormalOverrideParameter : packoffset(c168.x);
        float4 View_RoughnessOverrideParameter : packoffset(c169.x);
        float View_PrevFrameGameTime : packoffset(c170.x);
        float View_PrevFrameRealTime : packoffset(c170.y);
        float View_OutOfBoundsMask : packoffset(c170.z);
        float PrePadding_View_2732 : packoffset(c170.w);
        float3 View_WorldCameraMovementSinceLastFrame : packoffset(c171.x);
        float View_CullingSign : packoffset(c171.w);
        float View_NearPlane : packoffset(c172.x);
        float View_AdaptiveTessellationFactor : packoffset(c172.y);
        float View_GameTime : packoffset(c172.z);
        float View_RealTime : packoffset(c172.w);
        float View_DeltaTime : packoffset(c173.x);
        float View_EnvironmentTime : packoffset(c173.y);
        float View_PreviousEnvironmentTime : packoffset(c173.z);
        float View_MaterialTextureMipBias : packoffset(c173.w);
        float View_MaterialTextureDerivativeMultiply : packoffset(c174.x);
        int View_Random : packoffset(c174.y);
        int View_FrameNumber : packoffset(c174.z);
        int View_StateFrameIndexMod8 : packoffset(c174.w);
        int View_StateFrameIndex : packoffset(c175.x);
        int View_StateFrameDelayIndex : packoffset(c175.y);
        int View_DebugViewModeMask : packoffset(c175.z);
        float View_CameraCut : packoffset(c175.w);
        float View_UnlitViewmodeMask : packoffset(c176.x);
        float PrePadding_View_2820 : packoffset(c176.y);
        float PrePadding_View_2824 : packoffset(c176.z);
        float PrePadding_View_2828 : packoffset(c176.w);
        float4 View_DirectionalLightColor : packoffset(c177.x);
        float3 View_DirectionalLightDirection : packoffset(c178.x);
        float PrePadding_View_2860 : packoffset(c178.w);
        float4 View_TranslucencyLightingVolumeMin[2] : packoffset(c179.x);
        float4 View_TranslucencyLightingVolumeInvSize[2] : packoffset(c181.x);
        float4 View_TranslucencyLightingVolumeDistance[2] : packoffset(c183.x);
        float4 View_TemporalAAParams : packoffset(c185.x);
        float4 View_CircleDOFParams : packoffset(c186.x);
        int View_ForceDrawAllVelocities : packoffset(c187.x);
        float View_DepthOfFieldIntensity : packoffset(c187.y);
        float View_DepthOfFieldFocalDistance : packoffset(c187.z);
        float View_DepthOfFieldFstop : packoffset(c187.w);
        float View_LightModifierEnvironmentLight : packoffset(c188.x);
        float View_LightModifierDirectionalLight : packoffset(c188.y);
        float View_MotionBlurNormalizedToPixel : packoffset(c188.z);
        float View_bSubsurfacePostprocessEnabled : packoffset(c188.w);
        float4 View_GeneralPurposeTweak : packoffset(c189.x);
        float View_DemosaicVposOffset : packoffset(c190.x);
        float PrePadding_View_3044 : packoffset(c190.y);
        float PrePadding_View_3048 : packoffset(c190.z);
        float PrePadding_View_3052 : packoffset(c190.w);
        float3 View_IndirectLightingColorScale : packoffset(c191.x);
        float View_AtmosphericFogSunPower : packoffset(c191.w);
        float View_AtmosphericFogPower : packoffset(c192.x);
        float View_AtmosphericFogDensityScale : packoffset(c192.y);
        float View_AtmosphericFogDensityOffset : packoffset(c192.z);
        float View_AtmosphericFogGroundOffset : packoffset(c192.w);
        float View_AtmosphericFogDistanceScale : packoffset(c193.x);
        float View_AtmosphericFogAltitudeScale : packoffset(c193.y);
        float View_AtmosphericFogHeightScaleRayleigh : packoffset(c193.z);
        float View_AtmosphericFogStartDistance : packoffset(c193.w);
        float View_AtmosphericFogDistanceOffset : packoffset(c194.x);
        float View_AtmosphericFogSunDiscScale : packoffset(c194.y);
        float PrePadding_View_3112 : packoffset(c194.z);
        float PrePadding_View_3116 : packoffset(c194.w);
        float4 View_AtmosphereLightDirection[2] : packoffset(c195.x);
        float4 View_AtmosphereLightColor[2] : packoffset(c197.x);
        float4 View_AtmosphereLightColorGlobalPostTransmittance[2] : packoffset(c199.x);
        float4 View_AtmosphereLightDiscLuminance[2] : packoffset(c201.x);
        float4 View_AtmosphereLightDiscCosHalfApexAngle[2] : packoffset(c203.x);
        float4 View_SkyViewLutSizeAndInvSize : packoffset(c205.x);
        float3 View_SkyWorldCameraOrigin : packoffset(c206.x);
        float PrePadding_View_3308 : packoffset(c206.w);
        float4 View_SkyPlanetCenterAndViewHeight : packoffset(c207.x);
        row_major float4x4 View_SkyViewLutReferential : packoffset(c208.x);
        float4 View_SkyAtmosphereSkyLuminanceFactor : packoffset(c212.x);
        float View_SkyAtmospherePresentInScene : packoffset(c213.x);
        float View_SkyAtmosphereHeightFogContribution : packoffset(c213.y);
        float View_SkyAtmosphereBottomRadiusKm : packoffset(c213.z);
        float View_SkyAtmosphereTopRadiusKm : packoffset(c213.w);
        float4 View_SkyAtmosphereCameraAerialPerspectiveVolumeSizeAndInvSize : packoffset(c214.x);
        float View_SkyAtmosphereAerialPerspectiveStartDepthKm : packoffset(c215.x);
        float View_SkyAtmosphereCameraAerialPerspectiveVolumeDepthResolution : packoffset(c215.y);
        float View_SkyAtmosphereCameraAerialPerspectiveVolumeDepthResolutionInv : packoffset(c215.z);
        float View_SkyAtmosphereCameraAerialPerspectiveVolumeDepthSliceLengthKm : packoffset(c215.w);
        float View_SkyAtmosphereCameraAerialPerspectiveVolumeDepthSliceLengthKmInv : packoffset(c216.x);
        float View_SkyAtmosphereApplyCameraAerialPerspectiveVolume : packoffset(c216.y);
        int View_AtmosphericFogRenderMask : packoffset(c216.z);
        int View_AtmosphericFogInscatterAltitudeSampleNum : packoffset(c216.w);
        float4 View_EnvironmentLightFallbackContext : packoffset(c217.x);
        float4 View_FogContextDirectionalLightDirection : packoffset(c218.x);
        float4 View_FogContextDirectionalLightColor : packoffset(c219.x);
        float View_FogContextMediumIOR : packoffset(c220.x);
        int View_NumberOfFogContext : packoffset(c220.y);
        int PrePadding_View_3528 : packoffset(c220.z);
        int PrePadding_View_3532 : packoffset(c220.w);
        float4 View_FogContextHeightBasedContextAlbedo[4] : packoffset(c221.x);
        float4 View_FogContextHeightBasedContextDensity[4] : packoffset(c225.x);
        float4 View_FogContextTransmitContextAlbedo[4] : packoffset(c229.x);
        float4 View_FogContextTransmitContextDensity[4] : packoffset(c233.x);
        float4 View_FogContextRegionContext[4] : packoffset(c237.x);
        float4 View_FogContextLightContext[4] : packoffset(c241.x);
        float3 View_NormalCurvatureToRoughnessScaleBias : packoffset(c245.x);
        float View_RenderingReflectionCaptureMask : packoffset(c245.w);
        float View_RealTimeReflectionCapture : packoffset(c246.x);
        float View_RealTimeReflectionCapturePreExposure : packoffset(c246.y);
        float PrePadding_View_3944 : packoffset(c246.z);
        float PrePadding_View_3948 : packoffset(c246.w);
        float4 View_AmbientCubemapTint : packoffset(c247.x);
        float View_AmbientCubemapIntensity : packoffset(c248.x);
        float View_WetnessIntensity : packoffset(c248.y);
        float View_SkyLightApplyPrecomputedBentNormalShadowingFlag : packoffset(c248.z);
        float View_SkyLightAffectReflectionFlag : packoffset(c248.w);
        float View_SkyLightAffectGlobalIlluminationFlag : packoffset(c249.x);
        float PrePadding_View_3988 : packoffset(c249.y);
        float PrePadding_View_3992 : packoffset(c249.z);
        float PrePadding_View_3996 : packoffset(c249.w);
        float4 View_SkyLightColor : packoffset(c250.x);
        float4 View_MobileSkyIrradianceEnvironmentMap[7] : packoffset(c251.x);
        float View_MobilePreviewMode : packoffset(c258.x);
        float View_HMDEyePaddingOffset : packoffset(c258.y);
        float View_ReflectionCubemapMaxMip : packoffset(c258.z);
        float View_ShowDecalsMask : packoffset(c258.w);
        int View_DistanceFieldAOSpecularOcclusionMode : packoffset(c259.x);
        float View_IndirectCapsuleSelfShadowingIntensity : packoffset(c259.y);
        float PrePadding_View_4152 : packoffset(c259.z);
        float PrePadding_View_4156 : packoffset(c259.w);
        float3 View_ReflectionEnvironmentRoughnessMixingScaleBiasAndLargestWeight : packoffset(c260.x);
        int View_StereoPassIndex : packoffset(c260.w);
        float4 View_GlobalVolumeCenterAndExtent[4] : packoffset(c261.x);
        float4 View_GlobalVolumeWorldToUVAddAndMul[4] : packoffset(c265.x);
        float View_GlobalVolumeDimension : packoffset(c269.x);
        float View_GlobalVolumeTexelSize : packoffset(c269.y);
        float View_MaxGlobalDistance : packoffset(c269.z);
        float PrePadding_View_4316 : packoffset(c269.w);
        int2 View_CursorPosition : packoffset(c270.x);
        float View_bCheckerboardSubsurfaceProfileRendering : packoffset(c270.z);
        float PrePadding_View_4332 : packoffset(c270.w);
        float3 View_PrecomputedLightVolumeGridZParams : packoffset(c271.x);
        float PrePadding_View_4348 : packoffset(c271.w);
        float3 View_PrecomputedLightVolumeGridSize : packoffset(c272.x);
        float PrePadding_View_4364 : packoffset(c272.w);
        int3 View_PrecomputedLightVolumeGridSizeInt : packoffset(c273.x);
        int PrePadding_View_4380 : packoffset(c273.w);
        float3 View_VolumetricFogGridSize : packoffset(c274.x);
        float PrePadding_View_4396 : packoffset(c274.w);
        float3 View_VolumetricFogGridSizeReciprocal : packoffset(c275.x);
        float PrePadding_View_4412 : packoffset(c275.w);
        float3 View_VolumetricFogGridZParameter : packoffset(c276.x);
        float PrePadding_View_4428 : packoffset(c276.w);
        float3 View_VolumetricFogGridZParameterReciprocal : packoffset(c277.x);
        float PrePadding_View_4444 : packoffset(c277.w);
        float3 View_VolumetricFogGridCoordinateSolver : packoffset(c278.x);
        float PrePadding_View_4460 : packoffset(c278.w);
        float3 View_VolumetricFogGridCoordinateMinimum : packoffset(c279.x);
        float PrePadding_View_4476 : packoffset(c279.w);
        float3 View_VolumetricFogGridCoordinateMaximum : packoffset(c280.x);
        float View_VolumetricFogMaxDistance : packoffset(c280.w);
        float3 View_VolumetricLightmapWorldToUVScale : packoffset(c281.x);
        float PrePadding_View_4508 : packoffset(c281.w);
        float3 View_VolumetricLightmapWorldToUVAdd : packoffset(c282.x);
        float PrePadding_View_4524 : packoffset(c282.w);
        float3 View_VolumetricLightmapIndirectionTextureSize : packoffset(c283.x);
        float View_VolumetricLightmapBrickSize : packoffset(c283.w);
        float3 View_VolumetricLightmapBrickTexelSize : packoffset(c284.x);
        float View_StereoIPD : packoffset(c284.w);
        float View_IndirectLightingCacheShowFlag : packoffset(c285.x);
        float View_EyeToPixelSpreadAngle : packoffset(c285.y);
        float PrePadding_View_4568 : packoffset(c285.z);
        float PrePadding_View_4572 : packoffset(c285.w);
        row_major float4x4 View_WorldToVirtualTexture : packoffset(c286.x);
        float4 View_XRPassthroughCameraUVs[2] : packoffset(c290.x);
        int View_VirtualTextureFeedbackStride : packoffset(c292.x);
        int PrePadding_View_4676 : packoffset(c292.y);
        int PrePadding_View_4680 : packoffset(c292.z);
        int PrePadding_View_4684 : packoffset(c292.w);
        float4 View_RuntimeVirtualTextureMipLevel : packoffset(c293.x);
        float2 View_RuntimeVirtualTexturePackHeight : packoffset(c294.x);
        float PrePadding_View_4712 : packoffset(c294.z);
        float PrePadding_View_4716 : packoffset(c294.w);
        float4 View_RuntimeVirtualTextureDebugParams : packoffset(c295.x);
        int View_FarShadowStaticMeshLODBias : packoffset(c296.x);
        float View_MinRoughness : packoffset(c296.y);
        float PrePadding_View_4744 : packoffset(c296.z);
        float PrePadding_View_4748 : packoffset(c296.w);
        float4 View_HairRenderInfo : packoffset(c297.x);
        int View_EnableSkyLight : packoffset(c298.x);
        int View_HairRenderInfoBits : packoffset(c298.y);
        int View_HairComponents : packoffset(c298.z);
        int View_DebugContext : packoffset(c298.w);
        int View_DebugTweak : packoffset(c299.x);
    };

#endif //FF7REBIRTH_CBUFFER_VIEW

//|||||||||||||||||||||||||||||||||| CBUFFER - DEFERRED LIGHT UNIFORMS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CBUFFER - DEFERRED LIGHT UNIFORMS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CBUFFER - DEFERRED LIGHT UNIFORMS ||||||||||||||||||||||||||||||||||

#if defined(FF7REBIRTH_CBUFFER_DEFERRED_LIGHT_UNIFORMS)

    //cbuffer DeferredLightUniforms : register(b2, space0)
    cbuffer DeferredLightUniforms : register(FF7REBIRTH_CBUFFER_DEFERRED_LIGHT_UNIFORMS_BINDING)
    {
        float2 DeferredLightUniforms_DistanceFadeMAD : packoffset(c0.x);
        int DeferredLightUniforms_LightContextBitField : packoffset(c0.z);
        float PrePadding_DeferredLightUniforms_12 : packoffset(c0.w);
        float3 DeferredLightUniforms_Position : packoffset(c1.x);
        float DeferredLightUniforms_InvRadius : packoffset(c1.w);
        float3 DeferredLightUniforms_Color : packoffset(c2.x);
        float DeferredLightUniforms_Reserved0 : packoffset(c2.w);
        float3 DeferredLightUniforms_Direction : packoffset(c3.x);
        float DeferredLightUniforms_Reserved1 : packoffset(c3.w);
        float3 DeferredLightUniforms_Tangent : packoffset(c4.x);
        float DeferredLightUniforms_Reserved2 : packoffset(c4.w);
        float4 DeferredLightUniforms_SpotAngles : packoffset(c5.x);
        float DeferredLightUniforms_SourceRadius : packoffset(c6.x);
        float DeferredLightUniforms_SourceLength : packoffset(c6.y);
        float DeferredLightUniforms_Reserved3 : packoffset(c6.z);
        float DeferredLightUniforms_Reserved4 : packoffset(c6.w);
    };

#endif //FF7REBIRTH_CBUFFER_DEFERRED_LIGHT_UNIFORMS

//|||||||||||||||||||||||||||||||||| CBUFFER - PRECOMPUTED LIGHT ENVIRONMENT SCENE INFO ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CBUFFER - PRECOMPUTED LIGHT ENVIRONMENT SCENE INFO ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CBUFFER - PRECOMPUTED LIGHT ENVIRONMENT SCENE INFO ||||||||||||||||||||||||||||||||||

#if defined(FF7REBIRTH_CBUFFER_PLE_SCENE_INFO)

    //PLE: PrecomputedLightEnvironment
    //cbuffer PLESceneInfo : register(b2) 
    cbuffer PLESceneInfo : register(FF7REBIRTH_CBUFFER_PLE_SCENE_INFO_BINDING)
    {
        int PLESceneInfo_ReflectionOffsets[256] : packoffset(c0.x);
        int PrePadding_PLESceneInfo_4084 : packoffset(c255.y);
        int PrePadding_PLESceneInfo_4088 : packoffset(c255.z);
        int PrePadding_PLESceneInfo_4092 : packoffset(c255.w);
        int PLESceneInfo_NumProbeBounds[256] : packoffset(c256.x);
        int PrePadding_PLESceneInfo_8180 : packoffset(c511.y);
        int PrePadding_PLESceneInfo_8184 : packoffset(c511.z);
        int PrePadding_PLESceneInfo_8188 : packoffset(c511.w);
        float4 PLESceneInfo_ReflectionProperties[256] : packoffset(c512.x);
        float4 PLESceneInfo_PLEPositions[256] : packoffset(c768.x);
    };

#endif //FF7REBIRTH_CBUFFER_PLE_SCENE_INFO

//|||||||||||||||||||||||||||||||||| CBUFFER - FOG STRUCT ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CBUFFER - FOG STRUCT ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CBUFFER - FOG STRUCT ||||||||||||||||||||||||||||||||||

#if defined(FF7REBIRTH_CBUFFER_FOG_STRUCT)

    //cbuffer FogStruct : register(b1) 
    cbuffer FogStruct : register(FF7REBIRTH_CBUFFER_FOG_STRUCT_BINDING)
    {
        float4 FogStruct_DirectionalLightDirection : packoffset(c0.x);
        float4 FogStruct_DirectionalLightColor : packoffset(c1.x);
        float FogStruct_MediumIOR : packoffset(c2.x);
        int FogStruct_NumberOfFogContext : packoffset(c2.y);
        int PrePadding_FogStruct_40 : packoffset(c2.z);
        int PrePadding_FogStruct_44 : packoffset(c2.w);
        float4 FogStruct_HeightBasedContextAlbedo[4] : packoffset(c3.x);
        float4 FogStruct_HeightBasedContextDensity[4] : packoffset(c7.x);
        float4 FogStruct_TransmitContextAlbedo[4] : packoffset(c11.x);
        float4 FogStruct_TransmitContextDensity[4] : packoffset(c15.x);
        float4 FogStruct_RegionContext[4] : packoffset(c19.x);
        float4 FogStruct_LightContext[4] : packoffset(c23.x);
        float4 FogStruct_EnvironmentTextureContext[4] : packoffset(c27.x);
        float4 FogStruct_DistanceTextureContext[4] : packoffset(c31.x);
        float PrePadding_FogStruct_560 : packoffset(c35.x);
        float PrePadding_FogStruct_564 : packoffset(c35.y);
        float PrePadding_FogStruct_568 : packoffset(c35.z);
        float PrePadding_FogStruct_572 : packoffset(c35.w);
        float4 FogStruct_FarIntegratedScatteringTextureContext : packoffset(c36.x);
        float PrePadding_FogStruct_592 : packoffset(c37.x);
        float PrePadding_FogStruct_596 : packoffset(c37.y);
        float PrePadding_FogStruct_600 : packoffset(c37.z);
        float PrePadding_FogStruct_604 : packoffset(c37.w);
        float4 FogStruct_IntegratedScatteringVolumeTextureContext : packoffset(c38.x);
    };

#endif //FF7REBIRTH_CBUFFER_FOG_STRUCT

//|||||||||||||||||||||||||||||||||| CBUFFER - PRIMITIVE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CBUFFER - PRIMITIVE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CBUFFER - PRIMITIVE ||||||||||||||||||||||||||||||||||

#if defined(FF7REBIRTH_CBUFFER_PRIMITIVE)

    //cbuffer Primitive : register(b1, space0) 
    cbuffer Primitive : register(FF7REBIRTH_CBUFFER_PRIMITIVE_BINDING) 
    {
        row_major float4x4 Primitive_LocalToWorld : packoffset(c0.x);
        float4 Primitive_InvNonUniformScaleAndDeterminantSign : packoffset(c4.x);
        float4 Primitive_ObjectWorldPositionAndRadius : packoffset(c5.x);
        row_major float4x4 Primitive_WorldToLocal : packoffset(c6.x);
        row_major float4x4 Primitive_PreviousLocalToWorld : packoffset(c10.x);
        row_major float4x4 Primitive_PreviousWorldToLocal : packoffset(c14.x);
        float3 Primitive_ActorWorldPosition : packoffset(c18.x);
        float Primitive_UseSingleSampleShadowFromStationaryLights : packoffset(c18.w);
        float3 Primitive_ObjectBounds : packoffset(c19.x);
        float Primitive_LpvBiasMultiplier : packoffset(c19.w);
        float Primitive_DecalReceiverMask : packoffset(c20.x);
        float Primitive_PerObjectGBufferData : packoffset(c20.y);
        float Primitive_UseVolumetricLightmapShadowFromStationaryLights : packoffset(c20.z);
        float Primitive_DrawsVelocity : packoffset(c20.w);
        float4 Primitive_ObjectOrientation : packoffset(c21.x);
        float4 Primitive_NonUniformScale : packoffset(c22.x);
        float3 Primitive_LocalObjectBoundsMin : packoffset(c23.x);
        int Primitive_LightingChannelMask : packoffset(c23.w);
        float3 Primitive_LocalObjectBoundsMax : packoffset(c24.x);
        int Primitive_LightmapDataIndex : packoffset(c24.w);
        float3 Primitive_PreSkinnedLocalBoundsMin : packoffset(c25.x);
        int Primitive_SingleCaptureIndex : packoffset(c25.w);
        float3 Primitive_PreSkinnedLocalBoundsMax : packoffset(c26.x);
        int Primitive_OutputVelocity : packoffset(c26.w);
        int Primitive_Reserved0 : packoffset(c27.x);
        int Primitive_Reserved1 : packoffset(c27.y);
        int Primitive_PixelAttribute : packoffset(c27.z);
        float Primitive_DynamicCoverage : packoffset(c27.w);
    };

#endif //FF7REBIRTH_CBUFFER_PRIMITIVE

//|||||||||||||||||||||||||||||||||| CBUFFER - TRANSLUCENT BASE PASS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CBUFFER - TRANSLUCENT BASE PASS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CBUFFER - TRANSLUCENT BASE PASS ||||||||||||||||||||||||||||||||||

#if defined(FF7REBIRTH_CBUFFER_TRANSLUCENT_BASE_PASS)

    //cbuffer TranslucentBasePass : register(b2, space0) 
    cbuffer TranslucentBasePass : register(FF7REBIRTH_CBUFFER_TRANSLUCENT_BASE_PASS_BINDING) 
    {
        int TranslucentBasePass_Shared_Forward_NumLocalLights : packoffset(c0.x);
        int TranslucentBasePass_Shared_Forward_NumReflectionCaptures : packoffset(c0.y);
        int TranslucentBasePass_Shared_Forward_HasDirectionalLight : packoffset(c0.z);
        int TranslucentBasePass_Shared_Forward_NumGridCells : packoffset(c0.w);
        int3 TranslucentBasePass_Shared_Forward_CulledGridSize : packoffset(c1.x);
        int TranslucentBasePass_Shared_Forward_MaxCulledLightsPerCell : packoffset(c1.w);
        int TranslucentBasePass_Shared_Forward_LightGridPixelSizeShift : packoffset(c2.x);
        int PrePadding_TranslucentBasePass_Shared_Forward_36 : packoffset(c2.y);
        int PrePadding_TranslucentBasePass_Shared_Forward_40 : packoffset(c2.z);
        int PrePadding_TranslucentBasePass_Shared_Forward_44 : packoffset(c2.w);
        float3 TranslucentBasePass_Shared_Forward_LightGridZParams : packoffset(c3.x);
        float PrePadding_TranslucentBasePass_Shared_Forward_60 : packoffset(c3.w);
        float3 TranslucentBasePass_Shared_Forward_DirectionalLightColor : packoffset(c4.x);
        float PrePadding_TranslucentBasePass_Shared_Forward_76 : packoffset(c4.w);
        float3 TranslucentBasePass_Shared_Forward_DirectionalLightDirection : packoffset(c5.x);
        float PrePadding_TranslucentBasePass_Shared_Forward_92 : packoffset(c5.w);
        float3 TranslucentBasePass_Shared_Forward_DirectionalLightTangent : packoffset(c6.x);
        int TranslucentBasePass_Shared_Forward_DirectionalLightLightContextBitField : packoffset(c6.w);
        float2 TranslucentBasePass_Shared_Forward_DirectionalLightDistanceFadeMAD : packoffset(c7.x);
        int TranslucentBasePass_Shared_Forward_NumDirectionalLightCascades : packoffset(c7.z);
        int PrePadding_TranslucentBasePass_Shared_Forward_124 : packoffset(c7.w);
        float4 TranslucentBasePass_Shared_Forward_CascadeEndDepths : packoffset(c8.x);
        row_major float4x4 TranslucentBasePass_Shared_Forward_DirectionalLightWorldToShadowMatrix[4] : packoffset(c9.x);
        float4 TranslucentBasePass_Shared_Forward_DirectionalLightShadowmapMinMax[4] : packoffset(c25.x);
        float4 TranslucentBasePass_Shared_Forward_DirectionalLightShadowmapAtlasBufferSize : packoffset(c29.x);
        float TranslucentBasePass_Shared_Forward_DirectionalLightDepthBias : packoffset(c30.x);
        int TranslucentBasePass_Shared_Forward_DirectionalLightUseStaticShadowing : packoffset(c30.y);
        int TranslucentBasePass_Shared_Forward_SimpleLightsEndIndex : packoffset(c30.z);
        int TranslucentBasePass_Shared_Forward_ClusteredDeferredSupportedEndIndex : packoffset(c30.w);
        int4 TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowDepthTileSize : packoffset(c31.x);
        int4 TranslucentBasePass_Shared_Forward_DirectionalLightStaticShadowDepthTileRange : packoffset(c32.x);
        row_major float4x4 TranslucentBasePass_Shared_Forward_DirectionalLightWorldToStaticShadow : packoffset(c33.x);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_592 : packoffset(c37.x);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_596 : packoffset(c37.y);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_600 : packoffset(c37.z);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_604 : packoffset(c37.w);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_608 : packoffset(c38.x);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_612 : packoffset(c38.y);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_616 : packoffset(c38.z);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_620 : packoffset(c38.w);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_624 : packoffset(c39.x);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_628 : packoffset(c39.y);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_632 : packoffset(c39.z);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_636 : packoffset(c39.w);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_640 : packoffset(c40.x);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_644 : packoffset(c40.y);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_648 : packoffset(c40.z);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_652 : packoffset(c40.w);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_656 : packoffset(c41.x);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_660 : packoffset(c41.y);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_664 : packoffset(c41.z);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_668 : packoffset(c41.w);
        int TranslucentBasePass_Shared_ForwardISR_NumLocalLights : packoffset(c42.x);
        int TranslucentBasePass_Shared_ForwardISR_NumReflectionCaptures : packoffset(c42.y);
        int TranslucentBasePass_Shared_ForwardISR_HasDirectionalLight : packoffset(c42.z);
        int TranslucentBasePass_Shared_ForwardISR_NumGridCells : packoffset(c42.w);
        int3 TranslucentBasePass_Shared_ForwardISR_CulledGridSize : packoffset(c43.x);
        int TranslucentBasePass_Shared_ForwardISR_MaxCulledLightsPerCell : packoffset(c43.w);
        int TranslucentBasePass_Shared_ForwardISR_LightGridPixelSizeShift : packoffset(c44.x);
        int PrePadding_TranslucentBasePass_Shared_ForwardISR_708 : packoffset(c44.y);
        int PrePadding_TranslucentBasePass_Shared_ForwardISR_712 : packoffset(c44.z);
        int PrePadding_TranslucentBasePass_Shared_ForwardISR_716 : packoffset(c44.w);
        float3 TranslucentBasePass_Shared_ForwardISR_LightGridZParams : packoffset(c45.x);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_732 : packoffset(c45.w);
        float3 TranslucentBasePass_Shared_ForwardISR_DirectionalLightColor : packoffset(c46.x);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_748 : packoffset(c46.w);
        float3 TranslucentBasePass_Shared_ForwardISR_DirectionalLightDirection : packoffset(c47.x);
        float PrePadding_TranslucentBasePass_Shared_ForwardISR_764 : packoffset(c47.w);
        float3 TranslucentBasePass_Shared_ForwardISR_DirectionalLightTangent : packoffset(c48.x);
        int TranslucentBasePass_Shared_ForwardISR_DirectionalLightLightContextBitField : packoffset(c48.w);
        float2 TranslucentBasePass_Shared_ForwardISR_DirectionalLightDistanceFadeMAD : packoffset(c49.x);
        int TranslucentBasePass_Shared_ForwardISR_NumDirectionalLightCascades : packoffset(c49.z);
        int PrePadding_TranslucentBasePass_Shared_ForwardISR_796 : packoffset(c49.w);
        float4 TranslucentBasePass_Shared_ForwardISR_CascadeEndDepths : packoffset(c50.x);
        row_major float4x4 TranslucentBasePass_Shared_ForwardISR_DirectionalLightWorldToShadowMatrix[4] : packoffset(c51.x);
        float4 TranslucentBasePass_Shared_ForwardISR_DirectionalLightShadowmapMinMax[4] : packoffset(c67.x);
        float4 TranslucentBasePass_Shared_ForwardISR_DirectionalLightShadowmapAtlasBufferSize : packoffset(c71.x);
        float TranslucentBasePass_Shared_ForwardISR_DirectionalLightDepthBias : packoffset(c72.x);
        int TranslucentBasePass_Shared_ForwardISR_DirectionalLightUseStaticShadowing : packoffset(c72.y);
        int TranslucentBasePass_Shared_ForwardISR_SimpleLightsEndIndex : packoffset(c72.z);
        int TranslucentBasePass_Shared_ForwardISR_ClusteredDeferredSupportedEndIndex : packoffset(c72.w);
        int4 TranslucentBasePass_Shared_ForwardISR_DirectionalLightStaticShadowDepthTileSize : packoffset(c73.x);
        int4 TranslucentBasePass_Shared_ForwardISR_DirectionalLightStaticShadowDepthTileRange : packoffset(c74.x);
        row_major float4x4 TranslucentBasePass_Shared_ForwardISR_DirectionalLightWorldToStaticShadow : packoffset(c75.x);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1264 : packoffset(c79.x);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1268 : packoffset(c79.y);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1272 : packoffset(c79.z);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1276 : packoffset(c79.w);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1280 : packoffset(c80.x);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1284 : packoffset(c80.y);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1288 : packoffset(c80.z);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1292 : packoffset(c80.w);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1296 : packoffset(c81.x);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1300 : packoffset(c81.y);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1304 : packoffset(c81.z);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1308 : packoffset(c81.w);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1312 : packoffset(c82.x);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1316 : packoffset(c82.y);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1320 : packoffset(c82.z);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1324 : packoffset(c82.w);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1328 : packoffset(c83.x);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1332 : packoffset(c83.y);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1336 : packoffset(c83.z);
        float PrePadding_TranslucentBasePass_Shared_Reflection_1340 : packoffset(c83.w);
        float4 TranslucentBasePass_Shared_Reflection_SkyLightParameters : packoffset(c84.x);
        float TranslucentBasePass_Shared_Reflection_SkyLightCubemapBrightness : packoffset(c85.x);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1364 : packoffset(c85.y);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1368 : packoffset(c85.z);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1372 : packoffset(c85.w);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1376 : packoffset(c86.x);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1380 : packoffset(c86.y);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1384 : packoffset(c86.z);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1388 : packoffset(c86.w);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1392 : packoffset(c87.x);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1396 : packoffset(c87.y);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1400 : packoffset(c87.z);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1404 : packoffset(c87.w);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1408 : packoffset(c88.x);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1412 : packoffset(c88.y);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1416 : packoffset(c88.z);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1420 : packoffset(c88.w);
        float4 TranslucentBasePass_Shared_PlanarReflection_ReflectionPlane : packoffset(c89.x);
        float4 TranslucentBasePass_Shared_PlanarReflection_PlanarReflectionOrigin : packoffset(c90.x);
        float4 TranslucentBasePass_Shared_PlanarReflection_PlanarReflectionXAxis : packoffset(c91.x);
        float4 TranslucentBasePass_Shared_PlanarReflection_PlanarReflectionYAxis : packoffset(c92.x);
        row_major float3x4 TranslucentBasePass_Shared_PlanarReflection_InverseTransposeMirrorMatrix : packoffset(c93.x);
        float3 TranslucentBasePass_Shared_PlanarReflection_PlanarReflectionParameters : packoffset(c96.x);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1548 : packoffset(c96.w);
        float2 TranslucentBasePass_Shared_PlanarReflection_PlanarReflectionParameters2 : packoffset(c97.x);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1560 : packoffset(c97.z);
        float PrePadding_TranslucentBasePass_Shared_PlanarReflection_1564 : packoffset(c97.w);
        row_major float4x4 TranslucentBasePass_Shared_PlanarReflection_ProjectionWithExtraFOV[2] : packoffset(c98.x);
        float4 TranslucentBasePass_Shared_PlanarReflection_PlanarReflectionScreenScaleBias[2] : packoffset(c106.x);
        float2 TranslucentBasePass_Shared_PlanarReflection_PlanarReflectionScreenBound : packoffset(c108.x);
        int TranslucentBasePass_Shared_PlanarReflection_bIsStereo : packoffset(c108.z);
        float PrePadding_TranslucentBasePass_Shared_Fog_1740 : packoffset(c108.w);
        float PrePadding_TranslucentBasePass_Shared_Fog_1744 : packoffset(c109.x);
        float PrePadding_TranslucentBasePass_Shared_Fog_1748 : packoffset(c109.y);
        float PrePadding_TranslucentBasePass_Shared_Fog_1752 : packoffset(c109.z);
        float PrePadding_TranslucentBasePass_Shared_Fog_1756 : packoffset(c109.w);
        float4 TranslucentBasePass_Shared_Fog_DirectionalLightDirection : packoffset(c110.x);
        float4 TranslucentBasePass_Shared_Fog_DirectionalLightColor : packoffset(c111.x);
        float TranslucentBasePass_Shared_Fog_MediumIOR : packoffset(c112.x);
        int TranslucentBasePass_Shared_Fog_NumberOfFogContext : packoffset(c112.y);
        int PrePadding_TranslucentBasePass_Shared_Fog_1800 : packoffset(c112.z);
        int PrePadding_TranslucentBasePass_Shared_Fog_1804 : packoffset(c112.w);
        float4 TranslucentBasePass_Shared_Fog_HeightBasedContextAlbedo[4] : packoffset(c113.x);
        float4 TranslucentBasePass_Shared_Fog_HeightBasedContextDensity[4] : packoffset(c117.x);
        float4 TranslucentBasePass_Shared_Fog_TransmitContextAlbedo[4] : packoffset(c121.x);
        float4 TranslucentBasePass_Shared_Fog_TransmitContextDensity[4] : packoffset(c125.x);
        float4 TranslucentBasePass_Shared_Fog_RegionContext[4] : packoffset(c129.x);
        float4 TranslucentBasePass_Shared_Fog_LightContext[4] : packoffset(c133.x);
        float4 TranslucentBasePass_Shared_Fog_EnvironmentTextureContext[4] : packoffset(c137.x);
        float4 TranslucentBasePass_Shared_Fog_DistanceTextureContext[4] : packoffset(c141.x);
        float PrePadding_TranslucentBasePass_Shared_Fog_2320 : packoffset(c145.x);
        float PrePadding_TranslucentBasePass_Shared_Fog_2324 : packoffset(c145.y);
        float PrePadding_TranslucentBasePass_Shared_Fog_2328 : packoffset(c145.z);
        float PrePadding_TranslucentBasePass_Shared_Fog_2332 : packoffset(c145.w);
        float4 TranslucentBasePass_Shared_Fog_FarIntegratedScatteringTextureContext : packoffset(c146.x);
        float PrePadding_TranslucentBasePass_Shared_Fog_2352 : packoffset(c147.x);
        float PrePadding_TranslucentBasePass_Shared_Fog_2356 : packoffset(c147.y);
        float PrePadding_TranslucentBasePass_Shared_Fog_2360 : packoffset(c147.z);
        float PrePadding_TranslucentBasePass_Shared_Fog_2364 : packoffset(c147.w);
        float4 TranslucentBasePass_Shared_Fog_IntegratedScatteringVolumeTextureContext : packoffset(c148.x);
        float4 TranslucentBasePass_Shared_FogISR_DirectionalLightDirection : packoffset(c149.x);
        float4 TranslucentBasePass_Shared_FogISR_DirectionalLightColor : packoffset(c150.x);
        float TranslucentBasePass_Shared_FogISR_MediumIOR : packoffset(c151.x);
        int TranslucentBasePass_Shared_FogISR_NumberOfFogContext : packoffset(c151.y);
        int PrePadding_TranslucentBasePass_Shared_FogISR_2424 : packoffset(c151.z);
        int PrePadding_TranslucentBasePass_Shared_FogISR_2428 : packoffset(c151.w);
        float4 TranslucentBasePass_Shared_FogISR_HeightBasedContextAlbedo[4] : packoffset(c152.x);
        float4 TranslucentBasePass_Shared_FogISR_HeightBasedContextDensity[4] : packoffset(c156.x);
        float4 TranslucentBasePass_Shared_FogISR_TransmitContextAlbedo[4] : packoffset(c160.x);
        float4 TranslucentBasePass_Shared_FogISR_TransmitContextDensity[4] : packoffset(c164.x);
        float4 TranslucentBasePass_Shared_FogISR_RegionContext[4] : packoffset(c168.x);
        float4 TranslucentBasePass_Shared_FogISR_LightContext[4] : packoffset(c172.x);
        float4 TranslucentBasePass_Shared_FogISR_EnvironmentTextureContext[4] : packoffset(c176.x);
        float4 TranslucentBasePass_Shared_FogISR_DistanceTextureContext[4] : packoffset(c180.x);
        float PrePadding_TranslucentBasePass_Shared_FogISR_2944 : packoffset(c184.x);
        float PrePadding_TranslucentBasePass_Shared_FogISR_2948 : packoffset(c184.y);
        float PrePadding_TranslucentBasePass_Shared_FogISR_2952 : packoffset(c184.z);
        float PrePadding_TranslucentBasePass_Shared_FogISR_2956 : packoffset(c184.w);
        float4 TranslucentBasePass_Shared_FogISR_FarIntegratedScatteringTextureContext : packoffset(c185.x);
        float PrePadding_TranslucentBasePass_Shared_FogISR_2976 : packoffset(c186.x);
        float PrePadding_TranslucentBasePass_Shared_FogISR_2980 : packoffset(c186.y);
        float PrePadding_TranslucentBasePass_Shared_FogISR_2984 : packoffset(c186.z);
        float PrePadding_TranslucentBasePass_Shared_FogISR_2988 : packoffset(c186.w);
        float4 TranslucentBasePass_Shared_FogISR_IntegratedScatteringVolumeTextureContext : packoffset(c187.x);
        float PrePadding_TranslucentBasePass_3008 : packoffset(c188.x);
        float PrePadding_TranslucentBasePass_3012 : packoffset(c188.y);
        float PrePadding_TranslucentBasePass_3016 : packoffset(c188.z);
        float PrePadding_TranslucentBasePass_3020 : packoffset(c188.w);
        float PrePadding_TranslucentBasePass_3024 : packoffset(c189.x);
        float PrePadding_TranslucentBasePass_3028 : packoffset(c189.y);
        float PrePadding_TranslucentBasePass_3032 : packoffset(c189.z);
        float PrePadding_TranslucentBasePass_3036 : packoffset(c189.w);
        float PrePadding_TranslucentBasePass_3040 : packoffset(c190.x);
        float PrePadding_TranslucentBasePass_3044 : packoffset(c190.y);
        float PrePadding_TranslucentBasePass_3048 : packoffset(c190.z);
        float PrePadding_TranslucentBasePass_3052 : packoffset(c190.w);
        float PrePadding_TranslucentBasePass_3056 : packoffset(c191.x);
        float PrePadding_TranslucentBasePass_3060 : packoffset(c191.y);
        float PrePadding_TranslucentBasePass_3064 : packoffset(c191.z);
        float PrePadding_TranslucentBasePass_3068 : packoffset(c191.w);
        float PrePadding_TranslucentBasePass_3072 : packoffset(c192.x);
        float PrePadding_TranslucentBasePass_3076 : packoffset(c192.y);
        float PrePadding_TranslucentBasePass_3080 : packoffset(c192.z);
        float PrePadding_TranslucentBasePass_3084 : packoffset(c192.w);
        float PrePadding_TranslucentBasePass_3088 : packoffset(c193.x);
        float PrePadding_TranslucentBasePass_3092 : packoffset(c193.y);
        float PrePadding_TranslucentBasePass_3096 : packoffset(c193.z);
        float PrePadding_TranslucentBasePass_3100 : packoffset(c193.w);
        float PrePadding_TranslucentBasePass_3104 : packoffset(c194.x);
        float PrePadding_TranslucentBasePass_3108 : packoffset(c194.y);
        float PrePadding_TranslucentBasePass_3112 : packoffset(c194.z);
        float PrePadding_TranslucentBasePass_3116 : packoffset(c194.w);
        float PrePadding_TranslucentBasePass_3120 : packoffset(c195.x);
        float PrePadding_TranslucentBasePass_3124 : packoffset(c195.y);
        float PrePadding_TranslucentBasePass_3128 : packoffset(c195.z);
        float PrePadding_TranslucentBasePass_3132 : packoffset(c195.w);
        float PrePadding_TranslucentBasePass_3136 : packoffset(c196.x);
        float PrePadding_TranslucentBasePass_3140 : packoffset(c196.y);
        float PrePadding_TranslucentBasePass_3144 : packoffset(c196.z);
        float PrePadding_TranslucentBasePass_3148 : packoffset(c196.w);
        float PrePadding_TranslucentBasePass_3152 : packoffset(c197.x);
        float PrePadding_TranslucentBasePass_3156 : packoffset(c197.y);
        float PrePadding_TranslucentBasePass_3160 : packoffset(c197.z);
        float PrePadding_TranslucentBasePass_3164 : packoffset(c197.w);
        float4 TranslucentBasePass_HZBUvFactorAndInvFactor : packoffset(c198.x);
        float4 TranslucentBasePass_PrevScreenPositionScaleBias : packoffset(c199.x);
        float4 TranslucentBasePass_PreviousViewRectangleContext : packoffset(c200.x);
        float TranslucentBasePass_PrevSceneColorPreExposureInv : packoffset(c201.x);
        float PrePadding_TranslucentBasePass_3220 : packoffset(c201.y);
        float PrePadding_TranslucentBasePass_3224 : packoffset(c201.z);
        float PrePadding_TranslucentBasePass_3228 : packoffset(c201.w);
        float PrePadding_TranslucentBasePass_3232 : packoffset(c202.x);
        float PrePadding_TranslucentBasePass_3236 : packoffset(c202.y);
        float PrePadding_TranslucentBasePass_3240 : packoffset(c202.z);
        float PrePadding_TranslucentBasePass_3244 : packoffset(c202.w);
        float PrePadding_TranslucentBasePass_3248 : packoffset(c203.x);
        float PrePadding_TranslucentBasePass_3252 : packoffset(c203.y);
        float PrePadding_TranslucentBasePass_3256 : packoffset(c203.z);
        float PrePadding_TranslucentBasePass_3260 : packoffset(c203.w);
        float4 TranslucentBasePass_HZBCoordinateContext : packoffset(c204.x);
    };

#endif //FF7REBIRTH_CBUFFER_TRANSLUCENT_BASE_PASS


#endif //LIBRARY_FF7_REBIRTH_CONSTANT_BUFFERS