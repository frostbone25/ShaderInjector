#ifndef SRC_GAMES_FF7_REBIRTH_ACES_LUT_TONEMAP_FIT_HLSLI_
//[NO CONFIG]
#define SRC_GAMES_FF7_REBIRTH_ACES_LUT_TONEMAP_FIT_HLSLI_

// Analytic fit of the game's neutral ACES LUT transform, not its recovered authoring coefficients.
// Forward: scene BT.709 -> AP1 + 0.96 saturation -> fitted tone curve -> display BT.2020 nits.
// Inverse: remove those fitted stages from LUT output to estimate pre-tonemap scene BT.709.
// Scene units match the renderer: PQEncode(scene_bt709, 100.f) addresses the game's LUT.
// No extra input exposure, user diffuse-white scaling, or replacement tonemapper belongs in this fit.
// The inverse preserves signed BT.709 but cannot restore clipping or guarantee regional-grade separation.

namespace renodx_custom 
{
  namespace aces_lut_tonemap_fit 
  {
    namespace detail 
    {
      // Internal curve inputs use absolute nits; public scene inputs/outputs use renderer units.
      static const float SCENE_INPUT_NITS_PER_UNIT = 100.f;

      // Fixed color transforms. Desaturation is already folded into the input matrix; do not apply it twice.
      static const float3x3 BT709_TO_DESATURATED_AP1 = 
      {
        0.59727823459468787f, 0.35457132383515438f, 0.04821768053736683f,
        0.076013066221710571f, 0.90832209198414438f, 0.015657987861081114f,
        0.02840853947172646f, 0.13382431382313725f, 0.83756850106129088f
      };

      static const float3x3 AP1_TO_BT709 = 
      {
        1.7050515413284302f, -0.62179058790206909f, -0.083258479833602905f,
        -0.13025718927383423f, 1.1408027410507202f, -0.010548528283834457f,
        -0.024003278464078903f, -0.12896876037120819f, 1.1529718637466431f
      };

      static const float3x3 BT709_TO_BT2020 = 
      {
        0.62740391492843628f, 0.32928299903869629f, 0.043313100934028625f,
        0.069097302854061127f, 0.91954058408737183f, 0.011362300254404545f,
        0.016391400247812271f, 0.088013298809528351f, 0.89559531211853027f
      };

      // Inverse of BT709_TO_BT2020 * AP1_TO_BT709, folded offline.
      static const float3x3 DISPLAY_BT2020_TO_CURVE_AP1 = 
      {
        0.9748948659862477f, 0.019598885970034414f, 0.0055057321208834996f,
        0.002180219163087721f, 0.9955369899093329f, 0.0022851607716719274f,
        0.004797308741713887f, 0.024532015422295658f, 0.9706710877595698f
      };

      // Inverse of BT709_TO_DESATURATED_AP1: undo saturation, then convert AP1 -> BT.709 once.
      static const float3x3 DESATURATED_AP1_TO_BT709 = 
      {
        1.7644826561776943f, -0.6756762093790505f, -0.08894738884094018f,
        -0.1470342905741864f, 1.160275801759208f, -0.0132262996453071f,
        -0.03635477229869021f, -0.16246807106444341f, 1.1990623627902592f
      };

      // Quadratic B-spline controls in log10 nits: 64 intervals per half, all 66 controls active.
      // The two halves and their tangent extensions are C1 in exact arithmetic.
      static const float TONE_CURVE_LOW[66] = 
      {
        -9.1697186701335642f, -9.0497685064563136f, -8.9509790398012363f,
        -8.8521895731461608f, -8.7534456079168503f, -8.6544718500283118f,
        -8.5509314875240037f, -8.444221878074357f, -8.3347892155416652f,
        -8.2234433125516677f, -8.1107449834824141f, -7.9970850763122323f,
        -7.8825079177973745f, -7.7666183845688179f, -7.6483704612432284f,
        -7.5256539825475857f, -7.3960340641296165f, -7.2565527497864233f,
        -7.1628611581688348f, -7.0607943938981643f, -6.9538453438367789f,
        -6.8462156554810774f, -6.7400358976517962f, -6.635788246478632f,
        -6.5334765803610617f, -6.43231672503331f, -6.3310003130125478f,
        -6.2316947075977449f, -6.1359265331745432f, -6.03857848223607f,
        -5.941454044270019f, -5.8471294992897169f, -5.7555457512154042f,
        -5.6620783885314774f, -5.5720419339195129f, -5.4832006238060682f,
        -5.3941078417327279f, -5.3123595893114262f, -5.2195059196496816f,
        -5.1391648952634581f, -5.056847489312819f, -4.9737690975209947f,
        -4.8921512181115769f, -4.8087551045672949f, -4.7296726600504897f,
        -4.6485660048011415f, -4.565677479838179f, -4.4940920011518344f,
        -4.4046267300139217f, -4.3375302128806332f, -4.2432280049771656f,
        -4.186198237687127f, -3.9788914543981897f, -3.751468347895885f,
        -3.5739330257479631f, -3.3998414289026386f, -3.2534499559688981f,
        -3.1249983744917231f, -2.9848007752523875f, -2.8691111794498747f,
        -2.6494896511561721f, -2.4467277882593703f, -2.2643410066619363f,
        -2.1004511323879909f, -1.9333517111260783f, -1.6560276342282374f
      };

