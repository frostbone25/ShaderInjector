//LibraryAutoExposure.hlsl
//automatic exposure settings shared by the meter and the final exposure.
//this library owns the middle gray target, so the exposure meter (RenderPass_AutoExposure_Temporal.hlsl, which meters
//the sky as middle gray) and the final exposure (PixelShaderPass_PostProcessFinal.hlsl) always agree on what "neutral" is.
//it is included explicitly by those two shaders (not through ShaderIncludes.hlsl, so changing it only recompiles them).

#ifndef LIBRARY_AUTO_EXPOSURE
//[NO CONFIG]
#define LIBRARY_AUTO_EXPOSURE

//|||||||||||||||||||||||||||||||||| CONFIGURATION - AUTO EXPOSURE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - AUTO EXPOSURE ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION - AUTO EXPOSURE ||||||||||||||||||||||||||||||||||

//(AUTO_EXPOSURE) this is the middle gray value that the auto exposure will try to achieve, this is a standard value for middle gray

//(AUTO_EXPOSURE ONLY)
//this is the middle gray value (average brightness) that the auto exposure will try to achieve, 0.18 is the standard value for this
//HIGHER VALUES: brighter image
//LOWER VALUES: darker image
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.18
// [CONFIG CATEGORY]: Post Processing | Automatic Exposure
#define AUTO_EXPOSURE_MIDDLE_GRAY 0.2

#endif //LIBRARY_AUTO_EXPOSURE
