//LibraryTimeOfDay.hlsl

//include guard
#ifndef LIBRARY_TIME_OF_DAY
//[NO CONFIG]
#define LIBRARY_TIME_OF_DAY

//[NO CONFIG]
#define TIME_OF_DAY_ZENITH_DIRECTION float3(0, 0, 1)

//how bright the moonlight is at night (this also controls how bright the visible moon is in the dynamic sky)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define TIME_OF_DAY_NIGHT_MOONLIGHT_EXPOSURE 2.5
//(GLOBAL_MODE_TIME_OF_DAY ONLY)
//color of the moonlight when the moon is high up in the sky (red, green, blue)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define TIME_OF_DAY_NIGHT_MOONLIGHT_COLOR_ZENITH float3(0.2, 0.45, 1.0)
//(GLOBAL_MODE_TIME_OF_DAY ONLY)
//color of the moonlight when the moon is low at the horizon (red, green, blue)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define TIME_OF_DAY_NIGHT_MOONLIGHT_COLOR_HORIZON float3(0.1, 0.25, 1.0)

//(GLOBAL_MODE_TIME_OF_DAY ONLY)
//extra brightness for the sunlight (1 = normal)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define TIME_OF_DAY_SUNLIGHT_EXPOSURE_BOOST 1.0
//(GLOBAL_MODE_TIME_OF_DAY ONLY)
//color of the sunlight when the sun is high up, around midday (red, green, blue)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define TIME_OF_DAY_NIGHT_SUNLIGHT_ZENITH_COLOR float3(1.0, 0.95, 0.9)
//(GLOBAL_MODE_TIME_OF_DAY ONLY)
//color of the sunlight when the sun is about halfway down, in the morning/evening (red, green, blue)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define TIME_OF_DAY_NIGHT_SUNLIGHT_MIDDLE_COLOR float3(1.0, 0.4, 0.0)
//(GLOBAL_MODE_TIME_OF_DAY ONLY)
//color of the sunlight at sunrise/sunset, when the sun is right at the horizon (red, green, blue)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define TIME_OF_DAY_NIGHT_SUNLIGHT_HORIZON_COLOR float3(1.0, 0.15, 0.0)

//(GLOBAL_MODE_TIME_OF_DAY AND GLOBAL_MODE_TIME_OF_DAY_FIX_LOCAL_LIGHT_INTENSITY_BALANCE ONLY)
//how bright local lights are at night, after their brightness got evened out
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define TIME_OF_DAY_NIGHT_LOCAL_LIGHT_REBALANCE_EXPOSURE 100000.0

//(GLOBAL_MODE_TIME_OF_DAY ONLY)
//how bright areas in shadow are at night
//HIGHER VALUES: easier to see at night
//LOWER VALUES: darker nights
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define TIME_OF_DAY_NIGHT_AMBIENT_EXPOSURE 0.1

//(GLOBAL_MODE_TIME_OF_DAY AND CAMERA_AMBIENT_LIGHT ONLY)
//how bright the camera light is at night compared to the day (0.5 = half as bright)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define TIME_OF_DAY_NIGHT_AMBIENT_CAMERA_LIGHT_EXPOSURE_MULTIPLIER 0.5
//(GLOBAL_MODE_TIME_OF_DAY AND CAMERA_AMBIENT_LIGHT ONLY)
//how far the camera light reaches at night compared to the day (2 = twice as far)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define TIME_OF_DAY_NIGHT_AMBIENT_CAMERA_LIGHT_RANGE_MULTIPLIER 7.5
//(GLOBAL_MODE_TIME_OF_DAY AND CAMERA_AMBIENT_LIGHT ONLY)
//color of the camera light at night (red, green, blue), default is a cool blue
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Time Of Day
#define TIME_OF_DAY_NIGHT_AMBIENT_CAMERA_LIGHT_TINT float3(0.5, 0.75, 1.0)

bool SunlightExists(float4 View_DirectionalLightColor, float3 View_DirectionalLightDirection)
{
    return any(View_DirectionalLightColor);
    //return any(View_DirectionalLightColor) || any(View_DirectionalLightDirection);
}

float3 GetDynamicSunlightColor(float lerpFactor)
{
    return Lerp3(
        TIME_OF_DAY_NIGHT_SUNLIGHT_HORIZON_COLOR, 
        TIME_OF_DAY_NIGHT_SUNLIGHT_MIDDLE_COLOR, 
        TIME_OF_DAY_NIGHT_SUNLIGHT_ZENITH_COLOR, 
        lerpFactor);
}

