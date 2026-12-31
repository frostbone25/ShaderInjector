//Library_FF7Rebirth_Shading.hlsl

#include "Library_FF7Rebirth_GBuffer.hlsl"
#include "Library_FF7Rebirth_Lighting.hlsl"

#ifndef LIBRARY_FF7_REBIRTH_SHADING
//[NO CONFIG]
#define LIBRARY_FF7_REBIRTH_SHADING

//apparently game seems to have some kind of microshadowing? 
//it's much more muted than the uncharted 4 method... and more complicated
//they try to blend screen space AO with the material occlusion
//generally I would consider this a good idea, except for the fact that this creates some strange lighting situations
// 1. the game's SSAO is imprecise and halos quite a bit, often times despite being in direct light, visible dark AO halo happen darkening the surface light in an implausible way
// 2. near corners or at grazing angles surfaces become much darker than they should be despite being in direct light
//so one of the supposed changes and optional "upgrades" is to get rid of this behavior and instead keep the occlusion localized to just the material ambient occlusion

//apparently the game seems to have some kind of micro shadowing? they try to blend screen space AO with the material occlusion
//generally I would consider this a good idea, except for the fact that it creates visible dark halos around objects and in corners, even in direct light
//so this gets rid of that
//OFF: original look, dark halos included
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Shadows | Micro Shadows
#define SHADING_ORIGINAL_MICRO_SHADOW_HALO_FIX

//(EXPERIMENTAL) reworks shading for materials (mostly foliage) that let light pass through them
//so there is more visible light coming through leaves and grass when they are between you and the light source
//OFF: original look
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Material Shading
#define EXPERIMENTAL_FOLIAGE_SHADING

//||||||||||||||||||||||||||||||| STRUCTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STRUCTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STRUCTS |||||||||||||||||||||||||||||||

struct PixelVectors
{
    float2 ScreenUV;
    int2   PixelPos;
    float3 WorldPosition;
    float3 CameraVector;
    float3 LightVector;
    float  LightDistance;
    float  LightDistanceSq;
    float  DistanceAttenuation;
    float  ShadowedLightAttenuation;
    float  ContactShadow;
};

//||||||||||||||||||||||||||||||| DIFFUSE HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DIFFUSE HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DIFFUSE HELPERS |||||||||||||||||||||||||||||||

//original game
float ComputeMicroShadow(float screenAO, float materialAO)
{
    float product = screenAO * materialAO;
    float lower = min(screenAO, materialAO);
    float t = product + 1.0 - lower;
    float q = 1.0 - Pow5(t);
    return lower + Pow5(q) * (product - lower);
}

//original game
float DiffuseMicroShadow(float NdotL, float microAO, float attenuation)
{
    float visible = saturate(NdotL / max(0.001, sqrt(max(0.0, 1.0 - microAO))));
    return min(attenuation, visible * visible);
}

//original game
float SpecularMicroShadow(float NdotL, float noVAbs, float roughness, float microAO, float attenuation)
{
    float aoRemainder = sqrt(max(0.0, 1.0 - microAO));
    float roughMask = saturate(roughness * 3.5 - 0.5);
    float roughWeight = saturate(1.0 - Pow5(1.0 - roughMask));
    float grazing = Pow4(1.0 - noVAbs) * aoRemainder * roughWeight;
    float visible = saturate(NdotL / max(0.001, grazing));
    return min(attenuation, visible * visible);
}

//||||||||||||||||||||||||||||||| DIFFUSE HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DIFFUSE HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DIFFUSE HELPERS |||||||||||||||||||||||||||||||

//original game
float DiffuseEnergyCompensation(float roughness, float NdotL, float3 specularColor)
{
    float noLSafe = max(1.0e-6, NdotL);
    float r = max(0.04, roughness);
    float f0 = saturate(((r * noLSafe) + 0.0266916) / (noLSafe + 0.466495) * exp2((noLSafe / r) * log2(r)));
    float energy = max(1.0e-6, 1.0 - f0);
    float oneMinusNoL = 1.0 - noLSafe;
    float retro = Pow5(oneMinusNoL) * exp2(log2(exp2(log2(noLSafe) * (r * 4.7703)) * 2.36651 + 0.0387332) * r);
    float3 a = 1.0 + ((1.0 - energy) / energy) * specularColor;
    float3 b = retro + (energy - retro) * specularColor;
    return saturate(1.0 - dot(a * b, float3(0.333333, 0.333333, 0.333333)));
}

//original game
float DiffuseEnergyCompensationApproximation(float roughness, float NdotL, float3 specularColor)
{
    //fast approximation of UE's multi-scatter diffuse energy term.
    //the original used nested log2/exp2 expressions
    //this keeps the same intent which is reduce diffuse when the specular lobe is strong, especially near grazing.
    float specLum = dot(specularColor, float3(0.333333, 0.333333, 0.333333));
    float grazing = Pow5(1.0 - saturate(NdotL));
    float roughWeight = lerp(0.45, 0.12, saturate(roughness));
    return saturate(1.0 - specLum * roughWeight * (1.0 + grazing));
}

//||||||||||||||||||||||||||||||| SPECULAR HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SPECULAR HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SPECULAR HELPERS |||||||||||||||||||||||||||||||

float GGXSpecularScalar(float roughness, FAreaLobe lobe)
{
    float a = roughness * roughness;
    float a2 = a * a;
    float areaNorm = 1.0;

    if (lobe.HasSourceAngle)
        areaNorm = a2 / (lobe.SourceSin * 0.25 * (lobe.SourceSin + a * 3.0) + a2);

    float dDenom = lobe.NoH * lobe.NoH * (a2 - 1.0) + 1.0;
    float d = a2 * MATH_PI_INV / (dDenom * dDenom);

    float noV = max(1.0e-5, lobe.NoVAbs);
    float visDenom = a * (noV + lobe.NoL - 2.0 * noV * lobe.NoL) + 2.0 * noV * lobe.NoL;
    float vis = 0.5 / visDenom;
    return lobe.NoL * d * areaNorm * vis;
}

float3 SpecularEnergyScale(float roughness, float NdotL, float3 specularColor)
{
    float noLSafe = max(1.0e-6, NdotL);
    float r = max(0.04, roughness);
    float f0 = saturate(((r * noLSafe) + 0.0266916) / (noLSafe + 0.466495) * exp2((noLSafe / r) * log2(r)));
    float energy = max(1.0e-6, 1.0 - f0);
    return 1.0 + ((1.0 - energy) / energy) * specularColor;
}

