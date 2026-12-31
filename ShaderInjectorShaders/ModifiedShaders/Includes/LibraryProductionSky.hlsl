//LibraryProductionSky.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "LibraryMath.hlsl"
#include "LibraryRayIntersection.hlsl"
#include "LibraryVolumeRendering.hlsl"

//include guard
#ifndef LIBRARY_PRODUCTION_SKY
//[NO CONFIG]
#define LIBRARY_PRODUCTION_SKY

//||||||||||||||||||||||||||||||| VARIABLES |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| VARIABLES |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| VARIABLES |||||||||||||||||||||||||||||||

//radius of the planet for the sky colors, in thousands of kilometers (6.36 is earth)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_GROUND_RADIUS_MM 6.36
//radius of the planet including the air around it, in thousands of kilometers (6.46 is earth)
//the difference between this and the ground radius is how thick the air is
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_RADIUS_MM 6.46
//how much light clean air absorbs instead of scattering, 0 is none (like real air), higher values darken the sky
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_RAYLEIGH_ABSORPTION_BASE 0.0
//how much light gets scattered by dust and moisture in the air
//HIGHER VALUES: hazier, whiter sky with a bigger glow around the sun
//LOWER VALUES: clearer, deeper blue sky
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_MIE_SCATTERING_BASE 16.99
//how much light gets absorbed by dust and moisture in the air, higher values give you a darker and dirtier haze
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_MIE_ABSORPTION_BASE 4.4

//how tight the haze glows around the sun (default 0.8)
//HIGHER VALUES: small bright glow close to the sun
//LOWER VALUES: wide soft glow
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_MIE_G 0.8

//how many steps are used to calculate how sunlight fades as it goes through the air (default 40)
//HIGHER VALUES: slightly more accurate sunset colors
//LOWER VALUES: faster
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_TRANSMITTANCE_STEPS 40

//how many steps are used for light that bounces through the air more than once (default 20)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_MULTIPLE_SCATTERING_STEPS 20

//how many directions get checked for light that bounces through the air more than once (default 8)
//this number gets squared, so 8 actually means 64 directions
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES 8

//how many steps are used to calculate the color of the sky (default 20)
//HIGHER VALUES: smoother sky gradients, but slower
//LOWER VALUES: faster, but less accurate near the horizon
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_RAYMARCH_STEPS 20

//size (width, height) of the small table that stores how sunlight fades through the air
//NOTE: this has to match the size of the actual texture, so leave it alone
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_TRANSMITTANCE_RESOLUTION float2(256.0, 64.0)
//size (width, height) of the small table that stores light bouncing through the air
//NOTE: this has to match the size of the actual texture, so leave it alone
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_MULTIPLE_SCATTERING_RESOLUTION float2(32.0, 32.0)

//color and brightness of the ground that the sky sees (red, green, blue), brighter ground bounces more light back into the air near the horizon
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_GROUND_ALBEDO float3(0.3, 0.3, 0.3)
//how much clean air scatters red, green and blue light
//this is literally the thing that makes the sky blue and sunsets orange, so changing it changes the color of the sky
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_RAYLEIGH_SCATTERING_BASE float3(5.802, 13.558, 33.099998)
//how much red, green and blue light the ozone layer absorbs, this keeps the sky a deep blue (most noticeable around sunset)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_OZONE_ABSORPTION_BASE float3(0.65, 1.881, 0.085)

//||||||||||||||||||||||||||||||| SUN COLOR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SUN COLOR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SUN COLOR |||||||||||||||||||||||||||||||

float3 GetSunColor(Texture2D<float4> TransmittanceLUT, SamplerState TransmittanceLUTSampler, float3 directionalLightColor, float3 directionalLightDirection)
{
    float directionalLightColorLuminance = LuminanceRec709(directionalLightColor);
    float3 directionalLightColorChromaticity = directionalLightColor / max(directionalLightColorLuminance, 1.0e-6);

	float transmittanceLookupX = saturate(dot(directionalLightDirection, float3(0, 0, 1)) * 0.5f + 0.5f);
	float transmittanceLookupY = 0.0f;
    return TransmittanceLUT.SampleLevel(TransmittanceLUTSampler, float2(transmittanceLookupX, transmittanceLookupY), 0).rgb;
	//return directionalLightColorChromaticity * TransmittanceLUT.SampleLevel(TransmittanceLUTSampler, float2(transmittanceLookupX, transmittanceLookupY), 0).rgb;
}

