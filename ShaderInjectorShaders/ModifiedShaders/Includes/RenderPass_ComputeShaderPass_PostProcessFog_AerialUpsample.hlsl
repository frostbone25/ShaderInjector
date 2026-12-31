#include "ShaderIncludes.hlsl"
#include "LibraryDynamicSkyAerialSettings.hlsl"

SamplerState View_SharedBilinearClampedSampler : register(s0, space0);
Texture2DArray<float4> InputAerialScattering : register(t0, space0);
Texture2DArray<float4> InputAerialTransmittance : register(t1, space0);
Texture2D<float> AerialSceneDepth : register(t8, space0);
RWTexture2DArray<float4> OutputAerialScattering : register(u0, space0);
RWTexture2DArray<float4> OutputAerialTransmittance : register(u1, space0);

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b0, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

//[NO CONFIG]
#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//light-shaft visibility and rain from layer 4: four depth-weighted taps, so they stay on their own side of
//silhouettes. returns "no shadow, no rain" when the low-resolution targets have no shaft layer yet.
float4 SampleAerialLightShaftVisibility(float2 viewUV, float highViewDepthCm)
{
    float4 visibility = float4(1.0, 1.0, 1.0, 0.0);

#if defined(ENABLE_AERIAL_LIGHT_SHAFTS)
    uint sourceWidth;
    uint sourceHeight;
    uint sourceLayers;
    InputAerialScattering.GetDimensions(sourceWidth, sourceHeight, sourceLayers);

    if (sourceLayers <= AERIAL_LIGHT_SHAFT_LAYER)
        return visibility;

    float2 sourcePosition = viewUV * float2(sourceWidth, sourceHeight) - 0.5;
    int2 sourceCorner = int2(floor(sourcePosition));
    float2 sourceFraction = frac(sourcePosition);
    float4 visibilitySum = float4(0.0, 0.0, 0.0, 0.0);
    float weightSum = 0.0;

    [unroll]
    for (int tapIndex = 0; tapIndex < 4; tapIndex++)
    {
        int2 tapOffset = int2(tapIndex & 1, tapIndex >> 1);
        int2 tapPixel = clamp(sourceCorner + tapOffset, int2(0, 0), int2(sourceWidth, sourceHeight) - 1);
        float tapDepthCm = InputAerialTransmittance.Load(int4(tapPixel, 2, 0)).a * 1.0e5;
        float bilinearWeight = lerp(1.0 - sourceFraction.x, sourceFraction.x, float(tapOffset.x)) * lerp(1.0 - sourceFraction.y, sourceFraction.y, float(tapOffset.y));
        float depthWeight = 1.0e-4;

        if ((highViewDepthCm == 0.0) == (tapDepthCm == 0.0))
            depthWeight = 1.0 / (abs(highViewDepthCm - tapDepthCm) / max(highViewDepthCm, 1.0) + 0.02);

        float tapWeight = bilinearWeight * depthWeight + 1.0e-8;
        visibilitySum += InputAerialScattering.Load(int4(tapPixel, AERIAL_LIGHT_SHAFT_LAYER, 0)) * tapWeight;
        weightSum += tapWeight;
    }

    visibility = saturate(visibilitySum / weightSum);
#endif

    return visibility;
}

