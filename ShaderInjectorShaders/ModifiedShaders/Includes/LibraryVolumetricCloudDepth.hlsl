#ifndef LIBRARY_VOLUMETRIC_CLOUD_DEPTH
//[NO CONFIG]
#define LIBRARY_VOLUMETRIC_CLOUD_DEPTH

#include "LibrarySpaceConversions.hlsl"

//what resolution of the depth buffer the clouds use to figure out where mountains/buildings are, so they stop behind them
//0 is full, 1 is half, 2 is quarter resolution
//HIGHER VALUES: slightly faster, but coarser
//LOWER VALUES: more precise around the edges of scenery
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 2
// [CONFIG RANGE]: [0, 4]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define CLOUD_TRACE_DEPTH_MIP_LEVEL 2

//makes the outline of scenery a bit wider (in pixels) when clouds are behind it
//if you see dark outlines around mountains or buildings raise this
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 3
// [CONFIG RANGE]: [0, 6]
// [CONFIG CATEGORY]: Dynamic Sky | Clouds 3D | Quality
#define CLOUD_TRACE_DEPTH_PADDING_RADIUS 3

float CloudViewDepthToRayDistanceKm(float viewDepthKm, float3 worldViewDirection, float4x4 translatedWorldToView)
{
    //linear scene depth measures view z, while cloud intersections measure distance along a normalized world ray.
    float3 viewDirection = WorldDirToViewDir(worldViewDirection, translatedWorldToView);

    return viewDepthKm / max(abs(viewDirection.z), 1.0e-6);
}

#endif