//||||||||||||||||||||||||||||||| SKY COLOR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SKY COLOR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SKY COLOR |||||||||||||||||||||||||||||||

float3 GetSkylightColor(Texture2D<float4> TransmittanceLUT, SamplerState TransmittanceLUTSampler, float3 directionalLightColor, float3 directionalLightDirection)
{
	float transmittanceLookupX = saturate(dot(directionalLightDirection, float3(0, 0, 1)) * 0.5f + 0.5f);
	float transmittanceLookupY = 0.0f;
	return (1.0f - TransmittanceLUT.SampleLevel(TransmittanceLUTSampler, float2(transmittanceLookupX, transmittanceLookupY), 0).rgb);
	//return (1.0f - TransmittanceLUT.SampleLevel(TransmittanceLUTSampler, float2(transmittanceLookupX, transmittanceLookupY), 0).rgb) * GetSunColor(directionalLightColor, directionalLightDirection);
}

void GetAtmostphereScatteringValues(float3 vector_rayPosition, out float3 rayleighScattering, out float mieScattering, out float3 extinction)
{
    float altitudeKM = (length(vector_rayPosition) - ATMOSPHERE_GROUND_RADIUS_MM) * 1000.0;
    float rayleighDensity = exp(-altitudeKM / 8.0);
    float mieDensity = exp(-altitudeKM / 1.2);

    rayleighScattering = ATMOSPHERE_RAYLEIGH_SCATTERING_BASE * rayleighDensity;
    float rayleighAbsorption = ATMOSPHERE_RAYLEIGH_ABSORPTION_BASE * rayleighDensity;

    mieScattering = ATMOSPHERE_MIE_SCATTERING_BASE * mieDensity;
    float mieAbsorption = ATMOSPHERE_MIE_ABSORPTION_BASE * mieDensity;
    float3 ozoneAbsorption = ATMOSPHERE_OZONE_ABSORPTION_BASE * max(0.0, 1.0 - abs(altitudeKM - 25.0) / 15.0);

    extinction = rayleighScattering + rayleighAbsorption + mieScattering + mieAbsorption + ozoneAbsorption;
}

//||||||||||||||||||||||||||||||||||||||||||||| TRANSMITTANCE |||||||||||||||||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||||||||||||||||| TRANSMITTANCE |||||||||||||||||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||||||||||||||||| TRANSMITTANCE |||||||||||||||||||||||||||||||||||||||||||||

//analytical version
float3 GetTransmittance(float3 vector_rayPosition, float3 vector_sunDirection)
{
    if (RayIntersectSphere(vector_rayPosition, vector_sunDirection, ATMOSPHERE_GROUND_RADIUS_MM) > 0.0) 
        return float3(0, 0, 0);

    float atmosphereDistance = RayIntersectSphere(vector_rayPosition, vector_sunDirection, ATMOSPHERE_RADIUS_MM);
    float t = 0.0;

    float3 transmittance = float3(1, 1, 1);

    for (float i = 0.0; i < ATMOSPHERE_TRANSMITTANCE_STEPS; i += 1.0) 
    {
        float newT = ((i + 0.3) / ATMOSPHERE_TRANSMITTANCE_STEPS) * atmosphereDistance;
        float dt = newT - t;
        t = newT;

        float3 newPos = vector_rayPosition + t * vector_sunDirection;

        float3 rayleighScattering;
        float3 extinction;
        float mieScattering;
        GetAtmostphereScatteringValues(newPos, rayleighScattering, mieScattering, extinction);

        transmittance *= exp(-dt * extinction);
    }

    return transmittance;
}

