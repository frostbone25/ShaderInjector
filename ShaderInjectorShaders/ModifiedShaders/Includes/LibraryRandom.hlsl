//LibraryRandom.hlsl

#ifndef LIBRARY_RANDOM
//[NO CONFIG]
#define LIBRARY_RANDOM

//||||||||||||||||||||||||||||||| WHITE NOISE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| WHITE NOISE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| WHITE NOISE |||||||||||||||||||||||||||||||
//reference - https://github.com/needle-mirror/com.unity.render-pipelines.core/blob/master/ShaderLibrary/Random.hlsl

uint JenkinsHash(uint x)
{
    x += (x << 10u);
    x ^= (x >>  6u);
    x += (x <<  3u);
    x ^= (x >> 11u);
    x += (x << 15u);
    return x;
}

uint JenkinsHash(uint2 v) { return JenkinsHash(v.x ^ JenkinsHash(v.y));   }
uint JenkinsHash(uint3 v) { return JenkinsHash(v.x ^ JenkinsHash(v.yz));  }
uint JenkinsHash(uint4 v) { return JenkinsHash(v.x ^ JenkinsHash(v.yzw)); }

float ConstructFloat(int m) 
{
    const int ieeeMantissa = 0x007FFFFF; // Binary FP32 mantissa bitmask
    const int ieeeOne      = 0x3F800000; // 1.0 in FP32 IEEE

    m &= ieeeMantissa;                   // Keep only mantissa bits (fractional part)
    m |= ieeeOne;                        // Add fractional part to 1.0

    float  f = asfloat(m);               // Range [1, 2)
    return f - 1;                        // Range [0, 1)
}

float ConstructFloat(uint m) { return ConstructFloat(asint(m)); }

float GenerateHashedRandomFloat(uint x)  { return ConstructFloat(JenkinsHash(x)); }
float GenerateHashedRandomFloat(uint2 v) { return ConstructFloat(JenkinsHash(v)); }
float GenerateHashedRandomFloat(uint3 v) { return ConstructFloat(JenkinsHash(v)); }
float GenerateHashedRandomFloat(uint4 v) { return ConstructFloat(JenkinsHash(v)); }

//||||||||||||||||||||||||||||||| INTERLEAVED GRADIENT NOISE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| INTERLEAVED GRADIENT NOISE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| INTERLEAVED GRADIENT NOISE |||||||||||||||||||||||||||||||

//more deteriministic than blue noise and generally cleaner
//rebirth has a ton of damn aliasing already
float InterleavedGradientNoise(float2 vector_uvInt, int frameIndex)
{
	const float3 magic = float3(0.06711056f, 0.00583715f, 52.9829189f);
	//const float2 frameMagicScale = float2(2.083f, 4.867f);
    //vector_uvInt += frameIndex * frameMagicScale;

    vector_uvInt += 5.588238f * (float)(frameIndex & 63);
    
	return frac(magic.z * frac(dot(vector_uvInt, magic.xy)));
}

//more deteriministic than blue noise and generally cleaner
//rebirth has a ton of damn aliasing already
float InterleavedGradientNoise(float2 vector_uvInt)
{
	const float3 magic = float3(0.06711056f, 0.00583715f, 52.9829189f);
	const float2 frameMagicScale = float2(2.083f, 4.867f);

	return frac(magic.z * frac(dot(vector_uvInt, magic.xy)));
}

//||||||||||||||||||||||||||||||| BLUE NOISE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| BLUE NOISE |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| BLUE NOISE |||||||||||||||||||||||||||||||

//128x128x64
float4 SpatiotemporalBlueNoise(Texture3D<float4> BlueNoiseVolumeTexture, int2 vector_uvInt, int frameIndex)
{
    //IMPORTANT NOTE: theoretically this should be set to the same amount of "samples" whatever TAA or temporal solution is using
    //as blending too much can lead to situations where in motion things can wind up looking "worse" and more noisy
    //by default in the DXIL code this was hardcoded to 8 samples (value 7)
    //however, considering that in this game the TAA/DLSS solutions applied are incredibly agressive and appear to blend many many frames
    //I found that utilizing the entire volumes slices ironically led to the cleanest looking results for this game in both still and in motion
    int frameSlice = frameIndex & 63;

    int2 blueNoiseXY = vector_uvInt & 127;

    return BlueNoiseVolumeTexture.Load(int4(blueNoiseXY, frameSlice, 0));
}

//128x128x64
float4 SpatiotemporalBlueNoise(Texture3D<float4> BlueNoiseVolumeTexture, int2 vector_uvInt)
{
    int2 blueNoiseXY = vector_uvInt & 127;

    return BlueNoiseVolumeTexture.Load(int4(blueNoiseXY, 0, 0));
}


#endif //LIBRARY_RANDOM