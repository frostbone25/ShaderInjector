//PixelShaderPass_SSR_Sharp.hlsl
//sharp SSR (SSR_SHARP, declared in LibrarySSRSharp.hlsl): one mirror ray per pixel, without any noise or jitter.
//RGB is pre-exposed radiance, A is the coverage (0..1) that the reflection environment pass blends with.

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"
#include "LibrarySSRSharp.hlsl"

//|||||||||||||||||||||||||||||||||| CONFIGURATION - ROUGHNESS FADE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - ROUGHNESS FADE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - ROUGHNESS FADE ||||||||||||||||||||||||||||||||||

//a mirror ray cannot blur, so on rougher surfaces the reflection fades out instead. the defaults are fitted to a reference render of
//real rough reflections (many rays per pixel, see DeveloperDocs/GpuEffectAnalysis.md) to stay as close to it as one ray can.

//surfaces up to this roughness get the reflection at full intensity, with no ray distance limit

//(SSR_SHARP ONLY)
//surfaces up to this roughness get the reflection at full intensity (0 is a mirror, 1 is completely rough)
//HIGHER VALUES: more surfaces get strong reflections
//LOWER VALUES: only really smooth surfaces do
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.1
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Sharp SSR
#define SSR_SHARP_FULL_ROUGHNESS 0.1

//surfaces from this roughness on get no sharp reflection at all, and their rays are skipped (faster)

//(SSR_SHARP ONLY)
//surfaces rougher than this get no sharp reflection at all
//HIGHER VALUES: more surfaces reflect, but slower
//LOWER VALUES: less surfaces reflect, but faster
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.6
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Sharp SSR
#define SSR_SHARP_CUTOFF_ROUGHNESS 0.6

//shape of the fade between the two roughness values above
//0.5 = square root: stays strong at first, a little less than half at roughness 0.5, then drops off quickly
//1.0 = straight line, higher values fade out earlier

//(SSR_SHARP ONLY)
//shape of the fade between the two roughness values (1 = straight line)
//HIGHER VALUES: fades out earlier
//LOWER VALUES: stays strong at first, then drops off quickly
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0.1, 2.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Sharp SSR
#define SSR_SHARP_FADE_CURVE 0.5

//the farther away an object is, the more a rough surface blurs its reflection, so it fades out with distance
//this is the distance (in cm) at which an object is down to half, on a surface where the fade above is at one half (roughness 0.5)
//smoother surfaces reach much farther and rougher ones shorter, and the rays end at 6 times that distance
//the sky has no detail that could look too sharp, so it only follows the fade above

//(SSR_SHARP ONLY)
//the farther away an object is, the more a rough surface blurs its reflection, so we fade it out with distance
//this is the distance (in cm) where an object is down to about half on a half-rough surface
//HIGHER VALUES: things far away stay visible in rougher surfaces
//LOWER VALUES: only things close by are reflected there
//NOTE: smooth surfaces reach much farther, and the sky is always reflected
//
//PERFORMANCE IMPACT: Low
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 500.0
// [CONFIG RANGE]: [50.0, 20000.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Sharp SSR
#define SSR_SHARP_REFLECTION_DISTANCE 500.0

//|||||||||||||||||||||||||||||||||| CONFIGURATION - TRACE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - TRACE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - TRACE ||||||||||||||||||||||||||||||||||

//maximum raymarching steps per ray. short rays use fewer
//higher values find thin objects more reliably but are more expensive

//(SSR_SHARP ONLY)
//max raymarching steps per ray
//HIGHER VALUES: finds thin objects more reliably, but more expensive
//LOWER VALUES: faster, but thin objects can be missing
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG TYPE]: int
// [CONFIG DEFAULT]: 48
// [CONFIG RANGE]: [8, 256]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Sharp SSR
#define SSR_SHARP_STEP_COUNT 48

//how thick objects are assumed to be, as a fraction of their distance to the camera
//lower values reduce streaks behind objects, higher values reduce holes in the reflections

