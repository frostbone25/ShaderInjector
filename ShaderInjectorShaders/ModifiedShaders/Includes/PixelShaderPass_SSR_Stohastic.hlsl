//PixelShaderPass_SSR_Stohastic.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"
#include "LibrarySSRFastNoise.hlsl"

//|||||||||||||||||||||||||||||||||| CONFIGURATION - SSR MAIN ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SSR MAIN ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SSR MAIN ||||||||||||||||||||||||||||||||||

//disabled by default, but enabling this allows you to set the sample count of the raymarch yourself (SSR_STEP_COUNT)
//OFF: uses whatever the game picks
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Stochastic SSR
// #define SSR_OVERRIDE_STEP_COUNT

//(SSR_OVERRIDE_STEP_COUNT ONLY)
//how many raymarching steps we do for the SSR
//HIGHER VALUES: better quality/accuracy, less artifacts, but more expensive
//LOWER VALUES: faster, but more gaps and errors
//
//PERFORMANCE IMPACT: High
//[CONFIG TYPE]: int
//[CONFIG DEFAULT]: 8
//[CONFIG RANGE]: [1, 64]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Stochastic SSR
#define SSR_STEP_COUNT 32

//disabled by default, but this allows you to control how thick we assume objects are in the reflections (SSR_DEPTH_THICKNESS_MULTIPLIER_FACTOR)
//OFF: uses the thickness of the original game
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Stochastic SSR
// #define SSR_DEPTH_THICKNESS_MULTIPLIER

//(SSR_DEPTH_THICKNESS_MULTIPLIER ONLY)
//how thick we assume objects are in the reflections (1 = original game)
//HIGHER VALUES: reflections look more "full" with less gaps, but objects can look stretched
//LOWER VALUES: less artifacts, but reflections appear less "full"
//
//PERFORMANCE IMPACT: None
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.5
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Stochastic SSR
#define SSR_DEPTH_THICKNESS_MULTIPLIER_FACTOR 0.5

//SSR can hit sky pixels instead of skipping out on them and provide their reflection.
//this can improve the quality significantly allowing the original sky reflections (which usually are provided by cubemap reflections, but the mod supresses due to specular light leak issues) 
//to come back in full intensity and more accurately than the original fallback cubemaps.

//SSR can hit the sky instead of skipping it, so water and wet ground reflect the actual sky instead of a cubemap of it
//this can improve the quality significantly
//OFF: the sky is missing in these reflections, and surfaces can look too dark
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Stochastic SSR
#define SSR_HIT_SKY

//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - RANDOM ||||||||||||||||||||||||||||||||||
//NOTE: if desired, noise can be disabled entirely by default
//that would lead to a performance speedup but worse looking reflections

//this changes the noise pattern every frame, which with Temporal Anti-Aliasing (or DLSS or anything related) you want to do
//that way samples change every frame and results get blended together over time for a better final appearance (recommend leaving this on)
//OFF: the noise stands still, and stays visible
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Stochastic SSR
#define RANDOM_ANIMATE_NOISE

//pure random noise pattern (looks the noisiest)
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Stochastic SSR
// #define RANDOM_WHITE_NOISE

//random noise pattern that has better distribution than white noise, so it looks finer and smoother
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Stochastic SSR
#define RANDOM_BLUE_NOISE

//noise pattern that is made to look smooth across multiple frames (loaded from fast_noise.dds)
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Stochastic SSR
// #define RANDOM_FAST_NOISE

//more deterministic (less random) noise pattern, works really well with TAA but you can sometimes see the pattern
//(NOTE: only one noise pattern should be on at a time)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Stochastic SSR
// #define RANDOM_INTERLEAVED_GRADIENT_NOISE

//|||||||||||||||||||||||||||||||||| CONFIGURATION - SSR STOHASTIC ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SSR STOHASTIC ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - SSR STOHASTIC ||||||||||||||||||||||||||||||||||

//(SSR_STOHASTIC ONLY)
//smarter way of picking the random ray directions, so less rays go to waste and you get less noise
//OFF: original method, more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Stochastic SSR
#define SSR_USE_BOUNDED_VNDF

