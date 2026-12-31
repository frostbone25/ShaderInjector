//LibraryGTVBGI.hlsl

//Ground-Truth Visibility Bitmask (GT-VB) screen-space occlusion, shared by:
// - PixelShaderPass_SSAO_Raw.hlsl: the game's SSAO pass (half resolution), whose output goes through the game's own
//   bilateral/temporal filtering and upsampling before the lighting passes read it.
// - ComputeShaderPass_ReflectionEnvironment.hlsl: full resolution, traced directly where the AO is applied (GTVBAO_FULL_RES).
//
//NOTE: this file is included through ShaderIncludes.hlsl, BEFORE a pass declares its resources or the View cbuffer.
//nothing here may reference a pass texture or a View_* field directly; callers pass them in.
//NOTE: the configuration below is the only GT-VBAO configuration. both passes read the same values, so the half and full
//resolution paths are tuned together.

//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||

//Ground-Truth Visibility Bitmask Ambient Occlusion
//much higher quality and more accurate ambient occlusion that replaces the games original classic SSAO approach
//dramatically less haloing artifacts, and overall much closer to RTAO (ray-traced ambient occlusion)

//a new and much better ambient occlusion that replaces the game's original SSAO (ground-truth visibility bitmask)
//soft shadowing in corners and under objects looks a lot more natural, with way less dark halos around things
//OFF: original game SSAO
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO

//(GT_VBAO ONLY)
//calculate GT-VBAO at full resolution inside the reflection environment pass, instead of inside the games half resolution SSAO pass
//OFF: GT-VBAO replaces the games SSAO at half resolution, and is then bilateral/temporally filtered and upsampled by the game (cheaper, softer, less precise)
//ON: the games SSAO pass reverts to the original game SSAO, and GT-VBAO is traced for every full resolution pixel where ambient light is applied (sharper and more precise contact occlusion, but roughly 4x the trace cost and no dedicated denoiser, the games TAA is what resolves the noise)
//NOTE: with this on, the original game SSAO is still what direct lighting passes see (micro shadowing, GLOBAL_SHADING_DIRECT_LIGHTING_APPLY_SSAO)

//(GT_VBAO ONLY)
//calculate GT-VBAO at full resolution, instead of inside the game's SSAO pass
//ON: sharper and more precise, but noisier (only TAA cleans it up) and roughly 4x the cost
//OFF: softer and less precise, but gets filtered by the game and is much cheaper
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
// #define GTVBAO_FULL_RES

//(GT_VBAO ONLY)
//how many "samples" per pixel is the ambient occlusion
//HIGHER VALUES: higher quality, more accurate and less noise, but MUCH slower
//LOWER VALUES: lower quality, less accurate and more noise, but MUCH faster
//
//PERFORMANCE IMPACT: High
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 1
// [CONFIG RANGE]: [1, 32]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO_SLICE_COUNT 1

//(GT_VBAO ONLY)
//how many steps into the depth buffer for checking occlusions should we take
//HIGHER VALUES: higher quality, more accurate shadowing, but slower
//LOWER VALUES: lower quality, less accurate shadowing, but faster

//(GT_VBAO ONLY)
//how many steps should we take when checking for things that block light
//HIGHER VALUES: higher quality, more accurate shadowing, but slower
//LOWER VALUES: lower quality, less accurate shadowing, but faster
//
//PERFORMANCE IMPACT: High
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 8
// [CONFIG RANGE]: [1, 128]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO_STEP_COUNT 24

//(GT_VBAO ONLY)
//how far across the screen does the raymarch go, in FULL resolution pixels (the half resolution SSAO pass scales this down, so both paths cover the same screen area)
//NOTE: this is effectively your ambient occlusion "radius"
//NOTE: replaces GT_VBAO_RAY_WIDTH_PIXELS, which was measured in half resolution SSAO pixels (512 there = 1024 here)
//HIGHER VALUES: better coverage, more accurate shadowing, but slower
//LOWER VALUES: less coverage, less accurate shadowing, faster, but can restrict shadowing around objects too much

