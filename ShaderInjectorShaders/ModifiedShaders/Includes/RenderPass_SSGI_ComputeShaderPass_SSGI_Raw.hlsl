//RenderPass_SSGI_ComputeShaderPass_SSGI_Raw.hlsl

//NOTE TO SELF: We did implement a temporal feedback loop where since we had temporal buffers of the SSGI
//figured it would be nice to also create a loop where we could feed that result back into the direct lighting buffer that we sample for GI
//this does work, but the overall effect in most scenarios isn't that noticable, but unfortunately with how we had it setup it required the following...
// - 2 extra texture samples for each bounce now (also because the SSGI bounce light we are working with is in L1 SH)
// - 1 extra previous depth normal texture sample so we can reproject the previous bounce light result into the current framebuffer
//so doing all of that work for ultimately small visual gains isn't worth the performance cost or bloat.
//though in the future it would be worth doing this again, but instead we move this process to a seperate disjointed pre-pass that reprojects the previous SSGI result into the direct lighting framebuffer
//that way the SSGI raw sampling effectively remains untouched and the same, and we can get the temporal feedback much more cheaply than what we were doing here initally

//|||||||||||||||||||||||||||||||||| SSGI - RAW / TRACE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - RAW / TRACE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - RAW / TRACE ||||||||||||||||||||||||||||||||||

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (DIFFUSE / IRRADIANCE) |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (DIFFUSE / IRRADIANCE) |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONFIGURATION - GLOBAL ILLUMINATION (DIFFUSE / IRRADIANCE) |||||||||||||||||||||||||||||||

//controls for a new SSGI solution, ground-truth visibility bitmask ambient occlusion
// - intended to replace the games original SSAO
// - also is used to add local bounce light
//this is among the best that exist (or that I can find), and the implementation also factors in bounce/indirect lighting
//NOTE: this can be quite expensive, so in an attempt to keep performance reasonable this is hardcoded to only be 1 sample per pixel
//while theroetically we can calculate multiple samples of the SSGI, it gets VERY expensive very fast
//so to keep costs low it is kept to 1 sample, and the animated noise pattern will blend results over time for better quality for FAR cheaper.
//the only negative, is that you will wind up with more noise in your image especially in low light areas unfortunately
//this noise fortunately in 3.0 gets filtered through various spatial/temporal passes after this to clean up the image
//but the filtering can also introduce biases and smooth out some details too much

//how many SSGI rays we fire per pixel
//IMPORTANT NOTE: this setting is insanely expensive, if you want to send your GPU to heaven in the name of less noise and better quality... be my guest!
//HIGHER VALUES: better quality, less noise, but MUCH slower
//LOWER VALUES: worse quality, more noise, but MUCH faster
//
//PERFORMANCE IMPACT: High
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 1
// [CONFIG RANGE]: [1, 32]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_RAY_COUNT 1

//how many raymarching samples we do
//higher samples = better quality / less noise / worse performance
//lower samples = worse quality / more noise / better performance

//how many raymarching samples we do (how many steps each ray takes)
//HIGHER VALUES: better quality, less noise, but slower
//LOWER VALUES: worse quality, more noise, but faster
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 16
// [CONFIG RANGE]: [1, 128]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_RAYMARCHING_STEP_COUNT 16

//use normalized clip-space reach and depth-relative thickness so distant surfaces keep contributing.
//the horizon angles and SH directions still use reconstructed geometry so camera projection does not distort the lighting.
//comment this out to restore the original pixel reach and fixed world-space thickness.

//makes the bounce light reach the same amount of the screen no matter how far away things are, so surfaces in the distance keep contributing
//OFF: uses a fixed reach, so scenery in the distance gets little to no bounce light
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: bool
// [CONFIG DEFAULT]: true
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
// #define SSGI_CLIP_SPACE_TRACE

//maximum reach in aspect-corrected clip-space units, where 2.0 spans the shorter view dimension.
//this keeps a circular footprint with the same screen coverage at every SSGI output resolution.
//each half-ray is shortened at the view edge so its available steps stay on screen.

//(SSGI_CLIP_SPACE_TRACE ONLY)
//how far across the screen the bounce light can reach (2 = as far as the shorter side of the screen)
//HIGHER VALUES: light spreads farther
//LOWER VALUES: only surfaces close to each other light each other up
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.0
// [CONFIG RANGE]: [0.1, 4.0]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_CLIP_SPACE_RADIUS 2.0

//occluder thickness as a fraction of the sampled surface's linear view depth; 0.05 means five percent.
//this grows the world-space thickness with distance instead of using nonlinear device depth as a distance.
//SSGI_THICKNESS remains the minimum thickness so nearby surfaces retain their existing coverage.

//(SSGI_CLIP_SPACE_TRACE ONLY)
//how thick should we assume objects are, as a fraction of how far away they are (0.05 = 5%)
//we only see the front of things, so we have to guess
//HIGHER VALUES: objects block more light behind them
//LOWER VALUES: more light passes behind objects
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.05
// [CONFIG RANGE]: [0.0, 0.25]
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_CLIP_SPACE_THICKNESS 0.05

//how far out does the SSGI max screen-pixel reach when SSGI_CLIP_SPACE_TRACE is disabled
//NOTE: affects both the SSGI AO and bounce light