//lookup version
float3 GetTransmittanceLookup(Texture2D<float4> TransmittanceLUT, SamplerState TransmittanceLUTSampler, float3 vector_rayPosition, float3 vector_sunDirection)
{
    float height = length(vector_rayPosition);
    float3 up = vector_rayPosition / height;
    float sunCosZenithAngle = dot(vector_sunDirection, up);

    float2 vector_uv = float2(ATMOSPHERE_TRANSMITTANCE_RESOLUTION.x * clamp(0.5 + 0.5 * sunCosZenithAngle, 0.0, 1.0), ATMOSPHERE_TRANSMITTANCE_RESOLUTION.y * max(0.0, min(1.0, (height - ATMOSPHERE_GROUND_RADIUS_MM) / (ATMOSPHERE_RADIUS_MM - ATMOSPHERE_GROUND_RADIUS_MM))));
    vector_uv /= ATMOSPHERE_TRANSMITTANCE_RESOLUTION.xy;

    return TransmittanceLUT.SampleLevel(TransmittanceLUTSampler, vector_uv, 0).rgb;
}

//||||||||||||||||||||||||||||||||||||||||||||| MULTIPLE SCATTERING |||||||||||||||||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||||||||||||||||| MULTIPLE SCATTERING |||||||||||||||||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||||||||||||||||| MULTIPLE SCATTERING |||||||||||||||||||||||||||||||||||||||||||||

float3 GetSphericalDirection(float theta, float phi) 
{
    float cosPhi = cos(phi);
    float sinPhi = sin(phi);
    float cosTheta = cos(theta);
    float sinTheta = sin(theta);
    return float3(sinPhi * sinTheta, cosPhi, sinPhi * cosTheta);
}

//PURE analytical version
void GetMultipleScatteringAnalytical(
    float3 vector_rayPosition, 
    float3 vector_sunDirection, 
    out float3 lumTotal, 
    out float3 fms) 
{
    lumTotal = float3(0, 0, 0);
    fms = float3(0, 0, 0);

    float invSamples = 1.0 / float(ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES * ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES);

    for (int i = 0; i < ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES; i++) 
    {
        for (int j = 0; j < ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES; j++) 
        {
            // This integral is symmetric about theta = 0 (or theta = PI), so we
            // only need to integrate from zero to PI, not zero to 2*PI.
            float theta = MATH_PI * (float(i) + 0.5) / float(ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES);
            float phi = safeacos(1.0 - 2.0 * (float(j) + 0.5) / float(ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES));
            float3 vector_rayDirection = GetSphericalDirection(theta, phi);

            float atmosphereDistance = RayIntersectSphere(vector_rayPosition, vector_rayDirection, ATMOSPHERE_RADIUS_MM);
            float groundDistance = RayIntersectSphere(vector_rayPosition, vector_rayDirection, ATMOSPHERE_GROUND_RADIUS_MM);
            float tMax = atmosphereDistance;

            if (groundDistance > 0.0) 
                tMax = groundDistance;

            float cosTheta = dot(vector_rayDirection, vector_sunDirection);

            float miePhaseValue = GetMiePhase(ATMOSPHERE_MIE_G, cosTheta);
            float rayleighPhaseValue = GetRayleighPhase(-cosTheta);

            float3 lum = float3(0, 0, 0);
            float3 lumFactor = float3(0, 0, 0);
            float3 transmittance = float3(1, 1, 1);
            float t = 0.0;

            for (float stepI = 0.0; stepI < ATMOSPHERE_MULTIPLE_SCATTERING_STEPS; stepI += 1.0) 
            {
                float newT = ((stepI + 0.3) / ATMOSPHERE_MULTIPLE_SCATTERING_STEPS) * tMax;
                float dt = newT - t;
                t = newT;

                float3 vector_rayNewPosition = vector_rayPosition + t * vector_rayDirection;

                float3 rayleighScattering;
                float3 extinction;
                float mieScattering;
                GetAtmostphereScatteringValues(vector_rayNewPosition, rayleighScattering, mieScattering, extinction);

                float3 sampleTransmittance = exp(-dt * extinction);

                //integrate within each segment.
                float3 scatteringNoPhase = rayleighScattering + mieScattering;
                float3 scatteringF = (scatteringNoPhase - scatteringNoPhase * sampleTransmittance) / extinction;
                lumFactor += transmittance * scatteringF;

                float3 sunTransmittance = GetTransmittance(vector_rayNewPosition, vector_sunDirection);

                float3 rayleighInScattering = rayleighScattering * rayleighPhaseValue;
                float mieInScattering = mieScattering * miePhaseValue;
                float3 inScattering = (rayleighInScattering + mieInScattering) * sunTransmittance;

                //integrated scattering within path segment.
                float3 scatteringIntegral = (inScattering - inScattering * sampleTransmittance) / extinction;

                lum += scatteringIntegral * transmittance;
                transmittance *= sampleTransmittance;
            }

            if (groundDistance > 0.0) 
            {
                float3 vector_rayHitPosition = vector_rayPosition + groundDistance * vector_rayDirection;

                if (dot(vector_rayPosition, vector_sunDirection) > 0.0) 
                {
                    vector_rayHitPosition = normalize(vector_rayHitPosition) * ATMOSPHERE_GROUND_RADIUS_MM;
                    lum += transmittance * ATMOSPHERE_GROUND_ALBEDO * GetTransmittance(vector_rayHitPosition, vector_sunDirection);
                }
            }

            fms += lumFactor * invSamples;
            lumTotal += lum * invSamples;
        }
    }
}

