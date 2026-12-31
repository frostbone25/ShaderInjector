//LibraryVolumeRendering.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "LibraryMath.hlsl"

#ifndef LIBRARY_VOLUME_RENDERING
//[NO CONFIG]
#define LIBRARY_VOLUME_RENDERING

float CloudBeerTransmittance(float opticalDepth)
{
    //Beer-Lambert law. 
    //This is used for both camera-path extinction and the unmodified direct-light response.
    return exp(-max(opticalDepth, 0.0));
}

float CloudPowderProbability(float opticalDepth, float powderScale)
{
    //Guerrilla's inexpensive "powdered sugar" approximation: the chance of gathered in-scattering rises with depth into the cloud.
    return 1.0 - exp(-max(opticalDepth, 0.0) * powderScale);
}

float HenyeyGreenstein(float g, float cosTheta)
{
    //return (1.0 - g * g) / (4.0 * MATH_PI * pow(1.0 + g * g - 2.0 * g * cosTheta, 3.0f / 2.0f));
    return (1.0 - g * g) / (MATH_PI_FOUR * pow(1.0 + g * g - 2.0 * g * cosTheta, 1.5f));
}

float GetMiePhase(float g, float cosTheta) 
{
    //float scale = 3.0 / (8.0 * MATH_PI); //NOTE TO SELF: we can precompute this value
    const float scale = 0.11936620731f;

    float num = (1.0 - g * g) * (1.0 + cosTheta * cosTheta);
    float denom = (2.0 + g * g) * pow((1.0 + g * g - 2.0 * g * cosTheta), 1.5);

    return scale * num / denom;
}

float GetRayleighPhase(float cosTheta) 
{
    //float k = 3.0 / (16.0 * MATH_PI); //NOTE TO SELF: we can precompute this value
    const float k =  0.05968310365f; //NOTE TO SELF: we can precompute this value

    return k * (1.0 + cosTheta * cosTheta);
}

#endif //LIBRARY_VOLUME_RENDERING