//(SSR_SHARP ONLY)
//how thick objects are assumed to be, as a fraction of their distance to the camera (0.03 = 3%)
//HIGHER VALUES: less holes in the reflections, but streaks behind objects
//LOWER VALUES: less streaks, but more holes
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.03
// [CONFIG RANGE]: [0.0, 0.5]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Sharp SSR
#define SSR_SHARP_THICKNESS 0.03

//fades reflections of things close to the screen border, instead of cutting them off with a hard line
//this is the width of the fade on the roughest surfaces, 0.2 = the outer 20% on each side. it gets narrower with lower roughness,
//down to a fifth of it on a perfect mirror. 0 = no fade

//(SSR_SHARP ONLY)
//fades reflections of things close to the screen border, instead of cutting them off with a hard line (0.2 = the outer 20% on each side)
//HIGHER VALUES: wider, softer fade
//LOWER VALUES: narrower fade (0 = hard line)
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.2
// [CONFIG RANGE]: [0.0, 1.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Sharp SSR
#define SSR_SHARP_SCREEN_EDGE_FADE 0.2

//SSR can hit sky pixels instead of skipping out on them and provide their reflection.
//this can improve the quality significantly allowing the original sky reflections (which usually are provided by cubemap reflections, but the mod supresses due to specular light leak issues) 
//to come back in full intensity and more accurately than the original fallback cubemaps.

//SSR can hit the sky instead of skipping it, so water and wet ground reflect the actual sky instead of a cubemap of it
//this can improve the quality significantly
//OFF: the sky is missing in these reflections, and surfaces can look too dark
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Sharp SSR
#define SSR_HIT_SKY

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

Texture2D<float4> GBufferATexture : register(t1); //R10G10B10A2_UNORM (no mips)
Texture2D<float4> GBufferBTexture : register(t2); //B8G8R8A8_TYPELESS (no mips)
Texture2D<float4> GBufferETexture : register(t3); //B8G8R8A8_TYPELESS (no mips)
Texture2D<float4> GBufferVelocityTexture : register(t4);
Texture2D<float4> SceneDepthTexture : register(t5); //D32S8_TYPELESS (no mips)
Texture2D<float4> SceneColor : register(t6); //R16G16B16A16_FLOAT (no mips), previous frame
Texture2D<float4> HZB : register(t7); //R16_FLOAT, mip 0 is half resolution

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//NOTE TO SELF: these global cbuffers are pretty unique for basically all shaders, so these need to remain locally defined
cbuffer _Globals : register(b0) 
{
	int bSceneLightingChannelsValid : packoffset(c0.x);
	float4 SSRParams : packoffset(c1.x);

#if defined(GAME_VERSION_1_0_0_3)
	//present in the 1.0.0.3 layout even though the optimized original shader does not consume it. 
	//its insertion shifts every following SSR parameter.
	float PrevSceneColorPreExposureCorrection : packoffset(c2.x);
	float4 HZBUvFactorAndInvFactor : packoffset(c3.x);
	float4 PrevScreenPositionScaleBias : packoffset(c4.x);
	float4 PreviousViewRectangleContext : packoffset(c5.x);
#else
	float4 HZBUvFactorAndInvFactor : packoffset(c2.x);
	float4 PrevScreenPositionScaleBias : packoffset(c3.x);
	float4 PreviousViewRectangleContext : packoffset(c4.x);
#endif

};

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

struct VertexToFragment 
{
	float4 Position : SV_Position;
};

struct SurfaceData
{
    float3 translatedWorldPosition;
    float3 translatedWorldPositionNoOffset;
    float3 normal;
    float  roughness;
    uint   shadingModelId;
    float  deviceZ;
    float  linearDepth;
};

struct ScreenRay
{
    float3 startNdc;
    float3 deltaNdc; //the whole ray, cut at the screen border
    float2 hzbStart;
    float2 hzbDelta;
    float2 hzbLast;
    uint   stepCount;
    float  stepTime;
};

