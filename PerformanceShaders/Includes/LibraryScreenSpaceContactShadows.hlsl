//LibraryScreenSpaceContactShadows.hlsl

#include "LibrarySpaceConversions.hlsl"

//include guard
#ifndef LIBRARY_SCREEN_SPACE_CONTACT_SHADOWS
//[NO CONFIG]
#define LIBRARY_SCREEN_SPACE_CONTACT_SHADOWS

//||||||||||||||||||||||||||||||| MACROS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| MACROS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| MACROS |||||||||||||||||||||||||||||||

//use a more accurate thickness hueristic that grows with the projected pixel footprint of the occluder, instead of a constant thickness for every sample
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows
#define CONTACT_SHADOWS_IMPROVED_THICKNESS

//validate hits at their actual ray position with one neighbouring depth fetch per candidate.
//both marchers center the major coordinate, so validation needs at most one neighboring depth texel.
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows
#define CONTACT_SHADOWS_DDA_SURFACE_VALIDATION

//receiver exclusion in march steps.
//this prevents the first tested depth interval from overlapping the surface that launched the ray.
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 0.5
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows
#define CONTACT_SHADOWS_SELF_OCCLUSION_SKIP_STEPS 0.5

//extra exclusion at grazing light angles, where the ray remains close to the receiver plane for longer.
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 1.0
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows
#define CONTACT_SHADOWS_GRAZING_EXTRA_SKIP_STEPS 1.0

//sample complete ray intervals with t = u^2. This places more samples near the
//first valid part of the ray while retaining continuous coverage to the ray end.
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows
// #define CONTACT_SHADOWS_QUADRATIC_RAY_MARCH

//another requested feature...
//this is an added effect that will gradually "fade" contact shadows as it goes further out
//this does have a bit of a perf hit with (extra instructions per iteration in the loop now)
//I've done my best to optimize and keep it light, but it just requires more instructions to achieve
//still, in the grand scheme of things this should be pretty light and enabled if you really want to mitigate some of shortcomings (atleast its not another texture sample)
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows
#define CONTACT_SHADOWS_FALLOFF

//this shapes the falloff
//higher values = sharper/darker shadow further out
//lower values = softer/lighter shadow further out
//[CONFIG TYPE]: float
//[CONFIG DEFAULT]: 3.0
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows
#define CONTACT_SHADOWS_FALLOFF_CONTRAST 1.0

//OPTIMIZATION: this calculates contact shadows for every other pixel in a checkerboard like pattern that switches every frame
//it saves a small bit of frametime, but does have a quality degredation with more visible shimmering at distances
//disable if you want sharper true per-pixel contact shadows (at a bit of a perf hit)
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows
// #define CONTACT_SHADOW_CHECKERBOARD

//[CONTACT_SHADOW_CHECKERBOARD ONLY!] This only works if checkerboarding is enabled!
//this tries to fill in the gaps intelligently during checkerboard rendering minimize holes where no shadow is calculated
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows
#define CONTACT_SHADOW_CHECKERBOARD_QUAD_RECONSTRUCTION

//[CONTACT_SHADOW_CHECKERBOARD and CONTACT_SHADOW_CHECKERBOARD_QUAD_RECONSTRUCTION ONLY!] This only works if checkerboarding and quad reconstruction is enabled!
//sharper | checks within the 2x2 checker block and if there is a shadow pixel it just copies it
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows
// #define CONTACT_SHADOW_CHECKERBOARD_QUAD_RECONSTRUCTION_TYPE_MIN

//smoother | takes the values within the 2x2 checker block and averages them together for a slightly softer apperance
// [CONFIG CATEGORY]: Shadows | Screen Space Contact Shadows
#define CONTACT_SHADOW_CHECKERBOARD_QUAD_RECONSTRUCTION_TYPE_AVG

//||||||||||||||||||||||||||||||| HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| HELPERS |||||||||||||||||||||||||||||||

void ClipAgainstPlane(float startDistance, float endDistance, inout float exitT)
{
    if (endDistance < 0.0)
    {
        float denominator = startDistance - endDistance;

        if (denominator > 1e-6)
            exitT = min(exitT, startDistance / denominator);
    }
}

