//Library_FF7Rebirth_Lighting.hlsl

#ifndef LIBRARY_FF7REBIRTH_LIGHTING
//[NO CONFIG]
#define LIBRARY_FF7REBIRTH_LIGHTING

//||||||||||||||||||||||||||||||| STRUCTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STRUCTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STRUCTS |||||||||||||||||||||||||||||||

struct FAreaLobe
{
    float NoL;
    float NoVAbs;
    float VoH;
    float NoH;
    float SourceSin;
    bool  HasSourceAngle;
};

struct LightingTerms
{
    float3 Diffuse;
    float3 Specular;
    float3 Extra;
};

struct DeferredLight
{
	float2 DistanceFadeMAD;
    float3 Position;
    float  InvRadius;
    float3 Color;
    float3 Direction;
    float4 SpotAngles;
    float  SourceRadius;
    float  SourceLength;
    int    LightContextBitField;
	float3 Tangent;
};

//||||||||||||||||||||||||||||||| GET LIGHT DATA |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| GET LIGHT DATA |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| GET LIGHT DATA |||||||||||||||||||||||||||||||

DeferredLight GetDeferredLight(
    float2 DeferredLightUniforms_DistanceFadeMAD,
    int    DeferredLightUniforms_LightContextBitField,
    float3 DeferredLightUniforms_Position,
    float  DeferredLightUniforms_InvRadius,
    float3 DeferredLightUniforms_Color,
    float3 DeferredLightUniforms_Direction,
    float3 DeferredLightUniforms_Tangent,
    float4 DeferredLightUniforms_SpotAngles,
    float  DeferredLightUniforms_SourceRadius,
    float  DeferredLightUniforms_SourceLength)
{
    DeferredLight light;

	//float4 LightPositionAndInvRadius;
    light.Position = DeferredLightUniforms_Position;
    light.InvRadius = DeferredLightUniforms_InvRadius;

	//float4 LightColorAndFalloffExponent; (no falloff exponent)
    light.Color = DeferredLightUniforms_Color;

	//float3 LightDirection;
    light.Direction = DeferredLightUniforms_Direction;

	//float4 SpotAnglesAndSourceRadius;
    light.SpotAngles = DeferredLightUniforms_SpotAngles; //float2
    light.SourceRadius = DeferredLightUniforms_SourceRadius;
    light.SourceLength = DeferredLightUniforms_SourceLength;

	//float2 DistanceFadeMAD;
    light.DistanceFadeMAD = DeferredLightUniforms_DistanceFadeMAD;

	//custom
    light.LightContextBitField = DeferredLightUniforms_LightContextBitField;
	light.Tangent = DeferredLightUniforms_Tangent;

	//these from the base UE4 shader don't seem to exist
	//float MinRoughness;
	//float ContactShadowLength;
	//float4 ShadowMapChannelMask;
	//bool bInverseSquared;
	//bool bRadialLight;
	//bool bSpotLight;
	//uint ShadowedBits;

    return light;
}

//||||||||||||||||||||||||||||||| LIGHTING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| LIGHTING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| LIGHTING |||||||||||||||||||||||||||||||

float ApplySourceRadiusToNdotL(
    float NdotL, 
    float sourceRadius, 
    float distanceSquaredInverse)
{
    if (sourceRadius > 0.0)
    {
        float sinTheta = sqrt(saturate(sourceRadius * sourceRadius * distanceSquaredInverse));

        if (sinTheta > max(1.0e-5, NdotL))
        {
            float shifted = max(-sinTheta, NdotL) + sinTheta;
            NdotL = shifted * shifted * (0.25 / sinTheta);
        }
    }

    return max(0.0, NdotL);
}

FAreaLobe BuildAreaLobe(
    float3 vector_normalDirection, 
    float3 vector_viewDirection, 
    float3 vector_lightDirection, 
    float distanceSquared,
    float roughness, 
    float sourceRadius)
{
    FAreaLobe lobe;
    float invDist = rsqrt(max(0.0001, max(1.0, distanceSquared)));
    float noLRaw = dot(vector_normalDirection, vector_lightDirection);
    lobe.NoL = ApplySourceRadiusToNdotL(noLRaw, sourceRadius, rcp(max(0.0001, max(1.0, distanceSquared))));

    float a = roughness * roughness;
    lobe.SourceSin = saturate((1.0 - a) * sourceRadius * invDist);
    lobe.HasSourceAngle = (lobe.SourceSin > 0.0);

    float noV = dot(vector_normalDirection, vector_viewDirection);
    float voL = dot(vector_viewDirection, vector_lightDirection);

    if (lobe.HasSourceAngle)
    {
        float sourceCos = sqrt(max(0.0, 1.0 - lobe.SourceSin * lobe.SourceSin));
        float closest = 2.0 * noLRaw * noV - voL;

        if (closest < sourceCos)
        {
            float invClosestSin = rsqrt(max(1.0e-5, 1.0 - closest * closest));
            float tangentScale = invClosestSin * lobe.SourceSin;
            float newNoV = tangentScale * (noV - closest * noLRaw) + sourceCos * noLRaw;
            float newVoL = tangentScale * ((2.0 * noV * noV - 1.0) - closest * voL) + sourceCos * voL;
            float halfDenom = rsqrt(max(1.0e-5, 2.0 * newVoL + 2.0));
            lobe.NoH = saturate((newNoV + noV) * halfDenom);
            lobe.VoH = min((newVoL + 1.0) * halfDenom, 1.0);
            lobe.NoVAbs = abs(noV);
            return lobe;
        }

        lobe.NoVAbs = abs(noV);
        lobe.VoH = max(1.0e-5, lobe.NoVAbs);
        lobe.NoH = 1.0;
        return lobe;
    }

    float halfDenomNoArea = rsqrt(max(1.0e-5, 2.0 * voL + 2.0));
    lobe.NoH = saturate((noLRaw + noV) * halfDenomNoArea);
    lobe.VoH = min((voL + 1.0) * halfDenomNoArea, 1.0);
    lobe.NoVAbs = abs(noV);
    return lobe;
}

LightingTerms MakeTerms(
    float3 diffuse, 
    float3 specular, 
    float3 extra)
{
    LightingTerms terms;
    terms.Diffuse = diffuse;
    terms.Specular = specular;
    terms.Extra = extra;
    return terms;
}

#endif //LIBRARY_FF7REBIRTH_LIGHTING