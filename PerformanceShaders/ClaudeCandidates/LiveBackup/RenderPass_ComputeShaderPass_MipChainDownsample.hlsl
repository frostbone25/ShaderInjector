//RenderPass_ComputeShaderPass_MipChainDownsample.hlsl

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

//generates one destination level of the injector-owned mip texture.
//mip zero copies the game texture. 
//later levels use the filtering below.
Texture2D<float4> SourceTexture : register(t0);

RWTexture2D<float4> DestinationTexture : register(u0);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

cbuffer ShaderInjectorMipChainConstants : register(b0)
{
	uint CopyBaseLevel;
	uint SourceWidth;
	uint SourceHeight;

	//reserved, any structs/buffers should be 4 byte aligned
	uint Reserved;
};

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadId : SV_DispatchThreadID)
{
	uint destinationWidth;
	uint destinationHeight;
	DestinationTexture.GetDimensions(destinationWidth, destinationHeight);

	if (dispatchThreadId.x >= destinationWidth || dispatchThreadId.y >= destinationHeight)
		return;

	uint2 destinationPixel = dispatchThreadId.xy;
	
	//Mip Level 0
	if (CopyBaseLevel != 0)
	{
		DestinationTexture[destinationPixel] = SourceTexture.Load(int3(destinationPixel, 0));
		return;
	}

	//under dynamic resolution the injector packs the source level's covered extent into Reserved (width | height << 16,
	//zero = whole level). texels past it hold an older, larger view, so the footprint clamps inside the covered part.
	uint2 sourceExtent = uint2(max(SourceWidth, 1u), max(SourceHeight, 1u));
	if (Reserved != 0u)
		sourceExtent = clamp(uint2(Reserved & 0xFFFFu, Reserved >> 16), uint2(1u, 1u), sourceExtent);
	int2 maximumPixel = int2(sourceExtent) - 1;
	int2 sourceBase = int2(destinationPixel * 2u);
	int2 p00 = clamp(sourceBase, int2(0, 0), maximumPixel);
	int2 p10 = clamp(sourceBase + int2(1, 0), int2(0, 0), maximumPixel);
	int2 p01 = clamp(sourceBase + int2(0, 1), int2(0, 0), maximumPixel);
	int2 p11 = clamp(sourceBase + int2(1, 1), int2(0, 0), maximumPixel);

	DestinationTexture[destinationPixel] = (
		SourceTexture.Load(int3(p00, 0)) +
		SourceTexture.Load(int3(p10, 0)) +
		SourceTexture.Load(int3(p01, 0)) +
		SourceTexture.Load(int3(p11, 0))) * 0.25;
}