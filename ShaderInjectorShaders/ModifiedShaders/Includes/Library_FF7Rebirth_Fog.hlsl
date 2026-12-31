//LibraryFF7RebirthFog.hlsl

#ifndef LIBRARY_FF7_REBIRTH_FOG
//[NO CONFIG]
#define LIBRARY_FF7_REBIRTH_FOG

//float3 View_WorldCameraOrigin : packoffset(c75.x);
//int View_NumberOfFogContext : packoffset(c220.y);
//float4 View_FogContextRegionContext[4] : packoffset(c237.x);
int SelectDirectionalFogContext(
    float3 View_WorldCameraOrigin,
    int View_NumberOfFogContext,
    float4 View_FogContextRegionContext[4],
    int fallbackContextValue, //Fog Pass = -1 | Directional Light = 1
    float3 vector_viewDirection,
    float random)
{
    int fallbackContext = (View_NumberOfFogContext != 1) ? fallbackContextValue : 0;

    if (View_NumberOfFogContext <= 1)
        return fallbackContext;

    float4 distances = 0.0;

    [loop]
    for (int i = 0; i < 4 && i < View_NumberOfFogContext; ++i)
    {
        float4 region = View_FogContextRegionContext[i];
        float3 toCenter = region.xyz - View_WorldCameraOrigin;
        float rayCenter = dot(toCenter, vector_viewDirection);
        float cameraInside = dot(toCenter, toCenter) - region.w * region.w;
        float discriminant = rayCenter * rayCenter - cameraInside;

        if (cameraInside < 0.0 && discriminant >= 0.0)
        {
            float root = sqrt(discriminant);
            distances[i] = min(abs(rayCenter - root), abs(rayCenter + root));
        }
    }

    float totalDistance = dot(distances, float4(1, 1, 1, 1));
    float threshold = random * 0.9999 * totalDistance;

    if (distances.x > threshold) return 0;
    if (distances.x + distances.y > threshold) return 1;
    if (distances.x + distances.y + distances.z > threshold) return 2;
    if (distances.x + distances.y + distances.z + distances.w > threshold) return 3;

    return fallbackContext;
}

//float3 View_WorldCameraOrigin : packoffset(c75.x);
float DistanceToContainingSphere(
    float3 View_WorldCameraOrigin,
    float3 direction, 
    float4 sphere)
{
    float3 cameraToCenter = sphere.xyz - View_WorldCameraOrigin;
    float projectedCenter = dot(cameraToCenter, direction);
    float c = dot(cameraToCenter, cameraToCenter) - sphere.w * sphere.w;
    float discriminant = projectedCenter * projectedCenter - c;

    if (c < 0.0 && discriminant >= 0.0)
    {
        float root = sqrt(discriminant);
        return min(abs(projectedCenter - root), abs(projectedCenter + root));
    }

    return 0.0;
}

//the game's directional light intensity along a view ray, blended over the fog contexts by how far the ray runs
//inside each context's sphere (the same blend the directional light pass applies to surfaces). interior contexts
//carry little or no sunlight, so this doubles as an "outdoors" measure.
float GetBlendedFogContextLightIntensity(
    float3 View_WorldCameraOrigin,
    int View_NumberOfFogContext,
    float4 View_FogContextRegionContext[4],
    float4 View_FogContextLightContext[4],
    float3 direction)
{
    int fallbackContext = (View_NumberOfFogContext != 1) ? 1 : 0;

    if (View_NumberOfFogContext <= 1)
        return View_FogContextLightContext[fallbackContext].x;

    float totalDistance = 0.0;
    float weightedIntensity = 0.0;

    [unroll]
    for (int context = 0; context < 4; ++context)
    {
        if (context < View_NumberOfFogContext)
        {
            float distance = DistanceToContainingSphere(View_WorldCameraOrigin, direction, View_FogContextRegionContext[context]);
            totalDistance += distance;
            weightedIntensity += distance * View_FogContextLightContext[context].x;
        }
    }

    return totalDistance > 0.0 ? weightedIntensity / totalDistance : View_FogContextLightContext[fallbackContext].x;
}

//float3 View_WorldCameraOrigin : packoffset(c75.x);
//int View_NumberOfFogContext : packoffset(c220.y);
//float4 View_FogContextRegionContext[4] : packoffset(c237.x);
int SelectPostProcessFogContext(
    float3 View_WorldCameraOrigin,
    int View_NumberOfFogContext,
    float4 View_FogContextRegionContext[4],
    float3 direction, 
    float randomValue)
{
    int fallback = (View_NumberOfFogContext != 1) ? -1 : 0;

    if (View_NumberOfFogContext <= 1)
        return fallback;

    float distances[4] = { 0.0, 0.0, 0.0, 0.0 };

    [unroll]
    for (int i = 0; i < 4; ++i)
    {
        if (i < View_NumberOfFogContext)
            distances[i] = DistanceToContainingSphere(View_WorldCameraOrigin, direction, View_FogContextRegionContext[i]);
    }

    float threshold = randomValue * 0.9999 * dot(float4(distances[0], distances[1], distances[2], distances[3]), 1.0);
    float cumulative = distances[0];

    if (cumulative > threshold) 
        return 0;

    cumulative += distances[1];

    if (cumulative > threshold) 
        return 1;

    cumulative += distances[2];

    if (cumulative > threshold) 
        return 2;

    cumulative += distances[3];

    if (cumulative > threshold) 
        return 3;

    return fallback;
}

#endif //LIBRARY_FF7_REBIRTH_FOG