float PerspectiveCorrectDepth(
    float t,
    float depthOverWStart,
    float depthOverWEnd,
    float inverseWStart,
    float inverseWEnd)
{
    float inverseW = lerp(inverseWStart, inverseWEnd, t);
    float depthOverW = lerp(depthOverWStart, depthOverWEnd, t);
    return depthOverW * rcp(max(inverseW, 1e-8f));
}

float ContactShadowTraceT(float intervalU, float minimumTraceT)
{
    intervalU = saturate(intervalU);

    #if defined(CONTACT_SHADOWS_QUADRATIC_RAY_MARCH)
        intervalU *= intervalU;
    #endif

    //map the distribution onto the ray after receiver self-occlusion rejection,
    //rather than spending the most densely packed samples inside the skip zone.
    return mad(intervalU, 1.0f - minimumTraceT, minimumTraceT);
}

float CalculateAdaptiveContactShadowThickness(
    float sceneDepth,
    float contactShadowBias,
    float contactShadowMinThickness,
    float contactShadowThickness,
    float contactShadowThicknessScale,
    float4 View_BufferSizeAndInvSize,
    float4x4 View_ViewToClip,
    out float pixelFootprint)
{
    //a perspective pixel footprint grows linearly with depth
    //an orthographic pixel footprint remains constant
    float projectionDepthScale = (View_ViewToClip[3].w < 1.0f) ? sceneDepth : 1.0f;

    float inverseProjectionScaleX = rcp(max(abs(View_ViewToClip[0][0]), 1e-6f));
    float inverseProjectionScaleY = rcp(max(abs(View_ViewToClip[1][1]), 1e-6f));

    float pixelFootprintX = 2.0f * projectionDepthScale * inverseProjectionScaleX * View_BufferSizeAndInvSize.z;
    float pixelFootprintY = 2.0f * projectionDepthScale * inverseProjectionScaleY * View_BufferSizeAndInvSize.w;
    pixelFootprint = max(pixelFootprintX, pixelFootprintY);

    float minimumThickness = max(contactShadowMinThickness, contactShadowBias + 1e-4f);
    float maximumThickness = max(contactShadowThickness, minimumThickness);

    return clamp(contactShadowMinThickness + pixelFootprint * contactShadowThicknessScale, minimumThickness, maximumThickness);
}

//||||||||||||||||||||||||||||||| TRACE HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| TRACE HELPERS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| TRACE HELPERS |||||||||||||||||||||||||||||||

float4 PrepareContactShadowThickness(float contactShadowBias, float minimumThickness, float maximumThickness, float thicknessScale, float4 bufferSizeAndInvSize, float4x4 viewToClip)
{
    //projection and resolution do not change during a ray, so prepare their footprint scale once.
    float footprintX = 2.0f * bufferSizeAndInvSize.z * rcp(max(abs(viewToClip[0][0]), 1e-6f));
    float footprintY = 2.0f * bufferSizeAndInvSize.w * rcp(max(abs(viewToClip[1][1]), 1e-6f));
    float depthScale = max(footprintX, footprintY) * thicknessScale;
    float baseThickness = minimumThickness;

    if (viewToClip[3][3] >= 1.0f)
    {
        baseThickness += depthScale;
        depthScale = 0.0f;
    }

    minimumThickness = max(minimumThickness, contactShadowBias + 1e-4f);
    maximumThickness = max(maximumThickness, minimumThickness);

    //x/y are the affine thickness coefficients; z/w are the same minimum and maximum clamps used by the original march.
    return float4(baseThickness, depthScale, minimumThickness, maximumThickness);
}

bool ContactShadowDepthIntersects(float2 rayHomogeneousDepth, float sceneDepth, float2 biasAndThickness)
{
    //compare z/w without dividing by w; the clipped ray keeps the inverse-w denominator positive.
    float separationOverW = mad(-sceneDepth, rayHomogeneousDepth.y, rayHomogeneousDepth.x);
    return separationOverW > biasAndThickness.x * rayHomogeneousDepth.y && separationOverW < biasAndThickness.y * rayHomogeneousDepth.y;
}