//how far out does the SSGI reach across the screen, in pixels
//HIGHER VALUES: light spreads farther
//LOWER VALUES: only surfaces close to each other light each other up
//NOTE: only used when SSGI_CLIP_SPACE_TRACE is off
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 512.0
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_RAYMARCHING_WIDTH 2048.0

//world-space depth thickness, also used as the minimum thickness when SSGI_CLIP_SPACE_TRACE is enabled
//NOTE: affects both the SSGI AO and bounce light
//this controls how thick occluders are in the scene (since there is no way to properly determine the actual thickness of objects, we have to assume a generalized thickness)

//this controls how thick objects are in the scene, in cm units (since there is no way to properly determine the actual thickness of objects, we have to assume a generalized thickness)
//HIGHER VALUES: objects block more light behind them
//LOWER VALUES: more light passes behind objects
//NOTE: when SSGI_CLIP_SPACE_TRACE is on this is the minimum thickness
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 75.0
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_THICKNESS 75.0

//how much the SSGI ray is pushed away from the surface it originates from to prevent self-occlusion
//HIGHER VALUES: less blotches, but slightly less detail
//LOWER VALUES: more detail, but blotches can appear
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.0005
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_NORMAL_BIAS 0.0005

//use progressively coarser direct-lighting mips for distant, sparsely sampled ray-march hits. 
//this trades a small amount of high-frequency radiance detail for substantially lower aliasing and single-hit variance.

//uses a blurrier version of the image for light that comes from farther away
//you lose a tiny bit of detail but get a lot less flicker and noise, and it's slightly faster too (recommend leaving this on)
//
//PERFORMANCE IMPACT: Low
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_DISTANCE_MIP_ENABLE

//(SSGI_DISTANCE_MIP_ENABLE ONLY)
//how quickly it gets blurrier with distance
//HIGHER VALUES: smoother, but less detailed bounce light
//LOWER VALUES: more detail, but more flicker
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_DISTANCE_MIP_SCALE 0.5

//(SSGI_DISTANCE_MIP_ENABLE ONLY)
//limit for how blurry the image for light in the distance can get
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_DISTANCE_MIP_MAX_OFFSET 4.0

//clamp before SH projection so the L1 basis multiplier cannot overflow the signed FP16 coefficient targets. 
//existing reservoir prefilter already applies the same effective luminance ceiling downstream.

//max brightness that a single ray can bring in
//HIGHER VALUES: strong lights bounce more, but bright dots can appear
//LOWER VALUES: calmer image, but really bright sources bounce less
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Lighting | Screen Space Global Illumination | 1. Main
#define SSGI_RAW_LUMINANCE_LIMIT 64.0

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

struct SSGIRawSHSample
{
    float3 radiance;
    float visibility;
    float3 radianceMomentX;
    float3 radianceMomentY;
    float3 radianceMomentZ;
};

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointWrappedSampler : register(s0, space0);
SamplerState View_SharedPointClampedSampler : register(s1, space0);
SamplerState View_SharedBilinearWrappedSampler : register(s2, space0);
SamplerState View_SharedBilinearClampedSampler : register(s3, space0);
SamplerState View_SharedTrilinearClampedSampler : register(s4, space0);

//TextureCube<float4> View_EnvironmentLightFallbackTexture : register(t0); //BC6_UFLOAT (has mips) 256x256

//Texture2D<float4> View_PreIntegratedGF          : register(t1); //R16G16_UNORM (no mips)
//Texture2D<float4> View_ThinFilmTableTexture     : register(t2); //B8G8R8A8_TYPELESS (has mips) 32x32
//Texture2D<float4> GBufferATexture               : register(t3); //R10G10B10A2_UNORM (no mips)
Texture2D<float4> GBufferBTexture               : register(t4); //B8G8R8A8_TYPELESS (no mips)
Texture2D<float4> GBufferCTexture               : register(t5); //B8G8R8A8_TYPELESS (no mips)
//Texture2D<float4> GBufferDTexture               : register(t6); //B8G8R8A8_TYPELESS (no mips)
//Texture2D<float4> GBufferETexture               : register(t7); //B8G8R8A8_TYPELESS (no mips)
//Texture2D<float4> SceneDepthTexture             : register(t8); //D32S8_TYPELESS (no mips)
//Texture2D<float4> ScreenSpaceReflectionsTexture : register(t9); //R16G16B16A16_FLOAT (no mips)
//Texture2D<float4> AmbientOcclusionTexture       : register(t10); //R8_UNORM (no mips)
//Texture2D<float4> AmbiguousLightATexture        : register(t11); //B8G8R8A8_TYPELESS (no mips)
//Texture2D<float4> AmbiguousLightBTexture        : register(t12); //B8G8R8A8_TYPELESS (no mips)
//Texture2D<float4> EnvironmentIrradianceATexture : register(t13); //R16G16B16A16_FLOAT (no mips)
//Texture2D<float4> EnvironmentIrradianceBTexture : register(t14); //R16G16B16A16_FLOAT (no mips)