struct TraceResult
{
    float2 hitNdc;
    float  deviceZ; //0 for the sky
    bool   hit;
};

//||||||||||||||||||||||||||||||| ROUGHNESS FADE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| ROUGHNESS FADE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| ROUGHNESS FADE |||||||||||||||||||||||||||||||

//1 up to SSR_SHARP_FULL_ROUGHNESS, 0 from SSR_SHARP_CUTOFF_ROUGHNESS on, and a square root curve in between (at the default curve).
float GetRoughnessFade(float roughness)
{
    float remaining = saturate((SSR_SHARP_CUTOFF_ROUGHNESS - roughness) / max(SSR_SHARP_CUTOFF_ROUGHNESS - SSR_SHARP_FULL_ROUGHNESS, 1.0e-3f));

    //the last tenth of the curve is a straight line down to zero. a square root ends vertically, and with the 8-bit roughness of
    //the GBuffer that would leave a visible edge at the cutoff.
    return remaining * pow(max(remaining, 0.1f), SSR_SHARP_FADE_CURVE - 1.0f);
}

//distance at which an object is faded to one half: SSR_SHARP_REFLECTION_DISTANCE at half intensity, short near the cutoff, and
//unlimited at full intensity without a jump in between.
float GetHalfFadeDistance(float roughnessFade)
{
    return min(SSR_SHARP_REFLECTION_DISTANCE * roughnessFade / max(1.0f - roughnessFade, 1.0e-6f), 1.0e7f);
}

//the ray ends at this many times the distance above, where the fade below reaches zero.
static const float RAY_END_FACTOR = 6.0f;

//a rough surface sees an object through a cone that widens with distance, so its share of the reflection drops like 1 / (1 + distance).
float GetDistanceFade(float hitDistance, float halfFadeDistance)
{
    float relativeDistance = hitDistance / halfFadeDistance;
    return saturate(1.0f - relativeDistance / RAY_END_FACTOR) / (1.0f + relativeDistance);
}

//a rougher surface loses a part of that cone earlier when it gets close to the screen border.
float GetScreenEdgeFade(float2 ndc, float roughness)
{
    float fadeWidth = SSR_SHARP_SCREEN_EDGE_FADE * lerp(0.2f, 1.0f, saturate(roughness / max(SSR_SHARP_CUTOFF_ROUGHNESS, 1.0e-3f)));
    float2 borderDistance = saturate((1.0f - abs(ndc)) / max(fadeWidth, 1.0e-3f));
    return borderDistance.x * borderDistance.y;
}

//||||||||||||||||||||||||||||||| GBUFFER |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| GBUFFER |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| GBUFFER |||||||||||||||||||||||||||||||

