//LibraryTextureSampling.hlsl

//include guard
#ifndef LIBRARY_TEXTURE_SAMPLING
//[NO CONFIG]
#define LIBRARY_TEXTURE_SAMPLING

/*
int WrapIndex(int i, int size)
{
    i %= size;
    return (i < 0) ? i + size : i;
}

float4 LoadWrapped3D(Texture3D<float4> texture3D, int3 vector_position, int mip, int3 size)
{
    vector_position.x = WrapIndex(vector_position.x, size.x);
    vector_position.y = WrapIndex(vector_position.y, size.y);
    vector_position.z = WrapIndex(vector_position.z, size.z);

    return texture3D.Load(int4(vector_position, mip));
}

float4 SamplePointTrilinear(
    Texture3D<float4> tex,
    float3 uvw,
    float lod)
{
    uint baseW, baseH, baseD, mipCount;
    tex.GetDimensions(0, baseW, baseH, baseD, mipCount);

    lod = clamp(lod, 0.0, (float)(mipCount - 1));

    int mip0 = (int)floor(lod);
    int mip1 = min(mip0 + 1, (int)mipCount - 1);
    float mipT = lod - mip0;

    uint w0, h0, d0;
    uint w1, h1, d1;

    tex.GetDimensions(mip0, w0, h0, d0, mipCount);
    tex.GetDimensions(mip1, w1, h1, d1, mipCount);

    // Wrapped normalized coordinates.
    uvw = frac(uvw);

    float3 pos0 = uvw * float3(w0, h0, d0) - 0.5;
    int3 base0 = (int3)floor(pos0);
    float3 t0 = frac(pos0);

    float4 c000 = LoadWrapped3D(tex, base0 + int3(0, 0, 0), mip0, int3(w0, h0, d0));
    float4 c100 = LoadWrapped3D(tex, base0 + int3(1, 0, 0), mip0, int3(w0, h0, d0));
    float4 c010 = LoadWrapped3D(tex, base0 + int3(0, 1, 0), mip0, int3(w0, h0, d0));
    float4 c110 = LoadWrapped3D(tex, base0 + int3(1, 1, 0), mip0, int3(w0, h0, d0));
    float4 c001 = LoadWrapped3D(tex, base0 + int3(0, 0, 1), mip0, int3(w0, h0, d0));
    float4 c101 = LoadWrapped3D(tex, base0 + int3(1, 0, 1), mip0, int3(w0, h0, d0));
    float4 c011 = LoadWrapped3D(tex, base0 + int3(0, 1, 1), mip0, int3(w0, h0, d0));
    float4 c111 = LoadWrapped3D(tex, base0 + int3(1, 1, 1), mip0, int3(w0, h0, d0));

    float4 x00 = lerp(c000, c100, t0.x);
    float4 x10 = lerp(c010, c110, t0.x);
    float4 x01 = lerp(c001, c101, t0.x);
    float4 x11 = lerp(c011, c111, t0.x);

    float4 mip0Sample = lerp(
        lerp(x00, x10, t0.y),
        lerp(x01, x11, t0.y),
        t0.z);

    // Repeat the spatial interpolation for the next mip.
    float3 pos1 = uvw * float3(w1, h1, d1) - 0.5;
    int3 base1 = (int3)floor(pos1);
    float3 t1 = frac(pos1);

    float4 y000 = LoadWrapped3D(tex, base1 + int3(0, 0, 0), mip1, int3(w1, h1, d1));
    float4 y100 = LoadWrapped3D(tex, base1 + int3(1, 0, 0), mip1, int3(w1, h1, d1));
    float4 y010 = LoadWrapped3D(tex, base1 + int3(0, 1, 0), mip1, int3(w1, h1, d1));
    float4 y110 = LoadWrapped3D(tex, base1 + int3(1, 1, 0), mip1, int3(w1, h1, d1));
    float4 y001 = LoadWrapped3D(tex, base1 + int3(0, 0, 1), mip1, int3(w1, h1, d1));
    float4 y101 = LoadWrapped3D(tex, base1 + int3(1, 0, 1), mip1, int3(w1, h1, d1));
    float4 y011 = LoadWrapped3D(tex, base1 + int3(0, 1, 1), mip1, int3(w1, h1, d1));
    float4 y111 = LoadWrapped3D(tex, base1 + int3(1, 1, 1), mip1, int3(w1, h1, d1));

    float4 z00 = lerp(y000, y100, t1.x);
    float4 z10 = lerp(y010, y110, t1.x);
    float4 z01 = lerp(y001, y101, t1.x);
    float4 z11 = lerp(y011, y111, t1.x);

    float4 mip1Sample = lerp(
        lerp(z00, z10, t1.y),
        lerp(z01, z11, t1.y),
        t1.z);

    return lerp(mip0Sample, mip1Sample, mipT);
}
*/

#endif //LIBRARY_TEXTURE_SAMPLING