      static const float TONE_CURVE_HIGH[66] = 
      {
        -1.9047750275164304f, -1.6846043178378856f, -1.4940403395954516f,
        -1.3116264252215064f, -1.1524698214724536f, -0.97192965888287208f,
        -0.75128787169581035f, -0.56283658470113163f, -0.38227327171647296f,
        -0.21219067785836254f, -0.044451514479584821f, 0.1148566395589698f,
        0.26731911571221867f, 0.41671758850495377f, 0.5607346089690094f,
        0.70254486164082453f, 0.83839347601573122f, 0.96981122757584837f,
        1.0971917205151576f, 1.2083634178636669f, 1.3153420259970963f,
        1.4195770610607616f, 1.516440328058916f, 1.6138151206360365f,
        1.7052426644969769f, 1.7970755006117398f, 1.8826084536795473f,
        1.9655080925261885f, 2.0442537462651549f, 2.1192170155265568f,
        2.1921518398345534f, 2.2597884157398815f, 2.3255604507468819f,
        2.3872621951808806f, 2.4466866654282424f, 2.5025291388489328f,
        2.5544573044170016f, 2.6012963970847744f, 2.6440517613019763f,
        2.6824734680599271f, 2.7171727452846373f, 2.7483291410252373f,
        2.7762056384710445f, 2.8016781373914457f, 2.8249568585138061f,
        2.8466995587860566f, 2.8665708637192449f, 2.8849491710193527f,
        2.9017215484098093f, 2.9170091538186624f, 2.9309276081624773f,
        2.9432702948938037f, 2.9543521270935158f, 2.9638553296080148f,
        2.9724592819566857f, 2.9795590926197457f, 2.9857598355852937f,
        2.9906410352711008f, 2.9948317967092883f, 2.9976738349632028f,
        3.0003022927880538f, 3.0022435624126622f, 3.0045007579322398f,
        3.0059335931100479f, 3.0071380565144787f, 3.0193571362877938f
      };

      float EvaluateQuadraticSpline(float a, float b, float c, float t) 
      {
        return ((.5f * a - b + .5f * c) * t + b - a) * t + .5f * (a + b);
      }

      // log10 desaturated AP1 input nits -> log10 curve-output nits, before output color conversion.
      float EvaluateToneCurveLog10(float x) 
      {
        if (x <= -6.1890296337402866f) 
        {
          return -9.10974358829494f + 1.3481585693922093f * (x - (-6.1890296337402866f));
        }

        if (x >= 4.0260275046420775f) 
        {
          return 3.0132475964011363f + 0.17298429088308676f * (x - 4.0260275046420775f);
        }

        if (x < -0.49473621037468057f) 
        {
          float k = 64.f * (x - (-6.1890296337402866f)) / 5.6942934233656057f;
          uint j = min((uint)floor(k), 63u);
          return EvaluateQuadraticSpline(TONE_CURVE_LOW[j], TONE_CURVE_LOW[j + 1], TONE_CURVE_LOW[j + 2], k - j);
        }

        float k = 64.f * (x - (-0.49473621037468057f)) / 4.5207637150167583f;
        uint j = min((uint)floor(k), 63u);

        return EvaluateQuadraticSpline(TONE_CURVE_HIGH[j], TONE_CURVE_HIGH[j + 1], TONE_CURVE_HIGH[j + 2], k - j);
      }