//StructuredBuffer<FPrecomputedLightEnvironmentProbeBoundsInfo> PrecomputedLightProbeBoundsInfoSRVs[]    : register(t0, space20);
//StructuredBuffer<FPrecomputedLightEnvironmentProbe>           PrecomputedLightProbeSRVs[]              : register(t0, space5);
//StructuredBuffer<FPrecomputedLightEnvironmentProbeBound>      PrecomputedLightProbeBoundsSRVs[]        : register(t0, space7);
//StructuredBuffer<int>                                         PrecomputedLightProbeBoundsIndicesSRVs[] : register(t0, space8);
//TextureCubeArray<float4>                                      DistanceCubeArray[]                      : register(t0, space10);
//Buffer<float>                                                 OccluderTrianglesSRVs[]                  : register(t0, space11);
//Buffer<uint>                                                  OccluderIndicesSRVs[]                    : register(t0, space12);
//TextureCube<float4>                                           ReflectionCubemaps[]                     : register(t0, space1); //BC6_UFLOAT (has mips) 256x256

//Shader Injector
Texture2D<float4> DirectLightingBuffer : register(t0, space0);
Texture2D<float4> DepthNormal : register(t16, space0);
Texture3D<float4> FastNoise : register(t17, space0);

RWTexture2D<float4> OutSHColor0 : register(u0, space0); //R16G16B16A16_FLOAT (no mips)
RWTexture2D<float4> OutSHColor1 : register(u1, space0); //R16G16B16A16_FLOAT (no mips)

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

cbuffer _Globals : register(b0) 
{
	float AOObjectMaxDistance : packoffset(c0.x);
	float AOStepScale : packoffset(c0.y);
	float AOStepExponentScale : packoffset(c0.z);
	float AOMaxViewDistance : packoffset(c0.w);
	float DistanceFadeScale : packoffset(c1.x);
	float AOGlobalMaxOcclusionDistance : packoffset(c1.y);
	int2 TileListGroupSize : packoffset(c1.z);
	int CurrentLevelDownsampleFactor : packoffset(c2.x);
	float2 AOBufferSize : packoffset(c2.y);
	int DownsampleFactorToBaseLevel : packoffset(c2.w);
	float2 BaseLevelTexelSize : packoffset(c3.x);
	float BentNormalNormalizeFactor : packoffset(c3.z);
	float2 AOBufferBilinearUVMax : packoffset(c4.x);
	int2 ScreenGridConeVisibilitySize : packoffset(c4.z);
	float2 JitterOffset : packoffset(c5.x);
	int bSceneLightingChannelsValid : packoffset(c5.z);
	int4 StaticShadowDepthTileSize : packoffset(c6.x);
	int4 StaticShadowDepthTileRange : packoffset(c7.x);
	float4 HZBCoordinateContext : packoffset(c8.x);
	float4 DistantViewEnvironmentContext : packoffset(c9.x);
	int NumPrecomputedLightEnvironments : packoffset(c10.x);
	float4 DebugContext : packoffset(c11.x);
};

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_PLE_SCENE_INFO_BINDING b2, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_PLE_SCENE_INFO

//FIX: have to include the cbuffers manually here, can't include it 
#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| SPACE CONVERSIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SPACE CONVERSIONS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SPACE CONVERSIONS ||||||||||||||||||||||||||||||||||

//these values are uniform for a dispatch group.
//compute them once per 8x8 group, matching the approach used by the resolution-aware upsample pass.
groupshared uint2 GroupOutputSize;
groupshared uint GroupDepthNormalMipLevel;
groupshared uint GroupDirectLightingMipLevel;
groupshared uint GroupDirectLightingMipCount;

//OutSHColor0 is the authoritative resolution for this pass. it follows the scene-buffer layout, so under dynamic
//resolution the view covers only part of it. the march works in view-local texels: (0, 0) is the view's first texel and
//ViewTexelSize is how many output texels the view rectangle spans this frame.
uint2 GetOutputTextureSize()
{
    uint Width;
    uint Height;
    OutSHColor0.GetDimensions(Width, Height);
    return max(uint2(Width, Height), uint2(1u, 1u));
}

float3 ScreenPixelToViewRayZ1(float2 PixelXY, float2 ViewTexelSize)
{
    float2 NDC = ViewUVToNDC(PixelXY / ViewTexelSize);

    float4 ViewRay = mul(float4(NDC, 1.0f, 1.0f), View_ClipToView);
    ViewRay.xyz /= ViewRay.w;

    float RayZ = (abs(ViewRay.z) > 1.0e-6f) ? ViewRay.z : ((ViewRay.z < 0.0f) ? -1.0e-6f : 1.0e-6f);
    return ViewRay.xyz / RayZ;
}