#if defined(CONTACT_SHADOWS_DDA_SURFACE_VALIDATION)
bool ValidateContactShadowSurface(Texture2D<float4> DepthTexture, bool isCandidate, int2 samplePixel, float2 samplePixelPosition, bool majorIsX, float deviceDepth, float2 rayHomogeneousDepth, float2 biasAndThickness, int2 viewPixelMinimum, int2 viewPixelMaximum, float4 inverseDeviceDepthTransform)
{
    if (!isCandidate)
        return false;

    float minorPixelOffset = samplePixelPosition.x - (float(samplePixel.x) + 0.5f);

    if (majorIsX)
        minorPixelOffset = samplePixelPosition.y - (float(samplePixel.y) + 0.5f);

    //only real candidates enter the exchange; missing non-candidate donors are recovered by the single-neighbor texture fallback.
    if (minorPixelOffset == 0.0f)
        return true;

    int2 neighborOffset = int2(1, 0);

    if (majorIsX)
        neighborOffset = int2(0, 1);

    if (minorPixelOffset < 0.0f)
        neighborOffset = -neighborOffset;

    int2 neighborPixel = samplePixel + neighborOffset;

    if (any(neighborPixel < viewPixelMinimum) || any(neighborPixel >= viewPixelMaximum))
        return false;

    //this runs only after the candidate hit, and the requested neighbor is the exact texel the exchanges tried to find.
    float neighborDeviceDepth = DepthTexture.Load(int3(neighborPixel, 0)).r;
    float surfaceDeviceDepth = lerp(deviceDepth, neighborDeviceDepth, abs(minorPixelOffset));
    float surfaceDepth = DeviceDepthToWorldDepth(surfaceDeviceDepth, inverseDeviceDepthTransform);

    //the primary point depth already passed, so only the reconstructed surface remains to be checked.
    return ContactShadowDepthIntersects(rayHomogeneousDepth, surfaceDepth, biasAndThickness);
}
#endif

//||||||||||||||||||||||||||||||| SHARED MARCH |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHARED MARCH |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SHARED MARCH |||||||||||||||||||||||||||||||

