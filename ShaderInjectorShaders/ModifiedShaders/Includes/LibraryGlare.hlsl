//LibraryGlare.hlsl
//glare / starburst streaks for the final post process.
//this library owns the glare configuration, so the streak render pass and the final composite share one toggle.
//it is included explicitly by RenderPass_PostProcessFinal_GlareStreaks.hlsl and PixelShaderPass_PostProcessFinal.hlsl
//(not through ShaderIncludes.hlsl, so changing a glare setting only recompiles those two shaders).
//NOTE: this is separate from the game's own bloom (ENABLED_GLARE / GlareTexture in the final shader).

#ifndef LIBRARY_GLARE
//[NO CONFIG]
#define LIBRARY_GLARE

//|||||||||||||||||||||||||||||||||| CONFIGURATION - GLARE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - GLARE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - GLARE ||||||||||||||||||||||||||||||||||

//adds star shaped glare streaks (like a camera star filter) around bright parts of the image.
//the streaks are blurred along 4 directions (horizontal, vertical, and two diagonals) at a reduced resolution,
//then blended over the image in an energy conserving way, so only very bright sources produce visible streaks.
//OFF: the streak pass only clears its small texture and the final pass skips sampling it.

//adds star shaped glare streaks around really bright parts of the image (like a camera star filter)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Post Processing | Lens Flare/Glare
// #define GLARE_ENABLE

//(GLARE_ENABLE ONLY)
//how strong the glare is
//HIGHER VALUES: brighter, more visible streaks, but a softer image overall
//LOWER VALUES: only the brightest lights show streaks
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.05
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Post Processing | Lens Flare/Glare
#define GLARE_INTENSITY 0.05

//(GLARE_ENABLE ONLY)
//how many samples are taken along each streak, this also controls the length together with GLARE_SAMPLE_OFFSET
//HIGHER VALUES: smoother and longer streaks, but slower
//LOWER VALUES: faster, but long streaks can break up into dots
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 16
// [CONFIG RANGE]: [2, 32]
// [CONFIG CATEGORY]: Post Processing | Lens Flare/Glare
#define GLARE_SAMPLES 16

//spacing between streak samples, in pixels at 1080p (scaled with the screen height, so the look is the same at any
//resolution and glare downscale factor). this controls the streak length (GLARE_SAMPLES x GLARE_SAMPLE_OFFSET).
//large spacings automatically read from a blurrier mip, so the streak stays continuous instead of dotted.
//HIGHER VALUES: longer streaks
//LOWER VALUES: shorter, tighter streaks

//(GLARE_ENABLE ONLY)
//spacing between the streak samples, in pixels at 1080p (looks the same at any resolution)
//HIGHER VALUES: longer streaks
//LOWER VALUES: shorter, tighter streaks
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 6.0
// [CONFIG RANGE]: [0.5, 32.0]
// [CONFIG CATEGORY]: Post Processing | Lens Flare/Glare
#define GLARE_SAMPLE_OFFSET 6.0

//(GLARE_ENABLE ONLY)
//how quickly the streaks fade towards their tips
//HIGHER VALUES: streaks fade quickly, stays close to the light
//LOWER VALUES: streaks stay bright all the way to the tip (0 = no fade)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 3.0
// [CONFIG RANGE]: [0.0, 10.0]
// [CONFIG CATEGORY]: Post Processing | Lens Flare/Glare
#define GLARE_FALLOFF 3.0

//(GLARE_ENABLE ONLY)
//how strong the two diagonal streaks are, 1 is an even 8 point star and 0 is a 4 point cross (faster)
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Post Processing | Lens Flare/Glare
#define GLARE_DIAGONAL_WEIGHT 0.5

//(GLARE_ENABLE ONLY)
//rotates the whole star, in degrees
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0
// [CONFIG RANGE]: [0.0, 90.0]
// [CONFIG CATEGORY]: Post Processing | Lens Flare/Glare
#define GLARE_ROTATION 0.0

//chromatic dispersion of the glare: the final pass samples the upsampled glare 3 times, once per color channel.
//green is sampled in place, red and blue a fixed number of pixels to either side horizontally (the red copy of the glare
//appears shifted left, the blue copy right), which splits the streaks into color fringes. the offset is constant (it only depends on the screen resolution).
//costs two extra glare samples per pixel in the final pass (8 extra bilinear taps with GLARE_UPSAMPLE_BICUBIC).

//(GLARE_ENABLE ONLY)
//splits the streaks into slight rainbow colors, like an actual camera lens
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Post Processing | Lens Flare/Glare
// #define GLARE_CHROMATIC_DISPERSION_ENABLE

//(GLARE_CHROMATIC_DISPERSION_ENABLE ONLY)
//how far the colors get pulled apart, in pixels at 1080p
//HIGHER VALUES: wider color fringes (really high values will just show separate copies)
//LOWER VALUES: more subtle color fringes
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 4.0
// [CONFIG RANGE]: [0.0, 32.0]
// [CONFIG CATEGORY]: Post Processing | Lens Flare/Glare
#define GLARE_CHROMATIC_DISPERSION_SHIFT 4.0