//transmittance alpha of the full-resolution layers 0..2 carries far/near shaft visibility and the rain sun visibility
//to the main sky (the rain optical depth is read by the main sky straight from the low-resolution slices).
float GetAerialLightShaftAlpha(int prefixIndex, float4 shaftVisibility)
{
    return shaftVisibility[prefixIndex];
}

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadID : SV_DispatchThreadID)
{
    uint outputWidth;
    uint outputHeight;
    uint outputLayers;
    OutputAerialScattering.GetDimensions(outputWidth, outputHeight, outputLayers);

    if (any(dispatchThreadID.xy >= uint2(outputWidth, outputHeight)))
        return;


#if defined(ENABLE_INNER_ATMOSTPHERE) && defined(ENABLE_AERIAL_GAME_FOG_CONTEXTS)
    //with game fog contexts the main sky reads these prefixes only where its own scene depth is sky
    //(hasBakedAtmosphere); geometry takes its local fog from the game's contexts. The depth source is an exact
    //per-pixel copy of the scene depth, so this point load agrees with the main sky's own sky test.
    //Geometry pixels skip both the 9-tap x 4-layer reconstruction and the eight array stores (the stores were
    //most of the pass): nothing reads those texels, which hold zeros from creation or earlier finite values.
    uint depthWidth;
    uint depthHeight;
    AerialSceneDepth.GetDimensions(depthWidth, depthHeight);

    float geometryDeviceDepth = AerialSceneDepth.Load(int3(dispatchThreadID.xy, 0));

    if (depthWidth == outputWidth && depthHeight == outputHeight && geometryDeviceDepth > 0.0)
    {
        //geometry still needs the shaft visibility and rain lighting for the game fog: four stores instead of eight.
        float2 geometryViewUV = (float2(dispatchThreadID.xy) + 0.5) / float2(outputWidth, outputHeight);
        float4 geometryShaft = SampleAerialLightShaftVisibility(geometryViewUV, DeviceDepthToWorldDepth(geometryDeviceDepth, View_InvDeviceZToWorldZTransform));

        [unroll]
        for (int shaftLayer = 0; shaftLayer < 4; shaftLayer++)
            OutputAerialTransmittance[uint3(dispatchThreadID.xy, shaftLayer)] = float4(0.0, 0.0, 0.0, geometryShaft[shaftLayer]);

        return;
    }
#endif

    uint sourceWidth;
    uint sourceHeight;
    uint sourceLayers;
    InputAerialScattering.GetDimensions(sourceWidth, sourceHeight, sourceLayers);
    float2 viewUV = (float2(dispatchThreadID.xy) + 0.5) / float2(outputWidth, outputHeight);
    float2 sourceTexelSize = rcp(float2(sourceWidth, sourceHeight));
    //the fog depth source already contains only the active view.
    float2 sceneUV = viewUV;
    float highDeviceDepth = AerialSceneDepth.SampleLevel(View_SharedBilinearClampedSampler, sceneUV, 0.0);
    float highViewDepthCm = 0.0;

    if (highDeviceDepth > 0.0)
        highViewDepthCm = DeviceDepthToWorldDepth(highDeviceDepth, View_InvDeviceZToWorldZTransform);

    float4 shaftVisibility = SampleAerialLightShaftVisibility(viewUV, highViewDepthCm);

#if AERIAL_PERSPECTIVE_UPSAMPLE_BILINEAR_DEPTH
    //open-sky fast path. When the receiver and every texel under the 3x3 footprint are sky (bilinear depth and
    //geometry coverage both exactly 0), all nine taps share one depth weight, so the filter below reduces to the
    //fixed separable kernel [1 2 1] (x) bilinear over a 4x4 texel block. Per axis its texel weights are
    //(1-f)/4, (2-f)/4, (1+f)/4, f/4, i.e. two bilinear taps of weight (3-2f)/4 and (1+2f)/4: four taps per layer
    //instead of nine, and 8 + 32 fetches instead of 99. Same result up to hardware filtering precision; any
    //footprint touching geometry takes the full path.
    if (highDeviceDepth == 0.0)
    {
        float2 texelPosition = viewUV * float2(sourceWidth, sourceHeight) - 0.5;
        float2 baseTexel = floor(texelPosition);
        float2 fraction = texelPosition - baseTexel;
        float2 lowWeight = (3.0 - 2.0 * fraction) * 0.25;
        float2 highWeight = (1.0 + 2.0 * fraction) * 0.25;
        float2 lowUV = (baseTexel - 0.5 + (2.0 - fraction) / (3.0 - 2.0 * fraction)) * sourceTexelSize;
        float2 highUV = (baseTexel + 1.5 + fraction / (1.0 + 2.0 * fraction)) * sourceTexelSize;

        float2 tapUVs[4] = {float2(lowUV.x, lowUV.y), float2(highUV.x, lowUV.y), float2(lowUV.x, highUV.y), float2(highUV.x, highUV.y)};
        float tapWeights[4] = {lowWeight.x * lowWeight.y, highWeight.x * lowWeight.y, lowWeight.x * highWeight.y, highWeight.x * highWeight.y};

        //depth (layer 2 alpha) and geometry coverage (layer 3 alpha) are non-negative, so a zero sum over the
        //block means every texel the full filter would touch is sky.
        float footprintGeometry = 0.0;

        [unroll]
        for (int checkIndex = 0; checkIndex < 4; checkIndex++)
        {
            footprintGeometry += InputAerialTransmittance.SampleLevel(View_SharedBilinearClampedSampler, float3(tapUVs[checkIndex], 2.0), 0.0).a;
            footprintGeometry += InputAerialTransmittance.SampleLevel(View_SharedBilinearClampedSampler, float3(tapUVs[checkIndex], 3.0), 0.0).a;
        }

        if (footprintGeometry == 0.0)
        {
            [unroll]
            for (int fastPrefixIndex = 0; fastPrefixIndex < 4; fastPrefixIndex++)
            {
                float4 fastScattering = float4(0.0, 0.0, 0.0, 0.0);
                float3 fastTransmittance = float3(0.0, 0.0, 0.0);

                [unroll]
                for (int tapIndex = 0; tapIndex < 4; tapIndex++)
                {
                    fastScattering += InputAerialScattering.SampleLevel(View_SharedBilinearClampedSampler, float3(tapUVs[tapIndex], fastPrefixIndex), 0.0) * tapWeights[tapIndex];
                    fastTransmittance += InputAerialTransmittance.SampleLevel(View_SharedBilinearClampedSampler, float3(tapUVs[tapIndex], fastPrefixIndex), 0.0).rgb * tapWeights[tapIndex];
                }

                if (fastPrefixIndex == 3)
                    fastScattering.a = 0.0;

                OutputAerialScattering[uint3(dispatchThreadID.xy, fastPrefixIndex)] = fastScattering;
                OutputAerialTransmittance[uint3(dispatchThreadID.xy, fastPrefixIndex)] = float4(saturate(fastTransmittance), GetAerialLightShaftAlpha(fastPrefixIndex, shaftVisibility));
            }

            return;
        }
    }
#endif

    float2 sampleUVs[9];
    float sampleWeights[9];
    float totalWeight = 0.0;
    int2 fallbackPixel = int2(0, 0);
    float closestDepthDifferenceCm = 1.0e30;
    bool hasFallback = false;

    [unroll]
    for (int verticalOffset = -1; verticalOffset <= 1; verticalOffset++)
    {
        [unroll]
        for (int horizontalOffset = -1; horizontalOffset <= 1; horizontalOffset++)
        {
            int sampleIndex = (verticalOffset + 1) * 3 + horizontalOffset + 1;
            float2 sampleUV = viewUV + float2(horizontalOffset, verticalOffset) * sourceTexelSize;
            int2 samplePixel = clamp(int2(floor(sampleUV * float2(sourceWidth, sourceHeight))), int2(0, 0), int2(sourceWidth, sourceHeight) - 1);
            float pointViewDepthKm = InputAerialTransmittance.Load(int4(samplePixel, 2, 0)).a;
            float lowViewDepthKm;
            float geometryCoverage;

#if AERIAL_PERSPECTIVE_UPSAMPLE_BILINEAR_DEPTH
            lowViewDepthKm = InputAerialTransmittance.SampleLevel(View_SharedBilinearClampedSampler, float3(sampleUV, 2.0), 0.0).a;
            geometryCoverage = InputAerialTransmittance.SampleLevel(View_SharedBilinearClampedSampler, float3(sampleUV, 3.0), 0.0).a;
#else
            lowViewDepthKm = pointViewDepthKm;
            geometryCoverage = InputAerialTransmittance.Load(int4(samplePixel, 3, 0)).a;
#endif

            float horizontalWeight = 1.0;
            float verticalWeight = 1.0;

            if (horizontalOffset == 0)
                horizontalWeight = 2.0;

            if (verticalOffset == 0)
                verticalWeight = 2.0;

            //reject mixed sky/surface bilinear footprints, otherwise sky radiance can leak through an opaque silhouette.
            bool compatibleFootprint = geometryCoverage <= 1.0e-6 && highDeviceDepth == 0.0;

            if (highDeviceDepth > 0.0)
                compatibleFootprint = geometryCoverage >= 1.0 - 1.0e-6;

            float sampleWeight = 0.0;

            if (compatibleFootprint)
                sampleWeight = horizontalWeight * verticalWeight / (abs(highViewDepthCm - lowViewDepthKm * 1.0e5) + AERIAL_PERSPECTIVE_UPSAMPLE_DEPTH_EPSILON_CM);

            bool compatiblePoint = (highDeviceDepth == 0.0) == (pointViewDepthKm == 0.0);
            float pointDepthDifferenceCm = abs(highViewDepthCm - pointViewDepthKm * 1.0e5);
            float fallbackDepthToleranceCm = AERIAL_PERSPECTIVE_UPSAMPLE_FALLBACK_DEPTH_ABSOLUTE_TOLERANCE_CM + AERIAL_PERSPECTIVE_UPSAMPLE_FALLBACK_DEPTH_RELATIVE_TOLERANCE * highViewDepthCm;

            if (compatiblePoint && pointDepthDifferenceCm <= fallbackDepthToleranceCm && pointDepthDifferenceCm < closestDepthDifferenceCm)
            {
                closestDepthDifferenceCm = pointDepthDifferenceCm;
                fallbackPixel = samplePixel;
                hasFallback = true;
            }

            sampleUVs[sampleIndex] = sampleUV;
            sampleWeights[sampleIndex] = sampleWeight;
            totalWeight += sampleWeight;
        }
    }

    [unroll]
    for (int prefixIndex = 0; prefixIndex < 4; prefixIndex++)
    {
        float4 scattering = float4(0.0, 0.0, 0.0, 0.0);
        float3 transmittance = float3(1.0, 1.0, 1.0);

        if (totalWeight > 1.0e-20)
        {
            transmittance = float3(0.0, 0.0, 0.0);

            [unroll]
            for (int sampleIndex = 0; sampleIndex < 9; sampleIndex++)
            {
                float normalizedWeight = sampleWeights[sampleIndex] / totalWeight;
                scattering += InputAerialScattering.SampleLevel(View_SharedBilinearClampedSampler, float3(sampleUVs[sampleIndex], prefixIndex), 0.0) * normalizedWeight;
                transmittance += InputAerialTransmittance.SampleLevel(View_SharedBilinearClampedSampler, float3(sampleUVs[sampleIndex], prefixIndex), 0.0).rgb * normalizedWeight;
            }
        }
        else if (hasFallback)
        {
            //thin silhouettes may have no pure bilinear footprint; use their closest compatible point without another raymarch.
            scattering = InputAerialScattering.Load(int4(fallbackPixel, prefixIndex, 0));
            transmittance = InputAerialTransmittance.Load(int4(fallbackPixel, prefixIndex, 0)).rgb;
        }

        if (prefixIndex == 3)
            scattering.a = 0.0;

        OutputAerialScattering[uint3(dispatchThreadID.xy, prefixIndex)] = scattering;
        OutputAerialTransmittance[uint3(dispatchThreadID.xy, prefixIndex)] = float4(saturate(transmittance), GetAerialLightShaftAlpha(prefixIndex, shaftVisibility));
    }
}