SurfaceData DecodeSurface(float2 pixelPosition, int2 pixelCoordinate, float4 gbufferB)
{
    SurfaceData surface;

    float4 gbufferA = GBufferATexture.Load(int3(pixelCoordinate, 0));

    surface.deviceZ = SceneDepthTexture.Load(int3(pixelCoordinate, 0)).r;
    surface.shadingModelId = DecodeShadingModelID(gbufferB.a);
    surface.normal = DecodeGBufferNormal(gbufferA.xyz);
    surface.linearDepth = DeviceDepthToWorldDepth(surface.deviceZ, View_InvDeviceZToWorldZTransform);
    surface.translatedWorldPosition = CalculateReconstructTranslatedWorldPosition(pixelPosition, surface.linearDepth, View_ViewRectMin, View_ViewSizeAndInvSize, View_ScreenToTranslatedWorld);
    surface.roughness = saturate(gbufferB.b);

    if (View_WetnessIntensity > 0.0f)
    {
        float4 gbufferE = GBufferETexture.Load(int3(pixelCoordinate, 0));
        uint customBlendBits = ((uint)round(saturate(gbufferE.a) * 255.0f)) & 0x0fu;

        if (customBlendBits != 0u)
        {
            float customBlend = customBlendBits / 15.0f;
            surface.roughness *= sqrt(1.0f - customBlend);
            surface.normal = normalize(lerp(surface.normal, DecodeUnitVector(gbufferE.xyz), customBlend));
        }
    }

    if (surface.shadingModelId == SHADINGMODELID_PREINTEGRATED_SKIN)
        surface.roughness *= 0.93655f;
    else if (surface.shadingModelId == SHADINGMODELID_HAIR)
        surface.roughness = 0.48f;

    #if defined(ENABLE_STORM_WET_SURFACES)
        //storm rain directly overhead makes the surface wet and glossy (shared with every lighting/reflection pass), so the fade
        //sees the same roughness as the reflection environment pass.
        surface.roughness = ApplyStormWetRoughness(surface.roughness, GET_STORM_SURFACE_WETNESS(surface.translatedWorldPosition - View_PreViewTranslation, surface.normal));
    #endif

    #if defined(GLOBAL_DEBUG_ROUGHNESS_OVERRIDE)
        surface.roughness = GLOBAL_DEBUG_ROUGHNESS_OVERRIDE_VALUE;
    #endif

    //same position without the matrix translation, the coordinate system of ReconstructTranslatedWorldVector.
    float2 viewNdc;
    viewNdc.x = (pixelPosition.x - View_ViewRectMin.x) * View_ViewSizeAndInvSize.z * 2.0f - 1.0f;
    viewNdc.y = 1.0f - (pixelPosition.y - View_ViewRectMin.y) * View_ViewSizeAndInvSize.w * 2.0f;
    surface.translatedWorldPositionNoOffset = mul(float4(surface.linearDepth * float3(viewNdc, 1.0f), 0.0f), View_ScreenToTranslatedWorld).xyz;

    return surface;
}

//||||||||||||||||||||||||||||||| SSR TRACE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SSR TRACE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| SSR TRACE |||||||||||||||||||||||||||||||

int2 NdcToScenePixel(float2 ndc)
{
    float2 viewPixel = float2(ndc.x * 0.5f + 0.5f, 0.5f - ndc.y * 0.5f) * View_ViewSizeAndInvSize.xy;
    return (int2)View_ViewRectMin.xy + clamp((int2)viewPixel, 0, (int2)View_ViewSizeAndInvSize.xy - 1);
}

float LoadSceneDepth(float2 ndc)
{
    return SceneDepthTexture.Load(int3(NdcToScenePixel(ndc), 0)).r;
}

//how far the ray is behind the visible surface at that point of the ray, in reversed device depth. negative = in front of it.
float GetDepthBehindSurface(ScreenRay ray, float time)
{
    float3 rayNdc = ray.startNdc + ray.deltaNdc * time;
    return LoadSceneDepth(rayNdc.xy) - rayNdc.z;
}

//the same from the HZB: half resolution and 16-bit, so long rays stay in the GPU's cache.
float GetDepthBehindSurfaceHZB(ScreenRay ray, float time)
{
    int2 texel = (int2)clamp(ray.hzbStart + ray.hzbDelta * time, 0.0f, ray.hzbLast);
    return HZB.Load(int3(texel, 0)).r - (ray.startNdc.z + ray.deltaNdc.z * time);
}

//deepest a ray can be behind a surface and still count as inside the object. relative depth differences are the same in device depth.
float GetObjectThickness(ScreenRay ray, float time)
{
    return (ray.startNdc.z + ray.deltaNdc.z * time) * SSR_SHARP_THICKNESS;
}

//one halving of the interval that contains the crossing. depthBehind keeps the depth at the end that is behind the surface.
void BisectCrossing(ScreenRay ray, bool useHZB, bool insideObjectOnly, inout float frontTime, inout float behindTime, inout float depthBehind)
{
    float middleTime = (frontTime + behindTime) * 0.5f;
    float middleBehind = useHZB ? GetDepthBehindSurfaceHZB(ray, middleTime) : GetDepthBehindSurface(ray, middleTime);
    bool isBehind = middleBehind > 0.0f && (!insideObjectOnly || middleBehind < GetObjectThickness(ray, middleTime));

    frontTime = isBehind ? frontTime : middleTime;
    behindTime = isBehind ? middleTime : behindTime;
    depthBehind = isBehind ? middleBehind : depthBehind;
}