//(SSR_STOHASTIC ONLY)
//how many random reflection rays we fire per pixel
//HIGHER VALUES: less noise, but MUCH slower
//LOWER VALUES: faster, but noisy
//
//PERFORMANCE IMPACT: High
//[CONFIG TYPE]: int
//[CONFIG DEFAULT]: 1
//[CONFIG RANGE]: [1, 64]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Stochastic SSR
#define SSR_RAY_COUNT 1

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointClampedSampler : register(s0);

#if defined(RANDOM_BLUE_NOISE) && !defined(RANDOM_FAST_NOISE)
Texture3D<float4> View_SpatiotemporalBlueNoiseVolumeTexture : register(t0);
#endif
Texture3D<float4> FastNoise : register(t0, space0);

Texture2D<float4> GBufferATexture : register(t1);
Texture2D<float4> GBufferBTexture : register(t2);
Texture2D<float4> GBufferETexture : register(t3);
Texture2D<float4> GBufferVelocityTexture : register(t4);
Texture2D<float4> SceneDepthTexture : register(t5);
Texture2D<float4> SceneColor : register(t6);
Texture2D<float4> HZB : register(t7);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//NOTE TO SELF: these global cbuffers are pretty unique for basically all shaders, so these need to remain locally defined
cbuffer _Globals : register(b0) 
{
	int bSceneLightingChannelsValid : packoffset(c0.x);
	float4 SSRParams : packoffset(c1.x);

#if defined(GAME_VERSION_1_0_0_3)
	//present in the 1.0.0.3 layout even though the optimized original shader does not consume it. 
	//its insertion shifts every following SSR parameter.
	float PrevSceneColorPreExposureCorrection : packoffset(c2.x);
	float4 HZBUvFactorAndInvFactor : packoffset(c3.x);
	float4 PrevScreenPositionScaleBias : packoffset(c4.x);
	float4 PreviousViewRectangleContext : packoffset(c5.x);
#else
	float4 HZBUvFactorAndInvFactor : packoffset(c2.x);
	float4 PrevScreenPositionScaleBias : packoffset(c3.x);
	float4 PreviousViewRectangleContext : packoffset(c4.x);
#endif

};

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

struct VertexToFragment 
{
	float4 Position : SV_Position;
};

struct SurfaceData
{
    float3 translatedWorldPosition;
    float3 translatedWorldPositionNoOffset;
    float3 normal;
    float  roughness;
    uint   shadingModelId;
    float  linearDepth;
};

struct ScreenRay
{
    float3 startNdc;
    float3 deltaNdc;
    float2 startHzbUv;
    float3 hzbStep;
    float  depthThickness;
    uint   stepCount;
};

struct TraceResult
{
    float2 hzbUv;
    float  deviceZ;
    float  confidence; // Binary: one for a valid trace, zero for a miss.

    //1 when the result represents the depth-clear sky rather than geometry.
    //keeping this separate from deviceZ avoids reconstructing world position from a near-zero/infinite reversed-Z depth.
    float  skyHit;
};

//||||||||||||||||||||||||||||||| RANDOM |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| RANDOM |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| RANDOM |||||||||||||||||||||||||||||||

