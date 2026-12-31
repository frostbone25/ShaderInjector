//LibrarySSGI.hlsl

#ifndef LIBRARY_SSGI
//[NO CONFIG]
#define LIBRARY_SSGI

//safety limit for how much a light sample can get brightened up when another pixel reuses it
//HIGHER VALUES: slightly more accurate, but bright dots can appear
//LOWER VALUES: calmer image, but slightly darker bounce light
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define RESTIR_SH_MAX_RETARGET_RATIO 8.0

//Upsample one pixel of every 2x2 block per frame, a different one each frame, and let the full-resolution temporal filter
//put them together. A still view converges to the usual result; new or fast moving areas are softer for a few frames.
//Needs the full-resolution temporal filter: with that one disabled the interpolated values are shown as they are.

//(ONLY WHEN SSGI_FUL_RES_TEMPORAL_DISABLE IS OFF)
//OPTIMIZATION: only rebuilds 1 out of every 4 pixels of the bounce light each frame, and fills in the rest over the next frames
//ON: faster, looks the same when standing still, but moving things are a little softer for a moment
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
//#define SSGI_UPSAMPLE_HALF_RESOLUTION

//[NO CONFIG]
#define SSGI_UPSAMPLE_SCALE 2

//the pixel of each 2x2 block that is upsampled in a frame: diagonal pairs first, all four in four frames.
int2 SSGIUpsampleJitter(int frameIndex)
{
    uint phase = (uint)frameIndex & 3u;
    return int2((phase + 1u) >> 1, phase) & 1;
}

//|||||||||||||||||||||||||||||||||| CONSTANTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANTS ||||||||||||||||||||||||||||||||||

static const float RESTIR_TARGET_EPSILON = 1.0e-4f;
static const float RESTIR_CLIP_EPSILON = 1.0e-6f;
static const float RESTIR_MAX_RESOLVE_NORMALIZATION = 64.0f;

static const float ASVGF_EPSILON = 1.0e-6f;

static const float SSGI_SH_PROJECT_L1 = MATH_PI_FOUR * SH_Y1;

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

//Two RGBA targets carry a pair of reservoirs:
// - Color target
//      - RGB selected radiance
//      - A radiance weight sum
// - Occlusion target
//      - R selected visibility
//      - G visibility weight sum
//      - B candidate count M
//      - A current device depth
struct SSGIReservoirPair
{
    float3 selectedRadiance;
    float radianceWeightSum;
    float selectedVisibility;
    float visibilityWeightSum;
    float sampleCount;
    float deviceDepth;
};

struct SSGIReSTIRGeometry
{
    float3 worldPosition;
    float3 worldNormal;
    float linearDepth;
    float deviceDepth;
};

struct SSGISHData
{
    float3 L0;
    float3 L1X;
    float3 L1Y;
    float3 L1Z;
};


struct SSGISHReservoir
{
    SSGISHData selected;
    float weightSum;
    float sampleCount;
    float deviceDepth;
    float selectedTarget;
};

//|||||||||||||||||||||||||||||||||| TEXTURE HELPERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| TEXTURE HELPERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| TEXTURE HELPERS ||||||||||||||||||||||||||||||||||

//Mip selection is based on the actual output resolution instead of a fixed level. 
//This keeps the geometry/radiance footprint matched when this pass is rendered at different resolutions, including odd/non-power-of-two sizes.
uint2 GetMipDimensions(uint2 BaseDimensions, uint MipLevel)
{
    return max(BaseDimensions >> MipLevel, uint2(1u, 1u));
}

//select from actual resource dimensions rather than assuming the configured downscale remains exact for odd or non-power-of-two resolutions.
uint FindClosestMip(
    uint2 fullDimensions,
    uint mipCount,
    uint2 targetDimensions)
{
    uint validMipCount = max(mipCount, 1u);
    uint bestMip = 0u;
    uint2 mipDimensions = GetMipDimensions(fullDimensions, 0u);
    uint2 delta = (uint2)abs( (int2)mipDimensions - (int2)targetDimensions);
    uint bestError = delta.x + delta.y;

    [loop]
    for (uint mipLevel = 1u; mipLevel < validMipCount; ++mipLevel)
    {
        //once both axes fit, every smaller mip can only tie or increase the current error
        if (all(mipDimensions <= targetDimensions))
            break;

        mipDimensions = GetMipDimensions(fullDimensions, mipLevel);
        delta = (uint2)abs((int2)mipDimensions - (int2)targetDimensions);
        uint error = delta.x + delta.y;

        if (error < bestError)
        {
            bestError = error;
            bestMip = mipLevel;
        }
    }
    
    return bestMip;
}