float3 GetDynamicMoonlightColor(float lerpFactor)
{
    return lerp(
        TIME_OF_DAY_NIGHT_MOONLIGHT_COLOR_HORIZON, 
        TIME_OF_DAY_NIGHT_MOONLIGHT_COLOR_ZENITH, 
        lerpFactor);
}

//courtesy of YIIS via scenery mod (thank you!!!) so heres the explanation and reasoning behind this...
//currently all of the base game lighting shaders have a "View" cbuffer provided to them
//this contains a vast majority of properties from the engine itself that are critically important
//some of them are used, some of them are not, but the most important ones to make all of this work is the followimg...
// float4 View_DirectionalLightColor
// float3 View_DirectionalLightDirection
//these cbuffers reliably (from most of the testing anyway) give us the color and direction of the "directional light" that is in the game world
//the directional light of course is primarily for the sun that lights the game world, and since it's provided within the "View" cbuffer which is given to all shaders
//across all of the primary/core game shaders that we modify we can effectively track the direction and color of the directional light allowing us to do a time of day
//
//now a couple of things here built with the scenery mod (thanks YIIS) 
//
// - even though we have control over the directional light direction, we can't move or rotate the CSM shadowmaps which is critical for correct direct lighting
//scenery time-of-day feature moves the sun and handles all of this for us fortunately
//
// - there is no accurate way to determine what is "moonlight" and what is "daylight"
//we only have access to the directional light direction which is always a 3 component vector, and the color vector which is 4 components
//for directional light colors the first 3 components are always used for obvious sunlight coloring/intensity, but the alpha component appears unused
//because we dont want night to be "pitch black" and want moonlight, scenery effectively "reverse" the directional light when it dips below the horizon, allowing us to get our moonlighting (and shadows for it)
//but to allow us to properly discriminate if it's moonlight, the alpha component of the directional light becomes 0 to indicate it is now moonlight
//when it is "daytime" the alpha value becomes 1
bool IsDaylight(float4 View_DirectionalLightColor)
{
    return View_DirectionalLightColor.a > 0;
}

bool IsMoonlight(float4 View_DirectionalLightColor)
{
    return !IsDaylight(View_DirectionalLightColor);
}

float3 GetSunlightDirection(float4 View_DirectionalLightColor, float3 View_DirectionalLightDirection)
{
    if(IsDaylight(View_DirectionalLightColor))
        return View_DirectionalLightDirection;
    else
        return -View_DirectionalLightDirection;
}

float3 GetMoonlightDirection(float4 View_DirectionalLightColor, float3 View_DirectionalLightDirection)
{
    if(IsDaylight(View_DirectionalLightColor))
        return -View_DirectionalLightDirection;
    else
        return View_DirectionalLightDirection;
}

float GetSunDotProduct(float3 View_DirectionalLightDirection)
{
    return dot(View_DirectionalLightDirection, TIME_OF_DAY_ZENITH_DIRECTION);
}

float GetDayLerpTerm(float dotProductSun)
{
    return max(0.0f, dotProductSun);
}

float GetNightLerpTerm(float dotProductSun)
{
    return saturate(abs(min(0.0f, dotProductSun)) * 75.0f);
}

float GetNightLerpTerm(float4 View_DirectionalLightColor, float3 View_DirectionalLightDirection)
{
    if(!SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection))
        return 0.0f;

    float3 vector_moonDirection = GetMoonlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);
    float dotProductMoon = dot(vector_moonDirection, TIME_OF_DAY_ZENITH_DIRECTION);

    return saturate(dotProductMoon * 5.0f);
}

//this is an important part for our overall lighting which helps keep everything at night time accurately "exposed" and balanced correctly
//for most of the game world there are 100s (upwards of 1000s overall) of manually placed post process volumes scattered that set color/exposure settings for certain areas
//everything for the most part is authored for "daytime" but in night time this can pose a problem for us, as going through areas and interior spaces means there are unrealistic exposure adjustments
//those exposure adjustments will throw off the balancing of the light values when we do "night" lighting so to counter this, we will effectively "undo" these exposure adjustments
//that way at "night time" everything exposure wise is locked within the game world, no more adjustments when going through areas in the game
//this helps us significantly and importantly keeps the local light sources during night time fairly bright and untouched, especially when going from exterior to interior
//inside/interior spaces populated with light sources should be the brightest areas during night-time, while outside remains dark
//
//within the View cbuffer we have the following values...
// float View_PreExposure : packoffset(c164.y);
// float View_OneOverPreExposure : packoffset(c164.z);
float GetPreExposure(
    float4 View_DirectionalLightColor, 
    float3 View_DirectionalLightDirection,
    float View_PreExposure, 
    float View_OneOverPreExposure)
{
    #if defined(GLOBAL_MODE_TIME_OF_DAY)
        if(!SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection))
            return View_PreExposure;

        float3 vector_moonDirection = GetMoonlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);
        float dotProduct = dot(vector_moonDirection, TIME_OF_DAY_ZENITH_DIRECTION);
        float lerpFactor = saturate(dotProduct * 5.0f);

        return LerpHDR(1.0f, View_PreExposure, 1.0f - lerpFactor);
    #else
        return View_PreExposure;
    #endif
}