//(GLARE_ENABLE ONLY)
//smoothly upsamples the streaks to full resolution
//OFF: slightly faster, but the streaks can look blocky
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Post Processing | Lens Flare/Glare
#define GLARE_UPSAMPLE_BICUBIC

//|||||||||||||||||||||||||||||||||| STREAKS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STREAKS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STREAKS ||||||||||||||||||||||||||||||||||
//all four directional blurs read the same source independently, so they are evaluated in one pass:
//the result is identical to four separate blur passes followed by a combine pass, without three extra
//render targets, their writes/reads, and the extra draws and barriers.

//weight of a tap at normalized streak distance t (0 = center, 1 = tip).
float GlareTapWeight(float t)
{
	return exp2(-max(GLARE_FALLOFF, 0.0f) * t);
}

//sum of all tap weights (center + both sides of every direction). everything is a compile-time constant,
//so the compiler folds this into the final scale.
float GlareTotalWeight(float directionWeightSum)
{
	float sideWeight = 0.0f;

	[unroll]
	for (int sampleIndex = 1; sampleIndex <= GLARE_SAMPLES; ++sampleIndex)
		sideWeight += GlareTapWeight((float)sampleIndex / (float)GLARE_SAMPLES);

	return 1.0f + 2.0f * directionWeightSum * sideWeight;
}

//one streak tap pair (both sides of the light) along a direction given in texels.
float3 GlareSampleStreakPair(
	Texture2D<float4> sourceTexture,
	SamplerState linearClampSampler,
	float2 uv,
	float2 uvOffset,
	float lod)
{
	float3 colorA = sourceTexture.SampleLevel(linearClampSampler, uv + uvOffset, lod).rgb;
	float3 colorB = sourceTexture.SampleLevel(linearClampSampler, uv - uvOffset, lod).rgb;
	return colorA + colorB;
}

//computes the combined starburst at this glare texel.
//sourceTexture is the scene color mip chain (mip 0 = full resolution), pixelPosition/uv are the fullscreen pass inputs.
float3 GlareComputeStreaks(
	Texture2D<float4> sourceTexture,
	SamplerState linearClampSampler,
	float2 pixelPosition,
	float2 uv)
{
	uint sourceWidth;
	uint sourceHeight;
	uint sourceMipCount;
	sourceTexture.GetDimensions(0u, sourceWidth, sourceHeight, sourceMipCount);

	//fullscreen pass uv = pixel center / target size, so this recovers the glare texture size without constants.
	float2 outputSize = max(round(pixelPosition / max(uv, 1.0e-6f.xx)), 1.0f.xx);
	float2 outputTexelSize = rcp(outputSize);

	//the matching mip of the scene color pyramid is the downsampled source (glare downscale 4x = mip 2).
	float maximumLod = (float)(sourceMipCount - 1u);
	float baseLod = clamp(round(log2(max((float)sourceHeight / outputSize.y, 1.0f))), 0.0f, maximumLod);

	//tap spacing in glare texels. a bilinear tap covers 2 texels of its mip, so spacings past that read a coarser
	//mip to keep the streak continuous (mip is point-selected, keeping every tap a single bilinear fetch).
	float spacingTexels = max(GLARE_SAMPLE_OFFSET, 0.0f) * outputSize.y * (1.0f / 1080.0f);
	float tapLod = min(baseLod + max(ceil(log2(max(spacingTexels, 1.0e-3f)) - 1.0f), 0.0f), maximumLod);

	float rotation = radians(GLARE_ROTATION);
	float2 axisA = float2(cos(rotation), sin(rotation));
	float2 axisB = float2(-axisA.y, axisA.x);
	float2 diagonalA = (axisA + axisB) * 0.70710678f;
	float2 diagonalB = (axisB - axisA) * 0.70710678f;

	float diagonalWeight = saturate(GLARE_DIAGONAL_WEIGHT);
	float normalization = rcp(GlareTotalWeight(2.0f + 2.0f * diagonalWeight));

	float3 glare = sourceTexture.SampleLevel(linearClampSampler, uv, baseLod).rgb;

	[unroll]
	for (int sampleIndex = 1; sampleIndex <= GLARE_SAMPLES; ++sampleIndex)
	{
		float distanceTexels = spacingTexels * (float)sampleIndex;
		float tapWeight = GlareTapWeight((float)sampleIndex / (float)GLARE_SAMPLES);

		//1. left to right, 2. up to down
		float3 axial = GlareSampleStreakPair(sourceTexture, linearClampSampler, uv, axisA * distanceTexels * outputTexelSize, tapLod);
		axial += GlareSampleStreakPair(sourceTexture, linearClampSampler, uv, axisB * distanceTexels * outputTexelSize, tapLod);
		glare += axial * tapWeight;

		//3. diagonal 1, 4. diagonal 2 (compiled out entirely when the diagonal weight is 0)
		if (diagonalWeight > 0.0f)
		{
			float3 diagonal = GlareSampleStreakPair(sourceTexture, linearClampSampler, uv, diagonalA * distanceTexels * outputTexelSize, tapLod);
			diagonal += GlareSampleStreakPair(sourceTexture, linearClampSampler, uv, diagonalB * distanceTexels * outputTexelSize, tapLod);
			glare += diagonal * (tapWeight * diagonalWeight);
		}
	}

	//one clamp for the whole sum keeps an infinite source texel from reaching the R11G11B10 target.
	return min(max(glare * normalization, 0.0f.xxx), 64512.0f.xxx);
}

