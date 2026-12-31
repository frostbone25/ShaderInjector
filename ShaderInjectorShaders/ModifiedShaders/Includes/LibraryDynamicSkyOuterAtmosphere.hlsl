#ifndef LIBRARY_DYNAMIC_SKY_OUTER_ATMOSPHERE
//[NO CONFIG]
#define LIBRARY_DYNAMIC_SKY_OUTER_ATMOSPHERE

#include "LibraryProductionSky.hlsl"

//keep the bake and composite settings together so changing the atmosphere updates both paths.

//(DYNAMIC_SKY_ENABLE ONLY)
//this is the actual sky color, blue during the day, orange at sunset, dark at night
//OFF: no sky color at all, you just get stars, sun, moon and clouds on a dark background
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Dynamic Sky
#define ENABLE_OUTER_ATMOSTPHERE
//radius of the planet in kilometers (6360 is earth), this controls how much the sky and clouds curve down at the horizon
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define RUNTIME_ATMOSPHERE_BOTTOM_RADIUS_KM 6360.0
//what height counts as the ground for the sky (in centimeters), how high you are above it changes the haze and horizon slightly
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM 0.002
//how bright the sky is during the day
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define RUNTIME_ATMOSPHERE_DAY_INTENSITY 100000.0
//how bright the sky glow is at night
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define RUNTIME_ATMOSPHERE_NIGHT_INTENSITY 0.5
//mimics a polarizing filter on a camera, which darkens the part of the sky that is at a right angle to the sun (0 = off)
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define ATMOSPHERE_POLARIZATION_FACTOR 0.0

//the runtime textures and their raster viewports are also explicitly fixed to this size in the pass JSON.

//size of the small image that the sky colors get calculated into
//NOTE: this size is also fixed in the render pass files, so only changing this number will break the sky (leave it alone)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Dynamic Sky | Outer Atmosphere
#define DYNAMIC_SKY_OUTER_ATMOSPHERE_RESOLUTION 128.0

//|||||||||||||||||||||||||||||||||| HEMISPHERICAL OCTAHEDRAL MAPPING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| HEMISPHERICAL OCTAHEDRAL MAPPING ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| HEMISPHERICAL OCTAHEDRAL MAPPING ||||||||||||||||||||||||||||||||||

float3 DecodeDynamicSkyHemisphereDirection(float2 hemisphereUV)
{
    //rotate the square into the upper octahedron's diamond; the square boundary is the horizon.
    float2 squarePosition = hemisphereUV * 2.0 - 1.0;
    float2 diamondPosition = float2(squarePosition.x - squarePosition.y, squarePosition.x + squarePosition.y) * 0.5;
    float hemisphereHeight = max(1.0 - abs(diamondPosition.x) - abs(diamondPosition.y), 0.0);

    //atmosphere calculations use y-up, matching the replacement shader's world-ray xzy swizzle.
    return normalize(float3(diamondPosition.x, hemisphereHeight, diamondPosition.y));
}

float2 EncodeDynamicSkyHemisphereUV(float3 atmosphereDirection)
{
    //below-horizon rays deliberately use their horizontal direction on the lookup's horizon.
    atmosphereDirection.y = max(atmosphereDirection.y, 0.0);

    //straight down has no horizontal direction, so choose a stable point on the horizon.
    if (dot(atmosphereDirection, atmosphereDirection) < 1.0e-12)
        atmosphereDirection = float3(1.0, 0.0, 0.0);

    float directionLength = abs(atmosphereDirection.x) + atmosphereDirection.y + abs(atmosphereDirection.z);
    float2 diamondPosition = atmosphereDirection.xz / directionLength;
    float2 squarePosition = float2(diamondPosition.x + diamondPosition.y, diamondPosition.y - diamondPosition.x);
    float2 hemisphereUV = saturate(squarePosition * 0.5 + 0.5);

    //store the horizon exactly at the outer texel centers, avoiding edge extrapolation during bilinear sampling.
    return (hemisphereUV * (DYNAMIC_SKY_OUTER_ATMOSPHERE_RESOLUTION - 1.0) + 0.5) / DYNAMIC_SKY_OUTER_ATMOSPHERE_RESOLUTION;
}

void GetDynamicSkyOuterAtmosphereRay(float cameraHeightCm, float3 atmosphereDirection, out float3 atmospherePositionMm, out float atmosphereDistanceMm)
{
    //keep the original camera altitude convention and clip the march against the planet just as before.
    float cameraAltitudeMm = max(RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-3, (cameraHeightCm - RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM) * 1.0e-8);
    atmospherePositionMm = float3(0.0, ATMOSPHERE_GROUND_RADIUS_MM + cameraAltitudeMm, 0.0);

    atmosphereDistanceMm = RayIntersectSphere(atmospherePositionMm, atmosphereDirection, ATMOSPHERE_RADIUS_MM);
    float groundDistanceMm = RayIntersectSphere(atmospherePositionMm, atmosphereDirection, ATMOSPHERE_GROUND_RADIUS_MM);

    if (groundDistanceMm > 0.0)
        atmosphereDistanceMm = min(atmosphereDistanceMm, groundDistanceMm);

    atmosphereDistanceMm = max(atmosphereDistanceMm, 0.0);
}

#endif