float3 SpecularEnergyScaleApproximation(float roughness, float NdotL, float3 specularColor)
{
    //companion approximation for the specular energy boost.
    //this is cheaper and smoother than the recovered expression, while keeping colored F0.
    float grazing = Pow5(1.0 - saturate(NdotL));
    float boost = lerp(0.18, 0.04, saturate(roughness)) * grazing;
    return 1.0 + specularColor * boost;
}

float3 ThinFilmSpecular(
	Texture2D<float4> ThinFilmTableTexture,
	SamplerState BilinearClampedSampler,
	float3 brdfSpecular, 
	float VdotH, 
	float customX, 
	float customY)
{
    float3 thinFilm = ThinFilmTableTexture.SampleLevel(BilinearClampedSampler, float2(VdotH, customX), 0.0).rgb - 0.5;
    float thinFilmWeight = saturate(customX * 128.0) * saturate(customY) * 2.5;
    float fresnelWeight = Pow5(1.0 - VdotH);
    float whiteClamp = min(dot(brdfSpecular, float3(16.6667, 16.6667, 16.6667)), 1.0);
    float3 fresnelColor = brdfSpecular + (whiteClamp - brdfSpecular) * fresnelWeight;

    return saturate(fresnelColor + thinFilm * brdfSpecular * thinFilmWeight);
}

//||||||||||||||||||||||||||||||| SHADING - DEFAULT LIT |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING - DEFAULT LIT |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING - DEFAULT LIT |||||||||||||||||||||||||||||||

LightingTerms ShadeDefaultLit(
    GBufferData gbufferData, 
    PixelVectors pixelVectors, 
    DeferredLight light,
    Texture2D<float4> ThinFilmTableTexture,
	SamplerState BilinearClampedSampler)
{
    float roughness = max(0.04, gbufferData.Roughness);
    float distSq = max(0.0001, max(1.0, pixelVectors.LightDistanceSq));
    float invDistSq = rcp(distSq);
    FAreaLobe lobe = BuildAreaLobe(gbufferData.WorldNormal, pixelVectors.CameraVector, pixelVectors.LightVector, pixelVectors.LightDistanceSq, roughness, light.SourceRadius);

    float voH = max(1.0e-5, lobe.VoH);
    float noVAbs = max(1.0e-5, lobe.NoVAbs);
    float specScalar = GGXSpecularScalar(roughness, lobe);
    float3 specColor = ThinFilmSpecular(ThinFilmTableTexture, BilinearClampedSampler, gbufferData.SpecularColor, voH, gbufferData.CustomData.x, gbufferData.CustomData.y);
    float energy = DiffuseEnergyCompensation(roughness, lobe.NoL, gbufferData.SpecularColor);

    #if defined(GLOBAL_SHADING_MICRO_SHADOWS)
        float unchartedMicroShadow = Uncharted4_MicroShadowing(gbufferData.MaterialAO, lobe.NoL, GLOBAL_SHADING_MICRO_SHADOWS_STRENGTH);
		float specShadow = unchartedMicroShadow * pixelVectors.ShadowedLightAttenuation;
		float diffuseShadow = unchartedMicroShadow * pixelVectors.ShadowedLightAttenuation;
		float transmissionShadow = min(pixelVectors.ShadowedLightAttenuation, ComputeMicroShadow(gbufferData.ScreenAO, gbufferData.MaterialAO));
    #else
        #if defined(SHADING_ORIGINAL_MICRO_SHADOW_HALO_FIX)
            float microShadow = gbufferData.MaterialAO;
        #else
            float microShadow = ComputeMicroShadow(gbufferData.ScreenAO, gbufferData.MaterialAO);
        #endif

		float specShadow = SpecularMicroShadow(lobe.NoL, noVAbs, roughness, microShadow, pixelVectors.ShadowedLightAttenuation);
		float diffuseShadow = DiffuseMicroShadow(lobe.NoL, microShadow, pixelVectors.ShadowedLightAttenuation);
		float transmissionShadow = min(pixelVectors.ShadowedLightAttenuation, microShadow);
    #endif

    specShadow *= pixelVectors.ContactShadow;
    diffuseShadow *= pixelVectors.ContactShadow;
    transmissionShadow *= pixelVectors.ContactShadow; //transmission should recieve no contact shadowing

    float3 specular = specScalar * invDistSq * specColor * SpecularEnergyScale(roughness, lobe.NoL, gbufferData.SpecularColor) * specShadow;
    float diffuseScale = 1.0 - gbufferData.CustomData.z;

	#if defined(GLOBAL_SHADING_DEFAULT_LIT_BURLEY)
		float3 diffuse = Diffuse_Burley(gbufferData.ShadingDiffuseColor * diffuseScale, roughness, noVAbs, lobe.NoL, voH) * invDistSq * lobe.NoL * diffuseShadow;
	#elif defined(GLOBAL_SHADING_DEFAULT_LIT_OREN_NAYAR)
		float3 diffuse = Diffuse_OrenNayar(gbufferData.ShadingDiffuseColor * diffuseScale, roughness, noVAbs, lobe.NoL, voH) * invDistSq * lobe.NoL * diffuseShadow;
        //float3 diffuse = DiffuseEnergyPreservingOrenNayarSimplified(gbufferData.ShadingDiffuseColor * diffuseScale, roughness, pixelVectors.LightVector, pixelVectors.CameraVector, lobe.NoL, noVAbs) * diffuseShadow;
	#else //default game (Lambert)
        float3 diffuse = (gbufferData.ShadingDiffuseColor * diffuseScale) * invDistSq * (lobe.NoL * MATH_PI_INV) * energy * diffuseShadow;
	#endif

    float3 extra = gbufferData.ShadingDiffuseColor * (gbufferData.CustomData.z * MATH_PI_INV4) * invDistSq * energy * transmissionShadow;

    return MakeTerms(diffuse, specular, extra);
}

//||||||||||||||||||||||||||||||| SHADING - SUBSURFACE PROFILE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING - SUBSURFACE PROFILE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING - SUBSURFACE PROFILE |||||||||||||||||||||||||||||||

