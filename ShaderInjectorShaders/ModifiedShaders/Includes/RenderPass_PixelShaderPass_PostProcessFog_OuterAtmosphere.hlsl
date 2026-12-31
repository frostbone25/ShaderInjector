#include "ShaderIncludes.hlsl"
#include "LibraryDynamicSkyOuterAtmosphere.hlsl"

//both custom passes inherit the original fog draw's view constants; neither reads screen-sized resources.

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b0, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

#if !defined(DYNAMIC_SKY_OUTER_ATMOSPHERE_TRANSMITTANCE_PASS)
SamplerState View_SharedBilinearClampedSampler : register(s1, space0);

Texture2D<float4> Custom_SkyMultiScatteringLUT : register(t5, space0);
Texture2D<float4> Custom_SkyTransmittanceLUT : register(t6, space0);
#endif

float4 main(float4 pixelPosition : SV_Position) : SV_Target0
{
    //these are lookup texels, not camera pixels; include the exact horizon at the first and last texel centers.
    float2 hemisphereUV = (pixelPosition.xy - 0.5) / (DYNAMIC_SKY_OUTER_ATMOSPHERE_RESOLUTION - 1.0);
    float3 atmosphereDirection = DecodeDynamicSkyHemisphereDirection(hemisphereUV);

    float3 atmospherePositionMm;
    float atmosphereDistanceMm;
    GetDynamicSkyOuterAtmosphereRay(View_WorldCameraOrigin.z, atmosphereDirection, atmospherePositionMm, atmosphereDistanceMm);

#if defined(DYNAMIC_SKY_OUTER_ATMOSPHERE_TRANSMITTANCE_PASS)
    float3 atmosphereTransmittance = float3(1.0, 1.0, 1.0);

    if (!SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection) || atmosphereDistanceMm <= 0.0)
        return float4(atmosphereTransmittance, 1.0);

    //view-path extinction is independent of sun and moon direction, so this pass needs no lighting LUT samples.
    //match ProductionSkyRaymarch's sample positions and step lengths exactly, including its final shortened step.
    float previousDistanceMm = 0.0;

    for (uint sampleIndex = 0; sampleIndex < ATMOSPHERE_RAYMARCH_STEPS; sampleIndex++)
    {
        float sampleDistanceMm = ((float(sampleIndex) + 0.3) / ATMOSPHERE_RAYMARCH_STEPS) * atmosphereDistanceMm;
        float stepLengthMm = sampleDistanceMm - previousDistanceMm;
        previousDistanceMm = sampleDistanceMm;

        float3 samplePositionMm = atmospherePositionMm + sampleDistanceMm * atmosphereDirection;
        float3 rayleighScattering;
        float mieScattering;
        float3 atmosphereExtinction;
        GetAtmostphereScatteringValues(samplePositionMm, rayleighScattering, mieScattering, atmosphereExtinction);

        atmosphereTransmittance *= exp(-stepLengthMm * atmosphereExtinction);
    }

    return float4(atmosphereTransmittance, 1.0);
#else
    if (!SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection) || atmosphereDistanceMm <= 0.0)
        return float4(0.0, 0.0, 0.0, 1.0);

    float3 sunDirection = GetSunlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection).xzy;
    float3 moonDirection = GetMoonlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection).xzy;

    //retain the production sky integration and its separate daylight and moonlight contributions.
    float3 unusedTransmittance;
    float3 dayScattering = ProductionSkyRaymarch(
        Custom_SkyTransmittanceLUT,
        View_SharedBilinearClampedSampler,
        Custom_SkyMultiScatteringLUT,
        View_SharedBilinearClampedSampler,
        atmospherePositionMm,
        atmosphereDirection,
        sunDirection,
        atmosphereDistanceMm,
        ATMOSPHERE_RAYMARCH_STEPS,
        ATMOSPHERE_POLARIZATION_FACTOR,
        unusedTransmittance);

    float3 nightScattering = ProductionSkyRaymarch(
        Custom_SkyTransmittanceLUT,
        View_SharedBilinearClampedSampler,
        Custom_SkyMultiScatteringLUT,
        View_SharedBilinearClampedSampler,
        atmospherePositionMm,
        atmosphereDirection,
        moonDirection,
        atmosphereDistanceMm,
        ATMOSPHERE_RAYMARCH_STEPS,
        ATMOSPHERE_POLARIZATION_FACTOR,
        unusedTransmittance);

    //store scene-linear radiance; the replacement shader still applies pre-exposure once after compositing every layer.
    float3 atmosphereScattering = dayScattering * RUNTIME_ATMOSPHERE_DAY_INTENSITY + nightScattering * RUNTIME_ATMOSPHERE_NIGHT_INTENSITY;

    return float4(atmosphereScattering, 1.0);
#endif
}
