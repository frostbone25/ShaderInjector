//LibraryColor.hlsl

//include guard
#ifndef LIBRARY_COLOR
//[NO CONFIG]
#define LIBRARY_COLOR

//||||||||||||||||||||||||||||||| VIGNETTE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| VIGNETTE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| VIGNETTE |||||||||||||||||||||||||||||||

float Vignette(float2 uv, float radius, float smoothness) 
{
	float diff = radius - distance(uv, float2(0.5, 0.5));
	return smoothstep(-smoothness, smoothness, diff);
}

//||||||||||||||||||||||||||||||| LUMINANCE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| LUMINANCE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| LUMINANCE |||||||||||||||||||||||||||||||

//reference - https://github.com/chendi-YU/UnrealEngine/blob/master/Engine/Shaders/Common.usf
//this is old but fairly common... though in our case the other rec709 is more appropriate
float Luminance(float3 linearColor)
{
    return dot(linearColor, float3(0.3f, 0.59f, 0.11f));
}

//should be using this one
float LuminanceRec709(float3 linearColor)
{
    return dot(linearColor, float3(0.212639f, 0.715169f, 0.072192f));
}

//||||||||||||||||||||||||||||||| LINEAR / GAMMA |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| LINEAR / GAMMA |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| LINEAR / GAMMA |||||||||||||||||||||||||||||||

//Gamma20
float  Gamma20ToLinear(float  c) { return c * c; }
float3 Gamma20ToLinear(float3 c) { return c.rgb * c.rgb; }
float4 Gamma20ToLinear(float4 c) { return float4(Gamma20ToLinear(c.rgb), c.a); }

float  LinearToGamma20(float  c) { return sqrt(c); }
float3 LinearToGamma20(float3 c) { return sqrt(c.rgb); }
float4 LinearToGamma20(float4 c) { return float4(LinearToGamma20(c.rgb), c.a); }

//Gamma22
float  Gamma22ToLinear(float  c) { return PositivePow(c, 2.2); }
float3 Gamma22ToLinear(float3 c) { return PositivePow(c.rgb, float3(2.2, 2.2, 2.2)); }
float4 Gamma22ToLinear(float4 c) { return float4(Gamma22ToLinear(c.rgb), c.a); }

float  LinearToGamma22(float  c) { return PositivePow(c, 0.454545454545455); }
float3 LinearToGamma22(float3 c) { return PositivePow(c.rgb, float3(0.454545454545455, 0.454545454545455, 0.454545454545455)); }
float4 LinearToGamma22(float4 c) { return float4(LinearToGamma22(c.rgb), c.a); }

//||||||||||||||||||||||||||||||| LINEAR / SRGB |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| LINEAR / SRGB |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| LINEAR / SRGB |||||||||||||||||||||||||||||||

float SRGBToLinear(float c)
{
	if (c < 0.04045f)
		return c * (1.0f / 12.92f);

	return exp2(log2((c + 0.055f) * (1.0f / 1.055f)) * 2.4f);
}

float LinearToSRGB(float l)
{
	if (l < 0.0031308f)
		return l * 12.92f;

	return (pow(l, 1.0f / 2.4f) * 1.055f) - 0.055f;
}

float3 SRGBToLinear(float3 c)
{
	return float3(SRGBToLinear(c.r), SRGBToLinear(c.g), SRGBToLinear(c.b));
}

float3 LinearToSRGB(float3 l)
{
	return float3(LinearToSRGB(l.r), LinearToSRGB(l.g), LinearToSRGB(l.b));
}

//||||||||||||||||||||||||||||||| REC 709 / REC 2020 |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| REC 709 / REC 2020 |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| REC 709 / REC 2020 |||||||||||||||||||||||||||||||

float3 Rec709ToRec2020(float3 rgb)
{
    const float3x3 M = float3x3(
        0.6274040, 0.3292820, 0.0433136,
        0.0690970, 0.9195400, 0.0113612,
        0.0163916, 0.0880132, 0.8955950
    );

    return mul(M, rgb);
}