LightingTerms ShadeSubsurfaceProfile(
    GBufferData gbufferData, 
    PixelVectors pixelVectors, 
    DeferredLight light,
    Texture2D<float4> ThinFilmTableTexture,
	SamplerState BilinearClampedSampler)
{
    float roughness = max(0.04, gbufferData.Roughness);
    float distSq = max(0.0001, max(1.0, pixelVectors.LightDistanceSq));
    float invDistSq = rcp(distSq);
    FAreaLobe lobe = BuildAreaLobe(gbufferData.WorldNormal, pixelVectors.CameraVector, pixelVectors.LightVector, pixelVectors.LightDistanceSq, roughness, light.SourceRadius);

    float voH = max(1.0e-5, lobe.VoH);
    float noVAbs = max(1.0e-5, lobe.NoVAbs);
    float specScalar = GGXSpecularScalar(roughness, lobe);
    float3 specColor = ThinFilmSpecular(ThinFilmTableTexture, BilinearClampedSampler, gbufferData.SpecularColor, voH, gbufferData.CustomData.x, gbufferData.CustomData.y);
    float energy = DiffuseEnergyCompensation(roughness, lobe.NoL, gbufferData.SpecularColor);

    #if defined(GLOBAL_SHADING_MICRO_SHADOWS)
        float unchartedMicroShadow = Uncharted4_MicroShadowing(gbufferData.MaterialAO, lobe.NoL, GLOBAL_SHADING_MICRO_SHADOWS_STRENGTH);
		float specShadow = unchartedMicroShadow * pixelVectors.ShadowedLightAttenuation;
		float diffuseShadow = unchartedMicroShadow * pixelVectors.ShadowedLightAttenuation;
		float transmissionShadow = min(pixelVectors.ShadowedLightAttenuation, ComputeMicroShadow(gbufferData.ScreenAO, gbufferData.MaterialAO));
    #else
        #if defined(SHADING_ORIGINAL_MICRO_SHADOW_HALO_FIX)
            float microShadow = gbufferData.MaterialAO;
        #else
            float microShadow = ComputeMicroShadow(gbufferData.ScreenAO, gbufferData.MaterialAO);
        #endif

		float specShadow = SpecularMicroShadow(lobe.NoL, noVAbs, roughness, microShadow, pixelVectors.ShadowedLightAttenuation);
		float diffuseShadow = DiffuseMicroShadow(lobe.NoL, microShadow, pixelVectors.ShadowedLightAttenuation);
		float transmissionShadow = min(pixelVectors.ShadowedLightAttenuation, microShadow);
    #endif

    specShadow *= pixelVectors.ContactShadow;
    diffuseShadow *= pixelVectors.ContactShadow;
    //transmissionShadow *= pixelVectors.ContactShadow; //transmission should recieve no contact shadowing

    float3 specular = specScalar * invDistSq * specColor * SpecularEnergyScale(roughness, lobe.NoL, gbufferData.SpecularColor) * specShadow;
    float diffuseScale = 1.0 - gbufferData.CustomData.z;
    float3 diffuse = (gbufferData.ShadingDiffuseColor * diffuseScale) * invDistSq * (lobe.NoL * MATH_PI_INV) * energy * diffuseShadow;
    float3 extra = gbufferData.ShadingDiffuseColor * (gbufferData.CustomData.z * MATH_PI_INV4) * invDistSq * energy * transmissionShadow;
    
    return MakeTerms(diffuse, specular, extra);
}

#if defined(EXPERIMENTAL_FOLIAGE_SHADING)
LightingTerms ShadeFoliage(
    GBufferData gbufferData, 
    PixelVectors pixelVectors, 
    DeferredLight light,
    Texture2D<float4> ThinFilmTableTexture,
	SamplerState BilinearClampedSampler)
{
    float roughness = max(0.04, gbufferData.Roughness);
    float distSq = max(0.0001, max(1.0, pixelVectors.LightDistanceSq));
    float invDistSq = rcp(distSq);
    FAreaLobe lobe = BuildAreaLobe(gbufferData.WorldNormal, pixelVectors.CameraVector, pixelVectors.LightVector, pixelVectors.LightDistanceSq, roughness, light.SourceRadius);

    float voH = max(1.0e-5, lobe.VoH);
    float noVAbs = max(1.0e-5, lobe.NoVAbs);
    float specScalar = GGXSpecularScalar(roughness, lobe);
    float3 specColor = ThinFilmSpecular(ThinFilmTableTexture, BilinearClampedSampler, gbufferData.SpecularColor, voH, gbufferData.CustomData.x, gbufferData.CustomData.y);
    float energy = DiffuseEnergyCompensation(roughness, lobe.NoL, gbufferData.SpecularColor);

    #if defined(GLOBAL_SHADING_MICRO_SHADOWS)
        float unchartedMicroShadow = Uncharted4_MicroShadowing(gbufferData.MaterialAO, lobe.NoL, GLOBAL_SHADING_MICRO_SHADOWS_STRENGTH);
		float specShadow = unchartedMicroShadow * pixelVectors.ShadowedLightAttenuation;
		float diffuseShadow = unchartedMicroShadow * pixelVectors.ShadowedLightAttenuation;
		float transmissionShadow = min(pixelVectors.ShadowedLightAttenuation, ComputeMicroShadow(gbufferData.ScreenAO, gbufferData.MaterialAO));
    #else
        #if defined(SHADING_ORIGINAL_MICRO_SHADOW_HALO_FIX)
            float microShadow = gbufferData.MaterialAO;
        #else
            float microShadow = ComputeMicroShadow(gbufferData.ScreenAO, gbufferData.MaterialAO);
        #endif

		float specShadow = SpecularMicroShadow(lobe.NoL, noVAbs, roughness, microShadow, pixelVectors.ShadowedLightAttenuation);
		float diffuseShadow = DiffuseMicroShadow(lobe.NoL, microShadow, pixelVectors.ShadowedLightAttenuation);
		float transmissionShadow = min(pixelVectors.ShadowedLightAttenuation, microShadow);
    #endif

    specShadow *= pixelVectors.ContactShadow;
    diffuseShadow *= pixelVectors.ContactShadow;
    //transmissionShadow *= pixelVectors.ContactShadow; //transmission should recieve no contact shadowing

    //float3 translucencyLightVector = pixelVectors.LightVector;
    float3 translucencyLightVector = normalize(pixelVectors.LightVector + gbufferData.WorldNormal * 0.35f);
    float cosTheta = saturate(dot(-pixelVectors.CameraVector, translucencyLightVector));
    float transmissionTerm = HenyeyGreenstein(0.65f, cosTheta) + HenyeyGreenstein(0.8f, cosTheta);
    transmissionShadow = pixelVectors.ShadowedLightAttenuation; //use shadowmap shadows, our best friend when it comes to translucent shading
    transmissionShadow *= saturate(transmissionTerm); //apply the "view dependent" terms
    transmissionShadow *= gbufferData.ScreenAO * gbufferData.MaterialAO; //apply occlusion terms, as these are the closest we can get to object "thickness"

    float diffuseScale = 1.0 - gbufferData.CustomData.z;

    float3 specular = specScalar * invDistSq * specColor * SpecularEnergyScale(roughness, lobe.NoL, gbufferData.SpecularColor) * specShadow;

	#if defined(GLOBAL_SHADING_DEFAULT_LIT_BURLEY)
		float3 diffuse = Diffuse_Burley(gbufferData.ShadingDiffuseColor * diffuseScale, roughness, noVAbs, lobe.NoL, voH) * invDistSq * lobe.NoL * diffuseShadow;
	#elif defined(GLOBAL_SHADING_DEFAULT_LIT_OREN_NAYAR)
		float3 diffuse = Diffuse_OrenNayar(gbufferData.ShadingDiffuseColor * diffuseScale, roughness, noVAbs, lobe.NoL, voH) * invDistSq * lobe.NoL * diffuseShadow;
        //float3 diffuse = DiffuseEnergyPreservingOrenNayarSimplified(gbufferData.ShadingDiffuseColor * diffuseScale, roughness, pixelVectors.LightVector, pixelVectors.CameraVector, lobe.NoL, noVAbs) * diffuseShadow;
	#else //default game (Lambert)
        float3 diffuse = (gbufferData.ShadingDiffuseColor * diffuseScale) * invDistSq * (lobe.NoL * MATH_PI_INV) * energy * diffuseShadow;
	#endif

    float3 extra = gbufferData.ShadingDiffuseColor * MATH_PI_INV4 * invDistSq * energy * transmissionShadow;
    //float3 extra = gbufferData.ShadingDiffuseColor * (gbufferData.CustomData.z * MATH_PI_INV4) * invDistSq * energy * transmissionShadow;

    return MakeTerms(diffuse, specular, extra);
}
#endif