      // Fixed scalar inverse. Constant indices let the compiler fold every boundary and polynomial.
      // Each scalar follows six binary decisions in its half; all leaves share one quadratic solve.
      #define FF7_ACES_LUT_INVERSE_LEAF(C, J)                                                                                         \
        {                                                                                                                            \
          twice_inv_b = 2.f / (C[(J) + 1u] - C[J]);                                                                                  \
          discriminant_scale = (2.f * C[J] - 4.f * C[(J) + 1u] + 2.f * C[(J) + 2u]) / ((C[(J) + 1u] - C[J]) * (C[(J) + 1u] - C[J])); \
          base_y = 0.5f * (C[J] + C[(J) + 1u]);                                                                                      \
          segment_origin = input_origin + (float)(J) * input_step;                                                                   \
        }
      #define FF7_ACES_LUT_INVERSE_2(C, J)             \
        [branch]                                      \
        if (y < 0.5f * (C[(J) + 1u] + C[(J) + 2u])) { \
          FF7_ACES_LUT_INVERSE_LEAF(C, J)             \
        } else {                                      \
          FF7_ACES_LUT_INVERSE_LEAF(C, (J) + 1u)       \
        }
      #define FF7_ACES_LUT_INVERSE_4(C, J)             \
        [branch]                                      \
        if (y < 0.5f * (C[(J) + 2u] + C[(J) + 3u])) { \
          FF7_ACES_LUT_INVERSE_2(C, J)                \
        } else {                                      \
          FF7_ACES_LUT_INVERSE_2(C, (J) + 2u)         \
        }
      #define FF7_ACES_LUT_INVERSE_8(C, J)             \
        [branch]                                      \
        if (y < 0.5f * (C[(J) + 4u] + C[(J) + 5u])) { \
          FF7_ACES_LUT_INVERSE_4(C, J)                \
        } else {                                      \
          FF7_ACES_LUT_INVERSE_4(C, (J) + 4u)         \
        }
      #define FF7_ACES_LUT_INVERSE_16(C, J)            \
        [branch]                                      \
        if (y < 0.5f * (C[(J) + 8u] + C[(J) + 9u])) { \
          FF7_ACES_LUT_INVERSE_8(C, J)                \
        } else {                                      \
          FF7_ACES_LUT_INVERSE_8(C, (J) + 8u)         \
        }
      #define FF7_ACES_LUT_INVERSE_32(C, J)              \
        [branch]                                        \
        if (y < 0.5f * (C[(J) + 16u] + C[(J) + 17u])) { \
          FF7_ACES_LUT_INVERSE_16(C, J)                 \
        } else {                                        \
          FF7_ACES_LUT_INVERSE_16(C, (J) + 16u)          \
        }
      #define FF7_ACES_LUT_INVERSE_64(C, J)              \
        [branch]                                        \
        if (y < 0.5f * (C[(J) + 32u] + C[(J) + 33u])) { \
          FF7_ACES_LUT_INVERSE_32(C, J)                 \
        } else {                                        \
          FF7_ACES_LUT_INVERSE_32(C, (J) + 32u)          \
        }

      // log10 AP1 curve-output nits -> log10 AP1 curve-input nits. Does not invert output clamps.
      float InvertToneCurveLog10(float y) 
      {
        if (y <= -9.10974358829494f) 
        {
          return -6.1890296337402866f + (y - (-9.10974358829494f)) * (1.f / 1.3481585693922093f);
        }

        if (y >= 3.0132475964011363f) 
        {
          return 4.0260275046420775f + (y - 3.0132475964011363f) * (1.f / 0.17298429088308676f);
        }

        float twice_inv_b, discriminant_scale, base_y, input_origin, input_step, segment_origin;

        [branch]
        if (y < 0.5f * (TONE_CURVE_LOW[64] + TONE_CURVE_LOW[65])) 
        {
          input_origin = -6.1890296337402866f;
          input_step = 5.6942934233656057f / 64.f;
          FF7_ACES_LUT_INVERSE_64(TONE_CURVE_LOW, 0u)
        } 
        else 
        {
          input_origin = -0.49473621037468057f;
          input_step = 4.5207637150167583f / 64.f;
          FF7_ACES_LUT_INVERSE_64(TONE_CURVE_HIGH, 0u)
        }

        float delta_y = y - base_y;

        // Rationalized root: no cancellation as the quadratic term tends to zero.
        // The fixed curve's normalized discriminant stays above 0.3657.
        float t = saturate((twice_inv_b * delta_y) / (1.f + sqrt(1.f + discriminant_scale * delta_y)));

        return segment_origin + t * input_step;
      }

