//ReflectionEnvironment.hlsl
//Game Shader Version: 1.0.0.5

//NOTE: you'll find this in ShaderInjector/ModifiedShaders/Includes

//keeps the edges of SSR soft, so it blends smoothly into the cubemap reflections
//OFF: like the original game, with harder edges
//NOTE: when this is on GLOBAL_SSR_CONTRIBUTION_MULTIPLIER does nothing
//
//PERFORMANCE IMPACT: None
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Original SSR
#define SSR_SOFT_COVERAGE_ALPHA
#include "ComputeShaderPass_ReflectionEnvironment.hlsl"