//||||||||||||||||||||||||||||||| SHADING - PREINTEGRATED SKIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING - PREINTEGRATED SKIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING - PREINTEGRATED SKIN |||||||||||||||||||||||||||||||

LightingTerms ShadePreintegratedSkin(
    GBufferData gbufferData, 
    PixelVectors pixelVectors, 
    DeferredLight light,
    float wetnessOrFog)
{
    float roughnessNarrow = max(0.04, gbufferData.Roughness * 0.577);
    float roughnessWide = max(0.04, gbufferData.Roughness);
    float mixedRoughness = lerp(roughnessNarrow, roughnessWide, 0.85);
    float distSq = max(0.0001, max(1.0, pixelVectors.LightDistanceSq));
    float invDistSq = rcp(distSq);

    FAreaLobe lobe = BuildAreaLobe(gbufferData.WorldNormal, pixelVectors.CameraVector, pixelVectors.LightVector, pixelVectors.LightDistanceSq, mixedRoughness, light.SourceRadius);

    float noVAbs = max(1.0e-5, lobe.NoVAbs);
    float aNarrow = roughnessNarrow * roughnessNarrow;
    float a2Narrow = aNarrow * aNarrow;
    float aWide = roughnessWide * roughnessWide;
    float a2Wide = aWide * aWide;

    float areaNarrow = 1.0;
    float areaWide = 1.0;

    if (lobe.HasSourceAngle)
    {
        areaNarrow = a2Narrow / (lobe.SourceSin * 0.25 * (lobe.SourceSin + aNarrow * 3.0) + a2Narrow);
        areaWide = a2Wide / (lobe.SourceSin * 0.25 * (lobe.SourceSin + aWide * 3.0) + a2Wide);
    }

    float dNarrowDenom = lobe.NoH * lobe.NoH * (a2Narrow - 1.0) + 1.0;
    float dWideDenom = lobe.NoH * lobe.NoH * (a2Wide - 1.0) + 1.0;
    float dNarrow = a2Narrow * MATH_PI_INV * areaNarrow / (dNarrowDenom * dNarrowDenom);
    float dWide = a2Wide * MATH_PI_INV * areaWide / (dWideDenom * dWideDenom);

    float skinF0 = 0.0465206 - wetnessOrFog * 0.0401335;

    float dSkin = lerp(dNarrow, dWide, 0.85);
    float visDenom = mixedRoughness * mixedRoughness * (noVAbs + lobe.NoL - 2.0 * noVAbs * lobe.NoL) + 2.0 * noVAbs * lobe.NoL;
    float vis = 0.5 / visDenom;

    float roughFresnel = skinF0 + Pow5(1.0 - max(1.0e-5, lobe.VoH)) * (min(2.32603 - wetnessOrFog * 2.00668, 1.0) - skinF0);
    float specScalar = lobe.NoL * vis * dSkin * roughFresnel * invDistSq;

	float skinEnergy = saturate(1.0 - dot(float3(skinF0, skinF0, skinF0), float3(0.333333, 0.333333, 0.333333)));

    #if defined(GLOBAL_SHADING_MICRO_SHADOWS_SKIN)
        float unchartedMicroShadow = Uncharted4_MicroShadowing(gbufferData.MaterialAO, lobe.NoL, GLOBAL_SHADING_MICRO_SHADOWS_STRENGTH);
		float specShadow = unchartedMicroShadow * pixelVectors.ShadowedLightAttenuation;
		float diffuseShadow = unchartedMicroShadow * pixelVectors.ShadowedLightAttenuation;
    #else
        #if defined(SHADING_ORIGINAL_MICRO_SHADOW_HALO_FIX)
            float microShadow = gbufferData.MaterialAO;
        #else
            float microShadow = ComputeMicroShadow(gbufferData.ScreenAO, gbufferData.MaterialAO);
        #endif

		float specShadow = SpecularMicroShadow(lobe.NoL, noVAbs, mixedRoughness, microShadow, pixelVectors.ShadowedLightAttenuation);
		float diffuseShadow = DiffuseMicroShadow(lobe.NoL, microShadow, pixelVectors.ShadowedLightAttenuation);
    #endif

    specShadow *= pixelVectors.ContactShadow;
    diffuseShadow *= pixelVectors.ContactShadow;

	float3 specular = specScalar * specShadow;
    float3 diffuse = gbufferData.ShadingDiffuseColor * invDistSq * (lobe.NoL * MATH_PI_INV) * skinEnergy * diffuseShadow;
	return MakeTerms(diffuse, specular, float3(0, 0, 0));
}