//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| FUNCTIONS ||||||||||||||||||||||||||||||||||

float ASVGFDepthCompatibilityWeight(
    float expectedDeviceDepth,
    float candidateDeviceDepth,
    float4 invDeviceZToWorldZTransform,
    float absoluteThreshold,
    float relativeThreshold)
{
    if (expectedDeviceDepth <= 0.0f || expectedDeviceDepth > 1.0f || candidateDeviceDepth <= 0.0f || candidateDeviceDepth > 1.0f)
        return 0.0f;

    float expectedDepth = DeviceDepthToWorldDepth(expectedDeviceDepth, invDeviceZToWorldZTransform);
    float candidateDepth = DeviceDepthToWorldDepth(candidateDeviceDepth, invDeviceZToWorldZTransform);
    float tolerance = max(absoluteThreshold, max(abs(expectedDepth), abs(candidateDepth)) * relativeThreshold);
    float difference = abs(expectedDepth - candidateDepth);

    if (tolerance <= 0.0f || difference > tolerance)
        return 0.0f;

    return max(0.05f, saturate(1.0f - difference / tolerance));
}

//ASVGFSampleGeometry
float4 SampleDepthNormals(
    Texture2D<float4> depthNormalTexture,
    SamplerState pointSampler,
    float2 viewLocalUV,
    float4 invDeviceZToWorldZTransform)
{
    float4 packedGeometry = depthNormalTexture.SampleLevel(pointSampler, saturate(viewLocalUV), 0.0f);

    return float4(
        packedGeometry.rgb,
        DeviceDepthToWorldDepth(packedGeometry.a, invDeviceZToWorldZTransform));
}

//the depth-normal mip whose size is closest to an effect's resolution, so a filter sees the same prefiltered geometry as the trace.
float SSGIMatchingMipLevel(Texture2D<float4> depthNormalTexture, uint2 targetDimensions)
{
    uint fullWidth;
    uint fullHeight;
    uint mipCount;
    depthNormalTexture.GetDimensions(0u, fullWidth, fullHeight, mipCount);

    return (float)FindClosestMip(max(uint2(fullWidth, fullHeight), uint2(1u, 1u)), max(mipCount, 1u), max(targetDimensions, uint2(1u, 1u)));
}

//SampleDepthNormals at an explicit mip. averaged mips shorten the normal, so it's renormalized before any dot-product weight uses it.
float4 SampleDepthNormalsLevel(
    Texture2D<float4> depthNormalTexture,
    SamplerState geometrySampler,
    float2 sceneUV,
    float mipLevel,
    float4 invDeviceZToWorldZTransform)
{
    float4 packedGeometry = depthNormalTexture.SampleLevel(geometrySampler, saturate(sceneUV), mipLevel);
    float normalLength = length(packedGeometry.rgb);
    float3 worldNormal = normalLength > 1.0e-4f ? packedGeometry.rgb / normalLength : packedGeometry.rgb;

    return float4(
        worldNormal,
        DeviceDepthToWorldDepth(packedGeometry.a, invDeviceZToWorldZTransform));
}

bool ASVGFValidGeometry(float4 geometry)
{
    return geometry.w > 0.0f && all(isfinite(geometry));
}

float ASVGFGeometryWeight(
    float4 centerGeometry,
    float4 candidateGeometry,
    float sampleDistance,
    float depthAbsoluteSigma,
    float depthRelativeSigma,
    float normalPower)
{
    if (!ASVGFValidGeometry(centerGeometry) || !ASVGFValidGeometry(candidateGeometry))
        return 0.0f;

    float normalWeight = pow(saturate(dot(centerGeometry.xyz, candidateGeometry.xyz)), normalPower);
    float depthTolerance = max(depthAbsoluteSigma, max(abs(centerGeometry.w), abs(candidateGeometry.w)) * depthRelativeSigma * max(sampleDistance, 1.0f));
    float depthWeight = exp(-abs(centerGeometry.w - candidateGeometry.w) / max(depthTolerance, ASVGF_EPSILON));
    return normalWeight * depthWeight;
}