float4 GetRandom(float2 vector_pixelPositionInt, uint rayIndex)
{
    #if defined(RANDOM_FAST_NOISE)
        return SampleSSRFastNoise(FastNoise, (uint2)vector_pixelPositionInt,
                                  (uint)max(View_StateFrameIndex, 0), rayIndex);
    #elif defined(RANDOM_WHITE_NOISE)
		#if defined(RANDOM_ANIMATE_NOISE)
			return float4(
				GenerateHashedRandomFloat(int4(vector_pixelPositionInt, View_StateFrameIndex, rayIndex + 214135)), 
                GenerateHashedRandomFloat(int4(vector_pixelPositionInt, View_StateFrameIndex, rayIndex + 534234)), 
                GenerateHashedRandomFloat(int4(vector_pixelPositionInt, View_StateFrameIndex, rayIndex + 826433)), 
				GenerateHashedRandomFloat(int4(vector_pixelPositionInt, View_StateFrameIndex, rayIndex + 127331)));
		#else
			return float4(
				GenerateHashedRandomFloat(int3(vector_pixelPositionInt, rayIndex + 214135)), 
                GenerateHashedRandomFloat(int3(vector_pixelPositionInt, rayIndex + 534234)), 
                GenerateHashedRandomFloat(int3(vector_pixelPositionInt, rayIndex + 826433)), 
				GenerateHashedRandomFloat(int3(vector_pixelPositionInt, rayIndex + 127331)));
		#endif
	#elif defined(RANDOM_BLUE_NOISE)
		#if defined(RANDOM_ANIMATE_NOISE)
			return SpatiotemporalBlueNoise(View_SpatiotemporalBlueNoiseVolumeTexture, vector_pixelPositionInt, rayIndex + View_StateFrameIndex);
		#else
			return SpatiotemporalBlueNoise(View_SpatiotemporalBlueNoiseVolumeTexture, vector_pixelPositionInt, rayIndex);
		#endif
	#elif defined(RANDOM_INTERLEAVED_GRADIENT_NOISE)
		#if defined(RANDOM_ANIMATE_NOISE)
			return float4(
				InterleavedGradientNoise(vector_pixelPositionInt, View_StateFrameIndex + rayIndex),
				InterleavedGradientNoise(vector_pixelPositionInt, View_StateFrameIndex + rayIndex + 1),
                InterleavedGradientNoise(vector_pixelPositionInt, View_StateFrameIndex + rayIndex + 2),
                InterleavedGradientNoise(vector_pixelPositionInt, View_StateFrameIndex + rayIndex + 3));
		#else
			return float4(
				InterleavedGradientNoise(vector_pixelPositionInt, rayIndex),
				InterleavedGradientNoise(vector_pixelPositionInt, rayIndex + 1),
                InterleavedGradientNoise(vector_pixelPositionInt, rayIndex + 2),
                InterleavedGradientNoise(vector_pixelPositionInt, rayIndex + 3));
		#endif
	#else
		return float4(1.0f, 1.0f, 1.0f, 1.0f);
	#endif
}

//||||||||||||||||||||||||||||||| GBUFFER |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| GBUFFER |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| GBUFFER |||||||||||||||||||||||||||||||

SurfaceData DecodeSurface(float2 pixelPosition, int2 pixelCoordinate, float4 gbufferB)
{
    SurfaceData surface;

    float4 gbufferA = GBufferATexture.Load(int3(pixelCoordinate, 0));
    float deviceZ = SceneDepthTexture.Load(int3(pixelCoordinate, 0)).r;

    surface.shadingModelId = DecodeShadingModelID(gbufferB.a);
    surface.normal = DecodeGBufferNormal(gbufferA.xyz);
    surface.linearDepth = DeviceDepthToWorldDepth(deviceZ, View_InvDeviceZToWorldZTransform);
    surface.translatedWorldPosition = CalculateReconstructTranslatedWorldPosition(pixelPosition, surface.linearDepth, View_ViewRectMin, View_ViewSizeAndInvSize, View_ScreenToTranslatedWorld);
    surface.roughness = saturate(gbufferB.b);

    if (View_WetnessIntensity > 0.0f)
    {
        float4 gbufferE = GBufferETexture.Load(int3(pixelCoordinate, 0));
        uint customBlendBits = ((uint)round(saturate(gbufferE.a) * 255.0f)) & 0x0fu;

        if (customBlendBits != 0u)
        {
            float customBlend = customBlendBits / 15.0f;
            surface.roughness *= sqrt(1.0f - customBlend);
            surface.normal = normalize(lerp(surface.normal, DecodeUnitVector(gbufferE.xyz), customBlend));
        }
    }

    if (surface.shadingModelId == SHADINGMODELID_PREINTEGRATED_SKIN)
        surface.roughness *= 0.93655f;
    else if (surface.shadingModelId == SHADINGMODELID_HAIR)
        surface.roughness = 0.48f;

    #if defined(GLOBAL_DEBUG_ROUGHNESS_OVERRIDE)
        surface.roughness = GLOBAL_DEBUG_ROUGHNESS_OVERRIDE_VALUE;
    #endif

    // The hit-distance channel needs both positions in the same untranslated
    // coordinate system as ReconstructTranslatedWorldVector.
    float2 viewNdc;
    viewNdc.x = (pixelPosition.x - View_ViewRectMin.x) * View_ViewSizeAndInvSize.z * 2.0f - 1.0f;
    viewNdc.y = 1.0f - (pixelPosition.y - View_ViewRectMin.y) * View_ViewSizeAndInvSize.w * 2.0f;
    surface.translatedWorldPositionNoOffset = mul(float4(surface.linearDepth * float3(viewNdc, 1.0f), 0.0f), View_ScreenToTranslatedWorld).xyz;

    return surface;
}

