//Library_FF7Rebirth_GBuffer.hlsl

#include "LibraryMath.hlsl"

//include guard
#ifndef LIBRARY_FF7REBIRTH_GBUFFER
//[NO CONFIG]
#define LIBRARY_FF7REBIRTH_GBUFFER

//||||||||||||||||||||||||||||||| CONSTANTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONSTANTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONSTANTS |||||||||||||||||||||||||||||||
//DONT TOUCH THESE IF YOU DON'T KNOW WHAT YOU ARE DOING!!!

//these help tell us what KIND of shading to do for a material
static const int SHADINGMODELID_UNLIT              = 0;
static const int SHADINGMODELID_DEFAULT_LIT        = 1;
//static const int SHADINGMODELID_SUBSURFACE       = 2; //UNUSED BY THE GAME
static const int SHADINGMODELID_PREINTEGRATED_SKIN = 3;
//static const int SHADINGMODELID_CLEAR_COAT       = 4; //UNUSED BY THE GAME
static const int SHADINGMODELID_SUBSURFACE_PROFILE = 5;
//static const int SHADINGMODELID_TWOSIDED_FOLIAGE = 6; //UNUSED BY THE GAME
static const int SHADINGMODELID_HAIR               = 7;
static const int SHADINGMODELID_CLOTH              = 8;
static const int SHADINGMODELID_EYE                = 9;
//static const int SHADINGMODELID_NUM              = 10; //UNUSED BY THE GAME
//static const int SHADINGMODELID_MASK             = 0xF; //UNUSED BY THE GAME

//||||||||||||||||||||||||||||||| STRUCTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STRUCTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STRUCTS |||||||||||||||||||||||||||||||

struct GBufferData
{
    float4 GBufferA; //R10G10B10A2_UNORM (no mips)
    float4 GBufferB; //B8G8R8A8_UNORM (no mips)
    float4 GBufferC; //B8G8R8A8_SRGB (no mips)
    float4 GBufferD; //B8G8R8A8_UNORM (no mips)
    float4 GBufferE; //B8G8R8A8_UNORM (no mips)
    float  DeviceDepth; //D32S8_TYPELESS (no mips)
    float  ScreenAO; //R8_UNORM (no mips)

    float3 WorldNormal;
    float3 SecondaryNormalOrTangent;
    float3 BaseColor; //Same value as GBufferC.rgb after any debug override.
    float  Metallic;
    float  Specular; //Currently never assigned by SampleGBuffers; remains 0 from initialization.
    float  Roughness;
    float  MaterialAO;
    float4 CustomData; //Same value as GBufferD.
    int    ShadingModelID;
    float  WetnessOrIOR; 

    float3 DiffuseColor;
    float3 SpecularColor; //Same value as F0 after the wetness/IOR adjustment.
    float3 ShadingDiffuseColor;
    float  EyeMetallic;
    float  EyeRoughness;
    float  EyeAO;

    //Extra stuff to figure out
    uint PackedFlags;
    float3 F0; //Same value as SpecularColor after the wetness/IOR adjustment.
    float3 EnergyColor;
    float Medium;
};

//||||||||||||||||||||||||||||||| FUNCTIONS HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FUNCTIONS HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FUNCTIONS HELPERS |||||||||||||||||||||||||||||||

float3 DecodeGBufferNormal(float3 encodedGBufferNormal)
{
    return normalize(encodedGBufferNormal * 2.0f - 1.0f);
    //return SafeNormalize(encodedGBufferNormal * 2.0f - 1.0f);

    //IMPORTANT NOTE: THIS IS FALSE, TURNS OUT WE NEED TO NORMALIZE... WHY? because the normals have DITHERING!!!!!!!!!!!!!!! ARGHHHHHHHHHH
    //NOTE: I don't think normalize is necessary because everything should already be in range
    //normal render target is unorm which means it's range is 0..1
	//return encodedGBufferNormal * 2.0f - 1.0f;
}

uint DecodeShadingModelID(float encodedGBufferE)
{
    //return (uint)round(saturate(encodedGBufferE) * 255.0f) & 0x0fu;
    return (uint)round(saturate(encodedGBufferE) * 255.0f) & 15u;
}