void GetMultipleScattering(
    Texture2D<float4> TransmittanceLUT, 
    SamplerState TransmittanceLUTSampler, 
    float3 vector_rayPosition, 
    float3 vector_sunDirection, 
    out float3 lumTotal, 
    out float3 fms) 
{
    lumTotal = float3(0, 0, 0);
    fms = float3(0, 0, 0);

    float invSamples = 1.0 / float(ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES * ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES);

    for (int i = 0; i < ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES; i++) 
    {
        for (int j = 0; j < ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES; j++) 
        {
            // This integral is symmetric about theta = 0 (or theta = PI), so we
            // only need to integrate from zero to PI, not zero to 2*PI.
            float theta = MATH_PI * (float(i) + 0.5) / float(ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES);
            float phi = safeacos(1.0 - 2.0 * (float(j) + 0.5) / float(ATMOSPHERE_MULTIPLE_SCATTERING_SQUARED_SAMPLES));
            float3 vector_rayDirection = GetSphericalDirection(theta, phi);

            float atmosphereDistance = RayIntersectSphere(vector_rayPosition, vector_rayDirection, ATMOSPHERE_RADIUS_MM);
            float groundDistance = RayIntersectSphere(vector_rayPosition, vector_rayDirection, ATMOSPHERE_GROUND_RADIUS_MM);
            float tMax = atmosphereDistance;

            if (groundDistance > 0.0) 
                tMax = groundDistance;

            float cosTheta = dot(vector_rayDirection, vector_sunDirection);

            float miePhaseValue = GetMiePhase(ATMOSPHERE_MIE_G, cosTheta);
            float rayleighPhaseValue = GetRayleighPhase(-cosTheta);

            float3 lum = float3(0, 0, 0);
            float3 lumFactor = float3(0, 0, 0);
            float3 transmittance = float3(1, 1, 1);
            float t = 0.0;

            for (float stepI = 0.0; stepI < ATMOSPHERE_MULTIPLE_SCATTERING_STEPS; stepI += 1.0) 
            {
                float newT = ((stepI + 0.3) / ATMOSPHERE_MULTIPLE_SCATTERING_STEPS) * tMax;
                float dt = newT - t;
                t = newT;

                float3 vector_rayNewPosition = vector_rayPosition + t * vector_rayDirection;

                float3 rayleighScattering;
                float3 extinction;
                float mieScattering;
                GetAtmostphereScatteringValues(vector_rayNewPosition, rayleighScattering, mieScattering, extinction);

                float3 sampleTransmittance = exp(-dt * extinction);

                //integrate within each segment.
                float3 scatteringNoPhase = rayleighScattering + mieScattering;
                float3 scatteringF = (scatteringNoPhase - scatteringNoPhase * sampleTransmittance) / extinction;
                lumFactor += transmittance * scatteringF;

                float3 sunTransmittance = GetTransmittanceLookup(TransmittanceLUT, TransmittanceLUTSampler, vector_rayNewPosition, vector_sunDirection);
                //float3 sunTransmittance = GetTransmittance(vector_rayNewPosition, vector_sunDirection);

                float3 rayleighInScattering = rayleighScattering * rayleighPhaseValue;
                float mieInScattering = mieScattering * miePhaseValue;
                float3 inScattering = (rayleighInScattering + mieInScattering) * sunTransmittance;

                //integrated scattering within path segment.
                float3 scatteringIntegral = (inScattering - inScattering * sampleTransmittance) / extinction;

                lum += scatteringIntegral * transmittance;
                transmittance *= sampleTransmittance;
            }

            if (groundDistance > 0.0) 
            {
                float3 vector_rayHitPosition = vector_rayPosition + groundDistance * vector_rayDirection;

                if (dot(vector_rayPosition, vector_sunDirection) > 0.0) 
                {
                    vector_rayHitPosition = normalize(vector_rayHitPosition) * ATMOSPHERE_GROUND_RADIUS_MM;
                    lum += transmittance * ATMOSPHERE_GROUND_ALBEDO * GetTransmittanceLookup(TransmittanceLUT, TransmittanceLUTSampler, vector_rayHitPosition, vector_sunDirection);
                    //lum += transmittance * ATMOSPHERE_GROUND_ALBEDO * GetTransmittance(vector_rayHitPosition, vector_sunDirection);
                }
            }

            fms += lumFactor * invSamples;
            lumTotal += lum * invSamples;
        }
    }
}

