#ifndef LIBRARY_PRE_PASS_VELOCITY
//[NO CONFIG]
#define LIBRARY_PRE_PASS_VELOCITY

//include after ShaderIncludes.hlsl so the shared dimension and scene-UV helpers are available.
float4 LoadPrePassVelocity(Texture2D<float4> velocityTexture, float2 sceneUV, uint2 effectSize)
{
    uint fullWidth;
    uint fullHeight;
    uint mipCount;
    velocityTexture.GetDimensions(0u, fullWidth, fullHeight, mipCount);

    //use actual dimensions so odd-sized targets and later resolution changes select the nearest available mip.
    uint mipLevel = 0u;
    uint mipWidth = fullWidth;
    uint mipHeight = fullHeight;

    if (any(uint2(fullWidth, fullHeight) != effectSize))
    {
        mipLevel = FindClosestMip(uint2(fullWidth, fullHeight), mipCount, effectSize);
        velocityTexture.GetDimensions(mipLevel, mipWidth, mipHeight, mipCount);
    }

    uint2 velocityPixel = SceneUVToTexturePixel(sceneUV, uint2(mipWidth, mipHeight));

    //a point load preserves the selected sample's motion, expected depth and confidence as one payload.
    return velocityTexture.Load(int3(velocityPixel, mipLevel));
}

#endif