float SSGIReSTIRRadianceTarget(float3 radiance)
{
    return max(LuminanceRec709(radiance), RESTIR_TARGET_EPSILON);
}

float SSGIReSTIRVisibilityTarget(float visibility)
{
    return max(saturate(visibility), RESTIR_TARGET_EPSILON);
}

SSGIReservoirPair SSGIReSTIRInitialize(float3 radiance, float visibility, float deviceDepth)
{
    SSGIReservoirPair reservoir;
    reservoir.selectedRadiance = max(radiance, 0.0f);
    reservoir.radianceWeightSum = SSGIReSTIRRadianceTarget(reservoir.selectedRadiance);
    reservoir.selectedVisibility = saturate(visibility);
    reservoir.visibilityWeightSum = SSGIReSTIRVisibilityTarget(reservoir.selectedVisibility);
    reservoir.sampleCount = 1.0f;
    reservoir.deviceDepth = deviceDepth;
    return reservoir;
}

SSGIReservoirPair SSGIReSTIRUnpack(float4 colorData, float4 occlusionData)
{
    SSGIReservoirPair reservoir;
    reservoir.selectedRadiance = max(colorData.rgb, 0.0f);
    reservoir.radianceWeightSum = max(colorData.a, 0.0f);
    reservoir.selectedVisibility = saturate(occlusionData.r);
    reservoir.visibilityWeightSum = max(occlusionData.g, 0.0f);
    reservoir.sampleCount = max(occlusionData.b, 0.0f);
    reservoir.deviceDepth = occlusionData.a;
    return reservoir;
}

void SSGIReSTIRPack(
    SSGIReservoirPair reservoir,
    out float4 colorData,
    out float4 occlusionData)
{
    colorData = float4(reservoir.selectedRadiance, reservoir.radianceWeightSum);
    occlusionData = float4(
        reservoir.selectedVisibility,
        reservoir.visibilityWeightSum,
        reservoir.sampleCount,
        reservoir.deviceDepth);
}

void SSGIReSTIRLimitSampleCount(inout SSGIReservoirPair reservoir, float maximumSampleCount)
{
    if (reservoir.sampleCount > maximumSampleCount)
    {
        float scale = maximumSampleCount / reservoir.sampleCount;
        reservoir.radianceWeightSum *= scale;
        reservoir.visibilityWeightSum *= scale;
        reservoir.sampleCount = maximumSampleCount;
    }
}

void SSGIReSTIRApplyPreExposure(inout SSGIReservoirPair reservoir, float exposureRatio)
{
    exposureRatio = max(exposureRatio, 0.0f);
    reservoir.selectedRadiance *= exposureRatio;
    reservoir.radianceWeightSum *= exposureRatio;
}

void SSGIReSTIRCombine(
    inout SSGIReservoirPair currentReservoir,
    SSGIReservoirPair candidateReservoir,
    float radianceRandom,
    float visibilityRandom)
{
    if (candidateReservoir.sampleCount <= 0.0f)
        return;

    float candidateRadianceWeight = max(candidateReservoir.radianceWeightSum, 0.0f);
    float totalRadianceWeight = currentReservoir.radianceWeightSum + candidateRadianceWeight;

    if (candidateRadianceWeight > 0.0f && radianceRandom * totalRadianceWeight < candidateRadianceWeight)
        currentReservoir.selectedRadiance = candidateReservoir.selectedRadiance;

    currentReservoir.radianceWeightSum = totalRadianceWeight;

    float candidateVisibilityWeight = max(candidateReservoir.visibilityWeightSum, 0.0f);
    float totalVisibilityWeight = currentReservoir.visibilityWeightSum + candidateVisibilityWeight;

    if (candidateVisibilityWeight > 0.0f && visibilityRandom * totalVisibilityWeight < candidateVisibilityWeight)
        currentReservoir.selectedVisibility = candidateReservoir.selectedVisibility;

    currentReservoir.visibilityWeightSum = totalVisibilityWeight;
    currentReservoir.sampleCount += candidateReservoir.sampleCount;
}

