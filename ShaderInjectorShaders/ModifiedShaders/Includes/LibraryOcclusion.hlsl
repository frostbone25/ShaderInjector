//LibraryOcclusion.hlsl

#include "LibraryMath.hlsl"

#ifndef LIBRARY_OCCLUSION
//[NO CONFIG]
#define LIBRARY_OCCLUSION

//||||||||||||||||||||||||||||||| OCCLUSION |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| OCCLUSION |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| OCCLUSION |||||||||||||||||||||||||||||||

// ref: Practical Realtime Strategies for Accurate Indirect Occlusion
// Update ambient occlusion to colored ambient occlusion based on statitics of how light is bouncing in an object and with the albedo of the object
float3 GTAOMultiBounce(float visibility, float3 albedo)
{
    float3 a =  2.0404 * albedo - 0.3324;
    float3 b = -4.7951 * albedo + 0.6417;
    float3 c =  2.7552 * albedo + 0.6903;

    float x = visibility;
    return max(x, ((x * a + b) * x + c) * x);
}

//||||||||||||||||||||||||||||||| SPECULAR OCCLUSION |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SPECULAR OCCLUSION |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SPECULAR OCCLUSION |||||||||||||||||||||||||||||||

//based on Oat and Sander's 2008 technique area/solidAngle of intersection of two cone
float SphericalCapIntersectionSolidArea(float cosC1, float cosC2, float cosB)
{
    float r1 = FastACos(cosC1);
    float r2 = FastACos(cosC2);
    float rd = FastACos(cosB);
    float area = 0.0;

    if (rd <= max(r1, r2) - min(r1, r2))
    {
        // One cap is completely inside the other
        area = MATH_PI_TWO - MATH_PI_TWO * max(cosC1, cosC2);
    }
    else if (rd >= r1 + r2)
    {
        // No intersection exists
        area = 0.0;
    }
    else
    {
        float diff = abs(r1 - r2);
        float den = r1 + r2 - diff;
        float x = 1.0 - saturate((rd - diff) / max(den, 0.0001));
        area = smoothstep(0.0, 1.0, x);
        area *= MATH_PI_TWO - MATH_PI_TWO * max(cosC1, cosC2);
    }

    return area;
}

// ref: Practical Realtime Strategies for Accurate Indirect Occlusion
// http://blog.selfshadow.com/publications/s2016-shading-course/#course_content
// Original Cone-Cone method with cosine weighted assumption (p129 s2016_pbs_activision_occlusion)
float GetSpecularOcclusionFromBentAO(float3 V, float3 bentNormalWS, float3 normalWS, float ambientOcclusion, float roughness)
{
    // Retrieve cone angle
    // Ambient occlusion is cosine weighted, thus use following equation. See slide 129
    float cosAv = sqrt(1.0 - ambientOcclusion);
    roughness = max(roughness, 0.01); // Clamp to 0.01 to avoid edge cases
    float cosAs = exp2((-log(10.0) / log(2.0)) * (roughness * roughness));
    float cosB = dot(bentNormalWS, reflect(-V, normalWS));
    return SphericalCapIntersectionSolidArea(cosAv, cosAs, cosB) / (MATH_PI_TWO * (1.0 - cosAs));
}

#endif //LIBRARY_OCCLUSION