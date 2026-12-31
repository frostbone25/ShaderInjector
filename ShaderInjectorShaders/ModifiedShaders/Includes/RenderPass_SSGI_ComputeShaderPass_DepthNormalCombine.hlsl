//RenderPass_SSGI_ComputeShaderPass_DepthNormalCombine.hlsl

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

//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| RESOURCES ||||||||||||||||||||||||||||||||||
//resources passed in to the shader

SamplerState View_SharedPointWrappedSampler     : register(s0);
SamplerState View_SharedPointClampedSampler     : register(s1);
SamplerState View_SharedBilinearWrappedSampler  : register(s2);
SamplerState View_SharedBilinearClampedSampler  : register(s3);
SamplerState View_SharedTrilinearClampedSampler : register(s4);

//TextureCube<float4> View_EnvironmentLightFallbackTexture : register(t0);

//Texture2D<float4> View_PreIntegratedGF          : register(t1);
//Texture2D<float4> View_ThinFilmTableTexture     : register(t2);
Texture2D<float4> GBufferATexture               : register(t3);
Texture2D<float4> GBufferBTexture               : register(t4);
Texture2D<float4> GBufferCTexture               : register(t5);
Texture2D<float4> GBufferDTexture               : register(t6);
Texture2D<float4> GBufferETexture               : register(t7);
Texture2D<float4> SceneDepthTexture             : register(t8);
//Texture2D<float4> ScreenSpaceReflectionsTexture : register(t9);
//Texture2D<float4> AmbientOcclusionTexture       : register(t10);
//Texture2D<float4> AmbiguousLightATexture        : register(t11);
//Texture2D<float4> AmbiguousLightBTexture        : register(t12);
//Texture2D<float4> EnvironmentIrradianceATexture : register(t13);
//Texture2D<float4> EnvironmentIrradianceBTexture : register(t14);

RWTexture2D<float4> OutTextureColor : register(u0);

//StructuredBuffer<FPrecomputedLightEnvironmentProbeBoundsInfo> PrecomputedLightProbeBoundsInfoSRVs[]    : register(t0, space20);
//StructuredBuffer<FPrecomputedLightEnvironmentProbe>           PrecomputedLightProbeSRVs[]              : register(t0, space5);
//StructuredBuffer<FPrecomputedLightEnvironmentProbeBound>      PrecomputedLightProbeBoundsSRVs[]        : register(t0, space7);
//StructuredBuffer<int>                                         PrecomputedLightProbeBoundsIndicesSRVs[] : register(t0, space8);
//TextureCubeArray<float4>                                      DistanceCubeArray[]                      : register(t0, space10);
//Buffer<float>                                                 OccluderTrianglesSRVs[]                  : register(t0, space11);
//Buffer<uint>                                                  OccluderIndicesSRVs[]                    : register(t0, space12);
//TextureCube<float4>                                           ReflectionCubemaps[]                     : register(t0, space1);

//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONSTANT BUFFERS ||||||||||||||||||||||||||||||||||
//game data passed in to the shader

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW_BINDING b1, space0

//[NO CONFIG]
#define FF7REBIRTH_CBUFFER_VIEW

#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| MAIN COMPUTE SHADER ||||||||||||||||||||||||||||||||||
//NOTE: DO NOT CHANGE THE FUNCTION NAME, otherwise we lose the entry point and can't use the shader!

[numthreads(8, 8, 1)]
void main(uint3 dispatchThreadID : SV_DispatchThreadID)
{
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

	OutTextureColor[dispatchThreadID.xy] = float4(
		//GBufferATexture.Load(uint3(dispatchThreadID.xy, 0)).rgb, //normal
		DecodeGBufferNormal(GBufferATexture.Load(uint3(dispatchThreadID.xy, 0)).rgb), //normal
		SceneDepthTexture.Load(uint3(dispatchThreadID.xy, 0)).r); //depth
		//DeviceDepthToWorldDepth(SceneDepthTexture.Load(uint3(dispatchThreadID.xy, 0)).r, View_InvDeviceZToWorldZTransform)); //depth
}
