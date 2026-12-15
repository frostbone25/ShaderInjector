//LibraryFF7RebirthPrecomputedLightEnvironment.hlsl

#ifndef LIBRARY_FF7_REBIRTH_PRECOMPUTED_LIGHT_ENVIRONMENT
//[NO CONFIG]
#define LIBRARY_FF7_REBIRTH_PRECOMPUTED_LIGHT_ENVIRONMENT

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

//from RenderDoc
struct FPrecomputedLightEnvironmentProbeBoundsInfo
{
    int3 ProbeBoundsVolumeSize;
    int  MaxMipCount;
    row_major float4x4 WorldToProbeBoundsVolume;
    row_major float4x4 VolumeToWorld;
};

//from RenderDoc
struct FPrecomputedLightEnvironmentProbe
{
    float4 BoundingSphere;
    int    CubeIndex;
    int    CubeIndexOld;
    int    DistanceIndex;
    int    DataIndex;
};

//from RenderDoc
struct FPrecomputedLightEnvironmentProbeBound
{
    int  ProbeIndices[8];
    int4 BoundingMinAndSize;
};

//custom
struct ProbeSelection
{
    int Environment;
    int Bound;
    float3 LocalPosition;
    float3 GridPosition;
};

//custom
struct RebirthIrradianceProbe
{
    float3 BaseColor;
    float3 PositiveAxisLobes;
    float3 NegativeAxisLobes;
};

//custom
struct EnvironmentSamples
{
    float3 CubemapIrradianceRough;
    float3 CubemapReflectionRough;
    float3 CubemapIrradiance;
    float3 CubemapReflection;
};

//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||

static const uint FF7_PLE_INVALID_INDEX_28 = 0x0fffffffu;
static const uint FF7_PLE_INDEX_MASK_28    = 0x0fffffffu;

float3 TransformEnvironmentPositionToGrid(float3 environmentLocalPosition, FPrecomputedLightEnvironmentProbeBoundsInfo info)
{
    return mul(float4(environmentLocalPosition, 1.0f), info.WorldToProbeBoundsVolume).xyz;
}

float3 ComputeProbeCellFraction(
    FPrecomputedLightEnvironmentProbeBound bound,
    float3 gridPosition)
{
    float cellSize = (float)((uint)bound.BoundingMinAndSize.w & 0xffu);
    return saturate((gridPosition - float3(bound.BoundingMinAndSize.xyz)) / cellSize);
}

float ComputeProbeCornerWeight(uint corner, float3 cellFraction)
{
    float3 cornerSelector = float3(
        (corner >> 0u) & 1u,
        (corner >> 1u) & 1u,
        (corner >> 2u) & 1u);
    float3 cornerWeights = lerp(1.0f - cellFraction, cellFraction, cornerSelector);
    return cornerWeights.x * cornerWeights.y * cornerWeights.z;
}

bool IsProbeSelectionValid(ProbeSelection selection)
{
    return
        selection.Environment >= 0 &&
        selection.Bound >= 0 &&
        (((uint)selection.Bound & FF7_PLE_INDEX_MASK_28) != FF7_PLE_INVALID_INDEX_28);
}

int FindProbeBoundIndexAtGrid(
    uint environmentIndex,
    float3 gridPosition,
    FPrecomputedLightEnvironmentProbeBoundsInfo info,
    StructuredBuffer<int> probeBoundsIndicesBuffers[],
    out bool emptyRefinementEntry)
{
    emptyRefinementEntry = false;

    uint3 volumeSize = (uint3)info.ProbeBoundsVolumeSize;

    if (any(gridPosition < 0.0f) || any(gridPosition >= float3(volumeSize)))
        return -1;

    uint descriptor = NonUniformResourceIndex(environmentIndex);
    uint maxMipCount = (uint)info.MaxMipCount;
    uint3 cell = (uint3)floor(gridPosition);
    uint rootShift = (maxMipCount - 1u) & 31u;
    uint rootSpan = 1u << rootShift;
    uint3 root = cell >> rootShift;
    uint3 rootDimensions = (volumeSize + rootSpan - 1u) >> rootShift;
    uint rootIndex = (root.z * rootDimensions.y + root.y) * rootDimensions.x + root.x;
    int packedNode = probeBoundsIndicesBuffers[descriptor][rootIndex];

    if (packedNode == -1)
        return -1;

    uint nodeBits = (uint)packedNode;
    uint baseIndex = nodeBits & FF7_PLE_INDEX_MASK_28;
    uint childLevel = nodeBits >> 28u;

    if (childLevel == 0u)
        return (int)baseIndex;

    uint childShift = (maxMipCount - childLevel) & 31u;
    uint3 rootLocalPosition = cell - (root << rootShift);
    uint3 child = rootLocalPosition >> ((childLevel - 1u) & 31u);
    uint childIndex = baseIndex + child.x + (child.y << childShift) + (child.z << (childShift * 2u));
    int leaf = probeBoundsIndicesBuffers[descriptor][childIndex];

    if (leaf == -1)
    {
        emptyRefinementEntry = true;
        return -1;
    }

    return leaf & (int)FF7_PLE_INDEX_MASK_28;
}