float TraceScreenSpaceContactShadows(
    Texture2D<float4> DepthTexture,
    float3 vector_worldPosition,
    float3 vector_worldNormal,
    float3 vector_worldLightDirection,
    float lightDistance,
    float lightRadius,
    float random,
    float contactShadowBiasFactor,
    float contactShadowNormalBiasFactor,
    int contactShadowSamples,
    float contactShadowRayLength,
    float contactShadowThickness,
    float contactShadowThicknessScale,
    float contactShadowThicknessMin,
    float contactShadowExclusionRadiusMultiplier,
    bool contactShadowExclusionRadius,
    float4 View_BufferSizeAndInvSize,
    float4 View_InvDeviceZToWorldZTransform,
    float4 View_ScreenPositionScaleBias,
    float4x4 View_ViewToClip,
    float4x4 View_WorldToClip,
    bool useDeterministicDDA)
{
    if (contactShadowSamples <= 0 || contactShadowRayLength <= 1e-4f)
        return 1.0f;

    float pixelSize = max(View_BufferSizeAndInvSize.z, View_BufferSizeAndInvSize.w) * 100.0f;
    float contactShadowBias = pixelSize * contactShadowBiasFactor;
    float receiverNoL = saturate(dot(vector_worldNormal, vector_worldLightDirection));
    float grazingFactor = 1.0f - receiverNoL;

    vector_worldPosition += vector_worldNormal * (pixelSize * contactShadowNormalBiasFactor);

    float3 rayOrigin = vector_worldPosition + vector_worldLightDirection * contactShadowBias;
    float traceLength = contactShadowRayLength;

    if (contactShadowExclusionRadius)
    {
        float remainingLightDistance = max(lightDistance - contactShadowBias, 0.0f);
        float lightExclusionRadius = lightRadius * contactShadowExclusionRadiusMultiplier;
        traceLength = min(traceLength, max(remainingLightDistance - lightExclusionRadius, 0.0f));
    }

    if (traceLength <= 1e-4f)
        return 1.0f;

    float3 rayEnd = rayOrigin + vector_worldLightDirection * traceLength;
    float4 clipStart = mul(float4(rayOrigin, 1.0f), View_WorldToClip);
    float4 clipEnd = mul(float4(rayEnd, 1.0f), View_WorldToClip);

    if (clipStart.w <= 1e-5f)
        return 1.0f;

    float rayExitT = 1.0f;
    ClipAgainstPlane(clipStart.w - 1e-5f, clipEnd.w - 1e-5f, rayExitT);
    ClipAgainstPlane(clipStart.x + clipStart.w, clipEnd.x + clipEnd.w, rayExitT);
    ClipAgainstPlane(clipStart.w - clipStart.x, clipEnd.w - clipEnd.x, rayExitT);
    ClipAgainstPlane(clipStart.y + clipStart.w, clipEnd.y + clipEnd.w, rayExitT);
    ClipAgainstPlane(clipStart.w - clipStart.y, clipEnd.w - clipEnd.y, rayExitT);

    if (rayExitT <= 1e-4f)
        return 1.0f;

    clipEnd = lerp(clipStart, clipEnd, saturate(rayExitT));

    float inverseWStart = rcp(clipStart.w);
    float inverseWEnd = rcp(clipEnd.w);
    float3 ndcStart = clipStart.xyz * inverseWStart;
    float3 ndcEnd = clipEnd.xyz * inverseWEnd;
    float rayStartDepth = DeviceDepthToWorldDepth(ndcStart.z, View_InvDeviceZToWorldZTransform);
    float rayEndDepth = DeviceDepthToWorldDepth(ndcEnd.z, View_InvDeviceZToWorldZTransform);
    float depthOverWStart = rayStartDepth * inverseWStart;
    float depthOverWDelta = rayEndDepth * inverseWEnd - depthOverWStart;
    float inverseWDelta = inverseWEnd - inverseWStart;

    int2 bufferSize = max(int2(View_BufferSizeAndInvSize.xy), int2(1, 1));
    float2 pixelStart = mad(ndcStart.xy, View_ScreenPositionScaleBias.xy, View_ScreenPositionScaleBias.wz) * float2(bufferSize);
    float2 pixelEnd = mad(ndcEnd.xy, View_ScreenPositionScaleBias.xy, View_ScreenPositionScaleBias.wz) * float2(bufferSize);
    float2 pixelDelta = pixelEnd - pixelStart;
    float majorAxisLength = max(abs(pixelDelta.x), abs(pixelDelta.y));

    if (majorAxisLength < 1e-4f)
        return 1.0f;

    bool majorIsX = abs(pixelDelta.x) >= abs(pixelDelta.y);
    float majorStart = pixelStart.x;
    float majorEnd = pixelEnd.x;
    float majorDelta = pixelDelta.x;

    if (!majorIsX)
    {
        majorStart = pixelStart.y;
        majorEnd = pixelEnd.y;
        majorDelta = pixelDelta.y;
    }

    float inverseMajorDelta = rcp(majorDelta);
    int majorDirection = 1;

    if (majorDelta < 0.0f)
        majorDirection = -1;

    float receiverSkipSteps = CONTACT_SHADOWS_SELF_OCCLUSION_SKIP_STEPS + grazingFactor * CONTACT_SHADOWS_GRAZING_EXTRA_SKIP_STEPS;
    int skippedPixels = (int)max(1.0f, ceil(max(receiverSkipSteps, 0.0f)));
    int firstMajorPixel = (int)floor(majorStart) + majorDirection * skippedPixels;
    int lastMajorPixel = (int)floor(majorEnd - 0.5f);
    float firstPixelEntry = float(firstMajorPixel);

    if (majorDirection < 0)
    {
        lastMajorPixel = (int)ceil(majorEnd - 0.5f);
        firstPixelEntry += 1.0f;
    }

    int availablePixelCount = (lastMajorPixel - firstMajorPixel) * majorDirection + 1;

    if (availablePixelCount <= 0)
        return 1.0f;

    int sampleCount = min(contactShadowSamples, availablePixelCount);
    float samplePixelStride = 1.0f;
    float firstSampleOffset = 0.0f;

    if (!useDeterministicDDA)
    {
        //jitter chooses cells across the complete ray; centering each chosen cell removes the need for a 2x2 depth footprint.
        samplePixelStride = float(availablePixelCount) * rcp(float(sampleCount));
        firstSampleOffset = min(saturate(random), 0.99999994f) * samplePixelStride;

        //when every cell fits the budget, visit each exactly once instead of jittering away the first cell.
        if (sampleCount == availablePixelCount)
            firstSampleOffset = 0.5f;
    }

    #if defined(CONTACT_SHADOWS_IMPROVED_THICKNESS)
        float4 thicknessParameters = PrepareContactShadowThickness(contactShadowBias, contactShadowThicknessMin, contactShadowThickness, contactShadowThicknessScale, View_BufferSizeAndInvSize, View_ViewToClip);
    #endif

    #if defined(CONTACT_SHADOWS_DDA_SURFACE_VALIDATION)
        float2 viewMinimumUV = View_ScreenPositionScaleBias.wz - abs(View_ScreenPositionScaleBias.xy);
        float2 viewMaximumUV = View_ScreenPositionScaleBias.wz + abs(View_ScreenPositionScaleBias.xy);
        int2 viewPixelMinimum = max(int2(0, 0), int2(round(viewMinimumUV * float2(bufferSize))));
        int2 viewPixelMaximum = min(bufferSize, int2(round(viewMaximumUV * float2(bufferSize))));
    #else
        float minimumTraceT = max(0.0f, (firstPixelEntry - majorStart) * inverseMajorDelta);
        float halfPixelT = 0.5f * rcp(majorAxisLength);
    #endif

    int previousMajorPixel = -1;

    if (useDeterministicDDA)
    {
        const int depthLoadBatchSize = 4;

        [loop]
        for (int batchStart = 0; batchStart < sampleCount; batchStart += depthLoadBatchSize)
        {
            int2 samplePixels[depthLoadBatchSize];
            float2 samplePixelPositions[depthLoadBatchSize];
            float sampleTs[depthLoadBatchSize];
            float deviceDepths[depthLoadBatchSize];
            bool validSamples[depthLoadBatchSize];

            //prepare four independent texel addresses first so the compiler can issue their depth loads together.
            [unroll]
            for (int tapIndex = 0; tapIndex < depthLoadBatchSize; ++tapIndex)
            {
                int sampleStep = batchStart + tapIndex;
                int majorPixel = firstMajorPixel + majorDirection * sampleStep;
                float sampleT = min((float(majorPixel) + 0.5f - majorStart) * inverseMajorDelta, 1.0f);
                float2 samplePixelPosition = mad(pixelDelta, sampleT, pixelStart);

                if (majorIsX)
                    samplePixelPosition.x = float(majorPixel) + 0.5f;
                else
                    samplePixelPosition.y = float(majorPixel) + 0.5f;

                int2 samplePixel = int2(floor(samplePixelPosition));

                //clamp the fetch below, then discard out-of-bounds and padding lanes at the hit test
                validSamples[tapIndex] = (sampleStep < sampleCount) & all(uint2(samplePixel) < uint2(bufferSize));
                samplePixels[tapIndex] = samplePixel;
                samplePixelPositions[tapIndex] = samplePixelPosition;
                sampleTs[tapIndex] = sampleT;
            }

            //D3D returns zero outside the texture and the validity mask prevents those taps from producing a hit
            [unroll]
            for (int tapIndex = 0; tapIndex < depthLoadBatchSize; ++tapIndex)
            {
                deviceDepths[tapIndex] = DepthTexture.Load(int3(samplePixels[tapIndex], 0)).r;
            }

            //resolve in ray order so the first valid hit, including its falloff, remains the returned result.
            [unroll]
            for (int tapIndex = 0; tapIndex < depthLoadBatchSize; ++tapIndex)
            {
                float sampleT = sampleTs[tapIndex];
                float deviceDepth = deviceDepths[tapIndex];
                float sceneDepth = DeviceDepthToWorldDepth(deviceDepth, View_InvDeviceZToWorldZTransform);
                float thickness = contactShadowThickness;

                #if defined(CONTACT_SHADOWS_IMPROVED_THICKNESS)
                    thickness = clamp(mad(sceneDepth, thicknessParameters.y, thicknessParameters.x), thicknessParameters.z, thicknessParameters.w);
                #endif

                float2 rayHomogeneousDepth = float2(mad(sampleT, depthOverWDelta, depthOverWStart), max(mad(sampleT, inverseWDelta, inverseWStart), 1e-8f));
                float2 biasAndThickness = float2(contactShadowBias, thickness);
                bool hasHit = validSamples[tapIndex] & ContactShadowDepthIntersects(rayHomogeneousDepth, sceneDepth, biasAndThickness);

                #if defined(CONTACT_SHADOWS_DDA_SURFACE_VALIDATION)
                    //the candidate passed the ray test, so validation only reads its required neighboring texel now.
                    hasHit = ValidateContactShadowSurface(DepthTexture, hasHit, samplePixels[tapIndex], samplePixelPositions[tapIndex], majorIsX, deviceDepth, rayHomogeneousDepth, biasAndThickness, viewPixelMinimum, viewPixelMaximum, View_InvDeviceZToWorldZTransform);
                #elif defined(CONTACT_SHADOWS_IMPROVED_THICKNESS)
                    float segmentStartT = max(minimumTraceT, sampleT - halfPixelT);
                    float segmentEndT = min(1.0f, sampleT + halfPixelT);
                    float2 startHomogeneousDepth = float2(mad(segmentStartT, depthOverWDelta, depthOverWStart), max(mad(segmentStartT, inverseWDelta, inverseWStart), 1e-8f));
                    float2 endHomogeneousDepth = float2(mad(segmentEndT, depthOverWDelta, depthOverWStart), max(mad(segmentEndT, inverseWDelta, inverseWStart), 1e-8f));
                    float startSeparation = mad(-sceneDepth, startHomogeneousDepth.y, startHomogeneousDepth.x);
                    float endSeparation = mad(-sceneDepth, endHomogeneousDepth.y, endHomogeneousDepth.x);
                    bool passesFront = startSeparation > contactShadowBias * startHomogeneousDepth.y || endSeparation > contactShadowBias * endHomogeneousDepth.y;
                    bool passesBack = startSeparation < thickness * startHomogeneousDepth.y || endSeparation < thickness * endHomogeneousDepth.y;
                    hasHit = validSamples[tapIndex] && passesFront && passesBack;
                #endif

                if (!hasHit)
                    continue;

                #if defined(CONTACT_SHADOWS_FALLOFF)
                    return pow(sampleT * sampleT, CONTACT_SHADOWS_FALLOFF_CONTRAST);
                #else
                    return 0.0f;
                #endif
            }
        }
    }
    else
    {
        [loop]
        for (int sampleStep = 0; sampleStep < sampleCount; ++sampleStep)
        {
            int pixelOffset = min((int)floor(mad(float(sampleStep), samplePixelStride, firstSampleOffset)), availablePixelCount - 1);

            int majorPixel = firstMajorPixel + majorDirection * pixelOffset;

            //deterministic steps are already unique; only the jittered path needs the rounding/last-cell guard.
            if (majorPixel == previousMajorPixel)
                continue;

            previousMajorPixel = majorPixel;

            float sampleT = min((float(majorPixel) + 0.5f - majorStart) * inverseMajorDelta, 1.0f);
            float2 samplePixelPosition = mad(pixelDelta, sampleT, pixelStart);

            if (majorIsX)
                samplePixelPosition.x = float(majorPixel) + 0.5f;
            else
                samplePixelPosition.y = float(majorPixel) + 0.5f;

            int2 samplePixel = int2(floor(samplePixelPosition));

            if (any(samplePixel < int2(0, 0)) || any(samplePixel >= bufferSize))
                continue;

            float deviceDepth = DepthTexture.Load(int3(samplePixel, 0)).r;
            float sceneDepth = DeviceDepthToWorldDepth(deviceDepth, View_InvDeviceZToWorldZTransform);
            float thickness = contactShadowThickness;

            #if defined(CONTACT_SHADOWS_IMPROVED_THICKNESS)
                thickness = clamp(mad(sceneDepth, thicknessParameters.y, thicknessParameters.x), thicknessParameters.z, thicknessParameters.w);
            #endif

            float2 rayHomogeneousDepth = float2(mad(sampleT, depthOverWDelta, depthOverWStart), max(mad(sampleT, inverseWDelta, inverseWStart), 1e-8f));
            float2 biasAndThickness = float2(contactShadowBias, thickness);
            bool hasHit = ContactShadowDepthIntersects(rayHomogeneousDepth, sceneDepth, biasAndThickness);

            #if defined(CONTACT_SHADOWS_DDA_SURFACE_VALIDATION)
                //the final hit must pass at the sample center, so its wider interval test was redundant and caused unnecessary validation reads.
                hasHit = ValidateContactShadowSurface(DepthTexture, hasHit, samplePixel, samplePixelPosition, majorIsX, deviceDepth, rayHomogeneousDepth, biasAndThickness, viewPixelMinimum, viewPixelMaximum, View_InvDeviceZToWorldZTransform);
            #elif defined(CONTACT_SHADOWS_IMPROVED_THICKNESS)
                float segmentStartT = max(minimumTraceT, sampleT - halfPixelT);
                float segmentEndT = min(1.0f, sampleT + halfPixelT);
                float2 startHomogeneousDepth = float2(mad(segmentStartT, depthOverWDelta, depthOverWStart), max(mad(segmentStartT, inverseWDelta, inverseWStart), 1e-8f));
                float2 endHomogeneousDepth = float2(mad(segmentEndT, depthOverWDelta, depthOverWStart), max(mad(segmentEndT, inverseWDelta, inverseWStart), 1e-8f));
                float startSeparation = mad(-sceneDepth, startHomogeneousDepth.y, startHomogeneousDepth.x);
                float endSeparation = mad(-sceneDepth, endHomogeneousDepth.y, endHomogeneousDepth.x);
                bool passesFront = startSeparation > contactShadowBias * startHomogeneousDepth.y || endSeparation > contactShadowBias * endHomogeneousDepth.y;
                bool passesBack = startSeparation < thickness * startHomogeneousDepth.y || endSeparation < thickness * endHomogeneousDepth.y;
                hasHit = passesFront && passesBack;
            #endif

            if (!hasHit)
                continue;

            #if defined(CONTACT_SHADOWS_FALLOFF)
                return pow(sampleT * sampleT, CONTACT_SHADOWS_FALLOFF_CONTRAST);
            #else
                return 0.0f;
            #endif
        }
    }

    return 1.0f;
}