//||||||||||||||||||||||||||||||| SSR TRACE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SSR TRACE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SSR TRACE |||||||||||||||||||||||||||||||

float2 HzbUvToNdc(float2 hzbUv)
{
    float2 screenUv = saturate(hzbUv * HZBUvFactorAndInvFactor.zw);
	return mad(screenUv, float2(2.0f, -2.0f), float2(-1.0f, 1.0f));
}

#if defined(SSR_USE_BOUNDED_VNDF)
//ported from SphericalCapBoundedWithPDFRatio in the supplied Shadertoy image.glsl.
//bounded sampling: Kenta Eto and Yusuke Tokuyoshi, "Bounded VNDF Sampling for Smith-GGX Reflections" (2023).
//https://gpuopen.com/download/Bounded_VNDF_Sampling_for_Smith-GGX_Reflections.pdf
//MIT License
//Copyright © 2023 Pascal Gilcher
//Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
//The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
//THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
//IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
float3 ImportanceSampleGGX_BoundedVNDF(float2 random, float3 normal, float3 viewDirection, float microfacetRoughness, out bool valid)
{
    //build a stable tangent frame even when the view points straight along the normal.
    float3 referenceAxis = float3(0.0f, 0.0f, 1.0f);

    if (abs(normal.z) >= 0.999f)
        referenceAxis = float3(0.0f, 1.0f, 0.0f);

    float3 tangentDirection = normalize(cross(referenceAxis, normal));
    float3 bitangentDirection = cross(normal, tangentDirection);
    float3 viewDirectionTangent = float3(dot(viewDirection, tangentDirection), dot(viewDirection, bitangentDirection), dot(viewDirection, normal));

    //SSR only traces reflections from the front of the shading surface.
    valid = false;

    if (viewDirectionTangent.z <= 0.0f)
        return float3(0.0f, 0.0f, 0.0f);

    //stretch the view by GGX alpha, which the caller already computes as perceptual roughness squared.
    float3 stretchedViewDirection = normalize(float3(viewDirectionTangent.xy * microfacetRoughness, viewDirectionTangent.z));

    //this is the isotropic form of the Shadertoy's spherical-cap bound, with alpha.x == alpha.y <= 1.
    float microfacetRoughnessSquared = microfacetRoughness * microfacetRoughness;
    float projectedViewBound = 1.0f + length(viewDirectionTangent.xy);
    float projectedViewBoundSquared = projectedViewBound * projectedViewBound;
    float boundScale = (1.0f - microfacetRoughnessSquared) * projectedViewBoundSquared / (projectedViewBoundSquared + microfacetRoughnessSquared * viewDirectionTangent.z * viewDirectionTangent.z);
    float sphericalCapBound = boundScale * stretchedViewDirection.z;

    //the demo passes random.yx, so random.y controls azimuth and random.x controls cap height here.
    float azimuth = (2.0f * random.y - 1.0f) * 3.14159265358979323846f;
    float azimuthSine;
    float azimuthCosine;
    sincos(azimuth, azimuthSine, azimuthCosine);

    //noise can contain exactly 1; keep cap height inside the endpoint to avoid a zero halfway vector.
    float capRandom = min(random.x, 0.99999994f);
    float sphericalCapHeight = mad(1.0f - capRandom, 1.0f + sphericalCapBound, -sphericalCapBound);
    float sphericalCapRadius = sqrt(saturate(1.0f - sphericalCapHeight * sphericalCapHeight));
    float3 sphericalCapDirection = float3(sphericalCapRadius * azimuthCosine, sphericalCapRadius * azimuthSine, sphericalCapHeight);

    //unstretch the sampled halfway vector, then reflect the view around this microfacet normal.
    float3 stretchedMicrofacetNormal = sphericalCapDirection + stretchedViewDirection;
    float3 microfacetNormalTangent = normalize(float3(stretchedMicrofacetNormal.xy * microfacetRoughness, stretchedMicrofacetNormal.z));
    float3 reflectionDirectionTangent = reflect(-viewDirectionTangent, microfacetNormalTangent);

    //the bound reduces rejected rays, but some samples can still point below the surface.
    valid = reflectionDirectionTangent.z > 0.0f;

    //the demo's PDF ratio is constant per surface/view and cancels in this SSR's successful-hit average.
    //multiplying only radiance by that ratio would instead darken the normalized reflection.
    return tangentDirection * reflectionDirectionTangent.x + bitangentDirection * reflectionDirectionTangent.y + normal * reflectionDirectionTangent.z;
}
#endif