ProbeSelection FindProbeBound(
    float3 worldPosition,
    int numPrecomputedLightEnvironments,
    float4 environmentPositions[256],
    StructuredBuffer<FPrecomputedLightEnvironmentProbeBoundsInfo> probeBoundsInfoBuffers[],
    StructuredBuffer<int> probeBoundsIndicesBuffers[],
    bool strictIrradianceLookup)
{
    ProbeSelection result;
    result.Environment = -1;
    result.Bound = -1;
    result.LocalPosition = 0.0f;
    result.GridPosition = 0.0f;

    [loop]
    for (uint environmentIndex = 0u; environmentIndex < (uint)numPrecomputedLightEnvironments; ++environmentIndex)
    {
        float4 environment = environmentPositions[environmentIndex];

        //-2 in the bit representation of w marks an inactive environment.
        if (asint(environment.w) == -2)
            continue;

        uint descriptor = NonUniformResourceIndex(environmentIndex);

        FPrecomputedLightEnvironmentProbeBoundsInfo info = probeBoundsInfoBuffers[descriptor][0];

        float3 localPosition = worldPosition - environment.xyz;
        float3 gridPosition = TransformEnvironmentPositionToGrid(localPosition, info);
        bool emptyRefinementEntry;
        int boundIndex = FindProbeBoundIndexAtGrid(environmentIndex, gridPosition, info, probeBoundsIndicesBuffers, emptyRefinementEntry);

        if (boundIndex < 0)
        {
            //SampleGI path terminates on an empty fine lookup, while ReflectionEnvironment continues searching environments.
            if (strictIrradianceLookup && emptyRefinementEntry)
                return result;

            continue;
        }

        if (strictIrradianceLookup && (((uint)boundIndex & FF7_PLE_INDEX_MASK_28) == FF7_PLE_INVALID_INDEX_28))
        {
            return result;
        }

        result.Environment = (int)environmentIndex;
        result.Bound = boundIndex;
        result.LocalPosition = localPosition;
        result.GridPosition = gridPosition;
        return result;
    }

    return result;
}

//|||||||||||||||||||||||||||||||||| IRRADIANCE PROBES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| IRRADIANCE PROBES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| IRRADIANCE PROBES ||||||||||||||||||||||||||||||||||

float EvaluateDistanceCubeVisibility(
    TextureCubeArray<float4> distanceCubeTextures[],
    SamplerState distanceSampler,
    uint descriptor,
    int distanceIndex,
    float3 directionFromProbeToPoint,
    float probeDistance)
{
    if (distanceIndex == -1)
        return 1.0f;

    float2 distanceMoments = distanceCubeTextures[descriptor].SampleLevel(distanceSampler, float4(directionFromProbeToPoint, (float)distanceIndex), 0.0f).rg * 100.0f;
    float biasedMean = distanceMoments.x + 1.0f;

    if (probeDistance < biasedMean)
        return 1.0f;

    float variance = abs(distanceMoments.x * distanceMoments.x - distanceMoments.y) + 1.0f;
    float delta = probeDistance - biasedMean;
    return variance / (delta * delta + variance);
}

