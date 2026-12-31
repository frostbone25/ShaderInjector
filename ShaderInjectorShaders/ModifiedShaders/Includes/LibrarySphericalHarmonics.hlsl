//LibrarySphericalHarmonics.hlsl.hlsl

#include "LibraryMath.hlsl"

//include guard
#ifndef LIBRARY_SPHERICAL_HARMONICS
//[NO CONFIG]
#define LIBRARY_SPHERICAL_HARMONICS

//||||||||||||||||||||||||||||||| CONSTANTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONSTANTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONSTANTS |||||||||||||||||||||||||||||||
//NOTE: it looks like unfortunately probe data is very similar to ambient cube?
//this is perplexing and unfortunately means I can't do some cool shading stuff... but....
//we can convert this "ambient cube" into spherical harmonics by reprojecting ambient cube into SH coefficents
//this will allow us to do stuff with spherical harmonics!

//precomputed constants
static const float SH_Y00  = 0.2820947918f;
static const float SH_Y1   = 0.4886025119f;
static const float SH_Y20  = 0.3153915653f;
static const float SH_Y21  = 1.0925484306f;
static const float SH_Y22  = 0.5462742153f;

static const float SH_Y00_A = SH_Y00 * 4.1887902f; //4.1887902f = (4.0f * PI / 3.0f)
static const float SH_Y1_PI = SH_Y1 * MATH_PI;
static const float SH_Y20_A = SH_Y20 * 1.675516f; //1.675516f = (8.0f * PI / 15.0f)
static const float SH_Y22_A = SH_Y22 * 1.675516f; //1.675516f = (8.0f * PI / 15.0f)

//||||||||||||||||||||||||||||||| STRUCTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STRUCTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| STRUCTS |||||||||||||||||||||||||||||||

//the games ambient-cube projection has one shared chromaticity and only six non-zero scalar coefficients.
//normally i'd keep this fleshed out... but that's not entirely optimal performance wise
//lugging around 9 float3 coefficents will kind of inflate things
struct SimplifiedSH2
{
	float3 Chromaticity;
	float Coefficient0;
	float Coefficient1;
	float Coefficient2;
	float Coefficient3;
	float Coefficient6;
	float Coefficient8;
};

struct SphericalHarmonicsL1
{
    //order 0
	float3 Coefficient0;

    //order 1
	float3 Coefficient1;
	float3 Coefficient2;
	float3 Coefficient3;
};

struct SphericalHarmonicsL2
{
    //order 0
	float3 Coefficient0;

    //order 1
	float3 Coefficient1;
	float3 Coefficient2;
	float3 Coefficient3;

    //order 2
	float3 Coefficient4;
	float3 Coefficient5;
	float3 Coefficient6;
    float3 Coefficient7;
    float3 Coefficient8;
};

struct SphericalHarmonicsDominantLight
{
    float3 Direction;
    float3 HighlightRadiance;
    float  Directionality;
	float  MomentLength;
};

//||||||||||||||||||||||||||||||| FUNCTIONS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FUNCTIONS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| FUNCTIONS |||||||||||||||||||||||||||||||

float EvaluateSphericalHarmonicsScalar(SimplifiedSH2 sh, float3 direction)
{
	float value = sh.Coefficient0 * SH_Y00;
	value += SH_Y1 * dot(float3(sh.Coefficient3, sh.Coefficient1, sh.Coefficient2), direction);
	value += sh.Coefficient6 * SH_Y20 * (3.0f * direction.z * direction.z - 1.0f);
	value += sh.Coefficient8 * SH_Y22 * (direction.x * direction.x - direction.y * direction.y);
	return value;
}

float3 EvaluateSphericalHarmonics(SimplifiedSH2 sh, float3 direction)
{
	return sh.Chromaticity * EvaluateSphericalHarmonicsScalar(sh, direction);
}