//(GT_VBAO ONLY)
//how far across the screen do we look for things that block light, in full resolution pixels
//NOTE: this is effectively your ambient occlusion "radius"
//HIGHER VALUES: better coverage, more accurate shadowing, but slower
//LOWER VALUES: less coverage, faster, but can restrict shadowing around objects too much
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1024.0
// [CONFIG RANGE]: [1.0, 8192.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO_RAY_WIDTH_FULL_RES_PIXELS 1024.0

//(GT_VBAO ONLY)
//how "thick" should we assume most objects are in screen space
//HIGHER VALUES: surfaces are assumed to be thicker and thus introduce more shadowing, downside is that thin objects can have a halo-like shadow artifact behind them
//LOWER VALUES: surfaces are assumed to be thinner and thus introduce less shadowing, less haloing

//(GT_VBAO ONLY)
//how "thick" should we assume most objects are (we only see the front of things, so we have to guess)
//HIGHER VALUES: more shadowing, downside is that thin objects can have a halo-like shadow behind them
//LOWER VALUES: less shadowing, less haloing
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 50.0
// [CONFIG RANGE]: [1.0, 250.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO_THICKNESS 50.0

//(GT_VBAO ONLY)
//reduce self-occlusion issues by pushing the sample point away from the surface
//HIGHER VALUES: less self-occlusion issues, but weaker occlusion and can introduce inaccuracy
//LOWER VALUES: stronger occlusion thats more accurate but can be prone to self-occlusion that can create more overshadowing then necessary

//(GT_VBAO ONLY)
//reduces self-occlusion issues (surfaces shadowing themselves) by pushing the sample point away from the surface
//HIGHER VALUES: less self-occlusion issues, but weaker occlusion
//LOWER VALUES: stronger and more accurate occlusion, but can be prone to more overshadowing than necessary
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0005
// [CONFIG RANGE]: [0.0, 0.25]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO_NORMAL_BIAS 0.0005

//(GT_VBAO ONLY, game SSAO pass path only; GTVBAO_FULL_RES ignores it)
//read the far part of every ray from the game's hierarchical depth (HZB, 16-bit, about half resolution) instead of the full precision depth buffer
//at 1080p the full depth buffer (8 MB) does not fit the GPU's cache, so long rays spend most of their time waiting on memory; the HZB does fit
//OFF: every step reads full resolution depth (reference quality)
//ON: steps closer than GT_VBAO_HZB_FAR_TAP_START_PIXELS keep full resolution depth (contact detail), farther steps read the HZB (faster, slightly coarser far occlusion)

//(GT_VBAO ONLY, AND ONLY WHEN GTVBAO_FULL_RES IS OFF)
//OPTIMIZATION: checks things farther away with a smaller/rougher version of the depth buffer, close contact detail stays precise
//ON: much faster, and you can barely see a difference
//OFF: best possible precision
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO_HZB_FAR_TAPS

//(GT_VBAO_HZB_FAR_TAPS ONLY)
//distance along the ray, in FULL resolution pixels, after which steps read the HZB
//HIGHER VALUES: more steps use full resolution depth, closer to reference, slower
//LOWER VALUES: more steps use the HZB, faster, coarser

//(GT_VBAO_HZB_FAR_TAPS ONLY)
//past this distance (in pixels) we start using the smaller/rougher depth buffer
//HIGHER VALUES: more precise, but slower
//LOWER VALUES: faster, but coarser
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 256.0
// [CONFIG RANGE]: [1.0, 8192.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO_HZB_FAR_TAP_START_PIXELS 256.0

//which pass traces GT-VBAO. exactly one of these is set while GT_VBAO is on.
#if defined(GT_VBAO) && defined(GTVBAO_FULL_RES)
    // [NO CONFIG]
    #define GTVBAO_TRACE_IN_REFLECTION_ENVIRONMENT
#elif defined(GT_VBAO)
    // [NO CONFIG]
    #define GTVBAO_TRACE_IN_SSAO_PASS
#endif

//|||||||||||||||||||||||||||||||||| SETTINGS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SETTINGS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SETTINGS ||||||||||||||||||||||||||||||||||

struct GTVBAOSettings
{
    uint SliceCount;
    uint StepCount;
    float RayWidthPixels;   //in the traced depth texture's pixels
    float Thickness;        //world units
    float NormalBias;       //view units
};