float3 SSGIReSTIRResolveRadiance(SSGIReservoirPair reservoir)
{
    if (reservoir.sampleCount <= 0.0f || reservoir.radianceWeightSum <= 0.0f)
        return 0.0f;

    float selectedTarget = SSGIReSTIRRadianceTarget(reservoir.selectedRadiance);
    float normalization = reservoir.radianceWeightSum / max(reservoir.sampleCount * selectedTarget, RESTIR_TARGET_EPSILON);

    normalization = min(normalization, RESTIR_MAX_RESOLVE_NORMALIZATION);

    return max(reservoir.selectedRadiance * normalization, 0.0f);
}

float SSGIReSTIRResolveVisibility(SSGIReservoirPair reservoir)
{
    if (reservoir.sampleCount <= 0.0f || reservoir.visibilityWeightSum <= 0.0f)
        return 0.0f;

    float selectedTarget = SSGIReSTIRVisibilityTarget(reservoir.selectedVisibility);
    float normalization = reservoir.visibilityWeightSum / max(reservoir.sampleCount * selectedTarget, RESTIR_TARGET_EPSILON);

    normalization = min(normalization, RESTIR_MAX_RESOLVE_NORMALIZATION);

    return saturate(reservoir.selectedVisibility * normalization);
}

SSGIReSTIRGeometry SSGIReSTIRSampleGeometry(
    float2 viewUV,
    Texture2D<float4> depthNormalTexture,
    SamplerState pointClampedSampler,
    uint depthNormalMipLevel,
    float4x4 clipToWorld,
    float4 screenPositionScaleBias,
    float4 invDeviceZToWorldZTransform)
{
    float2 sceneUV = ViewUVToSceneUV(viewUV, screenPositionScaleBias);
    float4 packedGeometry = depthNormalTexture.SampleLevel(pointClampedSampler, sceneUV, (float)depthNormalMipLevel);
    float deviceDepth = packedGeometry.a;

    SSGIReSTIRGeometry geometry;
    geometry.deviceDepth = deviceDepth;
    geometry.linearDepth = DeviceDepthToWorldDepth(deviceDepth, invDeviceZToWorldZTransform);
    geometry.worldNormal = packedGeometry.rgb;
    geometry.worldPosition = CalculateWorldPosition(viewUV, deviceDepth, clipToWorld);
    return geometry;
}

bool SSGIReSTIRIsValidGeometry(SSGIReSTIRGeometry geometry)
{
    return
        geometry.deviceDepth > 0.0f &&
        geometry.deviceDepth <= 1.0f &&
        geometry.linearDepth > 0.0f &&
        all(isfinite(geometry.worldPosition)) &&
        all(isfinite(geometry.worldNormal));
}

bool SSGIReSTIRGeometryCompatibleInSpace(
    SSGIReSTIRGeometry centerGeometry,
    SSGIReSTIRGeometry candidateGeometry,
    float3 centerNormal,
    float3 candidateNormal,
    float3 surfaceDelta,
    float normalCosineThreshold,
    float depthAbsoluteTolerance,
    float depthRelativeTolerance,
    float normalDivergenceTolerance,
    float depthToleranceScale)
{
    if (!SSGIReSTIRIsValidGeometry(centerGeometry) || !SSGIReSTIRIsValidGeometry(candidateGeometry))
        return false;

    if (!all(isfinite(centerNormal)) || !all(isfinite(candidateNormal)) || !all(isfinite(surfaceDelta)))
        return false;

    centerNormal = normalize(centerNormal);
    candidateNormal = normalize(candidateNormal);
    float normalCosine = dot(centerNormal, candidateNormal);

    if (normalCosine < clamp(normalCosineThreshold, -1.0f, 1.0f))
        return false;

    float planeDistance = max(
        abs(dot(surfaceDelta, centerNormal)),
        abs(dot(surfaceDelta, candidateNormal)));

    float depthScale = max(abs(centerGeometry.linearDepth), abs(candidateGeometry.linearDepth));
    float planeTolerance = max(max(depthAbsoluteTolerance, 0.0f), depthScale * max(depthRelativeTolerance, 0.0f));

    planeTolerance += length(surfaceDelta) * saturate(1.0f - normalCosine) * max(normalDivergenceTolerance, 0.0f);

    return planeDistance <= planeTolerance * max(depthToleranceScale, 0.0f);
}

