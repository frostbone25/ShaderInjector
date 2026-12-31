// Full-resolution, shared depth/normal prepass at the SSR graphics anchor.

//|||||||||||||||||||||||||||||||||| SSGI - PRE PASS - DEPTH NORMALS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - PRE PASS - DEPTH NORMALS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SSGI - PRE PASS - DEPTH NORMALS ||||||||||||||||||||||||||||||||||

//this is a simple custom render pre-pass step to reduce texture sampling pressure later in the SSGI pipeline
//the operations that involve GT-VBGI and even filtering/upsampling involves sampling gbuffer normals and depth texture
//combining depth/normals into one texture simplifies things and shrinks texture reads that we need to do, which is usually where performance bottlenecks lie
//later we also generate mips of this render target, using the appropriate mip levels when tracing the SSGI and filtering/upsampling to reduce aliasing improve stability (at the cost of potential artifacts)

//library includes
//NOTE: this is where we have various useful shader functions
#include "ShaderIncludes.hlsl"

Texture2D<float4> GBufferATexture : register(t1);
Texture2D<float4> SceneDepthTexture : register(t5);

struct FullscreenVertexOutput
{
    float4 position : SV_Position;
};

float4 main(FullscreenVertexOutput input) : SV_Target0
{
    int2 pixel = int2(input.position.xy);

    //return float4(GBufferATexture.Load(int3(pixel, 0)).rgb, SceneDepthTexture.Load(int3(pixel, 0)).r);

    //NOTE TO SELF: depth normals render target is configured as R16B16G16A16_FLOAT (16 bytes per pixel)
	//so there is no reason really to "pack" these render targets tightly
	//
	//FUTURE NOTE: we can save alot memory by packing depth normals into R8G8B8A8_UNORM (4 bytes per pixel)
	// - normals would become two channel octahedron packed xy
	// - depth would be knocked down to 16 bit precision
	//there shouldn't be any noticable quality loss at all, and this would save us memory... BUT!
	//we would trade ALU cost every time we sample depth normals, needing to unpack normal or depth, but we need to check renderdoc timings for the real bottlenecks

	//NOTE TO SELF 2:
	//the other route is if we stay in 16 half float land
	//technically, we can decode gbuffer normal and depth to be a format that we can already use
	//the beauty here is that this saves us ALU every time we need to sample normals/depth later in the pipelines

	return float4(
		//GBufferATexture.Load(int3(pixel.xy, 0)).rgb, //normal
		DecodeGBufferNormal(GBufferATexture.Load(int3(pixel, 0)).rgb), //normal
		SceneDepthTexture.Load(int3(pixel, 0)).r); //depth
}