float EvaluateTriangleVisibility(
    Buffer<float> occluderTriangleBuffers[],
    Buffer<uint> occluderIndexBuffers[],
    int numProbeBounds[256],
    uint environmentIndex,
    uint descriptor,
    uint packedOccluderRange,
    float3 rayOrigin,
    float3 rayDirection,
    float rayLength)
{
    uint triangleCount = packedOccluderRange & 0xffu;
    uint firstTriangleIndex = packedOccluderRange >> 8u;

    if (triangleCount == 0u)
        return 1.0f;

    uint indexTableBase = (uint)numProbeBounds[environmentIndex];

    [loop]
    for (uint triangleOffset = 0u; triangleOffset < triangleCount; ++triangleOffset)
    {
        uint triangleIndex = occluderIndexBuffers[descriptor][indexTableBase + firstTriangleIndex + triangleOffset];
        uint firstFloat = triangleIndex * 9u;
        float3 vertex0 = float3(
            occluderTriangleBuffers[descriptor][firstFloat + 0u],
            occluderTriangleBuffers[descriptor][firstFloat + 1u],
            occluderTriangleBuffers[descriptor][firstFloat + 2u]);
        float3 vertex1 = float3(
            occluderTriangleBuffers[descriptor][firstFloat + 3u],
            occluderTriangleBuffers[descriptor][firstFloat + 4u],
            occluderTriangleBuffers[descriptor][firstFloat + 5u]);
        float3 vertex2 = float3(
            occluderTriangleBuffers[descriptor][firstFloat + 6u],
            occluderTriangleBuffers[descriptor][firstFloat + 7u],
            occluderTriangleBuffers[descriptor][firstFloat + 8u]);

        if (RayIntersectTriangle(rayOrigin, rayDirection, rayLength, vertex0, vertex1, vertex2))
            return 0.0f;
    }

    return 1.0f;
}

float EvaluateProbeVisibility(
    TextureCubeArray<float4> distanceCubeTextures[],
    Buffer<float> occluderTriangleBuffers[],
    Buffer<uint> occluderIndexBuffers[],
    SamplerState distanceSampler,
    int numProbeBounds[256],
    uint environmentIndex,
    uint descriptor,
    uint packedOccluderRange,
    int distanceIndex,
    float3 rayOrigin,
    float3 directionFromPointToProbe,
    float probeDistance)
{
    //per-shader leak-reduction toggles: the including shader defines these ABOVE its #include "ShaderIncludes.hlsl"
    //(this library is compiled at that include), so each shader has its own setting.
    #if defined(PROBE_LEAK_REDUCTION_DISABLE_DISTANCE_CUBEMAPS)
        float distanceVisibility = 1.0f;
    #else
        float distanceVisibility = EvaluateDistanceCubeVisibility(
            distanceCubeTextures,
            distanceSampler,
            descriptor,
            distanceIndex,
            -directionFromPointToProbe,
            probeDistance);
    #endif

    #if defined(PROBE_LEAK_REDUCTION_DISABLE_OCCLUDER_TRIANGLES)
        float triangleVisibility = 1.0f;
    #else
        float triangleVisibility = EvaluateTriangleVisibility(
            occluderTriangleBuffers,
            occluderIndexBuffers,
            numProbeBounds,
            environmentIndex,
            descriptor,
            packedOccluderRange,
            rayOrigin,
            directionFromPointToProbe,
            probeDistance);
    #endif

    return distanceVisibility * triangleVisibility;
}