//||||||||||||||||||||||||||||||| SHADING - EYE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING - EYE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING - EYE |||||||||||||||||||||||||||||||

LightingTerms ShadeEye(
    GBufferData gbufferData, 
    PixelVectors pixelVectors, 
    DeferredLight light,
    float wetnessOrFog)
{
    float roughness = max(0.04, gbufferData.Roughness);
    float distSq = max(0.0001, max(1.0, pixelVectors.LightDistanceSq));
    float invDistSq = rcp(distSq);

    FAreaLobe corneaLobe = BuildAreaLobe(gbufferData.WorldNormal, pixelVectors.CameraVector, pixelVectors.LightVector, pixelVectors.LightDistanceSq, roughness, light.SourceRadius);
    float noLEyeNormal = ApplySourceRadiusToNdotL(dot(gbufferData.SecondaryNormalOrTangent, pixelVectors.LightVector), light.SourceRadius, invDistSq);

    FAreaLobe specLobe = corneaLobe;
    float specScalar = GGXSpecularScalar(roughness, specLobe);

    float eyeF0 = 0.0387252 - wetnessOrFog * 0.0348016;
	float3 eyeF0Color = eyeF0;

    float irisDepthOrMask = saturate(gbufferData.EyeAO);
    float3 irisTangent = DecodeGBufferNormal(gbufferData.CustomData.xyz);
    float3 refractedLight = normalize(lerp(gbufferData.SecondaryNormalOrTangent, pixelVectors.LightVector, 0.671141));
    float3 irisBitangent = SafeNormalize(cross(irisTangent, gbufferData.SecondaryNormalOrTangent));

    float tangentX = dot(refractedLight, irisTangent);
    float tangentY = dot(refractedLight, irisBitangent);
    float causticWidth = max(0.01, 1.0 - saturate(irisDepthOrMask * 2.7 * sqrt(tangentX * tangentX + tangentY * tangentY)));
    float causticOffset = sqrt(Pow2(tangentX * 0.78 + irisDepthOrMask * 2.0) + Pow2(tangentY * 0.78)) * 0.55;
    float causticMask = min(saturate((causticWidth - causticOffset) / causticWidth), 1.0) * max(1.0, rcp(causticWidth));
    float glancingMask = saturate(1.0 - Pow2(1.0 - noLEyeNormal));

    float f0Drop = saturate(((0.08 * max(1.0e-5, specLobe.NoVAbs)) + 0.0266916) / (max(1.0e-5, specLobe.NoVAbs) + 0.466495) * exp2(max(1.0e-5, specLobe.NoVAbs) * -45.5482));
    float energy = max(1.0e-6, 1.0 - f0Drop);
    float retro = Pow5(1.0 - max(1.0e-5, specLobe.NoVAbs)) * exp2(log2(exp2(log2(max(1.0e-5, specLobe.NoVAbs)) * 0.381624) * 2.36651 + 0.0387332) * 0.08);
    float eyeEnergy = saturate(1.0 - ((1.0 + ((1.0 - energy) / energy) * 0.0387252) * (retro + (energy - retro) * 0.0387252)));

    int packedIrisNormal = (int)(gbufferData.CustomData.w * 255.0 + 0.5);
    int irisX = max(1, packedIrisNormal & 15);
    int irisY = max(1, (packedIrisNormal >> 4) & 15);
    float2 irisDisk = (float2(irisX, irisY) - 8.0) * 0.142857;
    float3 irisNormalLocal = SafeNormalize(float3(irisDisk, sqrt(max(0.0, 1.0 - dot(irisDisk, irisDisk)))));
    float3 irisNormal = irisNormalLocal.x * irisTangent + irisNormalLocal.y * irisBitangent + irisNormalLocal.z * gbufferData.SecondaryNormalOrTangent;

    float irisForward = exp2(log2(max(0.0, dot(irisNormal, refractedLight) * 0.5 + 0.5)) * 3.0);
    float irisShadowInput = sqrt(max(0.0, 1.0 - gbufferData.GBufferB.g));
    float irisShadow = saturate(irisForward / max(0.001, irisShadowInput));
    irisShadow *= irisShadow;

    float irisBlend = lerp(irisForward, noLEyeNormal, gbufferData.EyeMetallic);
    float causticEnergy = lerp(causticMask * causticMask * 1.2 * glancingMask * eyeEnergy, 1.0, gbufferData.EyeMetallic);
    float irisVisibility = lerp(irisShadow, 1.0f, gbufferData.EyeMetallic);
    float f0Fresnel = eyeF0 + Pow5(1.0 - max(1.0e-5, specLobe.VoH)) * (min(1.93626 - wetnessOrFog * 1.74008, 1.0) - eyeF0);
    float eyeSpecular = specScalar * f0Fresnel * invDistSq;
	float microShadow = ComputeMicroShadow(gbufferData.ScreenAO, gbufferData.ScreenAO);
    float specShadow = SpecularMicroShadow(corneaLobe.NoL, max(1.0e-5, specLobe.NoVAbs), roughness, microShadow, min(pixelVectors.ShadowedLightAttenuation, 1.0f));
    float diffuseShadow = DiffuseMicroShadow(irisBlend, microShadow, min(pixelVectors.ShadowedLightAttenuation, irisVisibility));

    specShadow *= pixelVectors.ContactShadow;
    diffuseShadow *= pixelVectors.ContactShadow;

	float3 specular = eyeSpecular * specShadow;
    float3 diffuse = gbufferData.ShadingDiffuseColor * causticEnergy * (irisBlend * MATH_PI_INV) * eyeEnergy * invDistSq * diffuseShadow;
	return MakeTerms(diffuse, specular, float3(0, 0, 0));
}

