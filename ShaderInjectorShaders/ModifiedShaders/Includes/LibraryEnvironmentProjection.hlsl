//LibraryEnvironmentProjection.hlsl

#include "LibraryMath.hlsl"

//include guard
#ifndef LIBRARY_ENVIRONMENT_PROJECTION
//[NO CONFIG]
#define LIBRARY_ENVIRONMENT_PROJECTION

//Equirectangular (Lat-Long Spherical) projection
float2 DirectionToEquirectangularUV(float3 direction)
{
    float x = -direction.x;
    float y = -direction.y;
    float angle = atan(y / x);

    if (direction.x > -0.0 && direction.y <= -0.0)
        angle += 3.14159;
    if (direction.x > -0.0 && direction.y > -0.0)
        angle -= 3.14159;

    float u = angle * 0.159155 + 1.0;

    if (direction.x == -0.0 && direction.y > -0.0)
        u = 0.75;
    if (direction.x == -0.0 && direction.y <= -0.0)
        u = 1.25;

    return float2(frac(u), asin(-direction.z) * 0.318310 + 0.5);
}

#endif //LIBRARY_ENVIRONMENT_PROJECTION