RebirthIrradianceProbe BlendProbeField(
    ProbeSelection selection,
    StructuredBuffer<FPrecomputedLightEnvironmentProbeBound> probeBoundBuffers[],
    StructuredBuffer<FPrecomputedLightEnvironmentProbe> probeBuffers[],
    StructuredBuffer<float> lightDataBuffers[],
    TextureCubeArray<float4> distanceCubeTextures[],
    Buffer<float> occluderTriangleBuffers[],
    Buffer<uint> occluderIndexBuffers[],
    SamplerState distanceSampler,
    int numProbeBounds[256])
{
    uint environmentIndex = (uint)selection.Environment;
    uint boundsIndex = (uint)selection.Bound;
    uint descriptor = NonUniformResourceIndex(environmentIndex);
    FPrecomputedLightEnvironmentProbeBound bounds = probeBoundBuffers[descriptor][boundsIndex];
    float3 cellFraction = ComputeProbeCellFraction(bounds, selection.GridPosition);
    uint packedOccluderRange = occluderIndexBuffers[descriptor][boundsIndex];
    float accumulatedLogCoefficients[9] = { 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f };
    float totalWeight = 0.0f;

    [unroll]
    for (uint corner = 0u; corner < 8u; ++corner)
    {
        int probeIndex = bounds.ProbeIndices[corner];

        if (probeIndex == -1)
            continue;

        FPrecomputedLightEnvironmentProbe probe = probeBuffers[descriptor][probeIndex];
        float3 vectorToProbe = probe.BoundingSphere.xyz - selection.LocalPosition;
        float probeDistance = length(vectorToProbe);
        float3 directionToProbe = vectorToProbe / probeDistance;
        float weight = ComputeProbeCornerWeight(corner, cellFraction);
        weight *= EvaluateProbeVisibility(
            distanceCubeTextures,
            occluderTriangleBuffers,
            occluderIndexBuffers,
            distanceSampler,
            numProbeBounds,
            environmentIndex,
            descriptor,
            packedOccluderRange,
            probe.DistanceIndex,
            selection.LocalPosition,
            directionToProbe,
            probeDistance);
        uint coefficientBase = (uint)probe.DataIndex * 9u;

        [unroll]
        for (uint coefficient = 0u; coefficient < 9u; ++coefficient)
        {
            float value = lightDataBuffers[descriptor][coefficientBase + coefficient];
            accumulatedLogCoefficients[coefficient] += log2(max(value, 1.0e-9f)) * weight;
        }

        totalWeight += weight;
    }

    RebirthIrradianceProbe field = (RebirthIrradianceProbe)0;

    if (totalWeight > 0.0f)
    {
        float inverseWeight = rcp(totalWeight);
        float coefficients[9];

        [unroll]
        for (uint coefficient = 0u; coefficient < 9u; ++coefficient)
        {
            coefficients[coefficient] = exp2(accumulatedLogCoefficients[coefficient] * inverseWeight);
        }

        field.BaseColor = float3(coefficients[0], coefficients[1], coefficients[2]);
        field.PositiveAxisLobes = float3(coefficients[3], coefficients[4], coefficients[5]);
        field.NegativeAxisLobes = float3(coefficients[6], coefficients[7], coefficients[8]);
    }

    return field;
}

float3 EvaluateDirectionalField(RebirthIrradianceProbe field, float3 direction)
{
    float3 positiveDirection = saturate(direction);
    float3 negativeDirection = saturate(-direction);
    float directionalIntensity = dot(field.PositiveAxisLobes, positiveDirection * positiveDirection) + dot(field.NegativeAxisLobes, negativeDirection * negativeDirection);
    float baseLuminance = LuminanceRec709(field.BaseColor);
    float inverseBaseLuminance = baseLuminance > 0.0f ? rcp(baseLuminance) : 0.0f;
    return field.BaseColor * (directionalIntensity * inverseBaseLuminance);
}

//|||||||||||||||||||||||||||||||||| FALLBACK CUBEMAP ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FALLBACK CUBEMAP ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FALLBACK CUBEMAP ||||||||||||||||||||||||||||||||||

EnvironmentSamples SampleFallbackEnvironment(
    TextureCube<float4> fallbackTexture,
    SamplerState pointWrappedSampler,
    SamplerState bilinearClampedSampler,
    SamplerState trilinearClampedSampler,
    float4 fallbackContext,
    float3 reflectionDirection,
    float3 normalDirection,
    float roughMip,
    float axisBlend)
{
    EnvironmentSamples environment = (EnvironmentSamples)0;

    if (fallbackContext.w == 0.0f)
        return environment;

    float scale = exp2(fallbackContext.x);
    environment.CubemapReflection = scale * fallbackTexture.SampleLevel(trilinearClampedSampler, reflectionDirection, roughMip).rgb;
    environment.CubemapReflectionRough = scale * fallbackTexture.SampleLevel(bilinearClampedSampler, reflectionDirection, 8.0f).rgb;
    environment.CubemapIrradianceRough = scale * fallbackTexture.SampleLevel(bilinearClampedSampler, normalDirection, 8.0f).rgb;
    float3 cubemapIrradiance = fallbackTexture.SampleLevel(bilinearClampedSampler, normalDirection, 4.0f).rgb;
    float3 cubemapAxisSample = fallbackTexture.SampleLevel(pointWrappedSampler, float3(1.0f, 0.0f, 0.0f), 7.0f).rgb;
    environment.CubemapIrradiance = scale * lerp(cubemapIrradiance, cubemapAxisSample, axisBlend);
    return environment;
}