      // Positive linear curve-output nits -> linear AP1 input nits. Same floor as the forward fit.
      float InvertToneCurveNits(float curve_nits) 
      {
        if (curve_nits <= 0.f)
          return 0.f;

        return pow(10.f, InvertToneCurveLog10(log10(max(curve_nits, 1e-30f))));
      }

      // Deliberately scalar per channel: no vector search, luminance substitution, or coupled root solve.
      float3 InvertToneCurveNits(float3 curve_nits) 
      {
        return float3(InvertToneCurveNits(curve_nits.r),
                      InvertToneCurveNits(curve_nits.g),
                      InvertToneCurveNits(curve_nits.b));
      }

      #undef FF7_ACES_LUT_INVERSE_64
      #undef FF7_ACES_LUT_INVERSE_32
      #undef FF7_ACES_LUT_INVERSE_16
      #undef FF7_ACES_LUT_INVERSE_8
      #undef FF7_ACES_LUT_INVERSE_4
      #undef FF7_ACES_LUT_INVERSE_2
      #undef FF7_ACES_LUT_INVERSE_LEAF
      // End fixed scalar inverse.

      // ST2084 PQ -> absolute nits, retaining the original fit's denominator protection.
      float3 DecodePQToNits(float3 q) 
      {
        float3 p = pow(max(q, 0.f), 32.f / 2523.f);
        return 10000.f * pow(max(p - 3424.f / 4096.f, 0.f) / max(2413.f / 128.f - (2392.f / 128.f) * p, 1e-20f), 16384.f / 2610.f);
      }

      }  // namespace detail

      // Linear scene BT.709 in renderer units -> fitted display BT.2020 in absolute nits, NOT PQ.
      // Caller controls any input clipping. Output retains the fit's original BT.2020 [0, 10000] clamp.
      float3 SceneBT709ToDisplayNits(float3 scene_bt709) 
      {
        float3 log_ap1_nits = log10(max(mul(detail::BT709_TO_DESATURATED_AP1, scene_bt709 * detail::SCENE_INPUT_NITS_PER_UNIT), 1e-30f));
        float3 log_curve_nits = float3(
            detail::EvaluateToneCurveLog10(log_ap1_nits.r),
            detail::EvaluateToneCurveLog10(log_ap1_nits.g),
            detail::EvaluateToneCurveLog10(log_ap1_nits.b));
        float3 curve_nits = pow(10.f, clamp(log_curve_nits, -40.f, 10.f));

        // Optional post-curve saturation remains disabled; input desaturation is already in the matrix.
        //   curve_nits = lerp(dot(curve_nits, float3(0.2722287168f, 0.6740817658f,
        //   0.0536895174f)).xxx, curve_nits, 0.96f);
        float3 display_bt709_nits = mul(detail::AP1_TO_BT709, curve_nits);

        // No lower BT.709 clamp: preserve the current fit's signed intermediate behavior.
        //   display_bt709_nits = max(0, display_bt709_nits);
        return clamp(mul(detail::BT709_TO_BT2020, display_bt709_nits), 0.f, 10000.f);
      }

      // Linear display BT.2020 in absolute nits -> estimated pre-tonemap scene BT.709 in renderer units.
      // Removes the fitted tone curve and input desaturation once; preserves signed recovered channels.
      // Scene here means estimated pre-baseline renderer values, not guaranteed recovery of the original grade.
      float3 EstimateSceneBT709FromNits(float3 display_bt2020_nits) 
      {
        float3 curve_nits = mul(detail::DISPLAY_BT2020_TO_CURVE_AP1, display_bt2020_nits);

        return mul(detail::DESATURATED_AP1_TO_BT709, detail::InvertToneCurveNits(curve_nits)) / detail::SCENE_INPUT_NITS_PER_UNIT;
      }

      // The game's BT.2020 PQ LUT output -> estimated pre-tonemap scene BT.709 in renderer units.
      // Does not sample the LUT, apply exposure, or divide by diffuse white. Clipping remains irreversible.
      float3 EstimateSceneBT709FromPQ(float3 lut_output_bt2020_pq) 
      {
        return EstimateSceneBT709FromNits(detail::DecodePQToNits(lut_output_bt2020_pq));
      }
  }  // namespace aces_lut_tonemap_fit
}  // namespace renodx_custom

#endif  // SRC_GAMES_FF7_REBIRTH_ACES_LUT_TONEMAP_FIT_HLSLI_