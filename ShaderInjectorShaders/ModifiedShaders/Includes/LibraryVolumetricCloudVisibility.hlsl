#ifndef LIBRARY_VOLUMETRIC_CLOUD_VISIBILITY
//[NO CONFIG]
#define LIBRARY_VOLUMETRIC_CLOUD_VISIBILITY

#include "LibraryVolumetricClouds.hlsl"
#include "LibraryVolumetricCloudDepth.hlsl"

struct VolumetricCloudVisibility
{
    float maximumRayDistanceKm;
    bool cloudVisible;
    bool requiresPartialTrace;
};

VolumetricCloudVisibility GetVolumetricCloudVisibility(float3 cameraPositionKm, float3 worldViewDirection, float sceneViewDepthKm, float4x4 translatedWorldToView, VolumetricCloudContext cloudContext)
{
    VolumetricCloudVisibility visibility;
    visibility.maximumRayDistanceKm = VOLUMETRIC_CLOUD_HORIZON_TRACE_DISTANCE_KM;
    visibility.cloudVisible = true;
    visibility.requiresPartialTrace = false;

    //visible sky can use the reconstructed layer immediately; its trace already handled cloud-layer intersection.
    if (sceneViewDepthKm <= 0.0)
        return visibility;

    float entryDistanceKm;
    float exitDistanceKm;

    if (!IntersectCloudLayer(cameraPositionKm, worldViewDirection, visibility.maximumRayDistanceKm, entryDistanceKm, exitDistanceKm, cloudContext))
    {
        visibility.cloudVisible = false;

        return visibility;
    }

    float sceneRayDistanceKm = CloudViewDepthToRayDistanceKm(sceneViewDepthKm, worldViewDirection, translatedWorldToView);

    if (sceneRayDistanceKm <= entryDistanceKm)
    {
        visibility.cloudVisible = false;

        return visibility;
    }

    //a surface inside the cloud interval needs its front segment integrated separately; one accumulated layer cannot split it exactly.
    if (sceneRayDistanceKm < exitDistanceKm)
    {
        visibility.requiresPartialTrace = true;
        visibility.maximumRayDistanceKm = sceneRayDistanceKm;
    }

    return visibility;
}

#endif