//|||||||||||||||||||||||||||||||||| UPSAMPLE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| UPSAMPLE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| UPSAMPLE ||||||||||||||||||||||||||||||||||
//the upsample back to full resolution happens inside the final pass fetch, so no full resolution glare texture
//is ever written or read back.

float3 GlareSampleUpsampled(Texture2D<float4> glareTexture, SamplerState linearClampSampler, float2 uv)
{
	#if defined(GLARE_UPSAMPLE_BICUBIC)
		uint glareWidth;
		uint glareHeight;
		glareTexture.GetDimensions(glareWidth, glareHeight);

		float2 glareSize = float2(max(glareWidth, 1u), max(glareHeight, 1u));
		float2 glareTexelSize = rcp(glareSize);
		float2 texelPosition = uv * glareSize - 0.5f;
		float2 baseTexel = floor(texelPosition);
		float2 fraction = texelPosition - baseTexel;

		//cubic B-spline weights; non-negative, so bright streaks never ring.
		float2 fraction2 = fraction * fraction;
		float2 fraction3 = fraction2 * fraction;
		float2 weight0 = (-fraction3 + 3.0f * fraction2 - 3.0f * fraction + 1.0f) * (1.0f / 6.0f);
		float2 weight1 = (3.0f * fraction3 - 6.0f * fraction2 + 4.0f) * (1.0f / 6.0f);
		float2 weight3 = fraction3 * (1.0f / 6.0f);
		float2 weight2 = 1.0f - weight0 - weight1 - weight3;

		//each pair of weights collapses into one bilinear tap.
		float2 group0 = weight0 + weight1;
		float2 group1 = weight2 + weight3;
		float2 uv0 = (baseTexel - 0.5f + weight1 / max(group0, 1.0e-6f)) * glareTexelSize;
		float2 uv1 = (baseTexel + 1.5f + weight3 / max(group1, 1.0e-6f)) * glareTexelSize;

		float3 glare = group0.y * (group0.x * glareTexture.SampleLevel(linearClampSampler, float2(uv0.x, uv0.y), 0.0f).rgb +
								   group1.x * glareTexture.SampleLevel(linearClampSampler, float2(uv1.x, uv0.y), 0.0f).rgb);
		glare += group1.y * (group0.x * glareTexture.SampleLevel(linearClampSampler, float2(uv0.x, uv1.y), 0.0f).rgb +
							 group1.x * glareTexture.SampleLevel(linearClampSampler, float2(uv1.x, uv1.y), 0.0f).rgb);
		return max(glare, 0.0f.xxx);
	#else
		return glareTexture.SampleLevel(linearClampSampler, uv, 0.0f).rgb;
	#endif
}

//|||||||||||||||||||||||||||||||||| CHROMATIC DISPERSION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CHROMATIC DISPERSION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CHROMATIC DISPERSION ||||||||||||||||||||||||||||||||||

//samples the upsampled glare: green in place, red at +GLARE_CHROMATIC_DISPERSION_SHIFT and blue at -SHIFT horizontally.
//the offset comes only from the glare texture's own size (same aspect as the screen), so it is identical every frame.
float3 GlareSampleDispersed(Texture2D<float4> glareTexture, SamplerState linearClampSampler, float2 uv)
{
	#if defined(GLARE_CHROMATIC_DISPERSION_ENABLE)
		uint glareWidth;
		uint glareHeight;
		glareTexture.GetDimensions(glareWidth, glareHeight);

		//1080p pixels -> screen pixels (x height / 1080) -> UV (/ width); the downscale factor cancels out.
		float2 shiftUV = float2(max(GLARE_CHROMATIC_DISPERSION_SHIFT, 0.0f) * (1.0f / 1080.0f) * (float)max(glareHeight, 1u) / (float)max(glareWidth, 1u), 0.0f);

		float red = GlareSampleUpsampled(glareTexture, linearClampSampler, uv + shiftUV).r;
		float green = GlareSampleUpsampled(glareTexture, linearClampSampler, uv).g;
		float blue = GlareSampleUpsampled(glareTexture, linearClampSampler, uv - shiftUV).b;
		return float3(red, green, blue);
	#else
		return GlareSampleUpsampled(glareTexture, linearClampSampler, uv);
	#endif
}

//energy conserving composite, like BLOOM_PHYSICAL: the glare is a normalized redistribution of the scene's own light.
float3 ApplyGlareStreaks(float3 sceneColor, Texture2D<float4> glareTexture, SamplerState linearClampSampler, float2 uv)
{
	float3 glare = min(GlareSampleDispersed(glareTexture, linearClampSampler, uv), 64512.0f.xxx);
	return lerp(sceneColor, glare, saturate(GLARE_INTENSITY));
}

#endif //LIBRARY_GLARE
