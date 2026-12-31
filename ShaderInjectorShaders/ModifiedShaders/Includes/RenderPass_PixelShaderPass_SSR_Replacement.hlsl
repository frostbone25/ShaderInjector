//RenderPass_PixelShaderPass_SSR_Replacement.hlsl

// Replaces the game's SSR pixel shader on the filtered SSR path: outputs the full-resolution temporal
// history (radiance + coverage) decoded from its packed texel.
#include "GlobalPreprocessorMacros.hlsl"
#include "LibrarySSRTemporalHistory.hlsl"

Texture2D<uint4> SSRTemporalHistory : register(t8, space0);

struct VertexToFragment { float4 Position : SV_Position; };

float4 main(VertexToFragment vertex) : SV_Target0
{
#if defined(GLOBAL_DISABLE_SSR)
    return 0.0f;
#endif
    float4 reflection = SSRTemporalHistoryUnpack(SSRTemporalHistory.Load(int3(int2(vertex.Position.xy), 0))).Color;
    return all(isfinite(reflection)) ? reflection : 0.0f;
}
