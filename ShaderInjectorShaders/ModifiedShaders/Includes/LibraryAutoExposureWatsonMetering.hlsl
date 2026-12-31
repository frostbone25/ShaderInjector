#ifndef LIBRARY_AUTO_EXPOSURE_WATSON_METERING_INCLUDED
//[NO CONFIG]
#define LIBRARY_AUTO_EXPOSURE_WATSON_METERING_INCLUDED

//watson's 2014 retinal ganglion cell model supplies the relative center weighting.
//https://humansystems.arc.nasa.gov/publications/watson_formula_human_retinal.pdf
//the coefficients and binocular averaging follow the metering implementation supplied for this change.
static const float AUTO_EXPOSURE_WATSON_MIDGET_SCALE_DEGREES = 41.03f;
static const float AUTO_EXPOSURE_WATSON_FIXED_POINT_SCALE = 1024.0f;

float2 AutoExposureWatsonValidatedTanHalfFOV(float2 tanHalfFOV)
{
    //keep both full viewing angles between 1 and 179 degrees.
    return clamp(abs(tanHalfFOV), 0.008726867f.xx, 114.58865f.xx);
}

float AutoExposureWatsonBinocularMidgetRGCDensity(float2 visualFieldDegrees)
{
    float eccentricity = length(visualFieldDegrees);

    //the directional interpolation has a zero denominator exactly at the gaze center.
    if (eccentricity == 0.0f)
        return 1.0f;

    float midgetFraction = rcp(1.0f + eccentricity / AUTO_EXPOSURE_WATSON_MIDGET_SCALE_DEGREES);

    float4 meridianDensity;
    meridianDensity.x = 0.9851f * pow(1.0f + eccentricity / 1.058f, -2.0f) + (1.0f - 0.9851f) * exp(-eccentricity / 22.14f);
    meridianDensity.y = 0.9935f * pow(1.0f + eccentricity / 1.035f, -2.0f) + (1.0f - 0.9935f) * exp(-eccentricity / 16.35f);
    meridianDensity.z = 0.9729f * pow(1.0f + eccentricity / 1.084f, -2.0f) + (1.0f - 0.9729f) * exp(-eccentricity / 7.633f);
    meridianDensity.w = 0.996f * pow(1.0f + eccentricity / 0.9932f, -2.0f) + (1.0f - 0.996f) * exp(-eccentricity / 12.13f);
    meridianDensity *= midgetFraction;

    float verticalDensity = meridianDensity.w;

    if (visualFieldDegrees.y >= 0.0f)
        verticalDensity = meridianDensity.y;

    float rightEyeHorizontalDensity = meridianDensity.z;
    float leftEyeHorizontalDensity = meridianDensity.x;

    if (visualFieldDegrees.x >= 0.0f)
    {
        rightEyeHorizontalDensity = meridianDensity.x;
        leftEyeHorizontalDensity = meridianDensity.z;
    }

    float2 visualFieldSquared = visualFieldDegrees * visualFieldDegrees;
    float eccentricitySquared = eccentricity * eccentricity;

    //each eye swaps its nasal and temporal meridians; both share the vertical meridian.
    float rightEyeDensity = eccentricitySquared / (visualFieldSquared.x / rightEyeHorizontalDensity + visualFieldSquared.y / verticalDensity);
    float leftEyeDensity = eccentricitySquared / (visualFieldSquared.x / leftEyeHorizontalDensity + visualFieldSquared.y / verticalDensity);

    return 0.5f * (rightEyeDensity + leftEyeDensity);
}

uint AutoExposureWatsonSampleWeight(float2 meterNDC, float2 tanHalfFOV)
{
    float2 visualFieldDegrees = degrees(atan(meterNDC * AutoExposureWatsonValidatedTanHalfFOV(tanHalfFOV)));
    float relativeDensity = AutoExposureWatsonBinocularMidgetRGCDensity(visualFieldDegrees);

    //preserve the supplied integer weight floor so peripheral samples still contribute.
    return max(1u, (uint)round(relativeDensity * AUTO_EXPOSURE_WATSON_FIXED_POINT_SCALE));
}

#endif