//CUSTOM VARIANT
//because normally when sampling environmental cubemap reflections... they only need to be sampled once based on the roughness to mip level
//not sampling those same cubemap reflections a few times for extra terms that aren't really that significant
//this slims down the texture samples from 5 to 1
EnvironmentSamples SampleFallbackEnvironmentSimplified(
    TextureCube<float4> fallbackTexture,
    SamplerState trilinearClampedSampler,
    float4 fallbackContext,
    float3 reflectionDirection,
    float roughMip)
{
    EnvironmentSamples environment = (EnvironmentSamples)0;

    if (fallbackContext.w == 0.0f)
        return environment;

    float scale = exp2(fallbackContext.x);
    environment.CubemapReflection = scale * fallbackTexture.SampleLevel(trilinearClampedSampler, reflectionDirection, roughMip).rgb;

    return environment;
}

//|||||||||||||||||||||||||||||||||| SCENE CUBEMAPS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SCENE CUBEMAPS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SCENE CUBEMAPS ||||||||||||||||||||||||||||||||||

EnvironmentSamples SampleProbeEnvironment(
    ProbeSelection selection,
    StructuredBuffer<FPrecomputedLightEnvironmentProbeBound> probeBoundBuffers[],
    StructuredBuffer<FPrecomputedLightEnvironmentProbe> probeBuffers[],
    TextureCubeArray<float4> distanceCubeTextures[],
    Buffer<float> occluderTriangleBuffers[],
    Buffer<uint> occluderIndexBuffers[],
    TextureCube<float4> reflectionCubemaps[],
    TextureCube<float4> fallbackTexture,
    SamplerState pointWrappedSampler,
    SamplerState bilinearClampedSampler,
    SamplerState trilinearClampedSampler,
    SamplerState distanceSampler,
    int numProbeBounds[256],
    int reflectionOffsets[256],
    float4 reflectionProperties[256],
    float4 fallbackContext,
    float3 reflectionDirection,
    float3 coatNormal,
    float roughMip,
    float axisBlend)
{
    if (!IsProbeSelectionValid(selection))
    {
        return SampleFallbackEnvironment(
            fallbackTexture,
            pointWrappedSampler,
            bilinearClampedSampler,
            trilinearClampedSampler,
            fallbackContext,
            reflectionDirection,
            coatNormal,
            roughMip,
            axisBlend);
    }

    uint environmentIndex = (uint)selection.Environment;
    uint descriptor = NonUniformResourceIndex(environmentIndex);
    FPrecomputedLightEnvironmentProbeBound bound = probeBoundBuffers[descriptor][selection.Bound];
    float3 cellFraction = ComputeProbeCellFraction(bound, selection.GridPosition);
    uint packedOccluderIndex = (uint)bound.BoundingMinAndSize.w >> 8u;
    uint packedOccluderRange = occluderIndexBuffers[descriptor][packedOccluderIndex];
    int reflectionIds[8] = { 0, 0, 0, 0, 0, 0, 0, 0 };
    float reflectionWeights[8] = { 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f };
    uint reflectionCount = 0u;

    [unroll]
    for (uint corner = 0u; corner < 8u; ++corner)
    {
        int probeIndex = bound.ProbeIndices[corner];

        if (probeIndex == -1)
            continue;

        FPrecomputedLightEnvironmentProbe probe = probeBuffers[descriptor][probeIndex];
        float3 vectorToProbe = probe.BoundingSphere.xyz - selection.LocalPosition;
        float probeDistance = length(vectorToProbe);
        float3 directionToProbe = vectorToProbe * rsqrt(dot(vectorToProbe, vectorToProbe));
        float weight = ComputeProbeCornerWeight(corner, cellFraction);
        weight *= EvaluateProbeVisibility(
            distanceCubeTextures,
            occluderTriangleBuffers,
            occluderIndexBuffers,
            distanceSampler,
            numProbeBounds,
            environmentIndex,
            descriptor,
            packedOccluderRange,
            probe.DistanceIndex,
            selection.LocalPosition,
            directionToProbe,
            probeDistance);

        if (weight <= 0.0f)
            continue;

        bool merged = false;

        [loop]
        for (uint reflection = 0u; reflection < reflectionCount; ++reflection)
        {
            if (reflectionIds[reflection] == probe.CubeIndexOld)
            {
                reflectionWeights[reflection] += weight;
                merged = true;
                break;
            }
        }

        if (!merged && reflectionCount < 8u)
        {
            reflectionIds[reflectionCount] = probe.CubeIndexOld;
            reflectionWeights[reflectionCount] = weight;
            ++reflectionCount;
        }
    }

    EnvironmentSamples environment = (EnvironmentSamples)0;

    if (reflectionCount == 0u)
        return environment;

    float3 logCubemapIrradianceRough = 0.0f;
    float3 logCubemapReflectionRough = 0.0f;
    float3 logCubemapIrradiance = 0.0f;
    float3 logCubemapReflection = 0.0f;
    float totalWeight = 0.0f;
    int reflectionOffset = reflectionOffsets[environmentIndex];

    [loop]
    for (uint reflection = 0u; reflection < reflectionCount; ++reflection)
    {
        float weight = reflectionWeights[reflection];

        if (weight <= 0.0f)
            continue;

        int cubeIndex = reflectionOffset + reflectionIds[reflection];
        float scale = exp2(reflectionProperties[cubeIndex].x);
        uint cubeDescriptor = NonUniformResourceIndex((uint)cubeIndex);
        float3 cubemapReflection = scale * reflectionCubemaps[cubeDescriptor].SampleLevel(trilinearClampedSampler, reflectionDirection, roughMip).rgb;
        float3 cubemapReflectionRough = scale * reflectionCubemaps[cubeDescriptor].SampleLevel(bilinearClampedSampler, reflectionDirection, 8.0f).rgb;
        float3 cubemapIrradiance = scale * reflectionCubemaps[cubeDescriptor].SampleLevel(bilinearClampedSampler, coatNormal, 4.0f).rgb;
        float3 cubemapIrradianceRough = scale * reflectionCubemaps[cubeDescriptor].SampleLevel(bilinearClampedSampler, coatNormal, 8.0f).rgb;
        float3 cubemapAxisSample = scale * reflectionCubemaps[cubeDescriptor].SampleLevel(pointWrappedSampler, float3(1.0f, 0.0f, 0.0f), 7.0f).rgb;

        logCubemapIrradianceRough += weight * log2(max(cubemapIrradianceRough, 1.0e-9f));
        logCubemapReflectionRough += weight * log2(max(cubemapReflectionRough, 1.0e-9f));
        logCubemapIrradiance += weight * log2(max(lerp(cubemapIrradiance, cubemapAxisSample, axisBlend), 1.0e-9f));
        logCubemapReflection += weight * log2(max(cubemapReflection, 1.0e-9f));
        totalWeight += weight;
    }

    if (totalWeight > 1.0e-4f)
    {
        float inverseTotalWeight = rcp(totalWeight);
        environment.CubemapIrradianceRough = exp2(logCubemapIrradianceRough * inverseTotalWeight);
        environment.CubemapReflectionRough = exp2(logCubemapReflectionRough * inverseTotalWeight);
        environment.CubemapIrradiance = exp2(logCubemapIrradiance * inverseTotalWeight);
        environment.CubemapReflection = exp2(logCubemapReflection * inverseTotalWeight);
    }
    else
    {
        environment.CubemapIrradianceRough = logCubemapIrradianceRough;
        environment.CubemapReflectionRough = logCubemapReflectionRough;
        environment.CubemapIrradiance = logCubemapIrradiance;
        environment.CubemapReflection = logCubemapReflection;
    }

    return environment;
}