float3 Rec2020ToRec709(float3 rgb)
{
    const float3x3 M = float3x3(
         1.6604910, -0.5876411, -0.0728499,
        -0.1245505,  1.1328999, -0.0083494,
        -0.0181508, -0.1005789,  1.1187297
    );

    return mul(M, rgb);
}

//||||||||||||||||||||||||||||||| HSL |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| HSL |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| HSL |||||||||||||||||||||||||||||||

float3 HslToRgb(float3 hsl) 
{
	float H = hsl.x; // Hue [0,1]
	float S = hsl.y; // Saturation [0,1]
	float L = hsl.z; // Lightness [0,1]
	float C = (1.0 - abs(2.0 * L - 1.0)) * S;  // Chroma
	float X = C * (1.0 - abs(fmod(H * 6.0, 2.0) - 1.0));  
	float m = L - C * 0.5;  
	float3 rgb = float3(0, 0, 0);

	if (H < 1.0 / 6.0) 
		rgb = float3(C, X, 0.0);
	else if (H < 2.0 / 6.0) 
		rgb = float3(X, C, 0.0);
	else if (H < 3.0 / 6.0) 
		rgb = float3(0.0, C, X);
	else if (H < 4.0 / 6.0) 
		rgb = float3(0.0, X, C);
	else if (H < 5.0 / 6.0) 
		rgb = float3(X, 0.0, C);
	else 
		rgb = float3(C, 0.0, X);

	return rgb + m;
}

//||||||||||||||||||||||||||||||| DEBUG |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DEBUG |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| DEBUG |||||||||||||||||||||||||||||||

//draws a colorful gradient pattern for checking colors
float3 GrangerRainbow(float2 uv) 
{
	float3 hsl = float3(uv.x, min((1.0 - uv.y) * 2.0, 1.0), min((uv.y), 0.5));
	float3 rainbow = HslToRgb(hsl) * (1.0f + (uv.y)) * 2;
	return rainbow;
}

//||||||||||||||||||||||||||||||| LERP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| LERP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| LERP |||||||||||||||||||||||||||||||

//this exists because in local light shader when during "night time" for the time of day mode in order to properly balance
//the exposure of the light sources, I applied a reinhard tonemap with LerpHDR
//while this worked, this created issues that led in some cases the original chromaticity becoming pure white and lost
//this preserves the chromaticity completely
float3 LerpHDRPreserveColor(float3 originalColor, float3 targetColor, float transition)
{
    const float EPSILON = 1e-5;

    originalColor = max(originalColor, 0.0);
    targetColor   = max(targetColor, 0.0);

    float originalLuminance = max(LuminanceRec709(originalColor), EPSILON);
    float targetLuminance = max(LuminanceRec709(targetColor), EPSILON);

    float interpolatedLuminance = exp2(lerp(log2(originalLuminance), log2(targetLuminance), saturate(transition)));

    // Use the target color's chromaticity.
    float3 targetChromaticity = targetColor / targetLuminance;

    return targetChromaticity * interpolatedLuminance;
}

//||||||||||||||||||||||||||||||| COLOR ADJUSTMENTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| COLOR ADJUSTMENTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| COLOR ADJUSTMENTS |||||||||||||||||||||||||||||||
//not in the original game, but just granting more control to users to tune their image

//converts a white balance offset into the LMS (CAT02) response of the matching white point.
//the white point slides along the CIE daylight locus for temperature, and off of it (green/magenta) for tint.
float3 WhiteBalanceToLMS(float temperature, float tint)
{
    //D65 white point chromaticity, cooler whites sit closer together so that side moves in smaller steps.
    float x = 0.31271f - temperature * (temperature < 0.0f ? 0.0833f : 0.0417f);
    float y = 2.87f * x - 3.0f * x * x - 0.27509507f + tint * 0.0417f;

    float3 XYZ = float3(x / y, 1.0f, (1.0f - x - y) / y);

    const float3x3 XYZToLMS = float3x3(
         0.7328, 0.4296, -0.1624,
        -0.7036, 1.6975,  0.0061,
         0.0030, 0.0136,  0.9834
    );

    return mul(XYZToLMS, XYZ);
}