//finds where the ray goes behind a surface inside one step.
//insideObjectOnly ignores everything that is deeper than the object thickness.
float RefineCrossing(ScreenRay ray, float frontTime, float behindTime, bool insideObjectOnly, out float depthBehind)
{
    static const float NOT_FOUND = 1.0e9f;
    depthBehind = NOT_FOUND;

    //each load waits for the one before, and the full resolution depth is the slowest one. so the HZB, which the march just read
    //around here, narrows it down to an eighth of the step first.
    [unroll]
    for (uint coarseIndex = 0u; coarseIndex < 3u; ++coarseIndex)
        BisectCrossing(ray, true, insideObjectOnly, frontTime, behindTime, depthBehind);

    //too deep already: the ray passed behind an object's edge, and more precision doesn't change that.
    bool passedBehindEdge = depthBehind < NOT_FOUND &&
        depthBehind >= GetObjectThickness(ray, behindTime) + abs(ray.deltaNdc.z) * ray.stepTime * (1.0f / 8.0f);

    //the full resolution depth decides the rest. this is what keeps the edges clean.
    [branch]
    if (!passedBehindEdge)
    {
        [unroll]
        for (uint fineIndex = 0u; fineIndex < 2u; ++fineIndex)
            BisectCrossing(ray, false, insideObjectOnly, frontTime, behindTime, depthBehind);
    }

    return behindTime;
}

//marches the ray and returns the first hit as a point on it (0..1), or -1 for a miss.
//without jitter every decision has to depend on the position alone and never on where a step happens to land, or the steps show up
//as bands and saw teeth in the mirror image. so the steps only find candidates, and each one is then checked exactly.
float MarchScreenRay(ScreenRay ray)
{
    //the march waits on memory, so each batch issues its depth loads together and then tests them in order.
    static const uint STEP_BATCH = 16u;

    float previousBehind = 0.0f;
    float secondPreviousBehind = 0.0f;

    [loop]
    for (uint batchStart = 0u; batchStart < ray.stepCount; batchStart += STEP_BATCH)
    {
        float behind[STEP_BATCH];
        uint batchIndex;

        [unroll]
        for (batchIndex = 0u; batchIndex < STEP_BATCH; ++batchIndex)
            behind[batchIndex] = GetDepthBehindSurfaceHZB(ray, min((float)(batchStart + batchIndex + 1u) * ray.stepTime, 1.0f));

        uint crossedMask = 0u;  //went from in front of a surface to behind it
        uint insideMask = 0u;   //behind a surface, but not deeper than the object thickness
        uint skippedMask = 0u;  //still in front, but a flat surface seen by the last two steps would have been crossed before this step.
                                //that happens when the ray hits an object just before it passes its edge. the depth jumps away from
                                //the ray there, without a jump it is only a curved surface, and most of the candidates were that

        [unroll]
        for (batchIndex = 0u; batchIndex < STEP_BATCH; ++batchIndex)
        {
            float time = min((float)(batchStart + batchIndex + 1u) * ray.stepTime, 1.0f);
            float currentBehind = behind[batchIndex];
            uint stepBit = batchStart + batchIndex < ray.stepCount ? 1u << batchIndex : 0u;

            crossedMask |= currentBehind > 0.0f && previousBehind <= 0.0f ? stepBit : 0u;
            insideMask |= currentBehind > 0.0f && currentBehind < GetObjectThickness(ray, time) ? stepBit : 0u;
            skippedMask |= currentBehind < previousBehind && previousBehind <= 0.0f && previousBehind > secondPreviousBehind &&
                2.0f * previousBehind - secondPreviousBehind > 0.0f ? stepBit : 0u;

            secondPreviousBehind = previousBehind;
            previousBehind = currentBehind;
        }

        uint candidateMask = crossedMask | insideMask | skippedMask;

        [loop]
        while (candidateMask != 0u)
        {
            uint candidateIndex = firstbitlow(candidateMask);
            uint candidateBit = 1u << candidateIndex;
            candidateMask &= ~candidateBit;

            float behindTime = (float)(batchStart + candidateIndex + 1u) * ray.stepTime;
            float frontTime = behindTime - ray.stepTime;

            [branch]
            if ((skippedMask & candidateBit) != 0u)
            {
                //look just behind the predicted crossing.
                float lastBehind = GetDepthBehindSurfaceHZB(ray, frontTime);
                float lastChange = lastBehind - GetDepthBehindSurfaceHZB(ray, frontTime - ray.stepTime);
                float skippedTime = frontTime + (saturate(-lastBehind / max(lastChange, 1.0e-12f)) + 0.0625f) * ray.stepTime;
                float skippedBehind = GetDepthBehindSurface(ray, skippedTime);

                if (skippedBehind > 0.0f && skippedBehind < GetObjectThickness(ray, skippedTime))
                    return skippedTime;
            }
            else
            {
                bool crossed = (crossedMask & candidateBit) != 0u;
                bool inside = (insideMask & candidateBit) != 0u;

                float depthBehind;
                float hitTime = RefineCrossing(ray, frontTime, behindTime, !crossed, depthBehind);

                //a small depth difference means the ray went through this surface, a large one that it passed behind an object's edge.
                if (depthBehind < GetObjectThickness(ray, hitTime) + abs(ray.deltaNdc.z) * ray.stepTime * (1.0f / 32.0f))
                    return hitTime;

                //passed behind an edge, but this step ended inside the object. take the point where it gets there.
                if (inside)
                    return crossed ? RefineCrossing(ray, frontTime, behindTime, true, depthBehind) : hitTime;
            }
        }
    }

    return -1.0f;
}