//resolutionScale = traced pixels per full resolution view pixel (1.0 at full resolution, 0.5 for the half resolution SSAO pass).
GTVBAOSettings GetGTVBAOSettings(float resolutionScale)
{
    GTVBAOSettings settings;
    settings.SliceCount = max((uint)GT_VBAO_SLICE_COUNT, 1u);
    settings.StepCount = max((uint)GT_VBAO_STEP_COUNT, 1u);
    settings.RayWidthPixels = max(GT_VBAO_RAY_WIDTH_FULL_RES_PIXELS * resolutionScale, 1.0f);
    settings.Thickness = GT_VBAO_THICKNESS;
    settings.NormalBias = GT_VBAO_NORMAL_BIAS;
    return settings;
}

//|||||||||||||||||||||||||||||||||| RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RANDOM ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RANDOM ||||||||||||||||||||||||||||||||||
//x drives the slice angle, y the step jitter, z the arc (bitmask bin) jitter.

//from an RGBA8 blue-noise texel (the SSAO pass binds a 128x128x64 blue-noise volume).
//sub-bin dither fills the space inside each 8-bit bin so long rays don't expose discrete angles or step positions.
float3 GTVBGIRandom(float3 blueNoise, int2 localPixel, uint frameIndex)
{
    uint hash = JenkinsHash(uint4(uint2(localPixel), frameIndex, 0x9e3779b9u));
    float3 subBinDither = float3(hash & 255u, (hash >> 8u) & 255u, (hash >> 16u) & 255u) * (1.0f / 256.0f);
    float3 quantizedNoise = (floor(saturate(blueNoise) * 255.0f + 0.5f) + subBinDither) * (1.0f / 256.0f);
    return frac(quantizedNoise + float(frameIndex) * float3(0.754877666f, 0.569840296f, 0.438579021f));
}

//texture-free variant for passes without a noise texture (ReflectionEnvironment).
//interleaved gradient noise spreads the slice angle evenly across neighboring pixels, which suits TAA accumulation;
//the step and arc jitters use hashed noise with the same golden-ratio animation as the blue-noise variant.
float3 GTVBGIRandomNoTexture(int2 localPixel, uint frameIndex)
{
    float sliceNoise = InterleavedGradientNoise(float2(localPixel), (int)frameIndex);
    uint hash = JenkinsHash(uint4(uint2(localPixel), frameIndex, 0x68bc21ebu));
    float2 hashedNoise = float2(hash & 0xffffu, hash >> 16u) * (1.0f / 65536.0f);
    return float3(sliceNoise, frac(hashedNoise + float(frameIndex) * float2(0.569840296f, 0.438579021f)));
}

//|||||||||||||||||||||||||||||||||| GT-VBAO ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| GT-VBAO ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| GT-VBAO ||||||||||||||||||||||||||||||||||

//view-space ray through a view-local pixel position, scaled so its z is 1.
float3 GTVBGIViewRayZ1(float2 localPixel, float2 viewSizeInverse, float4x4 clipToView)
{
    float2 localNdc = localPixel * (viewSizeInverse * 2.0f) - 1.0f;
    localNdc.y = -localNdc.y;
    float4 viewPoint = mul(float4(localNdc, 1.0f, 1.0f), clipToView);
    float3 viewPosition = viewPoint.xyz / viewPoint.w;
    float safeZ = (abs(viewPosition.z) > 1.0e-6f) ? viewPosition.z : ((viewPosition.z < 0.0f) ? -1.0e-6f : 1.0e-6f);
    return viewPosition / safeZ;
}

//optional second depth source for the far part of each ray (GT_VBAO_HZB_FAR_TAPS).
//a tap at distance > StartPixels reads farDepthTexture at texel floor((ndc * UVScale + UVBias) * Size) instead of depthTexture.
struct GTVBAOFarTaps
{
    bool Enabled;
    float StartPixels;  //in the traced depth texture's pixels
    float2 UVScale;     //y-up NDC -> farDepthTexture UV
    float2 UVBias;
    float2 Size;        //farDepthTexture mip 0 size in texels
};