//lookup version
float3 GetMultipleScatteringLookup(
    Texture2D<float4> MultipleScatteringLUT, 
    SamplerState MultipleScatteringLUTSampler,
    float3 vector_rayPosition, 
    float3 vector_sunDirection)
{
    float height = length(vector_rayPosition);
    float3 up = vector_rayPosition / height;
    float sunCosZenithAngle = dot(vector_sunDirection, up);

    float2 vector_uv = float2(ATMOSPHERE_MULTIPLE_SCATTERING_RESOLUTION.x * clamp(0.5 + 0.5 * sunCosZenithAngle, 0.0, 1.0), ATMOSPHERE_MULTIPLE_SCATTERING_RESOLUTION.y * max(0.0, min(1.0, (height - ATMOSPHERE_GROUND_RADIUS_MM) / (ATMOSPHERE_RADIUS_MM - ATMOSPHERE_GROUND_RADIUS_MM))));
    vector_uv /= ATMOSPHERE_MULTIPLE_SCATTERING_RESOLUTION.xy;

	return MultipleScatteringLUT.SampleLevel(MultipleScatteringLUTSampler, vector_uv, 0).rgb;
}

//||||||||||||||||||||||||||||||||||||||||||||| MAIN SHADER |||||||||||||||||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||||||||||||||||| MAIN SHADER |||||||||||||||||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||||||||||||||||| MAIN SHADER |||||||||||||||||||||||||||||||||||||||||||||

// Rayleigh light is most strongly polarized when the view ray is 90 degrees
// from the light direction. This returns an exposure-normalized transmission:
// 1.0 at polarizationStrength 0, with increasing rejection of the polarized
// single-scattered component as polarizationStrength approaches 1.
float GetRayleighPolarizationTransmission(float scatteringCosine, float polarizationStrength)
{
	float cosineSquared = saturate(scatteringCosine * scatteringCosine);
	float degreeOfLinearPolarization = (1.0f - cosineSquared) / max(1.0f + cosineSquared, 1.0e-4f);
	return 1.0f - saturate(polarizationStrength) * degreeOfLinearPolarization;
}