TraceResult TraceMirrorRay(SurfaceData surface, float3 traceDirection, float rayDistance, float roughnessFade)
{
    TraceResult result = (TraceResult)0;

    float4 startClip = mul(float4(surface.translatedWorldPosition, 1.0f), View_TranslatedWorldToClip);
    float4 directionClip = mul(float4(traceDirection, 0.0f), View_TranslatedWorldToClip);

    //a ray that comes back towards the camera has to end before it gets there.
    if (directionClip.w < 0.0f)
        rayDistance = min(rayDistance, 0.95f * startClip.w / -directionClip.w);

    float4 endClip = startClip + directionClip * rayDistance;

    ScreenRay ray;
    ray.startNdc = startClip.xyz * rcp(startClip.w);

    //0.1% towards the camera, a bit more than the precision of the 16-bit HZB, so the ray doesn't hit its own surface.
    //(the other SSR shaders use a larger offset, which makes the reflections visibly shorter.)
    ray.startNdc.z *= 1.001f;
    ray.deltaNdc = endClip.xyz * rcp(endClip.w) - ray.startNdc;

    //cut the ray where it leaves the screen.
    float2 screenBorder = float2(ray.deltaNdc.x >= 0.0f ? 1.0f : -1.0f, ray.deltaNdc.y >= 0.0f ? 1.0f : -1.0f);
    float2 borderTime = float2(
        abs(ray.deltaNdc.x) > 1.0e-6f ? (screenBorder.x - ray.startNdc.x) / ray.deltaNdc.x : 1.0f,
        abs(ray.deltaNdc.y) > 1.0e-6f ? (screenBorder.y - ray.startNdc.y) / ray.deltaNdc.y : 1.0f);
    ray.deltaNdc *= saturate(min(borderTime.x, borderTime.y));

    //rougher surfaces get fewer steps: their reflection is fainter, so a thin object that is missed is hard to see.
    float stepBudget = min(max(ceil(SSR_SHARP_STEP_COUNT * roughnessFade), 16.0f), (float)SSR_SHARP_STEP_COUNT);

    //one HZB texel (2 pixels) per step while the ray fits into the step budget, longer rays take larger steps.
    float2 deltaPixels = abs(ray.deltaNdc.xy) * View_ViewSizeAndInvSize.xy * 0.5f;
    ray.stepCount = (uint)clamp(ceil(max(deltaPixels.x, deltaPixels.y) * 0.5f), 1.0f, stepBudget);
    ray.stepTime = rcp((float)ray.stepCount);

    uint hzbWidth;
    uint hzbHeight;
    HZB.GetDimensions(hzbWidth, hzbHeight);
    float2 hzbViewSize = HZBUvFactorAndInvFactor.xy * float2(hzbWidth, hzbHeight);
    ray.hzbStart = float2(ray.startNdc.x * 0.5f + 0.5f, 0.5f - ray.startNdc.y * 0.5f) * hzbViewSize;
    ray.hzbDelta = float2(ray.deltaNdc.x * 0.5f, ray.deltaNdc.y * -0.5f) * hzbViewSize;
    ray.hzbLast = max(hzbViewSize - 1.0f, 0.0f);

    float hitTime = MarchScreenRay(ray);

    if (hitTime >= 0.0f)
    {
        float3 hitNdc = ray.startNdc + ray.deltaNdc * hitTime;
        result.hitNdc = hitNdc.xy;
        result.deviceZ = hitNdc.z;
        result.hit = true;
        return result;
    }

    #if defined(SSR_HIT_SKY)
        //nothing in the way: look up the point at infinity in the ray's direction. it is a sky reflection if the sky is visible there.
        if (directionClip.w > 1.0e-6f)
        {
            float2 skyNdc = directionClip.xy * rcp(directionClip.w);

            if (all(abs(skyNdc) <= 1.0f) && LoadSceneDepth(skyNdc) == 0.0f)
            {
                result.hitNdc = skyNdc;
                result.deviceZ = 0.0f;
                result.hit = true;
            }
        }
    #endif

    return result;
}