float3 ComputeReflectionTraceDirection(SurfaceData surface, float3 viewDirection, float2 random, out bool valid)
{
    //GBuffer roughness looks to be perceptual roughness
    //GGX expects roughness to be "roughness", plus this better matches the cubemap specular convolution level
	float perceptualRoughness = max(saturate(surface.roughness), MATH_MIN_ROUGHNESS);

	//skip the ggx sampling for very low roughness values (which should appear pin sharp anyway)
	if (perceptualRoughness <= MATH_MIN_ROUGHNESS)
	{
		valid = true;
		return reflect(-viewDirection, surface.normal);
	}

    #if defined(SSR_USE_BOUNDED_VNDF)
        //keep the bounded sampler in float precision, including when native half types are enabled.
        //float roughness = perceptualRoughness * perceptualRoughness * perceptualRoughness;
        float roughness = perceptualRoughness * perceptualRoughness; //<-- this appears most correct
        //float roughness = perceptualRoughness;

        return ImportanceSampleGGX_BoundedVNDF(random, surface.normal, viewDirection, roughness, valid);
    #else
        half roughness = perceptualRoughness * perceptualRoughness;

        return ImportanceSampleGGX_VNDF(
            random,
            surface.normal,
            viewDirection,
            roughness,
            valid);
    #endif
}

ScreenRay BuildScreenRay(SurfaceData surface, float3 traceDirection, float roughnessSquared, float random)
{
    ScreenRay ray;

    float4 startClip = mul(float4(surface.translatedWorldPosition, 1.0f), View_TranslatedWorldToClip);
    float3 endWorld = surface.translatedWorldPosition + traceDirection * surface.linearDepth;
    float4 endClip = mul(float4(endWorld, 1.0f), View_TranslatedWorldToClip);

    float inverseStartW = rcp(startClip.w);
    ray.startNdc = startClip.xyz * inverseStartW;
    ray.startNdc.z += 0.05f * inverseStartW;
    float3 endNdc = endClip.xyz * rcp(endClip.w);

    float roughnessLimitedDistance = 10.0f / max(1.0e-5f, roughnessSquared);

    float roughEndW = startClip.w + roughnessLimitedDistance * View_ViewToClip[0].w;
    float2 roughEndNdc = (startClip.xy + roughnessLimitedDistance * View_ViewToClip[0].xy) * rcp(roughEndW);

    float depthEndW = startClip.w + surface.linearDepth * View_ViewToClip[2].w;
    float depthEndNdc = (startClip.z + surface.linearDepth * View_ViewToClip[2].z) * rcp(depthEndW);

    float3 unclippedDelta = endNdc - ray.startNdc;

    float unclippedProjectedLength = length(unclippedDelta.xy);
    float screenRadius = 0.5f * unclippedProjectedLength;
    float2 overshoot = max(abs(unclippedDelta.xy + screenRadius * ray.startNdc.xy) - screenRadius, 0.0f);
    float2 axisFraction = 1.0f - overshoot / abs(unclippedDelta.xy);
    float clipScale = min(axisFraction.x, axisFraction.y) / screenRadius;
    ray.deltaNdc = unclippedDelta * clipScale;
    ray.depthThickness = max(abs(ray.deltaNdc.z), depthEndNdc - ray.startNdc.z);

	#if defined(SSR_DEPTH_THICKNESS_MULTIPLIER)
		ray.depthThickness *= SSR_DEPTH_THICKNESS_MULTIPLIER_FACTOR;
	#endif

    float roughProjectedLength = length(roughEndNdc - ray.startNdc.xy);
    float traceProjectedLength = max(1.0e-4f, unclippedProjectedLength * abs(clipScale));
    float stepEstimate = saturate(roughProjectedLength / traceProjectedLength) * 8.0f + random;

	#if defined(SSR_OVERRIDE_STEP_COUNT)
		ray.stepCount = SSR_STEP_COUNT;
	#else
		ray.stepCount = clamp((uint)ceil(stepEstimate), 1u, 8u);
	#endif

    ray.startHzbUv = float2(ray.startNdc.x * 0.5f + 0.5f, 0.5f - ray.startNdc.y * 0.5f) * HZBUvFactorAndInvFactor.xy;

	#if defined(SSR_OVERRIDE_STEP_COUNT)
		const float inverseStepCount = 1.0f / (float)SSR_STEP_COUNT;
		ray.hzbStep = float3(ray.deltaNdc.x * HZBUvFactorAndInvFactor.x, -ray.deltaNdc.y * HZBUvFactorAndInvFactor.y, ray.deltaNdc.z) * float3(0.5f * inverseStepCount, 0.5f * inverseStepCount, inverseStepCount);
		ray.depthThickness *= inverseStepCount;
	#else
		ray.hzbStep = float3(ray.deltaNdc.x * HZBUvFactorAndInvFactor.x, -ray.deltaNdc.y * HZBUvFactorAndInvFactor.y, ray.deltaNdc.z) * float3(1.0f / 16.0f, 1.0f / 16.0f, 1.0f / 8.0f);
		ray.depthThickness *= 0.125f;
	#endif

    return ray;
}

