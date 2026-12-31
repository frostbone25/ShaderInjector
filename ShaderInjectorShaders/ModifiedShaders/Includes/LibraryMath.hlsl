//LibraryMath.hlsl

//include guard
#ifndef LIBRARY_MATH
//[NO CONFIG]
#define LIBRARY_MATH

//||||||||||||||||||||||||||||||| CONSTANTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONSTANTS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| CONSTANTS |||||||||||||||||||||||||||||||

static const float MATH_PI            = 3.14159265359;
static const float MATH_PI_TWO        = 6.28318530717;
static const float MATH_PI_FOUR       = 12.5663706144;
static const float MATH_PI_INV        = 0.31830988618;
static const float MATH_PI_INV2       = 0.1591549431;
static const float MATH_PI_INV4       = 0.0795775;
static const float MATH_MIN_ROUGHNESS = 0.04;

static const float MATH_FLT_EPSILON   = 1.192092896e-07; //smallest positive number
static const float MATH_FLT_MIN       = 1.175494351e-38; //minimum representable positive floating-point number
static const float MATH_FLT_MAX       = 3.402823466e+38; //maximum representable floating-point number

static const float MATH_UINT8_MAX_VALUE = 255.0f;
static const float MATH_UINT8_INV_MAX_VALUE = 1.0f / 255.0f;

static const float MATH_UINT16_MAX_VALUE = 65535.0f;
static const float MATH_UINT16_INV_MAX_VALUE = 1.0f / 65535.0f;

//||||||||||||||||||||||||||||||| MATH FUNCTIONS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| MATH FUNCTIONS |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| MATH FUNCTIONS |||||||||||||||||||||||||||||||

float Square(float value) { return value * value; }
float2 Square(float2 value) { return value * value; }

float Pow2(float v) { return v * v; }
float Pow4(float v) { float v2 = v * v; return v2 * v2; }
float Pow5(float v) { return Pow4(v) * v; }

float  PositivePow(float base, float power)   { return pow(abs(base), power); }
float3 PositivePow(float3 base, float3 power) { return pow(abs(base), power); }

float3 SafeNormalize(float3 v)
{
    return v * rsqrt(dot(v, v));
}

float3 DecodeUnitVector(float3 packedVector)
{
    return SafeNormalize(packedVector * 2.0f - 1.0f);
}

float FastACosPos(float inX)
{
    float x = abs(inX);
    float res = (0.0468878 * x + -0.203471) * x + 1.570796; // p(x)
    res *= sqrt(1.0 - x);

    return res;
}

float FastACos(float inX)
{
    float res = FastACosPos(inX);
    return (inX >= 0) ? res : MATH_PI - res; // Undo range reduction
}

float safeacos(const float x) 
{
    return acos(clamp(x, -1.0, 1.0));
}

uint BitFieldInsert(uint mask, uint src, uint dst)
{
    return (src & mask) | (dst & ~mask);
}

float CopySign(float x, float s, bool ignoreNegZero = true)
{
    if (ignoreNegZero)
    {
        return (s >= 0) ? abs(x) : -abs(x);
    }
    else
    {
        uint negZero = 0x80000000u;
        uint signBit = negZero & asuint(s);
        return asfloat(BitFieldInsert(negZero, signBit, asuint(x)));
    }
}

float FastSign(float s, bool ignoreNegZero = true)
{
    return CopySign(1.0, s, ignoreNegZero);
}

float3x3 GetLocalFrame(float3 localZ)
{
    float x = localZ.x;
    float y = localZ.y;
    float z = localZ.z;
    float sz = FastSign(z);
    float a = 1 / (sz + z);
    float ya = y * a;
    float b = x * ya;
    float c = x * sz;

    float3 localX = float3(c * x * a - 1, sz * b, c);
    float3 localY = float3(b, y * ya - sz, y);

    return float3x3(localX, localY, localZ);
}

float SignNotZero(float x)
{
    return (x > 0.0) ? 1.0 : ((x < 0.0) ? -1.0 : 0.0);
}

//||||||||||||||||||||||||||||||| LERP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| LERP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| LERP |||||||||||||||||||||||||||||||

float LerpHDR(float valueFrom, float valueTo, float transition)
{
    return exp2(lerp(log2(valueFrom), log2(valueTo), transition));
}

float3 LerpHDR(float3 valueFrom, float3 valueTo, float transition)
{
    return exp2(lerp(log2(valueFrom), log2(valueTo), transition));
}

float3 Lerp3(float3 startValue, float3 middleValue, float3 endValue, float  transition)
{
    float t = saturate(transition);

    const float oneThird = 1.0 / 2.0;
    const float twoThirds = 2.0 / 3.0;

    return lerp(startValue, lerp(middleValue, endValue, saturate((t - oneThird) / oneThird)), saturate(t / oneThird));
}

#endif //LIBRARY_MATH