bool SSGIReSTIRGeometryCompatible(
    SSGIReSTIRGeometry centerGeometry,
    SSGIReSTIRGeometry candidateGeometry,
    float normalCosineThreshold,
    float depthAbsoluteTolerance,
    float depthRelativeTolerance,
    float normalDivergenceTolerance,
    float depthToleranceScale)
{
    return SSGIReSTIRGeometryCompatibleInSpace(
        centerGeometry,
        candidateGeometry,
        centerGeometry.worldNormal,
        candidateGeometry.worldNormal,
        candidateGeometry.worldPosition - centerGeometry.worldPosition,
        normalCosineThreshold,
        depthAbsoluteTolerance,
        depthRelativeTolerance,
        normalDivergenceTolerance,
        depthToleranceScale);
}

bool SSGIReSTIRGeometryCompatibleViewSpace(
    SSGIReSTIRGeometry centerGeometry,
    SSGIReSTIRGeometry candidateGeometry,
    float3x3 translatedWorldToView,
    float normalCosineThreshold,
    float depthAbsoluteTolerance,
    float depthRelativeTolerance,
    float normalDivergenceTolerance,
    float depthToleranceScale)
{
    //the GBuffer stores world-space normals. 
    //rotate directions with w=0 semantics, and rotate the translated-world position delta by the same matrix so every dot product remains in one coordinate system. 
    //camera translation cancels.
    float3 centerViewNormal = mul(centerGeometry.worldNormal, translatedWorldToView);
    float3 candidateViewNormal = mul(candidateGeometry.worldNormal, translatedWorldToView);
    float3 surfaceDeltaView = mul(candidateGeometry.worldPosition - centerGeometry.worldPosition, translatedWorldToView);

    return SSGIReSTIRGeometryCompatibleInSpace(
        centerGeometry,
        candidateGeometry,
        centerViewNormal,
        candidateViewNormal,
        surfaceDeltaView,
        normalCosineThreshold,
        depthAbsoluteTolerance,
        depthRelativeTolerance,
        normalDivergenceTolerance,
        depthToleranceScale);
}

//preserve the original defaults for callers that do not need pass-specific control. 
//the spatial pass uses the overload above and supplies its own macros.
bool SSGIReSTIRGeometryCompatible(
    SSGIReSTIRGeometry centerGeometry,
    SSGIReSTIRGeometry candidateGeometry)
{
    return SSGIReSTIRGeometryCompatible(
        centerGeometry,
        candidateGeometry,
        0.5f,
        1.0f,
        0.0025f,
        0.25f,
        4.0f);
}

bool SSGIReSTIRReprojectToPreviousView(
    float2 currentViewUV,
    float currentDeviceDepth,
    float4x4 clipToPreviousClip,
    out float2 previousViewUV,
    out float expectedPreviousDeviceDepth)
{
    expectedPreviousDeviceDepth = 0.0f;

    float4 previousClip = mul(float4(ViewUVToNDC(currentViewUV), currentDeviceDepth, 1.0f), clipToPreviousClip);

    if (previousClip.w <= RESTIR_CLIP_EPSILON)
        return false;

    float inverseW = rcp(previousClip.w);
    float2 previousNDC = previousClip.xy * inverseW;
    expectedPreviousDeviceDepth = previousClip.z * inverseW;
    previousViewUV = previousNDC * float2(0.5f, -0.5f) + 0.5f;

    return
        all(previousViewUV >= 0.0f) &&
        all(previousViewUV <= 1.0f) &&
        expectedPreviousDeviceDepth > 0.0f &&
        expectedPreviousDeviceDepth <= 1.0f;
}

bool SSGIReSTIRPreviousDepthCompatible(
    float expectedPreviousDeviceDepth,
    float sampledPreviousDeviceDepth,
    float4 invDeviceZToWorldZTransform,
    float absoluteThreshold,
    float relativeThreshold)
{
    if (sampledPreviousDeviceDepth <= 0.0f)
        return false;

    float expectedDepth = DeviceDepthToWorldDepth(expectedPreviousDeviceDepth, invDeviceZToWorldZTransform);
    float sampledDepth = DeviceDepthToWorldDepth(sampledPreviousDeviceDepth, invDeviceZToWorldZTransform);
    float tolerance = max(absoluteThreshold, max(abs(expectedDepth), abs(sampledDepth)) * relativeThreshold);

    return abs(expectedDepth - sampledDepth) <= tolerance;
}