//||||||||||||||||||||||||||||||| PREVIOUS FRAME COLOR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| PREVIOUS FRAME COLOR |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| PREVIOUS FRAME COLOR |||||||||||||||||||||||||||||||

float2 GetScreenMotion(float2 hitNdc, float hitDeviceZ)
{
    float2 encodedVelocity = GBufferVelocityTexture.Load(int3(NdcToScenePixel(hitNdc), 0)).xy;

    if (encodedVelocity.x != 0.0f)
        return clamp((encodedVelocity - 0.500008f) * 4.00018f, -2.0f, 2.0f);

    float4 previousClip = mul(float4(hitNdc, hitDeviceZ, 1.0f), View_ClipToPrevClip);
    float2 previousNdc = previousClip.xy * rcp(previousClip.w);
    return hitNdc - previousNdc;
}

//bilinear: the reprojected position falls between pixels, and picking the nearest one makes edges in the mirror image shimmer.
//only point samplers are bound to this pass, so the four texels are loaded and blended here.
float3 LoadPreviousSceneColor(float2 previousNdc, float previousPreExposureInverse)
{
    uint sceneColorWidth;
    uint sceneColorHeight;
    SceneColor.GetDimensions(sceneColorWidth, sceneColorHeight);

    float2 previousUv = previousNdc * PrevScreenPositionScaleBias.xy + PrevScreenPositionScaleBias.zw;
    float2 texelPosition = previousUv * float2(sceneColorWidth, sceneColorHeight) - 0.5f;
    float2 blend = frac(texelPosition);
    int2 texel = (int2)floor(texelPosition);

    int2 rectMin = (int2)PreviousViewRectangleContext.xy;
    int2 rectMax = (int2)(PreviousViewRectangleContext.xy + PreviousViewRectangleContext.zw) - 1;
    int2 texelMin = clamp(texel, rectMin, rectMax);
    int2 texelMax = clamp(texel + 1, rectMin, rectMax);

    //max() comes first, so an invalid (NaN) texel becomes black. min() alone would make it as bright as the buffer allows.
    float3 color00 = min(max(SceneColor.Load(int3(texelMin, 0)).rgb, 0.0f), 65504.0f);
    float3 color10 = min(max(SceneColor.Load(int3(texelMax.x, texelMin.y, 0)).rgb, 0.0f), 65504.0f);
    float3 color01 = min(max(SceneColor.Load(int3(texelMin.x, texelMax.y, 0)).rgb, 0.0f), 65504.0f);
    float3 color11 = min(max(SceneColor.Load(int3(texelMax, 0)).rgb, 0.0f), 65504.0f);

    return lerp(lerp(color00, color10, blend.x), lerp(color01, color11, blend.x), blend.y) * previousPreExposureInverse;
}

