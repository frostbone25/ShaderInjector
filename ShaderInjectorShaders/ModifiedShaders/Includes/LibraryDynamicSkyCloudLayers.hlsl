#ifndef LIBRARY_DYNAMIC_SKY_CLOUD_LAYERS
//[NO CONFIG]
#define LIBRARY_DYNAMIC_SKY_CLOUD_LAYERS

#include "LibraryDynamicSkyAerialSettings.hlsl"
#include "LibraryDynamicSkyOuterAtmosphere.hlsl"

//only analytic cloud boundaries are shared; density, lighting and opacity stay in the full-resolution dynamic sky.
bool IntersectCloud2DShell(float3 rayOriginKm, float3 rayDirection, float altitudeAboveGroundKm, float maximumRayDistanceKm, out float distanceKm)
{
    float groundAltitudeKm = RUNTIME_ATMOSPHERE_GROUND_HEIGHT_CM * 1.0e-5;
    float targetAltitudeKm = groundAltitudeKm + altitudeAboveGroundKm;
    float curvatureCoefficient = dot(rayDirection.xy, rayDirection.xy) * (0.5 / RUNTIME_ATMOSPHERE_BOTTOM_RADIUS_KM);
    float c = rayOriginKm.z - targetAltitudeKm;
    distanceKm = 1.0e20;

    if (curvatureCoefficient <= 1.0e-8)
    {
        if (abs(rayDirection.z) <= 1.0e-6)
            return false;

        float planeDistanceKm = -c / rayDirection.z;

        if (planeDistanceKm > 0.0)
            distanceKm = planeDistanceKm;
    }
    else
    {
        float discriminant = rayDirection.z * rayDirection.z - 4.0 * curvatureCoefficient * c;

        if (discriminant < 0.0)
            return false;

        float root = sqrt(discriminant);
        //use paired stable roots so a nearby cloud shell does not vanish through cancellation in sqrt(b*b-4*a*c)-b.
        float signedRoot = root;

        if (rayDirection.z < 0.0)
            signedRoot = -root;

        float stableRoot = -0.5 * (rayDirection.z + signedRoot);
        float nearRoot = stableRoot / curvatureCoefficient;
        float farRoot = 0.0;

        if (abs(stableRoot) > 1.0e-8)
            farRoot = c / stableRoot;

        if (nearRoot > 0.0)
            distanceKm = nearRoot;

        if (farRoot > 0.0)
            distanceKm = min(distanceKm, farRoot);
    }

    return distanceKm > 0.0 && distanceKm <= min(maximumRayDistanceKm, CLOUD_2D_MAX_TRACE_DISTANCE_KM);
}

#endif
