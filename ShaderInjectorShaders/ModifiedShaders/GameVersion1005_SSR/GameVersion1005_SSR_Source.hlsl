//SSR.hlsl
//Game Shader Version: 1.0.0.5

//NOTE: the globals cbuffer changes in the 1.0.0.3 | 1.0.0.2 | 1.0.0.1 | 1.0.0.0 version with the SSR
//[NO CONFIG]
//#define GAME_VERSION_1_0_0_3

//the sharp SSR switch (SSR_SHARP), shared with the reflection environment shader
#include "LibrarySSRSharp.hlsl"

//NOTE: you'll find this in ShaderInjector/ModifiedShaders/Includes

//the original game's reflections, but improved by the mod
//NOTE: does nothing when SSR_FILTERED_ENABLE or SSR_SHARP is on
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections
#define SSR_ORIGINAL

//reflections with realistic blur, made by firing rays in random directions (accurate, but noisy)
//NOTE: does nothing when SSR_FILTERED_ENABLE, SSR_SHARP or SSR_ORIGINAL is on
//
//PERFORMANCE IMPACT: High
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections
//#define SSR_STOHASTIC

#if defined(SSR_SHARP)
    #include "PixelShaderPass_SSR_Sharp.hlsl"
#elif defined(SSR_ORIGINAL)
    #include "PixelShaderPass_SSR.hlsl"
#elif defined(SSR_STOHASTIC)
    #include "PixelShaderPass_SSR_Stohastic.hlsl"
#else //revert to original game
    #include "PixelShaderPass_SSR.hlsl"
#endif