//||||||||||||||||||||||||||||||| MAIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| MAIN |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| MAIN |||||||||||||||||||||||||||||||

float4 main(VertexToFragment vertex) : SV_Target0
{
	#if defined(GLOBAL_DISABLE_SSR)
		return float4(0, 0, 0, 0);
	#endif

    float2 pixelPosition = vertex.Position.xy;
    int2 pixelCoordinate = (int2)pixelPosition;

    //tells the reflection environment pass that this buffer comes from the sharp SSR.
    if (all(pixelCoordinate == (int2)View_ViewRectMin.xy))
        return SSR_SHARP_MARK;

    //decode the shading model first so unlit pixels avoid the rest of the pass.
    float4 gbufferB = GBufferBTexture.Load(int3(pixelCoordinate, 0));

    if (DecodeShadingModelID(gbufferB.a) == SHADINGMODELID_UNLIT)
        return float4(0, 0, 0, 0);

    SurfaceData surface = DecodeSurface(pixelPosition, pixelCoordinate, gbufferB);
    float roughnessFade = GetRoughnessFade(surface.roughness);

    //past the cutoff the fallback reflections take over completely, so there is nothing to trace.
    if (roughnessFade <= 0.0f || surface.deviceZ <= 0.0f)
        return float4(0, 0, 0, 0);

    float3 viewDirection = normalize(View_TranslatedWorldCameraOrigin - surface.translatedWorldPosition);
    float3 traceDirection = reflect(-viewDirection, surface.normal);
    float halfFadeDistance = GetHalfFadeDistance(roughnessFade);

    TraceResult trace = TraceMirrorRay(surface, traceDirection, halfFadeDistance * RAY_END_FACTOR, roughnessFade);

    if (!trace.hit)
        return float4(0, 0, 0, 0);

    float coverage = roughnessFade;

    //objects fade out towards the end of the ray, so a shorter ray never ends in a hard edge.
    if (trace.deviceZ > 0.0f)
    {
        float3 hitPositionNoOffset = ReconstructTranslatedWorldVector(trace.hitNdc, trace.deviceZ, View_InvDeviceZToWorldZTransform, View_ScreenToTranslatedWorld);
        coverage *= GetDistanceFade(distance(hitPositionNoOffset, surface.translatedWorldPositionNoOffset), halfFadeDistance);
    }

    //the color comes from the previous frame, so it has to have been on screen there.
    float2 previousNdc = trace.hitNdc - GetScreenMotion(trace.hitNdc, trace.deviceZ);
    coverage *= GetScreenEdgeFade(previousNdc, surface.roughness);

    //written this way so an invalid (NaN) position is rejected as well.
    if (!(coverage > 0.0f))
        return float4(0, 0, 0, 0);

    float preExposure = GetPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreExposure, View_OneOverPreExposure);
    float previousPreExposureInverse = GetPreviousOneOverPreExposure(View_DirectionalLightColor, View_DirectionalLightDirection, View_PreviousPreExposure, View_PreviousOneOverPreExposure);

    return float4(LoadPreviousSceneColor(previousNdc, previousPreExposureInverse) * preExposure, coverage);
}
