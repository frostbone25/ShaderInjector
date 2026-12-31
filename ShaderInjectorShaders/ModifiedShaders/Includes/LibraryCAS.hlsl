//LibraryCAS.hlsl
//- AMD FidelityFX Super Resolution 1 (RCAS), Copyright (C) Advanced Micro Devices, Inc. (MIT License)
//  https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK
//  https://github.com/EndlesslyFlowering/ReShade_HDR_shaders
//  https://github.com/mqhaji/renodx/blob/main/src/games/silenthillf/composite/lilium_rcas.hlsli

#ifndef LIBRARY_CAS
//[NO CONFIG]
#define LIBRARY_CAS

//|||||||||||||||||||||||||||||||||| CAS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CAS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CAS ||||||||||||||||||||||||||||||||||

//this is set at the limit of providing unnatural results for sharpening: 0.25 - (1.0 / 16.0)
static const float SHARPEN_CAS_LOBE_LIMIT = 0.1875f;

//looks like Lilium found 0.99 through testing reduces the massive overshoot that would happen otherwise near peak white.
static const float SHARPEN_CAS_PEAK_LIMIT = 0.99f;

static const float SHARPEN_CAS_EPSILON = 1.0e-8f;

//computes the (negative) filter weight of the 4 neighbors.
//ringLuminance holds the neighbor luminances and centerLuminance the center, where 1.0 = the normalization point.
//sharpness is 0 to 1, noiseRemoval reduces sharpening (by up to half) on isolated pixels that look like noise.
float SharpenCASComputeLobe(float4 ringLuminance, float centerLuminance, float sharpness, bool noiseRemoval)
{
	float ringMin = min(min(ringLuminance.x, ringLuminance.y), min(ringLuminance.z, ringLuminance.w));
	float ringMax = max(max(ringLuminance.x, ringLuminance.y), max(ringLuminance.z, ringLuminance.w));

	//limits undershoot. this is a plain ratio, so unlike the source it uses the unclamped maximum:
	//clamping it would allow full sharpening next to very bright pixels and turn the darker side of the edge black.
	float hitMin = ringMin / max(4.0f * ringMax, SHARPEN_CAS_EPSILON);

	//limits overshoot past the peak. both ends are clamped (the source only clamps the maximum),
	//otherwise sharpening would switch off abruptly where the scene is brighter than the normalization point.
	float hitMax = (1.0f - min(ringMax, SHARPEN_CAS_PEAK_LIMIT)) / (4.0f * min(ringMin, SHARPEN_CAS_PEAK_LIMIT) - 4.0f);

	float lobe = max(-SHARPEN_CAS_LOBE_LIMIT, min(max(-hitMin, hitMax), 0.0f)) * saturate(sharpness);

	if (noiseRemoval)
	{
		//noise detection: how far the center is from its neighbors, relative to the local range.
		float localMin = min(ringMin, centerLuminance);
		float localMax = max(ringMax, centerLuminance);
		float noise = saturate(abs(dot(ringLuminance, 0.25f.xxxx) - centerLuminance) / max(localMax - localMin, SHARPEN_CAS_EPSILON));
		lobe *= 1.0f - 0.5f * noise;
	}

	return lobe;
}

//sharpens linear Rec.709 scene color.
//centerColor is sourceTexture already sampled at uv, texelSize is the size of one sourceTexture texel,
//uvMin/uvMax bound the rendered area, and exposure is the multiplier applied to the scene later on (1.0 if none).
//normalizationPoint is the scene brightness (after exposure) that is treated as peak white.
float3 ApplySharpenCAS(
	float3 centerColor,
	Texture2D<float4> sourceTexture,
	SamplerState linearClampSampler,
	float2 uv,
	float2 texelSize,
	float2 uvMin,
	float2 uvMax,
	float exposure,
	float sharpness,
	float normalizationPoint,
	bool noiseRemoval)
{
	//minimal 3x3 pixel neighborhood:
	//   b
	// d e f
	//   h
	float3 b = sourceTexture.SampleLevel(linearClampSampler, clamp(uv + float2(0.0f, -texelSize.y), uvMin, uvMax), 0.0f).rgb;
	float3 d = sourceTexture.SampleLevel(linearClampSampler, clamp(uv + float2(-texelSize.x, 0.0f), uvMin, uvMax), 0.0f).rgb;
	float3 f = sourceTexture.SampleLevel(linearClampSampler, clamp(uv + float2(texelSize.x, 0.0f), uvMin, uvMax), 0.0f).rgb;
	float3 h = sourceTexture.SampleLevel(linearClampSampler, clamp(uv + float2(0.0f, texelSize.y), uvMin, uvMax), 0.0f).rgb;

	//the upper bound matches the clamp on the center color and keeps infinite texels out of the filter.
	float4 ringLuminance = clamp(float4(LuminanceRec709(b), LuminanceRec709(d), LuminanceRec709(f), LuminanceRec709(h)), 0.0f, 64512.0f);
	float centerLuminance = max(LuminanceRec709(centerColor), 0.0f);

	float normalization = exposure / max(normalizationPoint, 1.0e-3f);
	ringLuminance *= normalization;
	centerLuminance *= normalization;

	float lobe = SharpenCASComputeLobe(ringLuminance, centerLuminance, sharpness, noiseRemoval);

	//resolve on luminance only, then apply it as a ratio so hue and saturation are preserved.
	//4 * lobe is never below -0.75, so this division is always safe.
	float sharpenedLuminance = (dot(ringLuminance, lobe.xxxx) + centerLuminance) / (4.0f * lobe + 1.0f);

	return min(centerColor * clamp(sharpenedLuminance / max(centerLuminance, SHARPEN_CAS_EPSILON), 0.0f, 4.0f), 64512.0f.xxx);
}

#endif //LIBRARY_CAS