float3 ApplyMediumToSpecular(float3 specularColor, float medium)
{
    float3 shifted = pow(max((specularColor - 0.02f) * (1.0f / 0.98f), 0.0f), 1.4f);
    return lerp(specularColor, shifted, medium);
}

//CUSTOM
bool IsFoliage(GBufferData gbufferData)
{
    //NOTE: by default the game does not discriminate foliage materials in shading, it's all treated as default lit generally
    //now this is a custom attempt at using the data already given to us by the engine, to more properly discriminate between foliage materials
    //this does not cover all of the actual foliage materials (mostly seems to cover grass/flowers/ivy, but no trees or leaves so mostly ground stuff)
    //but this gives us a decent chunk of it, the color picked value comes from the blue channel of GBufferD and is 0.34902
    //GBufferD is B8G8R8A8_TYPELESS (no mips)
    const float foliageMask = 89.0 / 255.0; //direct constant gives us 0.34902

    //discriminate as the custom data channel also has differing data depending on shading model ID
    //but as I mentioned earlier most foliage in the game appears to be drawn using the default lit shading model
    //so using that + the foliage mask gets us a reasonably good discriminator for some foliage materials
    //return (gbufferData.GBufferD.b == foliageMask) && (gbufferData.ShadingModelID == SHADINGMODELID_DEFAULT_LIT);
    return (gbufferData.GBufferD.b > 0.0f) && (gbufferData.ShadingModelID == SHADINGMODELID_DEFAULT_LIT);
}

//||||||||||||||||||||||||||||||| FUNCTIONS MAIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FUNCTIONS MAIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FUNCTIONS MAIN |||||||||||||||||||||||||||||||

//everything derived from metallic (diffuse color, F0 with the game's medium/wetness, energy and shading diffuse).
//SampleGBuffers calls it after decoding; call it again after changing Metallic so the derived terms follow.
void UpdateGBufferMetallicTerms(inout GBufferData gbufferData)
{
    bool isEye = (gbufferData.ShadingModelID == SHADINGMODELID_EYE);
    float packedSpecular = saturate(gbufferData.GBufferA.a);
    float specularScalar = clamp(packedSpecular < 0.666667f ? packedSpecular * 0.06f : packedSpecular * 0.36f - 0.2f, 0.0f, 0.16f);

    gbufferData.DiffuseColor = (1.0f - gbufferData.Metallic) * gbufferData.BaseColor;
    gbufferData.F0 = lerp(specularScalar.xxx, gbufferData.BaseColor, gbufferData.Metallic);
    gbufferData.F0 = ApplyMediumToSpecular(gbufferData.F0, gbufferData.Medium);
    gbufferData.SpecularColor = gbufferData.F0;
    gbufferData.EnergyColor = gbufferData.F0 * 0.45f + gbufferData.DiffuseColor;

    bool usesScalarDiffuse =
        isEye ||
        (gbufferData.ShadingModelID == SHADINGMODELID_SUBSURFACE_PROFILE) ||
        (gbufferData.ShadingModelID == SHADINGMODELID_PREINTEGRATED_SKIN);

    if(usesScalarDiffuse)
        gbufferData.ShadingDiffuseColor = 1.0f - gbufferData.Metallic;
    else
        gbufferData.ShadingDiffuseColor = gbufferData.DiffuseColor;
}

//storm wetness: a metallic offset that raises reflectivity (and, like a water film, darkens the diffuse a little).
//skin, hair and eyes keep their material.
void ApplyStormWetMetallic(inout GBufferData gbufferData, float wetness, float metallicOffset)
{
    if (wetness <= 0.0 || metallicOffset <= 0.0)
        return;

    if (gbufferData.ShadingModelID == SHADINGMODELID_EYE || gbufferData.ShadingModelID == SHADINGMODELID_HAIR ||
        gbufferData.ShadingModelID == SHADINGMODELID_PREINTEGRATED_SKIN || gbufferData.ShadingModelID == SHADINGMODELID_SUBSURFACE_PROFILE)
        return;

    gbufferData.Metallic = saturate(gbufferData.Metallic + saturate(metallicOffset) * saturate(wetness));
    UpdateGBufferMetallicTerms(gbufferData);
}

