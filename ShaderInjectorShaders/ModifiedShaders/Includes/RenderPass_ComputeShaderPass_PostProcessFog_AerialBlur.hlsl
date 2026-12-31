#include "ShaderIncludes.hlsl"
#include "LibraryDynamicSkyAerialSettings.hlsl"

//separable, depth-only bilateral blur of the low-resolution inner atmosphere (one axis per pass; the pass wrapper
//defines AERIAL_BLUR_AXIS). runs after the temporal pass, so its history stays unblurred.
//  layers 0..3 (sky air prefixes): blurred among sky texels (geometry texels only matter without game fog contexts).
//  layer 4 (light shafts, rain lighting): blurred among texels of similar depth.
//  layer 5 (rain slices): depends only on the view direction, so it is blurred with spatial weights alone.
//the alpha guides (frame tag, game time, view depth, geometry coverage and cloud topology) are copied untouched.

Texture2DArray<float4> InputAerialScattering : register(t0, space0);
Texture2DArray<float4> InputAerialTransmittance : register(t1, space0);
RWTexture2DArray<float4> OutputAerialScattering : register(u0, space0);
RWTexture2DArray<float4> OutputAerialTransmittance : register(u1, space0);

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b0, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

#ifndef AERIAL_BLUR_AXIS
//[NO CONFIG]
#define AERIAL_BLUR_AXIS int2(1, 0)
#endif

//[NO CONFIG]
#define AERIAL_BLUR_MAX_RADIUS 8

float GetAerialBlurDepthWeight(float centerDepthKm, float tapDepthKm)
{
    //sky only blends with sky, surfaces only with surfaces of similar depth.
    if ((centerDepthKm == 0.0) != (tapDepthKm == 0.0))
        return 0.0;

    if (centerDepthKm == 0.0)
        return 1.0;

    float relativeDifference = abs(tapDepthKm - centerDepthKm) / max(centerDepthKm, 1.0e-6);
    return exp(-relativeDifference / max(AERIAL_PERSPECTIVE_BLUR_DEPTH_TOLERANCE, 1.0e-4));
}

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadID : SV_DispatchThreadID)
{
    uint width;
    uint height;
    uint scatteringLayers;
    InputAerialScattering.GetDimensions(width, height, scatteringLayers);

    uint outputWidth;
    uint outputHeight;
    uint outputLayers;
    OutputAerialScattering.GetDimensions(outputWidth, outputHeight, outputLayers);

    if (any(dispatchThreadID.xy >= uint2(outputWidth, outputHeight)))
        return;

    int2 centerPixel = int2(min(dispatchThreadID.xy, uint2(width, height) - 1));
    int2 maximumPixel = int2(width, height) - 1;
    uint layerCount = min(scatteringLayers, outputLayers);
    float4 centerTransmittance[4];
    float4 centerScattering[4];

    [unroll]
    for (int layerIndex = 0; layerIndex < 4; layerIndex++)
    {
        centerScattering[layerIndex] = InputAerialScattering.Load(int4(centerPixel, layerIndex, 0));
        centerTransmittance[layerIndex] = InputAerialTransmittance.Load(int4(centerPixel, layerIndex, 0));
    }

    float centerDepthKm = centerTransmittance[2].a;

    //with game fog contexts the air prefixes of surfaces are never read: copy them instead of filtering.
    bool blurPrefixes = true;

#if defined(ENABLE_INNER_ATMOSTPHERE) && defined(ENABLE_AERIAL_GAME_FOG_CONTEXTS)
    blurPrefixes = centerDepthKm == 0.0;
#endif

    int radius = clamp(AERIAL_PERSPECTIVE_BLUR_RADIUS, 0, AERIAL_BLUR_MAX_RADIUS);
    float sigma = max((float)radius * 0.5, 0.5);

    float4 prefixScattering[4] = { (float4)0.0, (float4)0.0, (float4)0.0, (float4)0.0 };
    float3 prefixTransmittance[4] = { (float3)0.0, (float3)0.0, (float3)0.0, (float3)0.0 };
    float4 shaftSum = 0.0;
    float4 sliceSum = 0.0;
    float depthWeightSum = 0.0;
    float spatialWeightSum = 0.0;

    [loop]
    for (int tap = -radius; tap <= radius; tap++)
    {
        int2 tapPixel = clamp(centerPixel + AERIAL_BLUR_AXIS * tap, int2(0, 0), maximumPixel);
        float spatialWeight = exp(-0.5 * ((float)tap * (float)tap) / (sigma * sigma));
        float tapDepthKm = InputAerialTransmittance.Load(int4(tapPixel, 2, 0)).a;
        float depthWeight = spatialWeight * GetAerialBlurDepthWeight(centerDepthKm, tapDepthKm);

        if (depthWeight > 0.0)
        {
            if (blurPrefixes)
            {
                [unroll]
                for (int prefixIndex = 0; prefixIndex < 4; prefixIndex++)
                {
                    prefixScattering[prefixIndex] += InputAerialScattering.Load(int4(tapPixel, prefixIndex, 0)) * depthWeight;
                    prefixTransmittance[prefixIndex] += InputAerialTransmittance.Load(int4(tapPixel, prefixIndex, 0)).rgb * depthWeight;
                }
            }

            if (layerCount > AERIAL_LIGHT_SHAFT_LAYER)
                shaftSum += InputAerialScattering.Load(int4(tapPixel, AERIAL_LIGHT_SHAFT_LAYER, 0)) * depthWeight;

            depthWeightSum += depthWeight;
        }

        if (layerCount > AERIAL_RAIN_SLICE_LAYER)
            sliceSum += InputAerialScattering.Load(int4(tapPixel, AERIAL_RAIN_SLICE_LAYER, 0)) * spatialWeight;

        spatialWeightSum += spatialWeight;
    }

    //the center tap always has weight, so the sums are never empty.
    float inverseDepthWeight = 1.0 / max(depthWeightSum, 1.0e-20);

    [unroll]
    for (int prefixIndex = 0; prefixIndex < 4; prefixIndex++)
    {
        float4 scattering = centerScattering[prefixIndex];
        float3 transmittance = centerTransmittance[prefixIndex].rgb;

        if (blurPrefixes)
        {
            scattering = prefixScattering[prefixIndex] * inverseDepthWeight;
            transmittance = prefixTransmittance[prefixIndex] * inverseDepthWeight;
        }

        //layer 3 alpha is the cloud-shell topology id, not radiance.
        if (prefixIndex == 3)
            scattering.a = centerScattering[3].a;

        OutputAerialScattering[uint3(dispatchThreadID.xy, prefixIndex)] = scattering;
        OutputAerialTransmittance[uint3(dispatchThreadID.xy, prefixIndex)] = float4(transmittance, centerTransmittance[prefixIndex].a);
    }

    if (outputLayers > AERIAL_LIGHT_SHAFT_LAYER)
        OutputAerialScattering[uint3(dispatchThreadID.xy, AERIAL_LIGHT_SHAFT_LAYER)] = layerCount > AERIAL_LIGHT_SHAFT_LAYER ? shaftSum * inverseDepthWeight : float4(1.0, 1.0, 1.0, 0.0);

    if (outputLayers > AERIAL_RAIN_SLICE_LAYER)
        OutputAerialScattering[uint3(dispatchThreadID.xy, AERIAL_RAIN_SLICE_LAYER)] = layerCount > AERIAL_RAIN_SLICE_LAYER ? sliceSum / max(spatialWeightSum, 1.0e-20) : float4(0.0, 0.0, 0.0, 0.0);
}