//CUSTOM VARIANT
//because normally when sampling environmental cubemap reflections... they only need to be sampled once based on the roughness to mip level
//not sampling those same cubemap reflections a few times for extra terms that aren't really that significant
//this slims down the texture samples from 5 to 1
EnvironmentSamples SampleProbeEnvironmentSimplified(
    ProbeSelection selection,
    StructuredBuffer<FPrecomputedLightEnvironmentProbeBound> probeBoundBuffers[],
    StructuredBuffer<FPrecomputedLightEnvironmentProbe> probeBuffers[],
    TextureCubeArray<float4> distanceCubeTextures[],
    Buffer<float> occluderTriangleBuffers[],
    Buffer<uint> occluderIndexBuffers[],
    TextureCube<float4> reflectionCubemaps[],
    TextureCube<float4> fallbackTexture,
    SamplerState trilinearClampedSampler,
    SamplerState distanceSampler,
    int numProbeBounds[256],
    int reflectionOffsets[256],
    float4 reflectionProperties[256],
    float4 fallbackContext,
    float3 reflectionDirection,
    float roughMip)
{
    if (!IsProbeSelectionValid(selection))
    {
        return SampleFallbackEnvironmentSimplified(
            fallbackTexture,
            trilinearClampedSampler,
            fallbackContext,
            reflectionDirection,
            roughMip);
    }

    uint environmentIndex = (uint)selection.Environment;
    uint descriptor = NonUniformResourceIndex(environmentIndex);
    FPrecomputedLightEnvironmentProbeBound bound = probeBoundBuffers[descriptor][selection.Bound];
    float3 cellFraction = ComputeProbeCellFraction(bound, selection.GridPosition);
    uint packedOccluderIndex = (uint)bound.BoundingMinAndSize.w >> 8u;
    uint packedOccluderRange = occluderIndexBuffers[descriptor][packedOccluderIndex];
    int reflectionIds[8] = { 0, 0, 0, 0, 0, 0, 0, 0 };
    float reflectionWeights[8] = { 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f };
    uint reflectionCount = 0u;

    [unroll]
    for (uint corner = 0u; corner < 8u; ++corner)
    {
        int probeIndex = bound.ProbeIndices[corner];

        if (probeIndex == -1)
            continue;

        FPrecomputedLightEnvironmentProbe probe = probeBuffers[descriptor][probeIndex];
        float3 vectorToProbe = probe.BoundingSphere.xyz - selection.LocalPosition;
        float probeDistance = length(vectorToProbe);
        float3 directionToProbe = vectorToProbe * rsqrt(dot(vectorToProbe, vectorToProbe));
        float weight = ComputeProbeCornerWeight(corner, cellFraction);
        weight *= EvaluateProbeVisibility(
            distanceCubeTextures,
            occluderTriangleBuffers,
            occluderIndexBuffers,
            distanceSampler,
            numProbeBounds,
            environmentIndex,
            descriptor,
            packedOccluderRange,
            probe.DistanceIndex,
            selection.LocalPosition,
            directionToProbe,
            probeDistance);

        if (weight <= 0.0f)
            continue;

        bool merged = false;

        [loop]
        for (uint reflection = 0u; reflection < reflectionCount; ++reflection)
        {
            if (reflectionIds[reflection] == probe.CubeIndexOld)
            {
                reflectionWeights[reflection] += weight;
                merged = true;
                break;
            }
        }

        if (!merged && reflectionCount < 8u)
        {
            reflectionIds[reflectionCount] = probe.CubeIndexOld;
            reflectionWeights[reflectionCount] = weight;
            ++reflectionCount;
        }
    }

    EnvironmentSamples environment = (EnvironmentSamples)0;

    if (reflectionCount == 0u)
        return environment;

    float3 logCubemapReflection = 0.0f;
    float totalWeight = 0.0f;
    int reflectionOffset = reflectionOffsets[environmentIndex];

    [loop]
    for (uint reflection = 0u; reflection < reflectionCount; ++reflection)
    {
        float weight = reflectionWeights[reflection];

        if (weight <= 0.0f)
            continue;

        int cubeIndex = reflectionOffset + reflectionIds[reflection];
        float scale = exp2(reflectionProperties[cubeIndex].x);
        uint cubeDescriptor = NonUniformResourceIndex((uint)cubeIndex);
        float3 cubemapReflection = scale * reflectionCubemaps[cubeDescriptor].SampleLevel(trilinearClampedSampler, reflectionDirection, roughMip).rgb;

        logCubemapReflection += weight * log2(max(cubemapReflection, 1.0e-9f));
        totalWeight += weight;
    }

    if (totalWeight > 1.0e-4f)
    {
        float inverseTotalWeight = rcp(totalWeight);
        environment.CubemapReflection = exp2(logCubemapReflection * inverseTotalWeight);
    }
    else
    {
        environment.CubemapReflection = logCubemapReflection;
    }

    return environment;
}

#endif //LIBRARY_FF7_REBIRTH_PRECOMPUTED_LIGHT_ENVIRONMENT