GTVBAOFarTaps GTVBAONoFarTaps()
{
    GTVBAOFarTaps farTaps;
    farTaps.Enabled = false;
    farTaps.StartPixels = 0.0f;
    farTaps.UVScale = float2(0.0f, 0.0f);
    farTaps.UVBias = float2(0.0f, 0.0f);
    farTaps.Size = float2(0.0f, 0.0f);
    return farTaps;
}

//returns visibility (1 = unoccluded).
//depthTexture: device depth, traced with Load (no filtering, no mips).
//localPixel: view-local pixel position of the shaded point (pixel center), in depthTexture's resolution.
//viewSize / viewMin: the view rectangle inside depthTexture (samples outside it end the march).
//centerZ / deviceZ: linear and device depth of the shaded point. viewNormal: view-space normal.
float ComputeGTVBGIVisibilityWithFarTaps(
    Texture2D<float4> depthTexture,
    Texture2D<float4> farDepthTexture,
    GTVBAOFarTaps farTaps,
    float2 localPixel,
    float2 viewSize,
    int2 viewMin,
    float centerZ,
    float deviceZ,
    float3 viewNormal,
    float3 random,
    float4x4 clipToView,
    float4 invDeviceZToWorldZTransform,
    GTVBAOSettings settings)
{
    const uint fullMask = 0xffffffffu;
    const float inverseBitCount = 1.0f / 32.0f;
    const float inverseStepCount = 1.0f / float(settings.StepCount);
    const float inverseSliceCount = 1.0f / float(settings.SliceCount);
    float2 viewSizeInverse = rcp(max(viewSize, float2(1.0f, 1.0f)));
    float3 normal = normalize(viewNormal);
    float3 rayOrigin = GTVBGIViewRayZ1(localPixel, viewSizeInverse, clipToView);
    float3 rayDx = GTVBGIViewRayZ1(localPixel + float2(1.0f, 0.0f), viewSizeInverse, clipToView) - rayOrigin;
    float3 rayDy = GTVBGIViewRayZ1(localPixel + float2(0.0f, 1.0f), viewSizeInverse, clipToView) - rayOrigin;

    //the depth-scaled push reduces self-occlusion very close to the camera
    float3 viewPosition = rayOrigin * centerZ + normal * (settings.NormalBias + 0.025f * deviceZ);
    float3 viewDirection = normalize(-viewPosition);
    float accumulatedOcclusion = 0.0f;

    //traced depth pixel -> farDepthTexture texel, folded into one multiply-add.
    float2 farTexelScale = float2(2.0f, -2.0f) * viewSizeInverse * farTaps.UVScale * farTaps.Size;
    float2 farTexelBias = (float2(-1.0f, 1.0f) * farTaps.UVScale + farTaps.UVBias) * farTaps.Size + 0.5f * farTexelScale;

    //do not unroll: the body already holds the full two-sided depth march
    [loop]
    for (uint sliceIndex = 0u; sliceIndex < settings.SliceCount; ++sliceIndex)
    {
        //slices are evenly spaced over [0, PI) because each one marches both directions; random.x rotates the pattern
        float sliceAngle = (float(sliceIndex) + random.x) * inverseSliceCount * MATH_PI;
        float sinSlice, cosSlice;
        sincos(sliceAngle, sinSlice, cosSlice);
        float2 screenSliceDirection = float2(cosSlice, sinSlice);
        float3 rayStep = rayDx * cosSlice + rayDy * sinSlice;

        float3 slicePlaneNormal = normalize(cross(rayOrigin, -rayStep));
        float normalPlaneDot = dot(normal, slicePlaneNormal);
        float3 projectedNormal = normal - slicePlaneNormal * normalPlaneDot;
        float projectedNormalLengthSquared = max(1.0f - normalPlaneDot * normalPlaneDot, 0.0f);

        //no trustworthy projected normal in this slice: leave it unresolved rather than ending the other slices
        if (projectedNormalLengthSquared < 1.0e-8f)
            continue;

        float3 tangent = cross(slicePlaneNormal, normal);
        float inverseProjectedNormalLength = rsqrt(projectedNormalLengthSquared);
        float sinNormal = dot(tangent, viewDirection) * inverseProjectedNormalLength;
        float baseHorizon = 0.5f + 0.5f * sinNormal;
        float arcJitter = frac(random.z + float(sliceIndex) * 0.569840296f) * inverseBitCount;
        float stepJitter = frac(random.y + float(sliceIndex) * 0.754877666f);
        uint occupiedBits = 0u;

        // Every tap lies in the slice plane, so the march runs in a 2D basis of that plane (X = the view direction's
        // in-plane part, Y = perpendicular to it) with one constant offset for the receiver's normal bias.
        // The horizon cosine does not depend on the length of the delta, so each delta is divided by the tap's view depth:
        // delta / z = ray - viewPosition / z. That needs 1 / z, which is linear in device depth, instead of z itself, and
        // turns the reciprocal and two 3D deltas per tap into a few multiply-adds. Results match the 3D form to float
        // precision. (Perspective projections only: InvDeviceZToWorldZ.xy is zero for them.)
        float viewPlaneOffset = dot(viewDirection, slicePlaneNormal);
        float3 basisX = normalize(viewDirection - slicePlaneNormal * viewPlaneOffset);
        float3 basisY = cross(slicePlaneNormal, basisX);
        float2 planeRayOrigin = float2(dot(rayOrigin, basisX), dot(rayOrigin, basisY));
        float2 planeRayStep = float2(dot(rayStep, basisX), dot(rayStep, basisY));
        float2 planeReceiver = float2(dot(viewPosition, basisX), dot(viewPosition, basisY));
        float receiverPlaneOffset = dot(viewPosition, slicePlaneNormal);
        float receiverPlaneOffsetSquared = receiverPlaneOffset * receiverPlaneOffset;
        float viewAlongX = dot(viewDirection, basisX);
        float viewOffsetProduct = viewPlaneOffset * receiverPlaneOffset;

        [unroll]
        for (int side = -1; side <= 1; side += 2)
        {
            float sideValue = float(side);
            float2 screenDirection = screenSliceDirection * sideValue;
            float2 sideRayStep = planeRayStep * sideValue;
            float halfSide = sideValue * 0.5f;
            float horizonBias = baseHorizon + halfSide + arcJitter;
            //decorrelate the two sides' step jitter; sharing it leaves radius-coherent rings after the filter.
            float sideStepJitter = frac(stepJitter + ((side < 0) ? 0.0f : 0.5f));

            //fetch a few taps before using them so consecutive depth reads can overlap in flight.
            //batches of 4 where that reads fewer taps than 6: at 8 steps they read 8 taps per side instead of 12, and the near/far
            //switch falls between two batches (0.40 -> 0.35 ms at 1080p, same image).
            static const uint batchSize = (GT_VBAO_STEP_COUNT <= 4 || GT_VBAO_STEP_COUNT == 7 || GT_VBAO_STEP_COUNT == 8) ? 4u : 6u;

            [loop]
            for (uint firstStep = 0u; firstStep < settings.StepCount; firstStep += batchSize)
            {
                float distances[batchSize];
                float depths[batchSize];
                uint validMask[batchSize];
                float2 samplePixels[batchSize];
                float firstU = (float(firstStep) + sideStepJitter) * inverseStepCount;

                [unroll]
                for (uint tapIndex = 0u; tapIndex < batchSize; ++tapIndex)
                {
                    float u = firstU + float(tapIndex) * inverseStepCount;

                    //quadratic step distribution. keep the first tap outside the center pixel.
                    distances[tapIndex] = 1.0f + (settings.RayWidthPixels - 1.0f) * (u * u);
                    samplePixels[tapIndex] = localPixel + screenDirection * distances[tapIndex];

                    //tested on the float position, so the integer casts below only have to be right inside the view.
                    bool inside = all(samplePixels[tapIndex] >= 0.0f) && all(samplePixels[tapIndex] < viewSize);
                    validMask[tapIndex] = 0u - (uint(firstStep + tapIndex < settings.StepCount) & uint(inside));
                }

                //distances grow along the ray, so nearly every batch reads one texture only: one branch per batch.
                bool allNear = !farTaps.Enabled || distances[batchSize - 1u] <= farTaps.StartPixels;
                bool allFar = farTaps.Enabled && distances[0] > farTaps.StartPixels;

                [branch]
                if (allNear)
                {
                    [unroll]
                    for (uint nearFetch = 0u; nearFetch < batchSize; ++nearFetch)
                        depths[nearFetch] = depthTexture.Load(int3(int2(samplePixels[nearFetch]) + viewMin, 0)).x;
                }
                else if (allFar)
                {
                    [unroll]
                    for (uint farFetch = 0u; farFetch < batchSize; ++farFetch)
                        depths[farFetch] = farDepthTexture.Load(int3(int2(float2(int2(samplePixels[farFetch])) * farTexelScale + farTexelBias), 0)).x;
                }
                else
                {
                    [unroll]
                    for (uint mixedFetch = 0u; mixedFetch < batchSize; ++mixedFetch)
                    {
                        int2 depthPixel = int2(samplePixels[mixedFetch]);

                        if (distances[mixedFetch] > farTaps.StartPixels)
                            depths[mixedFetch] = farDepthTexture.Load(int3(int2(float2(depthPixel) * farTexelScale + farTexelBias), 0)).x;
                        else
                            depths[mixedFetch] = depthTexture.Load(int3(depthPixel + viewMin, 0)).x;
                    }
                }

                [unroll]
                for (uint tap = 0u; tap < batchSize; ++tap)
                {
                    //1 / view depth of the tap.
                    float inverseZ = mad(depths[tap], invDeviceZToWorldZTransform.z, -invDeviceZToWorldZTransform.w);
                    float2 sampleRay = planeRayOrigin + sideRayStep * distances[tap];
                    float2 frontDelta = sampleRay - planeReceiver * inverseZ;
                    float2 backDelta = frontDelta + sampleRay * (settings.Thickness * inverseZ);
                    float offsetSquared = receiverPlaneOffsetSquared * (inverseZ * inverseZ);
                    float2 alongView = float2(frontDelta.x, backDelta.x) * viewAlongX - viewOffsetProduct * inverseZ;
                    float2 lengthSquared = float2(dot(frontDelta, frontDelta), dot(backDelta, backDelta)) + offsetSquared;
                    float2 horizonCosines = alongView * rsqrt(max(lengthSquared, 1.0e-30f));

                    //the front edge is the lower horizon on the positive side and the upper one on the negative side.
                    horizonCosines = (side >= 0) ? horizonCosines.xy : horizonCosines.yx;

                    //horizon coordinate along the slice CDF, then the 32 bin masks (bin 32 = past the last bit = empty tail).
                    float2 horizon01 = saturate(horizonBias - halfSide * horizonCosines);
                    uint2 horizonBin = (uint2)(horizon01 * 32.0f);
                    uint2 tails = uint2(horizonBin.x < 32u ? fullMask << horizonBin.x : 0u, horizonBin.y < 32u ? fullMask << horizonBin.y : 0u);
                    occupiedBits |= tails.x & ~tails.y & validMask[tap];
                }

                //every bin covered, or the ray left the view: the rest of this side cannot add anything.
                if (occupiedBits == fullMask || validMask[batchSize - 1u] == 0u)
                    break;
            }

            if (occupiedBits == fullMask)
                break;
        }

        accumulatedOcclusion += float(countbits(occupiedBits)) * inverseBitCount;
    }

    return 1.0f - accumulatedOcclusion * inverseSliceCount;
}

//full precision depth for every step (the reference path, and the only one the full resolution ReflectionEnvironment path uses).
float ComputeGTVBGIVisibility(
    Texture2D<float4> depthTexture,
    float2 localPixel,
    float2 viewSize,
    int2 viewMin,
    float centerZ,
    float deviceZ,
    float3 viewNormal,
    float3 random,
    float4x4 clipToView,
    float4 invDeviceZToWorldZTransform,
    GTVBAOSettings settings)
{
    return ComputeGTVBGIVisibilityWithFarTaps(depthTexture, depthTexture, GTVBAONoFarTaps(), localPixel, viewSize, viewMin,
        centerZ, deviceZ, viewNormal, random, clipToView, invDeviceZToWorldZTransform, settings);
}