//||||||||||||||||||||||||||||||| SHADING - HAIR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING - HAIR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING - HAIR |||||||||||||||||||||||||||||||

LightingTerms ShadeHair(
    GBufferData gbufferData, 
    PixelVectors pixelVectors, 
    DeferredLight light,
    float wetnessOrFog)
{
    float roughness = max(0.04, gbufferData.Roughness);
    float distSq = max(0.0001, max(1.0, pixelVectors.LightDistanceSq));
    float invDistSq = rcp(distSq);

    //hair constructs a tangent frame from the view-projected normal, then evaluates the light in that frame. 
	//NOTE: GBufferD.xyz looks to be a decoded strand anisotropy vector?
    float baseNoV = dot(gbufferData.WorldNormal, pixelVectors.CameraVector);
    float3 strandTangent = SafeNormalize(gbufferData.WorldNormal * baseNoV - pixelVectors.CameraVector);
    float tangentLight = dot(strandTangent, pixelVectors.LightVector);
    float3 lightPlaneNormal = SafeNormalize(pixelVectors.LightVector - strandTangent * tangentLight);
    float3 strandVector = DecodeGBufferNormal(gbufferData.CustomData.xyz);

    float strandDotLight = dot(strandVector, pixelVectors.LightVector);
    float voL = dot(pixelVectors.CameraVector, pixelVectors.LightVector);
    float tangentView = dot(strandTangent, pixelVectors.CameraVector);
    float planeNoLRaw = dot(lightPlaneNormal, pixelVectors.LightVector);
    float planeNoV = dot(lightPlaneNormal, pixelVectors.CameraVector);
    float normalDotPlane = dot(gbufferData.WorldNormal, lightPlaneNormal);

    float3 hairBitangent = SafeNormalize(cross(lightPlaneNormal, strandTangent));
    float bitangentV = dot(hairBitangent, pixelVectors.CameraVector);
    float bitangentL = dot(hairBitangent, pixelVectors.LightVector);

    float planeNoL = ApplySourceRadiusToNdotL(planeNoLRaw, light.SourceRadius, invDistSq);

    float sourceSin = saturate(light.SourceRadius * 0.769600 * rsqrt(distSq));
    bool hasSourceAngle = (sourceSin > 0.0);

    float adjustedVoL = voL;
    float adjustedNoLForHalf = planeNoLRaw;
    float areaHalfN = 1.0;
    float areaHalfT = 0.0;
    float areaHalfB = 0.0;
    float voH = abs(planeNoV);

    if (hasSourceAngle)
    {
        float sourceCos = sqrt(max(0.0, 1.0 - sourceSin * sourceSin));
        float closest = 2.0 * planeNoLRaw * planeNoV - voL;

        if (closest < sourceCos)
        {
            float tangentScale = sourceSin * rsqrt(max(1.0e-5, 1.0 - closest * closest));
            adjustedNoLForHalf = tangentScale * (planeNoV - closest * planeNoLRaw) + sourceCos * planeNoLRaw;
            adjustedVoL = tangentScale * ((2.0 * planeNoV * planeNoV - 1.0) - closest * voL) + sourceCos * voL;

            float invHalfLen = rsqrt(max(1.0e-5, 2.0 * adjustedVoL + 2.0));
            areaHalfN = (adjustedNoLForHalf + planeNoV) * invHalfLen;
            areaHalfT = (tangentView + tangentLight) * invHalfLen;
            areaHalfB = (bitangentL + bitangentV) * invHalfLen;
            voH = min((adjustedVoL + 1.0) * invHalfLen, 1.0);
        }
    }
    else
    {
        float invHalfLen = rsqrt(max(1.0e-5, 2.0 * voL + 2.0));
        areaHalfN = (planeNoLRaw + planeNoV) * invHalfLen;
        areaHalfT = (tangentView + tangentLight) * invHalfLen;
        areaHalfB = (bitangentL + bitangentV) * invHalfLen;
        voH = min((voL + 1.0) * invHalfLen, 1.0);
    }

    float invRegularHalfLen = rsqrt(max(1.0e-5, 2.0 * adjustedVoL + 2.0));
    float regularHalfN = (adjustedNoLForHalf + planeNoV) * invRegularHalfLen;
    float regularHalfT = (tangentView + tangentLight) * invRegularHalfLen;
    float regularHalfB = (bitangentL + bitangentV) * invRegularHalfLen;

    float noVAbs = saturate(max(1.0e-5, abs(planeNoV)));
    voH = max(1.0e-5, voH);

    float f0Mask = saturate(-strandDotLight);
    float rim = exp2(log2(max(0.0, 1.0 - f0Mask * f0Mask)) * 24.0);

    float hairF0 = 0.0465206 - wetnessOrFog * 0.0401335;
    float fresnel = hairF0 + Pow5(1.0 - voH) * (min(2.32603 - wetnessOrFog * 2.00668, 1.0) - hairF0);
    float energy = saturate(1.0 - hairF0);

    float rough2 = roughness * roughness;
    float rough4 = rough2 * rough2;
    float longitudinalV = sqrt(Pow2(tangentView * rough2 * 0.55) + Pow2(bitangentV * rough2 * 1.45) + Pow2(noVAbs));
    float longitudinalL = sqrt(Pow2(tangentLight * rough2 * 0.55) + Pow2(bitangentL * rough2 * 1.45) + Pow2(planeNoL));
    float longitudinal = 0.5 / (longitudinalV * planeNoL + longitudinalL * noVAbs);

    float primaryDenom = Pow2(areaHalfT) * 2.63636 + Pow2(areaHalfB) * 0.37931 + Pow2(areaHalfN) * rough4 * 0.7975;

    float secondaryDenom0 = Pow2(regularHalfT) * 2.63636 + Pow2(regularHalfB) * 0.37931 + Pow2(regularHalfN) * 0.199375;
    float secondaryDenom1 = Pow2(regularHalfT) * 2.63636 + Pow2(regularHalfB) * 0.37931 + Pow2(regularHalfN) * 0.7975;
    float dSecondary0 = 0.063463 / max(1.0e-8, secondaryDenom0 * secondaryDenom0);
    float dSecondary1 = 0.253852 / max(1.0e-8, secondaryDenom1 * secondaryDenom1);

    float areaNorm = hasSourceAngle ? rough4 / (sourceSin * 0.25 * (sourceSin + rough2 * 3.0) + rough4) : 1.0;

    float strandScatter = exp2(-12.0 * strandDotLight * strandDotLight);
    float azimuth = saturate((normalDotPlane + 1.0) * 0.392699);
    float strandSinSq = 1.0 - tangentLight * tangentLight;
    float colorExponent = rsqrt(max(0.0625, strandSinSq));

	float3 coloredPrimary = exp2(log2(max(gbufferData.ShadingDiffuseColor, float3(1.0e-4, 1.0e-4, 1.0e-4))) * colorExponent);
    float primaryLumaScale = dot(gbufferData.ShadingDiffuseColor, float3(0.2126, 0.7152, 0.0722)) / max(0.0001, dot(coloredPrimary, float3(0.2126, 0.7152, 0.0722)));

    float primarySpec = rough4 * 0.253852 * planeNoL * rim * longitudinal * (1.0 / max(1.0e-8, primaryDenom * primaryDenom)) * fresnel * areaNorm * azimuth;

    float secondaryDWithoutScatter = dSecondary1 - 0.5 * strandScatter * dSecondary1;
    float secondaryBRDF = lerp(secondaryDWithoutScatter, dSecondary0, 0.15) * azimuth;
    float coloredDiffuseScalar = rim * planeNoL * energy * secondaryBRDF;

    float adjustedVoLForTransmission = adjustedVoL;
    float backscatterBase = max(0.0, adjustedVoLForTransmission * 1.8 + 1.81);
    float backscatterShape = (Pow2(adjustedVoLForTransmission) + 1.0) * 0.00807103 * exp2(log2(backscatterBase) * -1.5);
    float transmissionPhase = MATH_PI_INV4 + Pow2(strandSinSq) * (backscatterShape - MATH_PI_INV4);
    float transmissionScalar = rim * 0.425 * energy * strandScatter * transmissionPhase;

	float3 secondaryColor = exp2(log2(max(gbufferData.ShadingDiffuseColor, float3(1.0e-4, 1.0e-4, 1.0e-4))) * (0.5 * colorExponent));
    float secondaryLumaScale = dot(gbufferData.ShadingDiffuseColor, float3(0.2126, 0.7152, 0.0722)) / max(0.0001, dot(secondaryColor, float3(0.2126, 0.7152, 0.0722)));

    #if defined(GLOBAL_SHADING_MICRO_SHADOWS_HAIR)
        float microShadow = Uncharted4_MicroShadowing(gbufferData.MaterialAO, planeNoL, GLOBAL_SHADING_MICRO_SHADOWS_STRENGTH);
    #else
        #if defined(SHADING_ORIGINAL_MICRO_SHADOW_HALO_FIX)
            float microShadow = gbufferData.MaterialAO;
        #else
            float microShadow = ComputeMicroShadow(gbufferData.ScreenAO, gbufferData.MaterialAO);
        #endif
	#endif

    float halfWrappedNoL = planeNoL * 0.5 + 0.5;
    float roughMask = saturate(roughness * 3.5 - 0.5);
    float roughWeight = saturate(1.0 - Pow5(1.0 - roughMask));
    float specOcclusionDenom = max(0.001, Pow4(1.0 - saturate(baseNoV)) * sqrt(max(0.0, 1.0 - microShadow)) * roughWeight);
    float specVisibilitySq = Pow2(saturate(halfWrappedNoL / specOcclusionDenom));
    float diffuseVisibilitySq = Pow2(saturate(halfWrappedNoL / max(0.001, sqrt(max(0.0, 1.0 - microShadow)))));

    float specShadow = min(pixelVectors.ShadowedLightAttenuation, specVisibilitySq);
    float diffuseShadow = min(pixelVectors.ShadowedLightAttenuation, diffuseVisibilitySq);
    float transmissionShadow = min(pixelVectors.ShadowedLightAttenuation, diffuseVisibilitySq * diffuseVisibilitySq);

    specShadow *= pixelVectors.ContactShadow;
    diffuseShadow *= pixelVectors.ContactShadow;
    //transmissionShadow *= pixelVectors.ContactShadow; //transmission should recieve no contact shadowing

	float3 specular = primarySpec * invDistSq * specShadow;
    float3 diffuse = coloredDiffuseScalar * invDistSq * coloredPrimary * primaryLumaScale * diffuseShadow;
    float3 extra = transmissionScalar * invDistSq * secondaryColor * secondaryLumaScale * transmissionShadow;
    return MakeTerms(diffuse, specular, extra);
}

