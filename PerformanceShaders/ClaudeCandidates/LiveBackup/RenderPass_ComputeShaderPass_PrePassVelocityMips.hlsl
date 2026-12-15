//velocity mips retain a complete foreground sample instead of inventing motion or depth between two surfaces.
Texture2D<float4> sourceVelocity : register(t0, space0);
RWTexture2D<float4> destinationVelocity : register(u0, space0);

//the injector supplies these constants for every generated mip, including the full-resolution base copy.
cbuffer ShaderInjectorMipChainConstants : register(b0, space0)
{
    uint copyBaseLevel;
    uint sourceWidth;
    uint sourceHeight;
    uint reserved;
};

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadID : SV_DispatchThreadID)
{
    uint destinationWidth;
    uint destinationHeight;
    destinationVelocity.GetDimensions(destinationWidth, destinationHeight);

    uint2 destinationPixel = dispatchThreadID.xy;

    if (any(destinationPixel >= uint2(destinationWidth, destinationHeight)))
        return;

    if (copyBaseLevel != 0u)
    {
        destinationVelocity[destinationPixel] = sourceVelocity.Load(int3(destinationPixel, 0));
        return;
    }

    //map the complete source footprint so the last row/column survives odd dimensions and one-pixel mip tails.
    uint2 sourceSize = uint2(sourceWidth, sourceHeight);
    uint2 destinationSize = uint2(destinationWidth, destinationHeight);
    uint2 sourceMinimum = destinationPixel * sourceSize / destinationSize;
    //under dynamic resolution the injector packs the source level's covered extent into reserved (width | height << 16,
    //zero = whole level); texels past it hold an older, larger view and must not win the foreground selection.
    uint2 coveredSize = sourceSize;
    if (reserved != 0u)
        coveredSize = clamp(uint2(reserved & 0xFFFFu, reserved >> 16), uint2(1u, 1u), sourceSize);
    uint2 sourceMaximum = min((destinationPixel + 1u) * sourceSize / destinationSize, coveredSize);
    sourceMinimum = min(sourceMinimum, coveredSize - 1u);
    sourceMaximum = max(sourceMaximum, sourceMinimum + 1u);
    float4 selectedVelocity = 0.0f;

    [loop]
    for (uint verticalPixel = sourceMinimum.y; verticalPixel < sourceMaximum.y; ++verticalPixel)
    {
        [loop]
        for (uint horizontalPixel = sourceMinimum.x; horizontalPixel < sourceMaximum.x; ++horizontalPixel)
        {
            float4 candidateVelocity = sourceVelocity.Load(int3(horizontalPixel, verticalPixel, 0));

            if (!all(isfinite(candidateVelocity)) || candidateVelocity.a <= 0.0f || candidateVelocity.z <= 0.0f || candidateVelocity.z > 1.0f)
                continue;

            //Rebirth uses reversed Z, so larger expected device depth represents the nearest valid surface.
            if (candidateVelocity.z > selectedVelocity.z || (candidateVelocity.z == selectedVelocity.z && candidateVelocity.a > selectedVelocity.a))
                selectedVelocity = candidateVelocity;
        }
    }

    //UV displacement is resolution independent; do not scale it when writing a smaller mip.
    destinationVelocity[destinationPixel] = selectedVelocity;
}