float3 ProductionSkyRaymarch(
    Texture2D<float4> TransmittanceLUT, 
    SamplerState TransmittanceLUTSampler,
    Texture2D<float4> MultipleScatteringLUT,
    SamplerState MultipleScatteringLUTSampler,
    float3 vector_rayPosition, 
    float3 vector_rayDirection, 
    float3 vector_sunDirection, 
    float tMax, 
    float raymarchSamples, 
    float polarizationStrength,
    out float3 transmittance)
{
	float cosTheta = dot(vector_rayDirection, vector_sunDirection);

	float miePhaseValue = GetMiePhase(ATMOSPHERE_MIE_G, cosTheta);
	float rayleighPhaseValue = GetRayleighPhase(-cosTheta);
	float rayleighPolarizationTransmission = GetRayleighPolarizationTransmission(cosTheta, polarizationStrength);

	float3 color = float3(0, 0, 0);
	transmittance = float3(1, 1, 1);
	float t = 0.0;

	for (float i = 0.0; i < raymarchSamples; i += 1.0)
	{
		float newT = ((i + 0.3) / raymarchSamples) * tMax;
		float dt = newT - t;
		t = newT;

		float3 newPos = vector_rayPosition + t * vector_rayDirection;

		float3 rayleighScattering;
		float3 extinction;
		float mieScattering;
		GetAtmostphereScatteringValues(newPos, rayleighScattering, mieScattering, extinction);

		float3 sampleTransmittance = exp(-dt * extinction);

        //lookup variants
		float3 sunTransmittance = GetTransmittanceLookup(TransmittanceLUT, TransmittanceLUTSampler, newPos, vector_sunDirection);
		float3 psiMS = GetMultipleScatteringLookup(MultipleScatteringLUT, MultipleScatteringLUTSampler, newPos, vector_sunDirection);

		//a circular camera polarizer rejects the linearly polarized part of direct Rayleigh scattering.
        //multiple scattering stays unfiltered here because it is substantially depolarized.
		float3 directRayleigh = rayleighPhaseValue * sunTransmittance * rayleighPolarizationTransmission;
		float3 rayleighInScattering = rayleighScattering * (directRayleigh + psiMS);
		float3 mieInScattering = mieScattering * (miePhaseValue * sunTransmittance + psiMS);
		float3 inScattering = (rayleighInScattering + mieInScattering);
		float3 scatteringIntegral = (inScattering - inScattering * sampleTransmittance) / extinction;

		color += scatteringIntegral * transmittance;

		transmittance *= sampleTransmittance;
	}

	return color;
}

float3 ProductionSkyAnalyticalRaymarch(
    float3 vector_rayPosition, 
    float3 vector_rayDirection, 
    float3 vector_sunDirection, 
    float tMax, 
    float raymarchSamples, 
    float polarizationStrength,
    out float3 transmittance)
{
	float cosTheta = dot(vector_rayDirection, vector_sunDirection);

	float miePhaseValue = GetMiePhase(ATMOSPHERE_MIE_G, cosTheta);
	float rayleighPhaseValue = GetRayleighPhase(-cosTheta);
	float rayleighPolarizationTransmission = GetRayleighPolarizationTransmission(cosTheta, polarizationStrength);

	float3 color = float3(0, 0, 0);
	transmittance = float3(1, 1, 1);
	float t = 0.0;

	for (float i = 0.0; i < raymarchSamples; i += 1.0)
	{
		float newT = ((i + 0.3) / raymarchSamples) * tMax;
		float dt = newT - t;
		t = newT;

		float3 newPos = vector_rayPosition + t * vector_rayDirection;

		float3 rayleighScattering;
		float3 extinction;
		float mieScattering;
		GetAtmostphereScatteringValues(newPos, rayleighScattering, mieScattering, extinction);

		float3 sampleTransmittance = exp(-dt * extinction);
        float3 sunTransmittance = GetTransmittance(newPos, vector_sunDirection);

		float3 multiScatteringLum;
        float3 f_ms;
		GetMultipleScatteringAnalytical(newPos, vector_sunDirection, multiScatteringLum, f_ms);

		float3 psiMS = multiScatteringLum / max(float3(1, 1, 1) - f_ms, 1.0e-4);

		//a circular camera polarizer rejects the linearly polarized part of direct Rayleigh scattering.
        //multiple scattering stays unfiltered here because it is substantially depolarized.
		float3 directRayleigh = rayleighPhaseValue * sunTransmittance * rayleighPolarizationTransmission;
		float3 rayleighInScattering = rayleighScattering * (directRayleigh + psiMS);
		float3 mieInScattering = mieScattering * (miePhaseValue * sunTransmittance + psiMS);
		float3 inScattering = (rayleighInScattering + mieInScattering);
		float3 scatteringIntegral = (inScattering - inScattering * sampleTransmittance) / extinction;

		color += scatteringIntegral * transmittance;

		transmittance *= sampleTransmittance;
	}

	return color;
}

#endif //LIBRARY_PRODUCTION_SKY
