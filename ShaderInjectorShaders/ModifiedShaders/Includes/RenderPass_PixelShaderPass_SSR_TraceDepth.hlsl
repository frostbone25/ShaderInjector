//RenderPass_PixelShaderPass_SSR_TraceDepth.hlsl

// Full-resolution, single-channel copy of the prepass device depth (DepthNormals.a) for the SSR trace march.
//
// The trace's DDA fetches one full-resolution depth texel per step (up to SSR_DDA_MAX_STEPS per ray). Reading it from
// the RGBA16F DepthNormals texture moved 8 bytes per step although only alpha is used, which left the march
// bandwidth-bound. This R16_FLOAT copy holds the same half-precision value bit for bit (half -> float -> half is
// exact), so the trace finds exactly the same hits with a quarter of the memory traffic.
// Output: RenderPass_146:TraceDepth, scene-buffer layout, same size as DepthNormals mip 0.

Texture2D<float4> DepthNormals : register(t6, space0); //raw world normal RGB, device depth A

struct VertexToFragment
{
    float4 Position : SV_Position;
};

float main(VertexToFragment vertex) : SV_Target0
{
    return DepthNormals.Load(int3(int2(vertex.Position.xy), 0)).a;
}