GBufferData SampleGBuffers(
    int2 vector_uvInt,
    Texture2D<float4> GBufferATexture,
    Texture2D<float4> GBufferBTexture,
    Texture2D<float4> GBufferCTexture,
    Texture2D<float4> GBufferDTexture,
    Texture2D<float4> GBufferETexture,
    Texture2D<float4> SceneDepthTexture,
    Texture2D<float4> ScreenSpaceAOTexture,
    float View_WetnessIntensity,
    float View_FogContextMediumIOR)
{
    GBufferData gbufferData = (GBufferData)0;

    int3 sampleLocation = int3(vector_uvInt, 0);

    //R10G10B10A2_UNORM (no mips)
    gbufferData.GBufferA    = GBufferATexture.Load(sampleLocation);

    //B8G8R8A8_TYPELESS (no mips)
    gbufferData.GBufferB    = GBufferBTexture.Load(sampleLocation);

    //B8G8R8A8_TYPELESS (no mips)
    gbufferData.GBufferC    = GBufferCTexture.Load(sampleLocation);

    //B8G8R8A8_TYPELESS (no mips)
    gbufferData.GBufferD    = GBufferDTexture.Load(sampleLocation);

    //B8G8R8A8_TYPELESS (no mips)
    gbufferData.GBufferE    = GBufferETexture.Load(sampleLocation);

    //D32S8_TYPELESS (no mips)
    gbufferData.DeviceDepth = SceneDepthTexture.Load(sampleLocation).r;

    //R8_UNORM (no mips)
    gbufferData.ScreenAO    = ScreenSpaceAOTexture.Load(sampleLocation).r;

    #if defined(GLOBAL_DEBUG_WHITE_ALBEDO)
        gbufferData.GBufferC.rgb = float3(1, 1, 1);
    #endif

    gbufferData.PackedFlags = (uint)round(gbufferData.GBufferB.a * 255.0f);
    gbufferData.ShadingModelID = (int)(gbufferData.PackedFlags & 15u);

    uint outputMaskHighNibble = ((uint)round(saturate(gbufferData.GBufferE.a) * 255.0f) >> 4u) & 15u;
    gbufferData.WetnessOrIOR = (float)outputMaskHighNibble * 0.066667; //(1.0f / 15.0f)

    bool isEye = (gbufferData.ShadingModelID == SHADINGMODELID_EYE);

    gbufferData.WorldNormal = DecodeGBufferNormal(gbufferData.GBufferA.rgb);
    gbufferData.SecondaryNormalOrTangent = DecodeGBufferNormal(gbufferData.GBufferE.rgb);
    gbufferData.BaseColor  = gbufferData.GBufferC.rgb;
    gbufferData.CustomData = gbufferData.GBufferD;
    gbufferData.Roughness  = gbufferData.GBufferB.b;

    gbufferData.Metallic     = isEye ? 0.0f : gbufferData.GBufferB.r;
    gbufferData.MaterialAO   = isEye ? 1.0f : gbufferData.GBufferC.a;
    gbufferData.EyeMetallic  = isEye ? gbufferData.GBufferB.r : 0.0f;
    gbufferData.EyeRoughness = isEye ? gbufferData.GBufferB.g : 0.0f;
    gbufferData.EyeAO        = isEye ? gbufferData.GBufferC.a : 0.0f;

    #if defined(GLOBAL_DEBUG_ROUGHNESS_OVERRIDE)
        gbufferData.Roughness = GLOBAL_DEBUG_ROUGHNESS_OVERRIDE_VALUE;
    #endif

    #if defined(GLOBAL_DEBUG_METALLIC_OVERRIDE)
        gbufferData.Metallic = GLOBAL_DEBUG_METALLIC_OVERRIDE_VALUE;
    #endif

    gbufferData.Medium = saturate(gbufferData.WetnessOrIOR * (View_WetnessIntensity > 0.0f ? 1.0f : 0.0f) + (View_FogContextMediumIOR > 1.0f ? 1.0f : 0.0f));
    UpdateGBufferMetallicTerms(gbufferData);

    return gbufferData;
}