//||||||||||||||||||||||||||||||| SHADING - CLOTH |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING - CLOTH |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING - CLOTH |||||||||||||||||||||||||||||||

LightingTerms ShadeCloth(
    GBufferData gbufferData, 
    PixelVectors pixelVectors, 
    DeferredLight light,
    float wetnessOrFog)
{
    float roughness = max(0.5, gbufferData.Roughness);
    float distSq = max(0.0001, max(1.0, pixelVectors.LightDistanceSq));
    float invDistSq = rcp(distSq);
    FAreaLobe lobe = BuildAreaLobe(gbufferData.WorldNormal, pixelVectors.CameraVector, pixelVectors.LightVector, pixelVectors.LightDistanceSq, roughness, light.SourceRadius);

    float noVAbs = max(1.0e-5, lobe.NoVAbs);
    float voH = max(1.0e-5, lobe.VoH);
    float a = roughness * roughness;
    float a2 = a * a;
    float areaNorm = lobe.HasSourceAngle ? a2 / (lobe.SourceSin * 0.25 * (lobe.SourceSin + a * 3.0) + a2) : 1.0;

    float dDenom = lobe.NoH * lobe.NoH * (a2 - 1.0) + 1.0;
    float ggxD = a2 * MATH_PI_INV / (dDenom * dDenom);
    float clothD = ((rcp(a2) + 1.0) * MATH_PI_INV) * exp2(log2(max(0.0078125, 1.0 - lobe.NoH * lobe.NoH)) * rcp(a2));
    float mixedD = clothD + 0.5 * noVAbs * (ggxD - clothD);
    float vis = 0.25 / (noVAbs + lobe.NoL - noVAbs * lobe.NoL);

    float clothF0 = 0.0672154 - wetnessOrFog * 0.0528935;
    float fresnel = clothF0 + Pow5(1.0 - voH) * (min(3.36077 - wetnessOrFog * 2.64467, 1.0) - clothF0);
    float clothEnergy = saturate(1.0 - clothF0);

    float specScalar = mixedD * areaNorm * vis * fresnel;
	float3 sheenDiffuse = specScalar + gbufferData.ShadingDiffuseColor * (1.0 - gbufferData.CustomData.x) * (clothEnergy * mixedD);
    float lambert = clothEnergy * MATH_PI_INV;

    #if defined(GLOBAL_SHADING_MICRO_SHADOWS)
        float unchartedMicroShadow = Uncharted4_MicroShadowing(gbufferData.MaterialAO, lobe.NoL, GLOBAL_SHADING_MICRO_SHADOWS_STRENGTH);

        //quick fix for stupid red and caith looking too damn dark
        unchartedMicroShadow = lerp(1.0f, unchartedMicroShadow, GLOBAL_SHADING_CAIT_RED_CONTACT_MICRO_SHADOW_CONTRIBUTION_FIX);

		float specShadow = unchartedMicroShadow * pixelVectors.ShadowedLightAttenuation;
		float diffuseShadow = unchartedMicroShadow * pixelVectors.ShadowedLightAttenuation;
    #else
        #if defined(SHADING_ORIGINAL_MICRO_SHADOW_HALO_FIX)
            float microShadow = gbufferData.MaterialAO;
        #else
    		float microShadow = ComputeMicroShadow(gbufferData.ScreenAO, gbufferData.MaterialAO);
        #endif

		float specShadow = SpecularMicroShadow(lobe.NoL, noVAbs, gbufferData.Roughness, microShadow, pixelVectors.ShadowedLightAttenuation);
		float diffuseShadow = DiffuseMicroShadow(lobe.NoL, microShadow, pixelVectors.ShadowedLightAttenuation);
    #endif

    specShadow *= pixelVectors.ContactShadow;
    diffuseShadow *= pixelVectors.ContactShadow;
    //transmissionShadow *= pixelVectors.ContactShadow; //transmission should recieve no contact shadowing

    float3 specular = lobe.NoL * invDistSq * sheenDiffuse * specShadow;
    float3 diffuse = gbufferData.ShadingDiffuseColor * gbufferData.CustomData.x * invDistSq * lobe.NoL * lambert * diffuseShadow;
	return MakeTerms(diffuse, specular, float3(0, 0, 0));
}

