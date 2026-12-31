//ShaderIncludes.hlsl

//library includes
//NOTE: this needs to be declared at the top
#include "GlobalPreprocessorMacros.hlsl"

//generic
#include "LibraryBRDF.hlsl"
#include "LibraryColor.hlsl"
#include "LibraryDepthNormalReconstruction.hlsl"
#include "LibraryEnvironmentProjection.hlsl"
#include "LibraryMath.hlsl"
#include "LibraryMicroShadows.hlsl"
#include "LibraryNormalMapShadows.hlsl"
#include "LibraryProductionSky.hlsl"
#include "LibraryRandom.hlsl"
#include "LibraryRayIntersection.hlsl"
#include "LibraryScreenSpaceContactShadows.hlsl"
#include "LibrarySpaceConversions.hlsl"
#include "LibrarySphericalHarmonics.hlsl"
#include "LibraryOcclusion.hlsl"
#include "LibraryGTVBGI.hlsl" //after LibraryMath, LibraryRandom and LibrarySpaceConversions (uses MATH_PI, JenkinsHash, InterleavedGradientNoise, DeviceDepthToWorldDepth)
#include "LibraryTextureSampling.hlsl"
#include "LibraryTimeOfDay.hlsl"

#include "LibraryTonemap_RenoDX_Math.hlsl"
#include "LibraryTonemap_RenoDX_Color.hlsl"
#include "LibraryTonemap_AcesLUT_Fit.hlsl"
#include "LibraryTonemap_Psycho31.hlsl"
#include "LibraryTonemaps.hlsl"

#include "LibraryVolumeRendering.hlsl"
#include "LibraryVolumetricClouds.hlsl"

#include "LibrarySSGI.hlsl"

//game specific

//NOTE TO SELF: compilation errors doing this, this needs to be declared in the shader files where they are used
//the macros in here need to be declared within the shader that they are used, and then after those macros are declared, then you include
//#include "Library_FF7Rebirth_ConstantBuffers.hlsl"

#include "Library_FF7Rebirth_Fog.hlsl"
#include "Library_FF7Rebirth_GBuffer.hlsl"
#include "Library_FF7Rebirth_Lighting.hlsl"
#include "Library_FF7Rebirth_PrecomputedLightEnvironment.hlsl"
#include "Library_FF7Rebirth_Shading.hlsl"