void SSGISHPack(
    SSGISHData value,
    out float4 color0,
    out float4 color1)
{
    // C0 = L0.rgb, luminance(L1X)
    // C1 = luminance(L1Y), luminance(L1Z), unused, unused
    color0 = float4(value.L0, LuminanceRec709(value.L1X));
    color1 = float4(LuminanceRec709(value.L1Y), LuminanceRec709(value.L1Z), 0.0f, 0.0f);
}

SSGISHData SSGISHUnpack(
    float4 color0,
    float4 color1)
{
    SSGISHData result;
    result.L0 = color0.rgb;
    float l0Luminance = LuminanceRec709(result.L0);
    float3 chromaticity = abs(l0Luminance) > 1.0e-6f ? result.L0 / l0Luminance : 0.0f;
    result.L1X = chromaticity * color0.a;
    result.L1Y = chromaticity * color1.r;
    result.L1Z = chromaticity * color1.g;
    return result;
}

bool SSGISHIsFinite(SSGISHData value)
{
    return
        all(isfinite(value.L0)) &&
        all(isfinite(value.L1X)) &&
        all(isfinite(value.L1Y)) &&
        all(isfinite(value.L1Z));
}

float3 SSGISHEvaluateColor(SSGISHData value, float3 worldDirection)
{
    float3 direction = normalize(worldDirection);
    float3 positiveL0 = max(value.L0, 0.0f);
    float l0Coefficient = LuminanceRec709(positiveL0);

    if (l0Coefficient <= 1.0e-6f)
        return 0.0f;

    float3 chromaticity = positiveL0 / l0Coefficient;

    //this payload is already in explicit world-axis order
    //the reference's (Coefficient3, Coefficient1, Coefficient2) remap is exactly (X,Y,Z), so applying that indexed permutation again here would be incorrect.
    float3 effectiveL1 = float3(LuminanceRec709(value.L1X), LuminanceRec709(value.L1Y), LuminanceRec709(value.L1Z));

    float scalarValue = l0Coefficient * SH_Y00;
    scalarValue += SH_Y1 * dot(effectiveL1, direction);

    //adapted from EvaluateIrradianceZH3Hallucinated in LibrarySphericalHarmonics.hlsl
    //the available L0/L1 irradiance bands estimate a dominant zonal L2 term, yielding a three-band reconstruction.
    float momentLength = length(effectiveL1);

    if (momentLength > 1.0e-6f)
    {
        float3 dominantAxis = effectiveL1 / momentLength;
        float radianceL0 = l0Coefficient * MATH_PI_INV;
        float zonalL1Coefficient = momentLength * 0.47746482927568f;
        float ratio = min(zonalL1Coefficient / max(radianceL0, 1.0e-6f), 1.7320508075688772f);
        float radianceL2Coefficient = radianceL0 * (0.08f * ratio + 0.6f * ratio * ratio);
        float z = dot(dominantAxis, direction);
        scalarValue += radianceL2Coefficient * MATH_PI_INV4 * SH_Y20 * (3.0f * z * z - 1.0f);
    }

    return chromaticity * scalarValue;
}

float3 SSGISHClampColorMoment(
    float3 moment,
    float maximumMagnitude)
{
    float magnitudeSquared = dot(moment, moment);
    float maximumMagnitudeSafe = max(maximumMagnitude, 0.0f);

    if (magnitudeSquared > maximumMagnitudeSafe * maximumMagnitudeSafe && magnitudeSquared > 1.0e-12f)
        moment *= maximumMagnitudeSafe * rsqrt(magnitudeSquared);

    return moment;
}

SSGISHData SSGISHProjectDirectionalResult(
    float3 radiance,
    float3 radianceMomentX,
    float3 radianceMomentY,
    float3 radianceMomentZ)
{
    SSGISHData result;
    radiance = max(radiance, 0.0f);

    //L0 preserves RGB chromaticity
    //directional color is projected as one Rec.709 luminance lobe and reconstructed with that chromaticity
    float radianceLuminance = max(LuminanceRec709(radiance), 0.0f);
    float3 chromaticity = radianceLuminance > 1.0e-6f ? radiance / radianceLuminance : 0.0f;
    float3 luminanceMoment = float3(LuminanceRec709(radianceMomentX), LuminanceRec709(radianceMomentY), LuminanceRec709(radianceMomentZ));
    luminanceMoment = SSGISHClampColorMoment(luminanceMoment, radianceLuminance);
    float3 luminanceL1 = luminanceMoment * SSGI_SH_PROJECT_L1;

    result.L1X = chromaticity * luminanceL1.x;
    result.L1Y = chromaticity * luminanceL1.y;
    result.L1Z = chromaticity * luminanceL1.z;

    //keep DC energy independent of the directional lobe
    //the previous source-normal correction made L0 signed and caused chromaticity to explode when filtered values crossed zero
    result.L0 = radiance;

    return result;
}