//||||||||||||||||||||||||||||||| CONTACT SHADOW RELEVANCE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONTACT SHADOW RELEVANCE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONTACT SHADOW RELEVANCE |||||||||||||||||||||||||||||||
//optimization: false when every term that a contact shadow scales is already zero, so the ray march can be skipped without changing the pixel.
//that is any surface facing away from the light whose diffuse and specular are both proportional to N dot L.
//eye and hair wrap the light around the surface, and default lit transmission is scaled by the contact shadow too.
bool ContactShadowAffectsShading(GBufferData gbufferData, PixelVectors pixelVectors, DeferredLight light)
{
    if (gbufferData.ShadingModelID == SHADINGMODELID_EYE || gbufferData.ShadingModelID == SHADINGMODELID_HAIR)
        return true;

    if (gbufferData.ShadingModelID == SHADINGMODELID_DEFAULT_LIT && gbufferData.CustomData.z > 0.0f)
        return true;

    //the same N dot L that BuildAreaLobe produces, including the wrap from a light source radius.
    float inverseDistanceSquared = rcp(max(0.0001, max(1.0, pixelVectors.LightDistanceSq)));
    return ApplySourceRadiusToNdotL(dot(gbufferData.WorldNormal, pixelVectors.LightVector), light.SourceRadius, inverseDistanceSquared) > 0.0f;
}

//||||||||||||||||||||||||||||||| SHADING MAIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING MAIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHADING MAIN |||||||||||||||||||||||||||||||

LightingTerms ShadeMaterial(
    GBufferData gbufferData, 
    PixelVectors pixelVectors, 
    DeferredLight light,
    Texture2D<float4> ThinFilmTableTexture,
	SamplerState BilinearClampedSampler,
    float View_WetnessIntensity,
    float View_FogContextMediumIOR)
{
    float wetnessEnabled = (View_WetnessIntensity > 0.0) ? 1.0 : 0.0;
    float fogMediumEnabled = (View_FogContextMediumIOR > 1.0) ? 1.0 : 0.0;
    float wetnessOrFog = saturate(gbufferData.WetnessOrIOR * wetnessEnabled + fogMediumEnabled);

    switch (gbufferData.ShadingModelID)
    {
        case SHADINGMODELID_DEFAULT_LIT:
            #if defined(EXPERIMENTAL_FOLIAGE_SHADING)
                if(IsFoliage(gbufferData))
                    return ShadeFoliage(gbufferData, pixelVectors, light, ThinFilmTableTexture, BilinearClampedSampler);
                else
                    return ShadeDefaultLit(gbufferData, pixelVectors, light, ThinFilmTableTexture, BilinearClampedSampler);
            #else
                return ShadeDefaultLit(gbufferData, pixelVectors, light, ThinFilmTableTexture, BilinearClampedSampler);
            #endif
        case SHADINGMODELID_SUBSURFACE_PROFILE:
            return ShadeSubsurfaceProfile(gbufferData, pixelVectors, light, ThinFilmTableTexture, BilinearClampedSampler);
        case SHADINGMODELID_PREINTEGRATED_SKIN:
            return ShadePreintegratedSkin(gbufferData, pixelVectors, light, wetnessOrFog);
        case SHADINGMODELID_EYE:
            return ShadeEye(gbufferData, pixelVectors, light, wetnessOrFog);
        case SHADINGMODELID_HAIR:
            return ShadeHair(gbufferData, pixelVectors, light, wetnessOrFog);
        case SHADINGMODELID_CLOTH:
            return ShadeCloth(gbufferData, pixelVectors, light, wetnessOrFog);
        default:
			return (LightingTerms)0;
    }
}

#endif //LIBRARY_FF7_REBIRTH_SHADING