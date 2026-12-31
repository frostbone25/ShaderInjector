//LibraryRayIntersection.hlsl

//include guard
#ifndef LIBRARY_RAY_INTERSECTION
//[NO CONFIG]
#define LIBRARY_RAY_INTERSECTION

float RayIntersectSphere(float3 vector_rayOrigin, float3 vector_rayDirection, float radius)
{
    float b = dot(vector_rayOrigin, vector_rayDirection);
    float c = dot(vector_rayOrigin, vector_rayOrigin) - radius * radius;

    if (c > 0.0f && b > 0.0) 
        return -1.0;

    float discriminant = b * b - c;

    if (discriminant < 0.0) 
        return -1.0;

    if (discriminant > b * b) 
        return (-b + sqrt(discriminant));

    return -b - sqrt(discriminant);
}

bool RayIntersectTriangle(float3 vector_rayOrigin, float3 vector_rayDirection, float rayLength, float3 vertex0, float3 vertex1, float3 vertex2)
{
    //moller-trumbore intersection, matching the DXIL's epsilon and bounds.
    float3 edge1 = vertex1 - vertex0;
    float3 edge2 = vertex2 - vertex0;
    float3 p = cross(vector_rayDirection, edge2);
    float determinant = dot(edge1, p);

    if (abs(determinant) < 1.0e-6f)
        return false;

    float inverseDeterminant = rcp(determinant);
    float3 t = vector_rayOrigin - vertex0;
    float u = dot(t, p) * inverseDeterminant;

    if (u < 0.0f || u > 1.0f)
        return false;

    float3 q = cross(t, edge1);
    float v = dot(vector_rayDirection, q) * inverseDeterminant;

    if (v < 0.0f || u + v > 1.0f)
        return false;

    float hitDistance = dot(edge2, q) * inverseDeterminant;
    return hitDistance >= 1.0e-6f && hitDistance < rayLength;
}

bool RayIntersectQuad(float3 vector_rayDirection, float3 vector_lightDirection, float quadDistance, float2 quadSize, out float2 uv)
{
    uv = 0.0;

    float3 rd = normalize(vector_rayDirection);
    float3 n  = normalize(vector_lightDirection);

    //build stable tangent axes for the quad.
    float3 reference = abs(n.y) < 0.999 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0);

    float3 axisU = normalize(cross(reference, n));
    float3 axisV = cross(n, axisU);

    //quad plane: dot(position, n) = quadDistance
    float denom = dot(rd, n);

    //ray is parallel to the quad.
    if (abs(denom) < 1e-5)
        return false;

    float t = quadDistance / denom;

    //intersection is behind the ray origin.
    if (t <= 0.0)
        return false;

    float3 quadCenter = n * quadDistance;
    float3 hitPoint   = rd * t;
    float3 local      = hitPoint - quadCenter;

    float2 position;
    position.x = dot(local, axisU);
    position.y = dot(local, axisV);

    //convert from [-size/2, size/2] to [0, 1].
    uv = position / quadSize + 0.5;

    //hard rectangular boundary.
    return uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0;
}

#endif //LIBRARY_RAY_INTERSECTION