//reference - https://highperformancegraphics.org/untracked/2025/presentations/Pa5_1_hpg_2025_slides.pdf
//equation 12 in the HPG 2025 paper attenuates SH band l by exp(-l(l+1)/(2*kappa)) with kappa = 1/alpha.
//this gives the raw exp(-0.5*l(l+1)*alpha) weight.
float2 GetGlossySHBandWeights(float alpha)
{
	float l1RawWeight = exp(-alpha);
	float l2RawWeight = l1RawWeight * l1RawWeight * l1RawWeight;

	//x: exp(-1)
    //y: exp(-3)
	const float2 fullyRoughWeight = float2(0.3678794412f, 0.0497870684f);
	const float2 inverseWeightRange = float2(1.5819767069f, 1.0523956965f);
	return saturate((float2(l1RawWeight, l2RawWeight) - fullyRoughWeight) * inverseWeightRange);
}

float3 EvaluateRoughnessFilteredRadiance(SimplifiedSH2 irradianceSH, float3 direction, float alpha)
{
	float2 bandWeights = GetGlossySHBandWeights(alpha);

	float value = irradianceSH.Coefficient0 * MATH_PI_INV * SH_Y00;
	value += bandWeights.x * 0.47746482927568f * SH_Y1 * dot(float3(irradianceSH.Coefficient3, irradianceSH.Coefficient1, irradianceSH.Coefficient2), direction);
	value += bandWeights.y * 1.273239544735162f * (irradianceSH.Coefficient6 * SH_Y20 * (3.0f * direction.z * direction.z - 1.0f) + irradianceSH.Coefficient8 * SH_Y22 * (direction.x * direction.x - direction.y * direction.y));

	return irradianceSH.Chromaticity * value;
}

//||||||||||||||||||||||||||||||| HALLUCINATED ZH3 |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| HALLUCINATED ZH3 |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| HALLUCINATED ZH3 |||||||||||||||||||||||||||||||

float3 EvaluateIrradianceZH3Hallucinated(
	SimplifiedSH2 irradianceSH,
	float3 direction,
	float3 dominantAxis,
	float momentLength)
{
    //original input already contains the Lambert-convolved L0/L1 bands.
	float value = irradianceSH.Coefficient0 * SH_Y00;
	value += SH_Y1 * dot(float3(
		irradianceSH.Coefficient3,
		irradianceSH.Coefficient1,
		irradianceSH.Coefficient2), direction);

	float radianceL0 = irradianceSH.Coefficient0 * MATH_PI_INV;
	float zonalL1Coefficient = momentLength * 0.47746482927568f;
	float ratio = min(zonalL1Coefficient / max(radianceL0, 1e-6f), 1.7320508076f);
	float radianceL2Coefficient = radianceL0 * (0.08f * ratio + 0.6f * ratio * ratio);

	float z = dot(dominantAxis, direction);
	value += radianceL2Coefficient * MATH_PI_INV4 * SH_Y20 * (3.0f * z * z - 1.0f);

	return irradianceSH.Chromaticity * value;
}

//||||||||||||||||||||||||||||||| SPHERICAL HARMONICS DOMINANT DIRECTION |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SPHERICAL HARMONICS DOMINANT DIRECTION |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SPHERICAL HARMONICS DOMINANT DIRECTION |||||||||||||||||||||||||||||||

SphericalHarmonicsDominantLight ExtractDominantLight(SimplifiedSH2 irradianceSH)
{
    float3 firstMoment = float3(
        irradianceSH.Coefficient3, // X
        irradianceSH.Coefficient1, // Y
        irradianceSH.Coefficient2  // Z
    );

    float momentLength = length(firstMoment);
    float dcCoefficient = max(irradianceSH.Coefficient0, 1e-6f);
    float averageRadiance = max(irradianceSH.Coefficient0 * SH_Y00, 0.0f);

    SphericalHarmonicsDominantLight light;
    light.Direction = momentLength > 1e-6f ? firstMoment / momentLength : float3(0.0f, 0.0f, 1.0f);
    light.Directionality = saturate((SH_Y00 / SH_Y1) * momentLength / dcCoefficient);
	light.MomentLength = momentLength;

	float peakRadiance = max(EvaluateSphericalHarmonicsScalar(irradianceSH, light.Direction), 0.0f);
    light.HighlightRadiance = irradianceSH.Chromaticity * (max(peakRadiance - averageRadiance, 0.0f) * light.Directionality);

    return light;
}

#endif //LIBRARY_SPHERICAL_HARMONICS