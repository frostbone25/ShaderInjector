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
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO

//(GT_VBAO ONLY)
//calculate GT-VBAO at full resolution inside the reflection environment pass, instead of inside the games half resolution SSAO pass
//OFF: GT-VBAO replaces the games SSAO at half resolution, and is then bilateral/temporally filtered and upsampled by the game (cheaper, softer, less precise)
//ON: the games SSAO pass reverts to the original game SSAO, and GT-VBAO is traced for every full resolution pixel where ambient light is applied (sharper and more precise contact occlusion, but roughly 4x the trace cost and no dedicated denoiser, the games TAA is what resolves the noise)
//NOTE: with this on, the original game SSAO is still what direct lighting passes see (micro shadowing, GLOBAL_SHADING_DIRECT_LIGHTING_APPLY_SSAO)
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
// #define GTVBAO_FULL_RES

//(GT_VBAO ONLY)
//how many "samples" per pixel is the ambient occlusion
//HIGHER VALUES: higher quality, more accurate and less noise, but MUCH slower
//LOWER VALUES: lower quality, less accurate and more noise, but MUCH faster
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 1
// [CONFIG RANGE]: [1, 32]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO_SLICE_COUNT 1

//(GT_VBAO ONLY)
//how many steps into the depth buffer for checking occlusions should we take
//HIGHER VALUES: higher quality, more accurate shadowing, but slower
//LOWER VALUES: lower quality, less accurate shadowing, but faster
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
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 1024.0
// [CONFIG RANGE]: [1.0, 8192.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO_RAY_WIDTH_FULL_RES_PIXELS 1024.0

//(GT_VBAO ONLY)
//how "thick" should we assume most objects are in screen space
//HIGHER VALUES: surfaces are assumed to be thicker and thus introduce more shadowing, downside is that thin objects can have a halo-like shadow artifact behind them
//LOWER VALUES: surfaces are assumed to be thinner and thus introduce less shadowing, less haloing
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 50.0
// [CONFIG RANGE]: [1.0, 250.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO_THICKNESS 50.0

//(GT_VBAO ONLY)
//reduce self-occlusion issues by pushing the sample point away from the surface
//HIGHER VALUES: less self-occlusion issues, but weaker occlusion and can introduce inaccuracy
//LOWER VALUES: stronger occlusion thats more accurate but can be prone to self-occlusion that can create more overshadowing then necessary
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0005
// [CONFIG RANGE]: [0.0, 0.25]
// [CONFIG CATEGORY]: Lighting | Screen Space Ambient Occlusion
#define GT_VBAO_NORMAL_BIAS 0.0005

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

//returns visibility (1 = unoccluded).
//depthTexture: device depth, traced with Load (no filtering, no mips).
//localPixel: view-local pixel position of the shaded point (pixel center), in depthTexture's resolution.
//viewSize / viewMin: the view rectangle inside depthTexture (samples outside it end the march).
//centerZ / deviceZ: linear and device depth of the shaded point. viewNormal: view-space normal.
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

        //both directions of the slice march together: the mask is a union, so neither the order of hits nor which
        //side reaches a tap first can change visibility. one batch launches every depth read of both sides
        //(2 x batchSize independent loads) before any horizon math, halving the serial load rounds per pixel.
        static const uint batchSize = 6u;
        static const uint sideCount = 2u;
        //per side: [0] marches -screenSliceDirection (front/back horizons swapped), [1] marches +screenSliceDirection
        float sideStepJitter[sideCount] = { stepJitter, frac(stepJitter + 0.5f) };

        [loop]
        for (uint firstStep = 0u; firstStep < settings.StepCount; firstStep += batchSize)
        {
            float distances[sideCount][batchSize];
            float depths[sideCount][batchSize];
            uint validMask[sideCount][batchSize];

            [unroll]
            for (uint fetchSide = 0u; fetchSide < sideCount; ++fetchSide)
            {
                float2 screenDirection = (fetchSide == 0u) ? -screenSliceDirection : screenSliceDirection;

                [unroll]
                for (uint fetch = 0u; fetch < batchSize; ++fetch)
                {
                    uint stepIndex = firstStep + fetch;
                    float u = (float(stepIndex) + sideStepJitter[fetchSide]) * inverseStepCount;

                    distances[fetchSide][fetch] = 1.0f + (settings.RayWidthPixels - 1.0f) * (u * u);
                    float2 samplePixel = localPixel + screenDirection * distances[fetchSide][fetch];

                    //pixel extents are integral, so the unsigned comparison also rejects negative coordinates
                    int2 depthPixel = int2(floor(samplePixel));
                    bool inside = all(uint2(depthPixel) < uint2(viewSize));
                    validMask[fetchSide][fetch] = 0u - (uint(stepIndex < settings.StepCount) & uint(inside));

                    //D3D returns zero for off-texture loads and the mask also rejects taps outside a smaller viewport
                    depths[fetchSide][fetch] = depthTexture.Load(int3(depthPixel + viewMin, 0)).x;
                }
            }

            [unroll]
            for (uint tapSide = 0u; tapSide < sideCount; ++tapSide)
            {
                float sideValue = (tapSide == 0u) ? -1.0f : 1.0f;
                float3 viewRayStep = rayStep * sideValue;
                float halfSide = sideValue * 0.5f;

                [unroll]
                for (uint tap = 0u; tap < batchSize; ++tap)
                {
                    float sampleZ = DeviceDepthToWorldDepth(depths[tapSide][tap], invDeviceZToWorldZTransform);
                    float3 sampleRay = rayOrigin + viewRayStep * distances[tapSide][tap];
                    float3 frontDelta = sampleRay * sampleZ - viewPosition;
                    float3 backDelta = frontDelta + sampleRay * settings.Thickness;
                    float2 horizonCosines = float2(
                        dot(frontDelta, viewDirection) * rsqrt(max(dot(frontDelta, frontDelta), 1.0e-8f)),
                        dot(backDelta, viewDirection) * rsqrt(max(dot(backDelta, backDelta), 1.0e-8f)));
                    horizonCosines = (tapSide != 0u) ? horizonCosines.xy : horizonCosines.yx;

                    //mark the arc between the front and back horizons as occupied in the 32-bin visibility mask
                    float2 horizon01 = saturate(baseHorizon + halfSide - halfSide * horizonCosines + arcJitter);
                    uint2 horizonBin = (uint2)floor(horizon01 * 32.0f);
                    //two legal shifts cover all 33 boundaries, including the empty tail at bin 32
                    uint2 tails = (fullMask << (horizonBin >> 1u)) << (horizonBin - (horizonBin >> 1u));
                    occupiedBits |= tails.x & ~tails.y & validMask[tapSide][tap];
                }
            }

            //distance grows monotonically, so a side whose last tap left the view cannot re-enter it;
            //stop once both sides have left (or the mask is full)
            if (occupiedBits == fullMask || (validMask[0][batchSize - 1u] | validMask[1][batchSize - 1u]) == 0u)
                break;
        }

        accumulatedOcclusion += float(countbits(occupiedBits)) * inverseBitCount;
    }

    return 1.0f - accumulatedOcclusion * inverseSliceCount;
}