void SSGISHScaleRadiance(inout SSGISHData value, float scale)
{
    value.L0 *= scale;
    value.L1X *= scale;
    value.L1Y *= scale;
    value.L1Z *= scale;
}

void SSGISHScale(inout SSGISHData value, float scale)
{
    SSGISHScaleRadiance(value, scale);
}

SSGISHData SSGISHWeightedAdd(
    SSGISHData a,
    float aWeight,
    SSGISHData b,
    float bWeight)
{
    SSGISHData result;
    result.L0 = a.L0 * aWeight + b.L0 * bWeight;
    result.L1X = a.L1X * aWeight + b.L1X * bWeight;
    result.L1Y = a.L1Y * aWeight + b.L1Y * bWeight;
    result.L1Z = a.L1Z * aWeight + b.L1Z * bWeight;
    return result;
}

SSGISHData SSGISHLerp(SSGISHData a, SSGISHData b, float amount)
{
    return SSGISHWeightedAdd(a, 1.0f - amount, b, amount);
}

SSGISHData SSGISHLerpSeparate(
    SSGISHData a,
    SSGISHData b,
    float radianceAmount)
{
    SSGISHData result = (SSGISHData)0;
    result.L0 = lerp(a.L0, b.L0, radianceAmount);
    result.L1X = lerp(a.L1X, b.L1X, radianceAmount);
    result.L1Y = lerp(a.L1Y, b.L1Y, radianceAmount);
    result.L1Z = lerp(a.L1Z, b.L1Z, radianceAmount);
    return result;
}

float SSGISHReservoirTarget(
    SSGISHData sample,
    float3 receiverWorldNormal)
{
    float3 radiance = max(SSGISHEvaluateColor(sample, receiverWorldNormal), 0.0f);
    return max(LuminanceRec709(radiance), RESTIR_TARGET_EPSILON);
}

SSGISHReservoir SSGISHReservoirInitialize(
    SSGISHData sample,
    float deviceDepth,
    float3 receiverWorldNormal)
{
    SSGISHReservoir result;
    result.selected = sample;
    result.selectedTarget = SSGISHReservoirTarget(sample, receiverWorldNormal);
    result.weightSum = result.selectedTarget;
    result.sampleCount = 1.0f;
    result.deviceDepth = deviceDepth;
    return result;
}

SSGISHReservoir SSGISHReservoirUnpack(
    float4 color0,
    float4 color1,
    float4 metadata)
{
    SSGISHReservoir result;
    result.selected = SSGISHUnpack(color0, color1);
    result.weightSum = max(metadata.x, 0.0f);
    result.sampleCount = max(metadata.y, 0.0f);
    result.deviceDepth = metadata.z;
    result.selectedTarget = max(metadata.w, RESTIR_TARGET_EPSILON);
    return result;
}

void SSGISHReservoirPack(
    SSGISHReservoir reservoir,
    out float4 color0,
    out float4 color1,
    out float4 metadata)
{
    SSGISHPack(reservoir.selected, color0, color1);

    metadata = float4(
        max(reservoir.weightSum, 0.0f), 
        max(reservoir.sampleCount, 0.0f), 
        reservoir.deviceDepth, 
        max(reservoir.selectedTarget, RESTIR_TARGET_EPSILON));
}

bool SSGISHReservoirIsValid(SSGISHReservoir reservoir)
{
    return
        reservoir.sampleCount > 0.0f &&
        reservoir.weightSum > 0.0f &&
        SSGISHIsFinite(reservoir.selected) &&
        isfinite(reservoir.deviceDepth) &&
        isfinite(reservoir.selectedTarget);
}