GBufferData SampleGBuffers(
    int2 vector_uvInt,
    Texture2D<float4> GBufferATexture,
    Texture2D<float4> GBufferBTexture,
    Texture2D<float4> GBufferCTexture,
    Texture2D<float4> GBufferDTexture,
    Texture2D<float4> GBufferETexture,
    Texture2D<float4> SceneDepthTexture,
    float View_WetnessIntensity,
    float View_FogContextMediumIOR)
{
    GBufferData gbufferData = (GBufferData)0;

    int3 sampleLocation = int3(vector_uvInt, 0);

    //R10G10B10A2_UNORM (no mips)
    gbufferData.GBufferA    = GBufferATexture.Load(sampleLocation);

    //B8G8R8A8_TYPELESS (no mips)
    gbufferData.GBufferB    = GBufferBTexture.Load(sampleLocation);

    //B8G8R8A8_TYPELESS (no mips)
    gbufferData.GBufferC    = GBufferCTexture.Load(sampleLocation);

    //B8G8R8A8_TYPELESS (no mips)
    gbufferData.GBufferD    = GBufferDTexture.Load(sampleLocation);

    //B8G8R8A8_TYPELESS (no mips)
    gbufferData.GBufferE    = GBufferETexture.Load(sampleLocation);

    //D32S8_TYPELESS (no mips)
    gbufferData.DeviceDepth = SceneDepthTexture.Load(sampleLocation).r;

    //R8_UNORM (no mips)
    gbufferData.ScreenAO    = 1.0f;

    #if defined(GLOBAL_DEBUG_WHITE_ALBEDO)
        gbufferData.GBufferC.rgb = float3(1, 1, 1);
    #endif

    gbufferData.PackedFlags = (uint)round(gbufferData.GBufferB.a * 255.0f);
    gbufferData.ShadingModelID = (int)(gbufferData.PackedFlags & 15u);

    uint outputMaskHighNibble = ((uint)round(saturate(gbufferData.GBufferE.a) * 255.0f) >> 4u) & 15u;
    gbufferData.WetnessOrIOR = (float)outputMaskHighNibble * 0.066667; //(1.0f / 15.0f)

    bool isEye = (gbufferData.ShadingModelID == SHADINGMODELID_EYE);

    gbufferData.WorldNormal = DecodeGBufferNormal(gbufferData.GBufferA.rgb);
    gbufferData.SecondaryNormalOrTangent = DecodeGBufferNormal(gbufferData.GBufferE.rgb);
    gbufferData.BaseColor  = gbufferData.GBufferC.rgb;
    gbufferData.CustomData = gbufferData.GBufferD;
    gbufferData.Roughness  = gbufferData.GBufferB.b;

    gbufferData.Metallic     = isEye ? 0.0f : gbufferData.GBufferB.r;
    gbufferData.MaterialAO   = isEye ? 1.0f : gbufferData.GBufferC.a;
    gbufferData.EyeMetallic  = isEye ? gbufferData.GBufferB.r : 0.0f;
    gbufferData.EyeRoughness = isEye ? gbufferData.GBufferB.g : 0.0f;
    gbufferData.EyeAO        = isEye ? gbufferData.GBufferC.a : 0.0f;

    #if defined(GLOBAL_DEBUG_ROUGHNESS_OVERRIDE)
        gbufferData.Roughness = GLOBAL_DEBUG_ROUGHNESS_OVERRIDE_VALUE;
    #endif

    #if defined(GLOBAL_DEBUG_METALLIC_OVERRIDE)
        gbufferData.Metallic = GLOBAL_DEBUG_METALLIC_OVERRIDE_VALUE;
    #endif

    gbufferData.Medium = saturate(gbufferData.WetnessOrIOR * (View_WetnessIntensity > 0.0f ? 1.0f : 0.0f) + (View_FogContextMediumIOR > 1.0f ? 1.0f : 0.0f));
    UpdateGBufferMetallicTerms(gbufferData);

    return gbufferData;
}

#endif //LIBRARY_FF7REBIRTH_GBUFFER