float3 SampleSceneRadiance(
    float2 PixelXY,
    float2 ViewTexelSize,
    uint DirectLightingMipLevel,
    float RayDistance,
    float DeviceDepth,
    float3 WorldNormal)
{
    float2 ViewUV = PixelXY / ViewTexelSize;
    float2 SceneBufferUV = NDCToSceneBufferUV(ViewUVToNDC(ViewUV), View_ScreenPositionScaleBias);
    float radianceMipLevel = (float)DirectLightingMipLevel;

    #if defined(SSGI_DISTANCE_MIP_ENABLE)
        float additionalMip = min(log2(max(RayDistance, 1.0f)) * SSGI_DISTANCE_MIP_SCALE, SSGI_DISTANCE_MIP_MAX_OFFSET);
        radianceMipLevel = min(radianceMipLevel + additionalMip, (float)max(GroupDirectLightingMipCount, 1u) - 1.0f);
    #endif

    float3 radiance = DirectLightingBuffer.SampleLevel(View_SharedBilinearClampedSampler, SceneBufferUV, radianceMipLevel).rgb;

    return radiance;

	//return DirectLightingBuffer.SampleLevel(View_SharedBilinearClampedSampler, SceneBufferUV, (float)DirectLightingMipLevel).rgb +
	//Test.SampleLevel(View_SharedBilinearClampedSampler, SceneBufferUV, (float)DirectLightingMipLevel).rgb;

	//NOTE: technically on accuracy front we should be doing this so we can actually get the real diffuse term to scatter
	//however we get an issue where where bright emissives become black... and we tried potential strategies for retaining emissives but end up bringing back specular...
    //float4 directLighting = DirectLightingBuffer.SampleLevel(View_SharedBilinearClampedSampler, SceneBufferUV, (float)DirectLightingMipLevel);
	//float directLightingLuminance = max(LuminanceRec709(directLighting.rgb), MATH_FLT_EPSILON);
	//float3 directLightingChromaticity = directLighting.rgb / directLightingLuminance;
	//return directLightingChromaticity * directLighting.a;
}

//||||||||||||||||||||||||||||||| SCREEN SPACE GLOBAL ILLUMINATION / NEW AO |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SCREEN SPACE GLOBAL ILLUMINATION / NEW AO |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SCREEN SPACE GLOBAL ILLUMINATION / NEW AO |||||||||||||||||||||||||||||||

static const float SSGI_STEP_SCALE = pow(SSGI_RAYMARCHING_WIDTH, 1.0f / (float)SSGI_RAYMARCHING_STEP_COUNT);

