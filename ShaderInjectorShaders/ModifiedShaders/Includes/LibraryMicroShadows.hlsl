//LibraryMicroShadows.hlsl

#ifndef LIBRARY_MICRO_SHADOWS
//[NO CONFIG]
#define LIBRARY_MICRO_SHADOWS

float Uncharted4_MicroShadowing(float AO, float NdotL, float opacity)
{
    float aperture = 2.0 * AO * AO;
    float microshadow = saturate(NdotL + aperture - 1.0);
	return lerp(1.0f, microshadow, opacity);
}

float Uncharted4_MicroShadowing(float AO, float NdotL)
{
    float aperture = 2.0 * AO * AO;
	return saturate(NdotL + aperture - 1.0);
}

#endif //LIBRARY_MICRO_SHADOWS