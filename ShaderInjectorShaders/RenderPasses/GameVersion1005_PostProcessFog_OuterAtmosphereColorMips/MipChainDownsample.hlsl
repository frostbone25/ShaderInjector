Texture2D<float4> SourceSkyColor : register(t0, space0);

//the native mip generator supplies these four words and a one-level source view for each reduction draw.
cbuffer SkyColorMipConstants : register(b0, space0)
{
    uint copyBaseLevel;
    uint sourceWidth;
    uint sourceHeight;
    uint reserved;
};

float4 main(float4 pixelPosition : SV_Position) : SV_Target0
{
    uint2 destinationPixel = uint2(pixelPosition.xy);

    //keep mip zero identical to the original sky map, because the sky composite still uses its directional lookup.
    if (copyBaseLevel != 0u)
        return SourceSkyColor.Load(int3(destinationPixel, 0));

    uint2 sourceBasePixel = destinationPixel * 2u;
    uint2 maximumSourcePixel = uint2(sourceWidth, sourceHeight) - 1u;
    float4 averageSkyColor = float4(0.0, 0.0, 0.0, 0.0);

    //the fixed 128x128 map halves evenly down to 1x1, so repeated 2x2 means give the exact texel average.
    [unroll]
    for (uint verticalOffset = 0u; verticalOffset < 2u; verticalOffset++)
    {
        [unroll]
        for (uint horizontalOffset = 0u; horizontalOffset < 2u; horizontalOffset++)
        {
            uint2 sourcePixel = min(sourceBasePixel + uint2(horizontalOffset, verticalOffset), maximumSourcePixel);
            averageSkyColor += SourceSkyColor.Load(int3(sourcePixel, 0));
        }
    }

    return averageSkyColor * 0.25;
}