TraceResult TraceHierarchicalZ(ScreenRay ray, float random)
{
    TraceResult result = (TraceResult)0;

    uint hzbWidth;
    uint hzbHeight;
    HZB.GetDimensions(hzbWidth, hzbHeight);
    float2 hzbDimensions = float2(hzbWidth, hzbHeight);

    float previousDepthDifference = 0.0f;
    float sampleDistance = random;
    float2 sampleUv = ray.startHzbUv + sampleDistance * ray.hzbStep.xy;
    float rayDeviceZ = ray.startNdc.z + sampleDistance * ray.hzbStep.z;

    [loop]
    for (uint stepIndex = 0u; stepIndex < ray.stepCount; ++stepIndex)
    {
        int2 samplePixel = (int2)(sampleUv * hzbDimensions);
        float sampledDeviceZ = HZB.Load(int3(samplePixel, 0)).r;

        float depthDifference = rayDeviceZ - sampledDeviceZ;

        bool crossesSurface = abs(-ray.depthThickness - depthDifference) < ray.depthThickness;

        //a zero HZB depth is the reversed-Z far-plane/sky clear. 
        //the old SSR_HIT_SKY path accepted it, but then treated the result as finite geometry. 
        //mark it explicitly so the resolver can skip reconstruction.
        bool hitSky = false;

        #if defined(SSR_HIT_SKY)
            hitSky = crossesSurface && sampledDeviceZ == 0.0f;
        #endif

        if (crossesSurface && (sampledDeviceZ != 0.0f || hitSky))
        {
            float previous = (stepIndex == 0u) ? depthDifference - ray.hzbStep.z : previousDepthDifference;
            float refinement = saturate(previous / (previous - depthDifference));
            float hitDistance = abs(sampleDistance - 1.0f + refinement);

            result.hzbUv = ray.startHzbUv + hitDistance * ray.hzbStep.xy;
            result.deviceZ = hitSky ? 0.0f : ray.startNdc.z + hitDistance * ray.hzbStep.z;
            result.skyHit = hitSky ? 1.0f : 0.0f;

            result.confidence = 1.0f;

            return result;
        }

        previousDepthDifference = depthDifference;
        sampleDistance += 1.0f;
        sampleUv += ray.hzbStep.xy;
        rayDeviceZ += ray.hzbStep.z;
    }

    #if defined(SSR_HIT_SKY)
        //the jittered loop does not necessarily sample its end boundary. 
        //if the ray reaches or passes DeviceZ == 0 in that final interval, return the exact far-plane UV as a sky candidate. 
        //the resolver validates the actual SceneDepth texel before accepting its SceneColor.
        if (ray.hzbStep.z < 0.0f)
        {
            float farPlaneTime = ray.startNdc.z / -ray.hzbStep.z;
            float traceEndTime = (float)ray.stepCount;

            if (farPlaneTime >= 0.0f && farPlaneTime <= traceEndTime)
            {
                result.hzbUv = ray.startHzbUv + farPlaneTime * ray.hzbStep.xy;
                result.deviceZ = 0.0f;
                result.skyHit = 1.0f;
                result.confidence = 1.0f;
                return result;
            }
        }
    #endif

    return result;
}

