//LibrarySSRSharp.hlsl
//the SSR_SHARP switch, shared by the game's SSR pixel shader (GameVersion1005_SSR) and ComputeShaderPass_ReflectionEnvironment.hlsl.
//keep this file small: every property in here recompiles both shaders. the trace and fade settings are in PixelShaderPass_SSR_Sharp.hlsl.

//include guard
#ifndef LIBRARY_SSR_SHARP
//[NO CONFIG]
#define LIBRARY_SSR_SHARP

//clean, mirror-like SSR that replaces the game's jittered and noisy SSR. it wins over SSR_ORIGINAL and SSR_STOHASTIC.
//a mirror ray can't show roughness, so rougher surfaces fade out in intensity and ray distance instead, and hand over to the
//normal fallback reflections. it has no effect while the filtered SSR (SSR_FILTERED_ENABLE) is on, which replaces this shader.

//clean, mirror-like SSR that replaces the game's jittered and noisy SSR
//a mirror ray can't show roughness, so rougher surfaces just fade out instead
//NOTE: replaces SSR_ORIGINAL and SSR_STOHASTIC, but does nothing when SSR_FILTERED_ENABLE is on
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections
// #define SSR_SHARP

//the trace decides the final coverage (roughness fade x ray distance fade x screen edge fade) and nothing fades it a second time.
//so the reflection environment pass has to know which SSR it reads, and leave the filtered SSR exactly as it is. the sharp SSR marks
//its buffer for that: the first pixel of the view gets this color with a coverage of 0. no reflection is exactly this color (the
//values are exact in the buffer's 16-bit floats), and a shader that doesn't know the mark sees a pixel without a reflection.
//NOTE: the coverage itself always has to stay within 0..1. it was stored as 2 + coverage before, but the game has more reflection
//environment shaders than the modified one (the main menu uses one of them), and those turned it into blinding light.
static const float4 SSR_SHARP_MARK = float4(0.1875f, 0.34375f, 0.71875f, 0.0f);

bool IsSSRSharpMark(float4 firstPixel)
{
    return all(firstPixel == SSR_SHARP_MARK);
}

//blends SSR over the fallback reflections.
//sharp SSR has partial coverage over whole surfaces, so it needs a linear blend: the logarithmic one used by the other modes
//gets pulled to black wherever the fallback is close to black, which leaves a dark gap across the entire fade.
float3 BlendSSRWithFallback(float3 fallbackReflection, float4 screenSpaceReflections, bool isSharp)
{
    float coverage = saturate(screenSpaceReflections.a);

    //the limits turn an invalid (NaN) fallback into black, like the logarithm below does. otherwise it would get into the picture, and
    //from there into the reflections of the next frame.
    if (isSharp)
        return lerp(min(max(fallbackReflection, 0.0f), 65504.0f), screenSpaceReflections.rgb, coverage);

    return exp2(lerp(log2(max(fallbackReflection, 1.0e-9)), log2(max(screenSpaceReflections.rgb, 1.0e-9)), coverage));
}

#endif