//the public entry points retain their original arguments; the constant mode folds away during shader compilation.
float ScreenSpaceContactShadows(
    Texture2D<float4> DepthTexture,
    SamplerState PointClampedSampler,
    float3 vector_worldPosition,
    float3 vector_worldNormal,
    float3 vector_worldLightDirection,
    float lightDistance,
    float lightRadius,
    float random,
    float contactShadowBiasFactor,
    float contactShadowNormalBiasFactor,
    int contactShadowSamples,
    float contactShadowRayLength,
    float contactShadowThickness,
    float contactShadowThicknessScale,
    float contactShadowThicknessMin,
    float contactShadowExclusionRadiusMultiplier,
    bool contactShadowExclusionRadius,
    float4 View_BufferSizeAndInvSize,
    float4 View_InvDeviceZToWorldZTransform,
    float4 View_ScreenPositionScaleBias,
    float4x4 View_ViewToClip,
    float4x4 View_WorldToClip)
{
    return TraceScreenSpaceContactShadows(DepthTexture, vector_worldPosition, vector_worldNormal, vector_worldLightDirection, lightDistance, lightRadius, random, contactShadowBiasFactor, contactShadowNormalBiasFactor, contactShadowSamples, contactShadowRayLength, contactShadowThickness, contactShadowThicknessScale, contactShadowThicknessMin, contactShadowExclusionRadiusMultiplier, contactShadowExclusionRadius, View_BufferSizeAndInvSize, View_InvDeviceZToWorldZTransform, View_ScreenPositionScaleBias, View_ViewToClip, View_WorldToClip, false);
}

