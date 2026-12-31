//LibraryBRDF.hlsl

#include "LibraryMath.hlsl"

//include guard
#ifndef LIBRARY_BRDF
//[NO CONFIG]
#define LIBRARY_BRDF

//||||||||||||||||||||||||||||||| REFLECTION DIRECTION |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| REFLECTION DIRECTION |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| REFLECTION DIRECTION |||||||||||||||||||||||||||||||

#if defined(GLOBAL_CORRECT_REFLECTION_DIRECTION)
	float3 CalculateReflectionDirection(float3 vector_worldNormalDirection, float3 vector_viewDirection, float roughness)
	{
		//the normal correct way to get a reflection vector...
		return reflect(-vector_viewDirection, vector_worldNormalDirection);
	}
#else
	float3 CalculateReflectionDirection(float3 vector_worldNormalDirection, float3 vector_viewDirection, float roughness)
	{
		//the games original way of calculating a reflection vector...
		//i am not sure why on earth the game decides to stretch reflections with roughness
		//there are no anisotropic materials in the game, and even if they did whatever they are doing here is pretty poor
        float NdotV = dot(vector_worldNormalDirection, vector_viewDirection);
        float3 vector_reflectionDirection = normalize(2.0f * (NdotV * vector_worldNormalDirection - vector_viewDirection) + abs(NdotV) * vector_worldNormalDirection);
        return normalize(lerp(vector_reflectionDirection, vector_worldNormalDirection, roughness * roughness * roughness));
	}
#endif

//||||||||||||||||||||||||||||||| DIRECT DIFFUSE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DIRECT DIFFUSE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DIRECT DIFFUSE |||||||||||||||||||||||||||||||
//shading functions to use when we are shading with explicit/direct lights

//reference - https://github.com/chendi-YU/UnrealEngine/blob/master/Engine/Shaders/BRDF.usf
float3 Diffuse_Lambert(float3 brdfDiffuse)
{
	return brdfDiffuse * MATH_PI_INV;
}

//reference - https://github.com/chendi-YU/UnrealEngine/blob/master/Engine/Shaders/BRDF.usf
// [Burley 2012, "Physically-Based Shading at Disney"]
float3 Diffuse_Burley(float3 brdfDiffuse, float roughness, float NdotV, float NdotL, float VdotH)
{
	float FD90 = 0.5 + 2 * VdotH * VdotH * roughness;
	float FdV = 1 + (FD90 - 1) * Pow5(1 - NdotV);
	float FdL = 1 + (FD90 - 1) * Pow5(1 - NdotL);
	return brdfDiffuse * (MATH_PI_INV * FdV * FdL);
}

//reference - https://github.com/chendi-YU/UnrealEngine/blob/master/Engine/Shaders/BRDF.usf
// [Gotanda 2012, "Beyond a Simple Physically Based Blinn-Phong Model in Real-Time"]
float3 Diffuse_OrenNayar(float3 brdfDiffuse, float roughness, float NdotV, float NdotL, float VdotH)
{
	float a = roughness * roughness;
	float s = a; // / ( 1.29 + 0.5 * a );
	float s2 = s * s;
	float VoL = 2 * VdotH * VdotH - 1; // double angle identity
	float Cosri = VoL - NdotV * NdotL;
	float C1 = 1 - 0.5 * s2 / (s2 + 0.33);
	float C2 = 0.45 * s2 / (s2 + 0.09) * Cosri * (Cosri >= 0 ? rcp(max(NdotL, NdotV)) : 1);
	return brdfDiffuse * MATH_PI_INV * (C1 + C2) * (1 + roughness * 0.5);
}

const static float constant1_FON = 0.287793409210806; //0.5f - 2.0f / (3.0f * MATH_PI);
const static float constant2_FON = 0.0724882124569239; //2.0f / 3.0f - 28.0f / (15.0f * MATH_PI);

//NOTE 1: this is the approximated variant of oren nayar EON, I went and did comparisons with the exact, and the approximation is almost identical
//NOTE 2: this was also modified to be an isotropic variant (to save on calculating a TBN matrix and shifting vectors), which looks slightly different but good enough
//NOTE 3: this version dropped the multi-scatter lobe as it literally had zero effect on the final results for this isotropic variant (when comparing direct light on a BRDF 5x5 grid metallic v. smoothness)
float3 DiffuseEnergyPreservingOrenNayarSimplified(float3 brdfDiffuse, float roughness, float3 vector_lightDirection, float3 vector_viewDirection, float NdotL, float NdotV)
{
    float s = dot(vector_lightDirection, vector_viewDirection) - NdotL * NdotV;
    float t = max(NdotL, NdotV);
    float invT = rcp(t);
    float sovertF = (s > 0.0f) ? s * invT : s;
    float invDenom = 1.0f - constant1_FON * roughness;
    float scalar = invDenom * (1.0f + roughness * sovertF);
    return brdfDiffuse * (scalar * NdotL * MATH_PI_INV);
}

//||||||||||||||||||||||||||||||| SPECULAR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SPECULAR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SPECULAR |||||||||||||||||||||||||||||||

//simplified isotropic variant
//since the game does not have anisotropic specular or materials as far as I can tell
//roughness remains the same, and this collapses/simplifies some of the ALU cost
float3 ImportanceSampleGGX_VNDF(float2 random, float3 vector_worldNormalDirection, float3 vector_worldViewDirection, float roughness, out bool validSample)
{
    float3x3 localToWorld = GetLocalFrame(vector_worldNormalDirection);
    float3 localView = mul(localToWorld, vector_worldViewDirection);

    //isotropic GGX means one alpha stretches both tangent axes equally.
    float3 stretchedView = normalize(float3(roughness * localView.x, roughness * localView.y, localView.z));
    float3 tangent = stretchedView.z < 0.9999f ? normalize(cross(float3(0.0f, 0.0f, 1.0f), stretchedView)) : float3(1.0f, 0.0f, 0.0f);
    float3 bitangent = cross(stretchedView, tangent);

    float radius = sqrt(random.x);
    float phi = MATH_PI_TWO * random.y;
    float diskX = radius * cos(phi);
    float diskY = radius * sin(phi);
    float projectionBlend = 0.5f * (1.0f + stretchedView.z);
    diskY = (1.0f - projectionBlend) * sqrt(1.0f - diskX * diskX) + projectionBlend * diskY;

    float3 localHalfVector = diskX * tangent + diskY * bitangent + sqrt(max(0.0f, 1.0f - diskX * diskX - diskY * diskY)) * stretchedView;

    //unstretch the sampled visible normal back onto the GGX ellipsoid.
    localHalfVector = normalize(float3(roughness * localHalfVector.x, roughness * localHalfVector.y, max(0.0f, localHalfVector.z)));

    float viewDotHalf = saturate(dot(localView, localHalfVector));
    float3 localReflection = 2.0f * viewDotHalf * localHalfVector - localView;
    float3 outgoingDirection = mul(localReflection, localToWorld);

    validSample = dot(vector_worldNormalDirection, outgoingDirection) >= 0.001f;
    return outgoingDirection;
}

#endif //LIBRARY_BRDF