void SSGISHReservoirLimitSampleCount(
    inout SSGISHReservoir reservoir,
    float maximumSampleCount)
{
    maximumSampleCount = max(maximumSampleCount, 0.0f);

    if (reservoir.sampleCount > maximumSampleCount)
    {
        float scale = maximumSampleCount / max(reservoir.sampleCount, RESTIR_TARGET_EPSILON);
        reservoir.weightSum *= scale;
        reservoir.sampleCount = maximumSampleCount;
    }
}

void SSGISHReservoirWeight(
    inout SSGISHReservoir reservoir,
    float normalizedWeight)
{
    normalizedWeight = max(normalizedWeight, 0.0f);
    reservoir.weightSum *= normalizedWeight;
    reservoir.sampleCount *= normalizedWeight;
}

void SSGISHReservoirApplyPreExposure(
    inout SSGISHReservoir reservoir,
    float exposureRatio)
{
    exposureRatio = isfinite(exposureRatio) && exposureRatio > 0.0f ? exposureRatio : 1.0f;

    SSGISHScaleRadiance(reservoir.selected, exposureRatio);

    // Radiance dominates the shared target, so scale W coherently. The target
    // is refreshed at the receiver before the reservoir is resolved.
    reservoir.weightSum *= exposureRatio;
    reservoir.selectedTarget *= exposureRatio;
}

void SSGISHReservoirRetarget(
    inout SSGISHReservoir reservoir,
    float3 receiverWorldNormal)
{
    float newTarget = SSGISHReservoirTarget(reservoir.selected, receiverWorldNormal);
    float ratio = min(newTarget / max(reservoir.selectedTarget, RESTIR_TARGET_EPSILON), RESTIR_SH_MAX_RETARGET_RATIO);
    reservoir.weightSum *= max(ratio, 0.0f);
    reservoir.selectedTarget = newTarget;
}

void SSGISHReservoirCombineAverage(
    inout SSGISHReservoir current,
    SSGISHReservoir candidate,
    float3 receiverWorldNormal)
{
    if (!SSGISHReservoirIsValid(candidate))
        return;

    SSGISHReservoirRetarget(candidate, receiverWorldNormal);
    float currentWeight = max(current.weightSum, 0.0f);
    float candidateWeight = max(candidate.weightSum, 0.0f);
    float totalWeight = currentWeight + candidateWeight;
    float currentOcclusionWeight = max(current.sampleCount, 0.0f);
    float candidateOcclusionWeight = max(candidate.sampleCount, 0.0f);
    float totalOcclusionWeight = currentOcclusionWeight + candidateOcclusionWeight;
    SSGISHData currentSelected = current.selected;

    if (totalWeight > RESTIR_TARGET_EPSILON)
        current.selected = SSGISHWeightedAdd(current.selected, currentWeight / totalWeight, candidate.selected, candidateWeight / totalWeight);

    current.weightSum = totalWeight;
    current.sampleCount = totalOcclusionWeight;
    current.selectedTarget = SSGISHReservoirTarget(current.selected, receiverWorldNormal);
}

void SSGISHReservoirCombineRandom(
    inout SSGISHReservoir current,
    SSGISHReservoir candidate,
    float3 receiverWorldNormal,
    float randomValue)
{
    if (!SSGISHReservoirIsValid(candidate))
        return;

    SSGISHReservoirRetarget(candidate, receiverWorldNormal);
    float candidateWeight = max(candidate.weightSum, 0.0f);
    float totalWeight = max(current.weightSum, 0.0f) + candidateWeight;
    float currentOcclusionWeight = max(current.sampleCount, 0.0f);
    float candidateOcclusionWeight = max(candidate.sampleCount, 0.0f);
    float totalOcclusionWeight = currentOcclusionWeight + candidateOcclusionWeight;
    SSGISHData currentSelected = current.selected;

    if (candidateWeight > 0.0f && randomValue * totalWeight < candidateWeight)
    {
        current.selected = candidate.selected;
        current.selectedTarget = candidate.selectedTarget;
    }

    current.weightSum = totalWeight;
    current.sampleCount = totalOcclusionWeight;
}

float SSGISHReservoirNormalization(SSGISHReservoir reservoir)
{
    if (!SSGISHReservoirIsValid(reservoir))
        return 0.0f;

    return min(reservoir.weightSum / max(reservoir.sampleCount * reservoir.selectedTarget, RESTIR_TARGET_EPSILON), RESTIR_MAX_RESOLVE_NORMALIZATION);
}

#endif //LIBRARY_SSGI