float ScreenSpaceContactShadowsVariant(
    Texture2D<float4> DepthTexture,
    SamplerState PointClampedSampler,
    float3 vector_worldPosition,
    float3 vector_worldNormal,
    float3 vector_worldLightDirection,
    float lightDistance,
    float lightRadius,
    float contactShadowBiasFactor,
    float contactShadowNormalBiasFactor,
    int contactShadowSamples,
    float contactShadowRayLength,
    float contactShadowThickness,
    float contactShadowThicknessScale,
    float contactShadowThicknessMin,
    float contactShadowExclusionRadiusMultiplier,
    bool contactShadowExclusionRadius,
    float4 View_BufferSizeAndInvSize,
    float4 View_InvDeviceZToWorldZTransform,
    float4 View_ScreenPositionScaleBias,
    float4x4 View_ViewToClip,
    float4x4 View_WorldToClip)
{
    return TraceScreenSpaceContactShadows(DepthTexture, vector_worldPosition, vector_worldNormal, vector_worldLightDirection, lightDistance, lightRadius, 0.5f, contactShadowBiasFactor, contactShadowNormalBiasFactor, contactShadowSamples, contactShadowRayLength, contactShadowThickness, contactShadowThicknessScale, contactShadowThicknessMin, contactShadowExclusionRadiusMultiplier, contactShadowExclusionRadius, View_BufferSizeAndInvSize, View_InvDeviceZToWorldZTransform, View_ScreenPositionScaleBias, View_ViewToClip, View_WorldToClip, true);
}

#endif //LIBRARY_SCREEN_SPACE_CONTACT_SHADOWS