float GetOneOverPreExposure(
    float4 View_DirectionalLightColor, 
    float3 View_DirectionalLightDirection,
    float View_PreExposure, 
    float View_OneOverPreExposure)
{
    #if defined(GLOBAL_MODE_TIME_OF_DAY)
        if(!SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection))
            return View_OneOverPreExposure;

        float3 vector_moonDirection = GetMoonlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);
        float dotProduct = dot(vector_moonDirection, TIME_OF_DAY_ZENITH_DIRECTION);
        float lerpFactor = saturate(dotProduct * 5.0f);

        return LerpHDR(1.0f, View_OneOverPreExposure, 1.0f - lerpFactor);
    #else
        return View_OneOverPreExposure;
    #endif
}

float GetPreviousPreExposure(
    float4 View_DirectionalLightColor, 
    float3 View_DirectionalLightDirection,
    float View_PreviousPreExposure, 
    float View_PreviousOneOverPreExposure)
{
    #if defined(GLOBAL_MODE_TIME_OF_DAY)
        if(!SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection))
            return View_PreviousPreExposure;

        float3 vector_moonDirection = GetMoonlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);
        float dotProduct = dot(vector_moonDirection, TIME_OF_DAY_ZENITH_DIRECTION);
        float lerpFactor = saturate(dotProduct * 5.0f);

        return LerpHDR(1.0f, View_PreviousPreExposure, 1.0f - lerpFactor);
    #else
        return View_PreviousPreExposure;
    #endif
}

float GetPreviousOneOverPreExposure(
    float4 View_DirectionalLightColor, 
    float3 View_DirectionalLightDirection,
    float View_PreviousPreExposure, 
    float View_PreviousOneOverPreExposure)
{
    #if defined(GLOBAL_MODE_TIME_OF_DAY)
        if(!SunlightExists(View_DirectionalLightColor, View_DirectionalLightDirection))
            return View_PreviousOneOverPreExposure;

        float3 vector_moonDirection = GetMoonlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection);
        float dotProduct = dot(vector_moonDirection, TIME_OF_DAY_ZENITH_DIRECTION);
        float lerpFactor = saturate(dotProduct * 5.0f);

        return LerpHDR(1.0f, View_PreviousOneOverPreExposure, 1.0f - lerpFactor);
    #else
        return View_PreviousOneOverPreExposure;
    #endif
}

//|||||||||||||||||||||||||||||||||| PRECOMPUTED SPHERICAL HARMONIC HDRIS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| PRECOMPUTED SPHERICAL HARMONIC HDRIS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| PRECOMPUTED SPHERICAL HARMONIC HDRIS ||||||||||||||||||||||||||||||||||

//ORDER = 0 | M = 0
float SphericalHarmonicBasis0(float3 dir)
{
	return 0.282094791773878f;
}

//ORDER = 1 | M = -1
float SphericalHarmonicBasis1(float3 dir)
{
	return 0.48860251190292f * dir.y;
}

//ORDER = 1 | M = 0
float SphericalHarmonicBasis2(float3 dir)
{
	return 0.48860251190292f * dir.z;
}

//ORDER = 1 | M = 1
float SphericalHarmonicBasis3(float3 dir)
{
	return 0.48860251190292f * dir.x;
}

//ORDER = 2 | M = -2
float SphericalHarmonicBasis4(float3 dir)
{
	return 1.09254843059208f * dir.x * dir.y;
}

//ORDER = 2 | M = -1
float SphericalHarmonicBasis5(float3 dir)
{
	return 1.09254843059208f * dir.y * dir.z;
}

//ORDER = 2 | M = 0
float SphericalHarmonicBasis6(float3 dir)
{
	return 0.31539156525252f * (3 * dir.z * dir.z - 1);
}

//ORDER = 2 | M = 1
float SphericalHarmonicBasis7(float3 dir)
{
	return 1.09254843059208f * dir.x * dir.z;
}