//NOTE TO SELF: the original implementation had an adjustable directions count, this means we could have a really high quality/clean SSGI
//however because we are already doing alot of raymarching, I have removed it so we are effectively doing 1 direction per pixel
//using noise we will just temporally accumulate results, this will lead to the best performance
SSGIRawSHSample ComputeGTVBGI(
    float2 PixelXY,         // view-local texel coordinate
    float2 ViewTexelSize,   // output texels covered by the view rectangle this frame
    float ViewScale,        // view texels relative to the full-resolution view (dynamic resolution)
    float3 WorldPos,        // world-space surface position
    float3 WorldNormal,     // world-space surface normal
    float preExposureInverse,
    uint DepthNormalMipLevel,
    uint DirectLightingMipLevel)
{
    const uint MASK_ALL = 0xFFFFFFFFu;
    const float inv32 = rcp(32.0f);
    const float InvStepCount = rcp((float)SSGI_RAYMARCHING_STEP_COUNT);
    const float InvSSGISampleCount = rcp((float)SSGI_RAY_COUNT);

    // ---------- view-space quantities for this pixel ----------
    float3 ViewPos = WorldToViewSpace(WorldPos, View_PreViewTranslation, View_TranslatedWorldToView);
    float3 ViewNormal = normalize(WorldDirToViewDir(WorldNormal, View_TranslatedWorldToView));

    //view direction = direction FROM surface TO camera, in view space.
    //in UE4 view space the camera is at the origin.
    float3 ViewDir = normalize(-ViewPos);
    float2 ViewSize = ViewTexelSize;

    //the width is tuned in full-resolution texels; scale it so the screen footprint holds under dynamic resolution.
    float rayMarchWidth = max(SSGI_RAYMARCHING_WIDTH * ViewScale, 1.0f);

    #if defined(SSGI_CLIP_SPACE_TRACE)
        //clip coordinates span two units across the view; use the shorter axis to preserve a circular pixel footprint.
        rayMarchWidth = max(SSGI_CLIP_SPACE_RADIUS * 0.5f * min(ViewSize.x, ViewSize.y), 1.0f);
    #endif

    //screen-space origin and one-pixel view-ray derivatives.
    float3 RayOrigin = ScreenPixelToViewRayZ1(PixelXY, ViewTexelSize);
    float3 RayDx = ScreenPixelToViewRayZ1(PixelXY + float2(1.0f, 0.0f), ViewTexelSize) - RayOrigin;
    float3 RayDy = ScreenPixelToViewRayZ1(PixelXY + float2(0.0f, 1.0f), ViewTexelSize) - RayOrigin;

    //========================= FAST NOISE =========================
    //fast_noise.dds is a 128 x 128 x 64 RGBA8 volume. x drives slice angle, y drives ray steps, and z drives arc jitter.
    uint2 noisePixel = (uint2)floor(PixelXY);
    uint noiseFrame = (uint)max(View_StateFrameIndex, 0);

    //stagger the angle phase between screen tiles so pixels 128 apart don't trace in lockstep.
    uint2 noiseTile = noisePixel >> 7u;
    uint angleFrame = noiseFrame + noiseTile.x * 17u + noiseTile.y * 29u;

    //keep each tile's XY fixed through all 64 slices, then offset it for the next cycle.
    uint2 angleTileOffset = (angleFrame >> 6u) * uint2(37u, 71u);
    uint3 angleCoordinate = uint3((noisePixel + angleTileOffset) & 127u, angleFrame & 63u);
    float angleNoise = FastNoise.Load(int4(angleCoordinate, 0)).a;

    //keep the existing step and arc sequences, including their 32-slice addressing.
    uint2 noiseCoordinateXY = noisePixel & 127u;
    uint noiseCoordinateZ = noiseFrame & 31u;
    uint2 auxiliaryCoordinateXY = (noiseCoordinateXY.yx + uint2(37u, 71u)) & 127u;
    float stepNoise = FastNoise.Load(int4(noiseCoordinateXY, noiseCoordinateZ, 0)).g;
    float arcNoise = FastNoise.Load(int4(auxiliaryCoordinateXY, (noiseCoordinateZ + 11u) & 31u, 0)).r;

    //fill the space inside each 8-bit bin so long rays don't expose discrete angles or step positions.
    uint subBinHash = JenkinsHash(uint4(noisePixel, noiseFrame, 0x9e3779b9u));
    float3 subBinDither = float3(
        (subBinHash      ) & 255u,
        (subBinHash >>  8) & 255u,
        (subBinHash >> 16) & 255u) * (1.0f / 256.0f);

    float3 fastNoise = float3(angleNoise, stepNoise, arcNoise);
    float3 random = (floor(saturate(fastNoise) * 255.0f + 0.5f) + subBinDither) * (1.0f / 256.0f);

    //the angle follows the texture's temporal order. step and arc keep their original phase rotations.
    random.yz = frac(random.yz + (float)noiseFrame * float2(0.569840296f, 0.438579021f));

    //========================= WHITE NOISE =========================
    //random = float3(
    //    GenerateHashedRandomFloat(uint4(PixelXY, frameIndex, 0x68bc21ebu)),
    //    GenerateHashedRandomFloat(uint4(PixelXY, frameIndex, 0x02e5be93u)),
    //    GenerateHashedRandomFloat(uint4(PixelXY, frameIndex, 0x03e56253u)));

    //quick coherence testing
    //random.x = GenerateHashedRandomFloat(uint4(PixelXY, frameIndex, 0x68bc21ebu));
    //random.y = GenerateHashedRandomFloat(uint4(PixelXY, frameIndex, 0x68bc21ebu));
    //random.z = GenerateHashedRandomFloat(uint4(PixelXY, frameIndex, 0x68bc21ebu));

    float3 AccumulatedGI = 0.0f;
    float3 AccumulatedGIMomentX = 0.0f;
    float3 AccumulatedGIMomentY = 0.0f;
    float3 AccumulatedGIMomentZ = 0.0f;
    float AccumulatedOcclusion = 0.0f;

    //do not unroll this outer loop: its body already contains the full two-sided depth march, and unrolling several slices can greatly increase shader size.
    [loop]
    for (uint SSGISampleIndex = 0u; SSGISampleIndex < SSGI_RAY_COUNT; ++SSGISampleIndex)
    {
        //the N slices are evenly spaced over [0, PI), because each slice traces both directions. 
        //random.x rotates the complete pattern per pixel and frame.
        float SliceAngle = ((float)SSGISampleIndex + random.x) * InvSSGISampleCount * MATH_PI;

        float SinSlice;
        float CosSlice;
        sincos(SliceAngle, SinSlice, CosSlice);
        float2 ScreenSliceDir2D = float2(CosSlice, SinSlice);

        float3 RayStep = RayDx * ScreenSliceDir2D.x + RayDy * ScreenSliceDir2D.y;

        // ---------- slice-plane geometry ----------
        float3 SlicePlaneNormal = normalize(cross(RayOrigin, -RayStep));

        float ViewNormalPlaneDot = dot(ViewNormal, SlicePlaneNormal);
        float3 ProjViewNormal = ViewNormal - SlicePlaneNormal * ViewNormalPlaneDot;

        //both inputs are normalized, so length(projected N)^2 is 1-dot^2.
        float ProjNormalLen2 = max(1.0f - ViewNormalPlaneDot * ViewNormalPlaneDot, 0.0f);

        //this slice cannot produce a trustworthy projected normal. 
        //treat it as unresolved rather than terminating all of the remaining slices.
        if (ProjNormalLen2 < 1.0e-8f)
            continue;

        //cross(P, projected N) is identical to cross(P, N).
        float3 Tangent = cross(SlicePlaneNormal, ViewNormal);

        //these are view-space row vectors. 
        //use the explicit row-major view-to-translated-world matrix; reusing WorldToView here rotates the directional basis in the wrong camera convention.
        float3 WorldSlicePlaneNormal = mul(SlicePlaneNormal, (float3x3)View_ViewToTranslatedWorld);
        float3 WorldProjViewNormal = mul(ProjViewNormal, (float3x3)View_ViewToTranslatedWorld);
        float3 WorldTangent = mul(Tangent, (float3x3)View_ViewToTranslatedWorld);

        float InvProjNormalLen = rsqrt(ProjNormalLen2);
        float cosN = dot(ProjViewNormal, ViewDir) * InvProjNormalLen;
        float sinN = dot(Tangent, ViewDir) * InvProjNormalLen;

        float BaseHor = 0.5f + 0.5f * sinN;

        //give every slice a different low-discrepancy jitter while retaining exactly random.z/random.y for SSGISampleIndex == 0.
        float ArcJitter = frac(random.z + (float)SSGISampleIndex * 0.569840296f) * inv32;
        float DirectionStepJitter = frac(random.y + (float)SSGISampleIndex * 0.754877666f);

        float3 SliceGI = float3(0.0f, 0.0f, 0.0f);
        float3 SliceGIMomentX = 0.0f;
        float3 SliceGIMomentY = 0.0f;
        float3 SliceGIMomentZ = 0.0f;
        float3 SliceOcclusionMoment = 0.0f;
        uint OcclusionBits = 0u;

        //march the positive and negative halves of this slice.
        [unroll]
        for (int Side = -1; Side <= 1; Side += 2)
        {
            float SideF = (float)Side;
            float2 HorizonDir = ScreenSliceDir2D * SideF;
            float3 HorizonRayStep = RayStep * SideF;
            float StepJitter = frac(DirectionStepJitter + ((Side < 0) ? 0.0f : 0.5f));

            float halfRayWidth = rayMarchWidth;

            #if defined(SSGI_CLIP_SPACE_TRACE)
                //use the first screen edge along this direction, rather than spending the remaining march outside the view.
                float2 distanceToViewEdge = ViewSize - PixelXY;

                if (HorizonDir.x < 0.0f)
                    distanceToViewEdge.x = PixelXY.x;

                if (HorizonDir.y < 0.0f)
                    distanceToViewEdge.y = PixelXY.y;

                float2 distanceAlongHalfRay = distanceToViewEdge / max(abs(HorizonDir), float2(1.0e-6f, 1.0e-6f));
                halfRayWidth = min(halfRayWidth, min(distanceAlongHalfRay.x, distanceAlongHalfRay.y));

                //there is no valid sample at least one output pixel away on this half-ray.
                if (halfRayWidth < 1.0f)
                    continue;
            #endif

            [loop]
            for (uint StepIdx = 0u; StepIdx < SSGI_RAYMARCHING_STEP_COUNT; ++StepIdx)
            {
                //one jittered sample inside each normalized interval.
                float u = ((float)StepIdx + StepJitter) * InvStepCount;

                //quadratic distance distribution.
                float SampleT = 1.0f + (halfRayWidth - 1.0f) * (u * u);
                float2 SamplePixel = PixelXY + HorizonDir * SampleT;
                float3 SampleViewRay = RayOrigin + HorizonRayStep * SampleT;

                //stop when this half-ray leaves the active view.
                if (any(SamplePixel < 0.0f) || any(SamplePixel >= ViewSize))
                    break;

                uint2 SampleOutputPixel = (uint2)floor(SamplePixel);
                float2 SampleSceneBufferUV = NDCToSceneBufferUV(ViewUVToNDC(SamplePixel / ViewTexelSize), View_ScreenPositionScaleBias);

                // ---------- sample depth and compute view-space positions ----------
				float4 depthNormalSample = DepthNormal.SampleLevel(View_SharedPointClampedSampler, SampleSceneBufferUV, (float)DepthNormalMipLevel);
				float DeviceZ = depthNormalSample.a;

                #if defined(SSGI_CLIP_SPACE_TRACE)
                    //reverse-Z sky has no surface or finite thickness to add to the visibility mask.
                    if (DeviceZ <= 0.0f)
                        continue;
                #endif

                float SampledDepth = DeviceDepthToWorldDepth(DeviceZ, View_InvDeviceZToWorldZTransform);

                float sampleThickness = SSGI_THICKNESS;

                #if defined(SSGI_CLIP_SPACE_TRACE)
                    //a constant thickness/depth ratio keeps distant surfaces from collapsing to almost empty angular masks.
                    sampleThickness = max(sampleThickness, SampledDepth * SSGI_CLIP_SPACE_THICKNESS);
                #endif

                float3 FrontDelta = SampleViewRay * SampledDepth - ViewPos;
                float3 BackDelta = FrontDelta + SampleViewRay * sampleThickness;

                float3 ViewSampleDirection = FrontDelta * rsqrt(max(dot(FrontDelta, FrontDelta), 1.0e-8f));
                float3 WorldSampleDirection = mul(ViewSampleDirection, (float3x3)View_ViewToTranslatedWorld);
                WorldSampleDirection *= rsqrt(max(dot(WorldSampleDirection, WorldSampleDirection), 1.0e-8f));

                //project onto the view direction to get cos(horizon angle).
                float2 HorCos = float2(dot(FrontDelta, ViewDir) * rsqrt(max(dot(FrontDelta, FrontDelta), 1.0e-8f)), dot(BackDelta, ViewDir) * rsqrt(max(dot(BackDelta, BackDelta), 1.0e-8f)));

                //flip endpoint order for the negative half of the slice.
                HorCos = (Side >= 0) ? HorCos.xy : HorCos.yx;

                //map the horizon cosines into a [0,1] arc on the bitmask circle.
                float d05 = SideF * 0.5f;
                float2 Hor01 = BaseHor + d05 - d05 * HorCos;
                Hor01 = saturate(Hor01 + ArcJitter);

                //convert the arc to a 32-bit angular occupancy mask.
                uint2 HorInt = (uint2)floor(Hor01 * 32.0f);
                uint mX = (HorInt.x < 32u) ? (MASK_ALL << HorInt.x) : 0u;
                uint mY = (HorInt.y != 0u) ? (MASK_ALL >> (32u - HorInt.y)) : 0u;
                uint SampleOccBits = mX & mY;

                //the bitmask supplies an angular measure while FrontDelta supplies the representative world-space direction for that newly occupied sector. 
                //this converts the existing horizon integration into a first directional moment without changing its scalar occlusion result.
                uint NewlyOccludedBits = SampleOccBits & (~OcclusionBits);

                if (NewlyOccludedBits != 0u)
                    SliceOcclusionMoment += WorldSampleDirection * ((float)countbits(NewlyOccludedBits) * inv32);

                // ---------- bounce light ----------
                //GI contribution from angular sectors first resolved here.
                uint NewlyVisibleBits = SampleOccBits & (~OcclusionBits);

                if (NewlyVisibleBits != 0u)
                {
					float3 SampledWorldNormal = depthNormalSample.rgb;
                    float SampleNormalPlaneDot = dot(SampledWorldNormal, WorldSlicePlaneNormal);
                    float ProjSampledLen2 = max(1.0f - SampleNormalPlaneDot * SampleNormalPlaneDot, 0.0f);

                    // ---------- backface rejection ----------
                    if (ProjSampledLen2 > 1.0e-8f)
                    {
                        float InvProjSampledLen = rsqrt(ProjSampledLen2);
                        float n = InvProjNormalLen * InvProjSampledLen;

                        float sinPhi = dot(WorldProjViewNormal, SampledWorldNormal) * n;
                        float cosPhi = dot(WorldTangent, SampledWorldNormal) * n;

                        bool FlipT = (cosPhi < 0.0f);

                        if (!FlipT)
                            sinPhi = -sinPhi;

                        bool c = (sinPhi > sinN);
                        float m0 = c ? 1.0f : 0.0f;
                        float m1 = c ? -0.5f : 0.5f;
                        float Hor01Single = m0 + m1 * (cosN * abs(cosPhi) + sinN * sinPhi) + 0.5f * sinN;

                        Hor01Single = saturate(Hor01Single + ArcJitter);
                        uint HorIntSingle = (uint)floor(Hor01Single * 32.0f);
                        uint VisBitsN = (HorIntSingle < 32u) ? (MASK_ALL << HorIntSingle) : 0u;

                        if (!FlipT)
                            VisBitsN = ~VisBitsN;

                        NewlyVisibleBits &= VisBitsN;
                    }

                    if (NewlyVisibleBits != 0u)
                    {
                        float Visibility = (float)countbits(NewlyVisibleBits) * inv32;

                        //OutTextureColor is destination-only.
                        //reading it while neighboring threads write it is an unordered UAV race.
                        float3 SampledRadiance = SampleSceneRadiance(SamplePixel, ViewTexelSize, DirectLightingMipLevel, SampleT, DeviceZ, SampledWorldNormal);

                        SliceGI += SampledRadiance * Visibility;

                        float3 directionalRadiance = SampledRadiance * Visibility;
                        SliceGIMomentX += directionalRadiance * WorldSampleDirection.x;
                        SliceGIMomentY += directionalRadiance * WorldSampleDirection.y;
                        SliceGIMomentZ += directionalRadiance * WorldSampleDirection.z;
                    }
                }

                OcclusionBits |= SampleOccBits;

                if (OcclusionBits == MASK_ALL)
                    break;
            }

            if (OcclusionBits == MASK_ALL)
                break;
        }

        float SliceOcclusion = (float)countbits(OcclusionBits) * inv32;

        AccumulatedGI += SliceGI;
        AccumulatedGIMomentX += SliceGIMomentX;
        AccumulatedGIMomentY += SliceGIMomentY;
        AccumulatedGIMomentZ += SliceGIMomentZ;
        AccumulatedOcclusion += SliceOcclusion;
    }

    //integrate the independently evaluated slices.
    float3 GI = AccumulatedGI * InvSSGISampleCount;
    float3 GIMomentX = AccumulatedGIMomentX * InvSSGISampleCount;
    float3 GIMomentY = AccumulatedGIMomentY * InvSSGISampleCount;
    float3 GIMomentZ = AccumulatedGIMomentZ * InvSSGISampleCount;
    float Occlusion = AccumulatedOcclusion * InvSSGISampleCount;

    SSGIRawSHSample result;
    result.radiance = GI * preExposureInverse;
    result.visibility = 1.0f - Occlusion;
    result.radianceMomentX = GIMomentX * preExposureInverse;
    result.radianceMomentY = GIMomentY * preExposureInverse;
    result.radianceMomentZ = GIMomentZ * preExposureInverse;
    return result;
}

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadId : SV_DispatchThreadID, uint3 groupThreadId : SV_GroupThreadID)
{
    if (all(groupThreadId.xy == uint2(0u, 0u)))
    {
        GroupOutputSize = GetOutputTextureSize();

        uint depthNormalWidth;
        uint depthNormalHeight;
        uint depthNormalMipCount;
        DepthNormal.GetDimensions(0u, depthNormalWidth, depthNormalHeight, depthNormalMipCount);

        uint directLightingWidth;
        uint directLightingHeight;
        uint directLightingMipCount;
        DirectLightingBuffer.GetDimensions(0u, directLightingWidth, directLightingHeight, directLightingMipCount);

        uint2 depthNormalFullSize = max(uint2(depthNormalWidth, depthNormalHeight), uint2(1u, 1u));
        uint2 directLightingFullSize = max(uint2(directLightingWidth, directLightingHeight), uint2(1u, 1u));

        GroupDepthNormalMipLevel = FindClosestMip(depthNormalFullSize, max(depthNormalMipCount, 1u), GroupOutputSize);
        GroupDirectLightingMipLevel = FindClosestMip(directLightingFullSize, max(directLightingMipCount, 1u), GroupOutputSize);
        GroupDirectLightingMipCount = max(directLightingMipCount, 1u);
    }

    GroupMemoryBarrierWithGroupSync();

    uint2 OutputSize = GroupOutputSize;

    if (any(dispatchThreadId.xy >= OutputSize))
        return;

    uint2 OutputPixel = dispatchThreadId.xy;
    float2 OutputPixelPosition = (float2)OutputPixel + 0.5f;

    //the output follows the scene-buffer layout: texel / size is a scene UV and the view covers only its rectangle.
    ViewRectangle currentView = MakeViewRectangle(View_ViewRectMin, View_ViewSizeAndInvSize, View_BufferSizeAndInvSize);
    float2 SceneBufferUV = OutputPixelPosition / (float2)OutputSize;
    float2 ViewUV = ViewRectangleSceneUVToViewUV(currentView, SceneBufferUV);

    if (!IsInsideViewUV(ViewUV))
    {
        OutSHColor0[OutputPixel] = float4(0, 0, 0, 0);
        OutSHColor1[OutputPixel] = float4(0, 0, 0, 0);
        return;
    }

    float2 ViewTexelSize = max(currentView.rectSize * (float2)OutputSize / currentView.bufferSize, 1.0f);
    float ViewScale = saturate(min(currentView.rectSize.x / currentView.bufferSize.x, currentView.rectSize.y / currentView.bufferSize.y));

    float preExposure = GetPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);
    float preExposureInverse = GetOneOverPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);

    float4 depthNormalSample = DepthNormal.SampleLevel(View_SharedBilinearClampedSampler, SceneBufferUV, (float)GroupDepthNormalMipLevel);
	float DeviceDepth = depthNormalSample.a;
    float3 WorldNormal = depthNormalSample.rgb;
    float3 worldPosition = CalculateWorldPosition(ViewUV, DeviceDepth, View_ClipToWorld);

    if (DeviceDepth <= 0.0f)
	{
        OutSHColor0[OutputPixel] = float4(0, 0, 0, 0);
        OutSHColor1[OutputPixel] = float4(0, 0, 0, 0);
        return;
	}

    SSGIRawSHSample ssgi = (SSGIRawSHSample)0;

	float3 vector_rayOriginSSGI = worldPosition + WorldNormal * SSGI_NORMAL_BIAS;

	//self shadowing issues when really close to surfaces
	vector_rayOriginSSGI += WorldNormal * 0.025f * DeviceDepth;

	ssgi = ComputeGTVBGI(
        ViewUV * ViewTexelSize,
        ViewTexelSize,
        ViewScale,
        vector_rayOriginSSGI,
        WorldNormal,
        preExposureInverse,
        GroupDepthNormalMipLevel,
        GroupDirectLightingMipLevel);

	//project the integrated radiance and visibility plus their first world- space directional moments. 
    //color L0 remains a stable positive DC term; the compact luminance L1 lobe is evaluated through ZH3 downstream.
    float3 exposedRadiance = preExposure * ssgi.radiance;
    float3 exposedMomentX = preExposure * ssgi.radianceMomentX;
    float3 exposedMomentY = preExposure * ssgi.radianceMomentY;
    float3 exposedMomentZ = preExposure * ssgi.radianceMomentZ;
    float exposedLuminance = dot(max(exposedRadiance, 0.0f), float3(0.2126f, 0.7152f, 0.0722f));

    if (exposedLuminance > SSGI_RAW_LUMINANCE_LIMIT)
    {
        float coefficientScale = SSGI_RAW_LUMINANCE_LIMIT / max(exposedLuminance, 1.0e-6f);
        exposedRadiance *= coefficientScale;
        exposedMomentX *= coefficientScale;
        exposedMomentY *= coefficientScale;
        exposedMomentZ *= coefficientScale;
    }

    SSGISHData shSample = SSGISHProjectDirectionalResult(exposedRadiance, exposedMomentX, exposedMomentY, exposedMomentZ);
    float4 shColor0;
    float4 shColor1;
    SSGISHPack(shSample, shColor0, shColor1);

	OutSHColor0[OutputPixel] = shColor0;
	OutSHColor1[OutputPixel] = shColor1;
}