//photographic white balance on linear rec709 color, both controls are [-1, 1] and 0 is neutral.
//temperature: negative = cooler (blue), positive = warmer (amber)
//tint: negative = green, positive = magenta
//the brightness of neutral colors is preserved, so this only shifts color and not exposure.
float3 WhiteBalance(float3 color, float temperature, float tint)
{
    const float3x3 Rec709ToLMS = float3x3(
        0.390405, 0.549941, 0.00892632,
        0.0708416, 0.963172, 0.00135775,
        0.0231082, 0.128021, 0.936245
    );

    const float3x3 LMSToRec709 = float3x3(
         2.85847,  -1.62879,  -0.0248910,
        -0.210182,  1.15820,   0.000324281,
        -0.0418120, -0.118169, 1.06867
    );

    float3 balance = WhiteBalanceToLMS(0.0f, 0.0f) / WhiteBalanceToLMS(clamp(temperature, -1.0f, 1.0f), clamp(tint, -1.0f, 1.0f));

    float3 balancedColor = mul(LMSToRec709, mul(Rec709ToLMS, color) * balance);
    float3 balancedWhite = mul(LMSToRec709, mul(Rec709ToLMS, 1.0f.xxx) * balance);

    //very saturated colors can land outside of rec709, clip them so later adjustments stay valid.
    return max(balancedColor / LuminanceRec709(balancedWhite), 0.0f.xxx);
}

float3 ColorAdjustments(
    float3 inputColor,
    float adjustmentTemperature,
    float adjustmentTint,
    float3 adjustmentLift,
    float adjustmentBrightnessEV,
    float3 adjustmentGain,
    float adjustmentContrastPivot,
    float adjustmentContrast,
    float adjustmentSaturation,
    float adjustmentVibrance,
    float adjustmentTintFactor,
    float3 adjustmentTintColor,
    float adjustmentGamma)
{
    float3 color = inputColor;

    //white balance corrects the scene color first, skipped when neutral so the default image is untouched.
    if (adjustmentTemperature != 0.0f || adjustmentTint != 0.0f)
        color = WhiteBalance(color, adjustmentTemperature, adjustmentTint);

    //lift adjusts the black level.
    color += adjustmentLift;

    //brightness expressed as exposure stops.
    color *= exp2(adjustmentBrightnessEV);

    //per-channel gain.
    color *= adjustmentGain;

    //contrast around a configurable linear-light pivot.
    color = (color - adjustmentContrastPivot.xxx) * adjustmentContrast + adjustmentContrastPivot.xxx;

    //prevent negative values from creating invalid gamma results.
    color = max(color, 0.0f.xxx);

    //standard saturation.
    //float luminance = Luminance(color);
	float luminance = LuminanceRec709(color);
    color = lerp(luminance.xxx, color, adjustmentSaturation);

    //vibrance affects less-saturated colors more strongly.
    //luminance = Luminance(color);
	luminance = LuminanceRec709(color);

    float channelMax = max(color.r, max(color.g, color.b));
    float channelMin = min(color.r, min(color.g, color.b));
    float chroma = channelMax - channelMin;

    float vibranceAmount = adjustmentVibrance * (1.0f - saturate(chroma));

    color = lerp(luminance.xxx, color, max(0.0f, 1.0f + vibranceAmount));

    //multiplicative tinting preserves black.
    float3 tintMultiplier = lerp(1.0f.xxx, max(adjustmentTintColor, 0.0f.xxx), saturate(adjustmentTintFactor));

    color *= tintMultiplier;

    //artistic gamma. Gamma > 1 brightens the midtones.
    color = pow(max(color, 0.0f.xxx), rcp(max(adjustmentGamma, 1.0e-4f)));

    return color;
}

#endif //LIBRARY_COLOR