//ORDER = 2 | M = 2
float SphericalHarmonicBasis8(float3 dir)
{
	return 0.54627421529604f * (dir.x * dir.x - dir.y * dir.y);
}

float3 ApplySphericalHarmonicsRadiance(float3 sphericalHarmonicCoefficents[9], float3 direction)
{
    float3 sphericalHarmonicsRadiance = float3(0, 0, 0);

    //order 0
	sphericalHarmonicsRadiance += sphericalHarmonicCoefficents[0] * SphericalHarmonicBasis0(direction);

    //order 1
    sphericalHarmonicsRadiance += sphericalHarmonicCoefficents[1] * SphericalHarmonicBasis1(direction);
	sphericalHarmonicsRadiance += sphericalHarmonicCoefficents[2] * SphericalHarmonicBasis2(direction);
	sphericalHarmonicsRadiance += sphericalHarmonicCoefficents[3] * SphericalHarmonicBasis3(direction);

    //order 2
	sphericalHarmonicsRadiance += sphericalHarmonicCoefficents[4] * SphericalHarmonicBasis4(direction);
	sphericalHarmonicsRadiance += sphericalHarmonicCoefficents[5] * SphericalHarmonicBasis5(direction);
	sphericalHarmonicsRadiance += sphericalHarmonicCoefficents[6] * SphericalHarmonicBasis6(direction);
	sphericalHarmonicsRadiance += sphericalHarmonicCoefficents[7] * SphericalHarmonicBasis7(direction);
	sphericalHarmonicsRadiance += sphericalHarmonicCoefficents[8] * SphericalHarmonicBasis8(direction);

	return sphericalHarmonicsRadiance;
}

static const float3 sphericalHarmonicCoefficents_radianceDay1[9] =
{
    float3(1.8219, 1.990843, 2.402928), //0
    float3(0.2668508, 0.3093601, 0.3970602), //1
    float3(0.3676161, 0.4118509, 0.4617493), //2
    float3(-0.02935509, -0.03450723, -0.04192433), //3
    float3(-0.011236, -0.0127979, -0.01397307), //4
    float3(0.07397442, 0.08614065, 0.1016991), //5
    float3(0.143425, 0.1636979, 0.1930116), //6
    float3(0.05898018, 0.04624084, 0.02798896), //7
    float3(-0.01545316, -0.01139132, -0.01785844) //8
};

static const float3 sphericalHarmonicCoefficents_radianceDay2[9] =
{
    float3(1.507636, 1.959918, 2.462579), //0
    float3(0.1734995, 0.2438111, 0.3322138), //1
    float3(0.3805905, 0.3457865, 0.3035958), //2
    float3(0.0262025, 0.01674654, 0.009330339), //3
    float3(0.00264843, 0.00276661, 0.003026521), //4
    float3(0.05019613, 0.05409887, 0.0550607), //5
    float3(0.4897343, 0.5198123, 0.5145258), //6
    float3(0.02174129, 0.01217854, 0.005711638), //7
    float3(0.3117519, 0.3700428, 0.3914683) //8
};

static const float3 sphericalHarmonicCoefficents_radianceDay3[9] =
{
    float3(1.279359, 1.567083, 1.964311), //0
    float3(0.1319376, 0.1812967, 0.2647087), //1
    float3(0.4422542, 0.4603741, 0.4333802), //2
    float3(-0.02043636, -0.01931784, -0.01359703), //3
    float3(-0.003548056, -0.003454207, -0.002712722), //4
    float3(0.04151528, 0.04679368, 0.04810551), //5
    float3(0.5132586, 0.5248012, 0.4889764), //6
    float3(-0.01643427, -0.01687223, -0.0162206), //7
    float3(0.2722957, 0.2874731, 0.2582693) //8
};

static const float3 sphericalHarmonicCoefficents_radianceDay4[9] =
{
    float3(2.076233, 2.287466, 2.466165), //0
    float3(0.2257073, 0.2821034, 0.3564264), //1
    float3(0.4115298, 0.3327338, 0.2332169), //2
    float3(-0.03317784, -0.005039765, 0.02021452), //3
    float3(-0.0009952286, -0.0003581969, 0.0007434167), //4
    float3(0.008163244, 0.01318772, 0.01819433), //5
    float3(0.7061786, 0.5851506, 0.3953842), //6
    float3(-0.04072788, -0.02968742, -0.01742761), //7
    float3(0.4528521, 0.4239577, 0.298227) //8
};