//||||||||||||||||||||||||||||||| SSR HISTORY / TEMPORAL BLENDING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SSR HISTORY / TEMPORAL BLENDING |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SSR HISTORY / TEMPORAL BLENDING |||||||||||||||||||||||||||||||

int2 GetVelocityPixel(float2 hitNdc)
{
    float2 bufferUv = hitNdc * View_ScreenPositionScaleBias.xy + View_ScreenPositionScaleBias.wz;
    int2 pixel = (int2)(bufferUv * View_BufferSizeAndInvSize.xy);
    int2 viewMin = (int2)View_ViewRectMin.xy;
    int2 viewMax = (int2)(View_ViewRectMin.xy + View_ViewSizeAndInvSize.xy) - 1;
    return clamp(pixel, viewMin, viewMax);
}

float2 GetScreenMotion(float2 hitNdc, float hitDeviceZ)
{
    float2 encodedVelocity = GBufferVelocityTexture.Load(int3(GetVelocityPixel(hitNdc), 0)).xy;

    if (encodedVelocity.x != 0.0f)
        return clamp((encodedVelocity - 0.500008f) * 4.00018f, -2.0f, 2.0f);

    float4 previousClip = mul(float4(hitNdc, hitDeviceZ, 1.0f), View_ClipToPrevClip);
    float2 previousNdc = previousClip.xy * rcp(previousClip.w);
    return hitNdc - previousNdc;
}

float3 LoadPreviousSceneColor(float2 previousNdc, float previousPreExposureInverse)
{
    float2 previousUv = previousNdc * PrevScreenPositionScaleBias.xy + PrevScreenPositionScaleBias.zw;

    uint sceneColorWidth;
    uint sceneColorHeight;
    SceneColor.GetDimensions(sceneColorWidth, sceneColorHeight);

    int2 rectMin = (int2)PreviousViewRectangleContext.xy;
    int2 rectMax = (int2)(PreviousViewRectangleContext.xy + PreviousViewRectangleContext.zw) - 1;
    int2 pixel = (int2)(previousUv * float2(sceneColorWidth, sceneColorHeight));
    pixel = clamp(pixel, rectMin, rectMax);

    float3 history = SceneColor.Load(int3(pixel, 0)).rgb;
    return min(history, 65504.0f) * previousPreExposureInverse;
}

