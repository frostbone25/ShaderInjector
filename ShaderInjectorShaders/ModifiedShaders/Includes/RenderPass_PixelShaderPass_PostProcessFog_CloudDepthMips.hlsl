Texture2D<float> SourceDepth : register(t0, space0);

//the injector supplies this fixed mip-generator ABI, replacing the game's b0 during native mip draws.
cbuffer CloudDepthMipConstants : register(b0, space0)
{
    uint copyBaseLevel;
    uint sourceWidth;
    uint sourceHeight;
    uint reserved;
};

float main(float4 pixelPosition : SV_Position) : SV_Target0
{
    uint2 destinationPixel = uint2(pixelPosition.xy);

    if (copyBaseLevel != 0)
        return SourceDepth.Load(int3(destinationPixel, 0));

    uint2 sourceSize = uint2(sourceWidth, sourceHeight);
    uint2 destinationSize = max(sourceSize / 2u, uint2(1u, 1u));

    //cover the complete source footprint, including the trailing row or column when mip dimensions round down.
    uint2 sourceBegin = destinationPixel * sourceSize / destinationSize;
    uint2 sourceEnd = ((destinationPixel + 1u) * sourceSize + destinationSize - 1u) / destinationSize;
    float minimumDepth = 1.0;

    [loop]
    for (uint verticalPixel = sourceBegin.y; verticalPixel < sourceEnd.y; verticalPixel++)
    {
        [loop]
        for (uint horizontalPixel = sourceBegin.x; horizontalPixel < sourceEnd.x; horizontalPixel++)
            minimumDepth = min(minimumDepth, SourceDepth.Load(int3(horizontalPixel, verticalPixel, 0)));
    }

    //reverse-z sky is zero, so even one sky sample keeps the reduced footprint open for cloud tracing.
    return minimumDepth;
}
