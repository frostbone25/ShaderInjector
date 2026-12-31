//[NO CONFIG]
#define LOCAL_EXPOSURE_RENDER_PASS_AVAILABLE

//the glare streaks (RenderPass_145:Glare) are bound at t18.
//[NO CONFIG]
#define GLARE_RENDER_PASS_AVAILABLE

//the temporal auto-exposure history (RenderPass_100:ExposureHistory, written right after ReflectionEnvironment) is bound at t16
//as Previous: it stays readable in frames without ReflectionEnvironment (menus) and is a zero bootstrap before the first write.
//[NO CONFIG]
#define AUTO_EXPOSURE

#include "PixelShaderPass_PostProcessFinal.hlsl"