static const float3 sphericalHarmonicCoefficents_radianceDay5[9] =
{
    float3(2.087371, 2.385143, 3.132734), //0
    float3(0.1962919, 0.2726479, 0.4369119), //1
    float3(0.9510838, 0.8428814, 0.7355415), //2
    float3(-0.07364307, -0.06109418, -0.03834455), //3
    float3(-0.00296286, -0.005310962, -0.00686523), //4
    float3(0.01094375, 0.0211651, 0.04697748), //5
    float3(0.8150296, 0.7172771, 0.5855898), //6
    float3(-0.06409983, -0.04843025, -0.02776), //7
    float3(0.4723523, 0.438116, 0.3825102), //8
};

static const float3 sphericalHarmonicCoefficents_radianceDay6[9] =
{
    float3(3.332471, 3.113181, 3.626235), //0
    float3(0.4839899, 0.502445, 0.6273667), //1
    float3(0.9741047, 0.6624779, 0.583207), //2
    float3(0.03831071, 0.02737513, 0.01407958), //3
    float3(0.0008599454, 0.001211385, 1.494042e-06), //4
    float3(0.1075194, 0.08561772, 0.09377175), //5
    float3(0.6781579, 0.3934905, 0.2616133), //6
    float3(0.02090605, 0.006338492, -0.003703363), //7
    float3(0.2735213, 0.1710672, 0.09131484) //8
};

static const float3 sphericalHarmonicCoefficents_radianceNight[9] =
{
    float3(0.3475478, 0.4456808, 0.5556107), //0
    float3(0.1042171, 0.1246314, 0.141029), //1
    float3(0.0939796, 0.10633, 0.1093711), //2
    float3(-0.001331461, -0.002833498, -0.003342261), //3
    float3(-0.001000004, -0.001236236, -0.001298138), //4
    float3(0.05635351, 0.05954357, 0.05602925), //5
    float3(0.05680012, 0.05315575, 0.04828672), //6
    float3(0.0006984248, -0.0007067276, -0.001815911), //7
    float3(0.01880679, 0.01178786, 0.007192183) //8
};

float3 RotateSkySampleWithSun(float3 sampleDirection, float3 sunDirection)
{
    float2 sunHorizontal = sunDirection.xz;
    float lengthSquared = dot(sunHorizontal, sunHorizontal);

    //sun is directly overhead; horizontal rotation is undefined.
    if (lengthSquared < 1.0e-6f)
        return sampleDirection;

    sunHorizontal *= rsqrt(lengthSquared);

    float s = sunHorizontal.x;
    float c = sunHorizontal.y;

    float3x3 rotation = float3x3(
         c, 0.0f, -s,
      0.0f, 1.0f, 0.0f,
         s, 0.0f,  c
    );

    return mul(rotation, sampleDirection);
}

float3 GetApproximateSkyReflection(float3 vector_rayDirection, float4 View_DirectionalLightColor, float3 View_DirectionalLightDirection)
{
    float3 finalColor = float3(0, 0, 0);
        
    float3 vector_sunDirection = GetSunlightDirection(View_DirectionalLightColor, View_DirectionalLightDirection).xzy;
    float3 vector_sampleDirection = RotateSkySampleWithSun(vector_rayDirection.zyx, vector_sunDirection.zyx);

    float3 sphericalHarmonicsRadianceDay = ApplySphericalHarmonicsRadiance(sphericalHarmonicCoefficents_radianceDay2, vector_sampleDirection);
    float3 sphericalHarmonicsRadianceSunset = ApplySphericalHarmonicsRadiance(sphericalHarmonicCoefficents_radianceDay4, vector_sampleDirection);
    float3 sphericalHarmonicsRadianceNight = ApplySphericalHarmonicsRadiance(sphericalHarmonicCoefficents_radianceNight, float3(vector_sampleDirection.x, vector_sampleDirection.y, -vector_sampleDirection.z));
    sphericalHarmonicsRadianceDay = max(0.0f, sphericalHarmonicsRadianceDay);
    sphericalHarmonicsRadianceSunset = max(0.0f, sphericalHarmonicsRadianceSunset);
    sphericalHarmonicsRadianceNight = max(0.0f, sphericalHarmonicsRadianceNight);

    float sunDot = saturate(dot(vector_sunDirection, float3(0, 1, 0)));
    finalColor = lerp(sphericalHarmonicsRadianceSunset, sphericalHarmonicsRadianceDay, saturate(sunDot * 2.0f));
    finalColor = lerp(finalColor, sphericalHarmonicsRadianceNight, 1.0f - saturate(sunDot * 10.0f));
    finalColor = Gamma22ToLinear(finalColor);

    return finalColor;
}

#endif //LIBRARY_TIME_OF_DAY
