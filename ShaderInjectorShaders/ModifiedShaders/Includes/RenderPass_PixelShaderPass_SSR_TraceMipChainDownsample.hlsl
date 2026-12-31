//RenderPass_PixelShaderPass_SSR_TraceMipChainDownsample.hlsl


//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState LinearClampSampler : register(s0);

//generates one destination level of the injector-owned mip texture.
//mip zero copies the game texture. 
//later levels use the editable 2x2 filter below.
Texture2D<float4> SourceTexture : register(t0);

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

//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| STRUCTS ||||||||||||||||||||||||||||||||||

struct FullscreenVertexOutput
{
	float4 position : SV_Position;
	float2 uv : TEXCOORD0;
};

//||||||||||||||||||||||||||||| TEXTURE SAMPLES |||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||| TEXTURE SAMPLES |||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||| TEXTURE SAMPLES |||||||||||||||||||||||||||||

//under dynamic resolution the injector packs the source level's covered extent into Reserved (width | height << 16,
//zero = whole level). texels past it hold an older, larger view, so taps clamp inside the covered part.
static float2 ActiveSourceUVMaximum = 1.0f;

void ResolveActiveSourceUVMaximum()
{
	if (Reserved == 0u)
		return;

	float2 sourceSize = float2(max(SourceWidth, 1u), max(SourceHeight, 1u));
	float2 coveredSize = clamp(float2(Reserved & 0xFFFFu, Reserved >> 16), 1.0f, sourceSize);
	ActiveSourceUVMaximum = (coveredSize - 0.5f) / sourceSize;
}

float4 ColorSample(float2 vector_uv)
{
	vector_uv = min(vector_uv, ActiveSourceUVMaximum);
	return SourceTexture.SampleLevel(LinearClampSampler, vector_uv, 0.0);
}

//||||||||||||||||||||||||||||| DOWNSAMPLE AVERAGE |||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||| DOWNSAMPLE AVERAGE |||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||| DOWNSAMPLE AVERAGE |||||||||||||||||||||||||||||

float4 Downsample_Average2x2(float2 vector_uv, float2 texelSize)
{
    float4 color = ColorSample(vector_uv + float2(texelSize.x, 0)) +
    ColorSample(vector_uv - float2(texelSize.x, 0)) +
    ColorSample(vector_uv + float2(0, texelSize.y)) +
    ColorSample(vector_uv - float2(0, texelSize.y));
    return color * 0.25f;
}

//||||||||||||||||||||||||||||| DOWNSAMPLE KAWASE |||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||| DOWNSAMPLE KAWASE |||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||| DOWNSAMPLE KAWASE |||||||||||||||||||||||||||||

float4 Downsample_Kawase2x2(float2 vector_uv, float2 texelSize)
{
    //dual kawase downsample: sample center + 4 diagonal corners
	float2 halfTexelSize = texelSize * 0.5;

	//sample center with 4x weight
    float4 color = ColorSample(vector_uv) * 4.0f;
	
	//sample 4 diagonal corners with 1x weight each
	color += ColorSample(vector_uv + float2(-halfTexelSize.x, -halfTexelSize.y)); //bottom-left
	color += ColorSample(vector_uv + float2( halfTexelSize.x, -halfTexelSize.y)); //bottom-right
	color += ColorSample(vector_uv + float2(-halfTexelSize.x,  halfTexelSize.y)); //top-left
	color += ColorSample(vector_uv + float2( halfTexelSize.x,  halfTexelSize.y)); //top-right
	
	//normalize by total weight 8
	//return color / 8.0;
    return color * 0.125;
}

//||||||||||||||||||||||||||||| DOWNSAMPLE BOX 13 TAP |||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||| DOWNSAMPLE BOX 13 TAP |||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||| DOWNSAMPLE BOX 13 TAP |||||||||||||||||||||||||||||
// Better, temporally stable box filtering
// [Jimenez14] http://goo.gl/eomGso
// . . . . . . .
// . A . B . C .
// . . D . E . .
// . F . G . H .
// . . I . J . .
// . K . L . M .
// . . . . . . .
half4 Downsample_Box13Tap(float2 vector_uv, float2 texelSize)
{
    half4 A = ColorSample(vector_uv + texelSize * float2(-1.0, -1.0));
    half4 B = ColorSample(vector_uv + texelSize * float2(0.0, -1.0));
    half4 C = ColorSample(vector_uv + texelSize * float2(1.0, -1.0));
    half4 D = ColorSample(vector_uv + texelSize * float2(-0.5, -0.5));
    half4 E = ColorSample(vector_uv + texelSize * float2(0.5, -0.5));
    half4 F = ColorSample(vector_uv + texelSize * float2(-1.0, 0.0));
    half4 G = ColorSample(vector_uv);
    half4 H = ColorSample(vector_uv + texelSize * float2(1.0, 0.0));
    half4 I = ColorSample(vector_uv + texelSize * float2(-0.5, 0.5));
    half4 J = ColorSample(vector_uv + texelSize * float2(0.5, 0.5));
    half4 K = ColorSample(vector_uv + texelSize * float2(-1.0, 1.0));
    half4 L = ColorSample(vector_uv + texelSize * float2(0.0, 1.0));
    half4 M = ColorSample(vector_uv + texelSize * float2(1.0, 1.0));

    //half2 div = (1.0 / 4.0) * half2(0.5, 0.125);
	half2 div = 0.25 * half2(0.5, 0.125);

    half4 o = (D + E + I + J) * div.x;
    o += (A + B + G + F) * div.y;
    o+= (B + C + H + G) * div.y;
    o+= (F + G + L + K) * div.y;
    o+= (G + H + M + L) * div.y;

    return o;
}

//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN PIXEL SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

float4 main(FullscreenVertexOutput input) : SV_Target0
{
	//mip level 0 (copy)
	if (CopyBaseLevel != 0)
		return SourceTexture.SampleLevel(LinearClampSampler, input.uv, 0.0);

	//progressive mip levels...
	ResolveActiveSourceUVMaximum();

	float2 texelSize = rcp(float2(max(SourceWidth, 1u), max(SourceHeight, 1u)));

	//float4 finalColor = Downsample_Average2x2(input.uv, texelSize);
	//float4 finalColor = Downsample_Kawase2x2(input.uv, texelSize);
	float4 finalColor = Downsample_Box13Tap(input.uv, texelSize);

	//if (CopyBaseLevel == 1)
	{
		//float centerWeight = Vignette(input.uv, 0.2f, 0.35f); 
		//return saturate(finalColor * centerWeight * 2);
	}
	//else
	{
		return finalColor;
	}
}