float4 ResolveReflectionRay(SurfaceData surface, float3 viewDirection, float roughnessSquared, float2 pixelPosition, uint rayIndex, float previousPreExposureInverse)
{
    //RGB: historyColor
    //A: binary hit validity
    float4 reflectionRay = float4(0, 0, 0, 0);
    float4 random = GetRandom(pixelPosition, rayIndex);

    bool validMicrofacetSample;
    float3 traceDirection = ComputeReflectionTraceDirection(surface, viewDirection, random.xy, validMicrofacetSample);

    if (!validMicrofacetSample)
        return reflectionRay;

    ScreenRay ray = BuildScreenRay(surface, traceDirection, roughnessSquared, random.x);
    TraceResult trace = TraceHierarchicalZ(ray, random.y);

    #if defined(SSR_HIT_SKY)
        //with an infinite reversed-Z projection, DeviceZ approaches zero without crossing it. 
        //a miss can still be the visible sky: project the reflection direction (a position with w = 0) to its screen-space point at infinity.
        if (trace.confidence <= 0.0f)
        {
            float4 directionClip = mul(float4(traceDirection, 0.0f), View_TranslatedWorldToClip);
            bool travelsDeeperIntoView = directionClip.w > 1.0e-6f;

            if (travelsDeeperIntoView)
            {
                float2 skyNdc = directionClip.xy / directionClip.w;
                bool skyDirectionIsOnScreen = all(abs(skyNdc) <= 1.0f);

                if (skyDirectionIsOnScreen)
                {
                    trace.hzbUv = float2(skyNdc.x * 0.5f + 0.5f, 0.5f - skyNdc.y * 0.5f) * HZBUvFactorAndInvFactor.xy;
                    trace.deviceZ = 0.0f;
                    trace.skyHit = 1.0f;
                    trace.confidence = 1.0f;
                }
            }
        }
    #endif

    if (trace.confidence <= 0.0f)
        return reflectionRay;

    float2 hitNdc = HzbUvToNdc(trace.hzbUv);
    bool skyHit = trace.skyHit > 0.5f;
    float hitDistance = 0.0f;

    if (skyHit)
    {
        //HZB can be conservative or mip-filtered, so verify the full-res depth texel before using the corresponding SceneColor as sky.
        int2 skyPixel = GetVelocityPixel(hitNdc);
        float skyDepth = SceneDepthTexture.Load(int3(skyPixel, 0)).r;

        if (skyDepth != 0.0f)
            return reflectionRay;

        hitDistance = 65504.0f; // A distant valid sample for the cone test.
    }
    else
    {
        float3 hitPositionNoOffset = ReconstructTranslatedWorldVector(hitNdc, trace.deviceZ,
            View_InvDeviceZToWorldZTransform, View_ScreenToTranslatedWorld);
        float reconstructedDistance = length(hitPositionNoOffset - surface.translatedWorldPositionNoOffset);
        if (!isfinite(reconstructedDistance))
            return reflectionRay;
        hitDistance = clamp(reconstructedDistance, 0.01f, 65504.0f);
    }

    //The previous scene color must exist on-screen; this is a validity test,
    //not a distance or edge-strength fade.
    float2 motion = GetScreenMotion(hitNdc, trace.deviceZ);
    float2 previousNdc = hitNdc - motion;

    if (!all(isfinite(previousNdc)) || any(abs(previousNdc) > 1.0f))
        return reflectionRay;

    reflectionRay.rgb = LoadPreviousSceneColor(previousNdc, previousPreExposureInverse);
    //reflectionRay.a = hitDistance;
    reflectionRay.a = 1.0f;

    return reflectionRay;
}

//||||||||||||||||||||||||||||||| MAIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| MAIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| MAIN |||||||||||||||||||||||||||||||

float4 main(VertexToFragment vertex) : SV_Target0
{
	#if defined(GLOBAL_DISABLE_SSR)
		return float4(0, 0, 0, 0);
	#endif

    float preExposure = GetPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);
    float previousPreExposureInverse = GetPreviousOneOverPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreviousPreExposure, View_PreviousOneOverPreExposure);

    float2 pixelPosition = vertex.Position.xy;
    int2 pixelCoordinate = (int2)pixelPosition;

    //decode the shading model first so unlit pixels avoid the rest of the pass.
    float4 gbufferB = GBufferBTexture.Load(int3(pixelCoordinate, 0));
    uint shadingModelId = DecodeShadingModelID(gbufferB.a);

    if (shadingModelId == SHADINGMODELID_UNLIT)
        return float4(0, 0, 0, 0);

    SurfaceData surface = DecodeSurface(pixelPosition, pixelCoordinate, gbufferB);
    float3 viewDirection = normalize(View_TranslatedWorldCameraOrigin - surface.translatedWorldPosition);
    float roughnessSquared = surface.roughness * surface.roughness;

    float3 validRadiance = 0.0f;
    float validRayCount = 0.0f;
    float validHitDistance = 0.0f;

	[loop]
	for (uint rayIndex = 0u; rayIndex < SSR_RAY_COUNT; ++rayIndex)
	{
		float4 reflectionRay = ResolveReflectionRay(surface, viewDirection, roughnessSquared, pixelPosition, rayIndex, previousPreExposureInverse);
		if (reflectionRay.a > 0.0f)
		{
			validRadiance += reflectionRay.rgb;
			validHitDistance += reflectionRay.a;
			validRayCount += 1.0f;
		}
	}

    return float4(validRadiance * (preExposure / max(validRayCount, 1.0f)),
                  validHitDistance / max(validRayCount, 1.0f));
}
