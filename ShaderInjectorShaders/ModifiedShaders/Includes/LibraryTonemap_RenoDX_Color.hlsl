#ifndef LIBRARY_TONEMAP_RENODX_COLOR
//[NO CONFIG]
#define LIBRARY_TONEMAP_RENODX_COLOR

//source - https://github.com/clshortfuse/renodx/blob/main/src/shaders/color.hlsl
//Copyright (C) 2026 Carlos Lopez
//Modifications Copyright (C) 2026 Musa Haji (GitHub: mqhaji)
//SPDX-License-Identifier: MIT

static const float3x3 BT709_TO_XYZ_MAT = float3x3(
    0.4123907993f, 0.3575843394f, 0.1804807884f,
    0.2126390059f, 0.7151686788f, 0.0721923154f,
    0.0193308187f, 0.1191947798f, 0.9505321522f);

static const float3x3 XYZ_TO_BT709_MAT = float3x3(
    3.2409699419f, -1.5373831776f, -0.4986107603f,
    -0.9692436363f, 1.8759675015f, 0.0415550574f,
    0.0556300797f, -0.2039769589f, 1.0569715142f);

static const float3x3 BT2020_TO_XYZ_MAT = float3x3(
    0.6369580483f, 0.1446169036f, 0.1688809752f,
    0.2627002120f, 0.6779980715f, 0.0593017165f,
    0.0000000000f, 0.0280726930f, 1.0609850577f);

static const float3x3 XYZ_TO_BT2020_MAT = float3x3(
    1.7166511880f, -0.3556707838f, -0.2533662814f,
    -0.6666843518f, 1.6164812366f, 0.0157685458f,
    0.0176398574f, -0.0427706133f, 0.9421031212f);

static const float3x3 AP1_TO_XYZ_MAT = float3x3(
    0.6624541811f, 0.1340042065f, 0.1561876870f,
    0.2722287168f, 0.6740817658f, 0.0536895174f,
    -0.0055746495f, 0.0040607335f, 1.0103391003f);

static const float3x3 STOCKMAN_CVRL_XYZ_TO_LMS_2DEG_FIT = float3x3(
    0.2670502842655792, 0.8471990148492798, -0.03470416612462053,
    -0.38706882411220156, 1.165429935890458, 0.10302286696614202,
    0.026727793989083093, -0.02729131667566509, 0.5333267257603284);

static const float3x3 STOCKMAN_CVRL_LMS_TO_XYZ_2DEG_FIT = Invert3x3(STOCKMAN_CVRL_XYZ_TO_LMS_2DEG_FIT);

static const float3x3 STOCKMAN_SHARP_LMS_TO_XFYFZF_MAT = float3x3(
    1.94735469f, -1.41445123f, 0.36476327f,
    0.68990272f, +0.34832189f, 0.00000000f,
    0.00000000f, +0.00000000f, 1.93485343f);

static const float3x3 XYZ_TO_DISPLAYP3_MAT = float3x3(
    2.4934969119f, -0.9313836179f, -0.4027107845f,
    -0.8294889696f, 1.7626640603f, 0.0236246858f,
    0.0358458302f, -0.0761723893f, 0.9568845240);

static const float3x3 D60_TO_D65_MAT = float3x3(
    0.987223982f, -0.00611322838f, 0.0159532874f,
    -0.00759837171f, 1.00186145f, 0.00533003592f,
    0.00307257706f, -0.00509596150f, 1.08168065f);

static const float3x3 BT709_TO_AP1_MAT = float3x3(
    0.6130974024, 0.3395231462, 0.0473794514,
    0.0701937225, 0.9163538791, 0.0134523985,
    0.0206155929, 0.1095697729, 0.8698146342);

static const float3x3 BT709_TO_BT2020_MAT = mul(XYZ_TO_BT2020_MAT, BT709_TO_XYZ_MAT);

namespace xfyfzf 
{
    namespace from 
    {
        float3 LMS(float3 lms) 
        {
            return mul(STOCKMAN_SHARP_LMS_TO_XFYFZF_MAT, lms);
        }
    }  // namespace from
}  // namespace xfyfzf

namespace yf 
{
    namespace from 
    {
        float LMS(float3 lms) 
        {
            return xfyfzf::from::LMS(lms).y;
        }
    }  // namespace from
}  // namespace yf

#endif  // LIBRARY_TONEMAP_RENODX_COLOR