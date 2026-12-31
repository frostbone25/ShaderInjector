#ifndef LIBRARY_TONEMAP_RENODX_MATH
//[NO CONFIG]
#define LIBRARY_TONEMAP_RENODX_MATH

//source - https://github.com/clshortfuse/renodx/blob/main/src/shaders/math.hlsl
//Copyright (C) 2026 Carlos Lopez
//Modifications Copyright (C) 2026 Musa Haji (GitHub: mqhaji)
//SPDX-License-Identifier: MIT

float3 CopySign(float3 mag, float3 sgn) 
{
    return asfloat((asuint(sgn) & 0x80000000u) | (asuint(mag) & 0x7FFFFFFFu));
}

float3 Select(bool3 condition, float3 true_value, float3 false_value) 
{
    return select(condition, true_value, false_value);
}

float DivideSafe(float dividend, float divisor, float fallback) 
{
    return select(divisor == 0.f, fallback, dividend / divisor);
}

float Min(float x, float y) 
{
    return min(x, y);
}

float Min(float x, float y, float z) 
{
    return Min(x, Min(y, z));
}

float Min(float3 xyz) 
{
    return Min(xyz.x, xyz.y, xyz.z);
}

float Max(float x, float y) 
{
    return max(x, y);
}

float Max(float x, float y, float z) 
{
    return Max(x, Max(y, z));
}

float Max(float3 xyz) 
{
    return Max(xyz.x, xyz.y, xyz.z);
}

#ifdef __SLANG__
[__readNone]
#endif
float3x3 Invert3x3(float3x3 m) 
{
    float a = m[0][0], b = m[0][1], c = m[0][2];
    float d = m[1][0], e = m[1][1], f = m[1][2];
    float g = m[2][0], h = m[2][1], i = m[2][2];

    float A = (e * i - f * h);
    float B = -(d * i - f * g);
    float C = (d * h - e * g);
    float D = -(b * i - c * h);
    float E = (a * i - c * g);
    float F = -(a * h - b * g);
    float G = (b * f - c * e);
    float H = -(a * f - c * d);
    float I = (a * e - b * d);

    float det = a * A + b * B + c * C;
    float invDet = DivideSafe(1.0, det, 0.0);

    return float3x3(
        A, D, G,
        B, E, H,
        C, F, I)
        * invDet;
}

#endif  // LIBRARY_TONEMAP_RENODX_MATH