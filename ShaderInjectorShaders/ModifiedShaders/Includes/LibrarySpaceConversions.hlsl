//LibrarySpaceConversions.hlsl

//include guard
#ifndef LIBRARY_SPACE_CONVERSIONS
//[NO CONFIG]
#define LIBRARY_SPACE_CONVERSIONS

int2 GetScreenUVInt(
    float2 vector_normalizedScreenUV, 
    float4 View_BufferSizeAndInvSize)
{
    return int2(vector_normalizedScreenUV * View_BufferSizeAndInvSize.xy);
}

float2 ResolveScreenUV(
    float4 screenVector,
    float4 View_ScreenPositionScaleBias)
{
    float2 projectionUV = screenVector.xy / screenVector.w;
    return projectionUV * View_ScreenPositionScaleBias.xy + View_ScreenPositionScaleBias.wz;
}

//View_ScreenPositionScaleBias maps clip NDC into buffer UV.
//it's bias is stored in .wz for this shader permutation (not .zw).
//using the inverse of that exact mapping keeps reconstruction valid when the view occupies only a portion of the render buffer, including dynamic resolution and odd sizes.
float2 BufferUVToNDC(
    float2 bufferUV,
    float4 View_ScreenPositionScaleBias)
{
    return (bufferUV - View_ScreenPositionScaleBias.wz) / View_ScreenPositionScaleBias.xy;
}

float2 OutputPixelToViewUV(float2 OutputPixel, uint2 OutputSize)
{
    return OutputPixel / float2(OutputSize);
}

float2 ViewLocalUVToSceneUV(
    float2 viewLocalUV,
    float4 View_ViewRectMin,
    float4 View_ViewSizeAndInvSize,
    float4 View_BufferSizeAndInvSize)
{
    float2 scenePixel = View_ViewRectMin.xy + viewLocalUV * View_ViewSizeAndInvSize.xy;
    return scenePixel * View_BufferSizeAndInvSize.zw;
}

float2 SceneUVToViewLocalUV(
    float2 sceneUV,
    float4 View_ViewRectMin,
    float4 View_ViewSizeAndInvSize,
    float4 View_BufferSizeAndInvSize)
{
    float2 scenePixel = sceneUV * View_BufferSizeAndInvSize.xy;
    return (scenePixel - View_ViewRectMin.xy) * View_ViewSizeAndInvSize.zw;
}

uint2 SceneUVToTexturePixel(
    float2 sceneUV, 
    uint2 textureSize)
{
    return min((uint2)(saturate(sceneUV) * (float2)textureSize), max(textureSize, uint2(1u, 1u)) - 1u);
}

//convert normalized coordinates within this view to Unreal's clip-space NDC.
//texture V grows downward, while clip-space Y grows upward.
float2 ViewUVToNDC(float2 viewUV)
{
    return float2(viewUV.x * 2.0f - 1.0f, 1.0f - viewUV.y * 2.0f);
}

float2 NDCToViewUV(float2 NDC)
{
    return float2(NDC.x * 0.5f + 0.5f, 0.5f - NDC.y * 0.5f);
}

//View_ScreenPositionScaleBias describes the game's source scene-buffer view, not the custom output target. 
//it remains useful for mapping normalized view coordinates into the bound GBuffer/depth/direct-lighting textures without relying on View_ViewSizeAndInvSize or View_BufferSizeAndInvSize.
float2 NDCToSceneBufferUV(
    float2 NDC,
    float4 View_ScreenPositionScaleBias)
{
    return NDC * View_ScreenPositionScaleBias.xy + View_ScreenPositionScaleBias.wz;
}

float2 ViewUVToSceneUV(
    float2 viewUV, 
    float4 screenPositionScaleBias)
{
    float2 ndc = ViewUVToNDC(viewUV);
    return ndc * screenPositionScaleBias.xy + screenPositionScaleBias.wz;
}

float2 ViewPixelToBufferUV(
    float2 viewPixel,
    float4 View_ViewRectMin,
    float4 View_BufferSizeAndInvSize)
{
    float2 bufferPixel = viewPixel + View_ViewRectMin.xy;
    return bufferPixel * View_BufferSizeAndInvSize.zw;
}

uint2 ScreenPixelToBufferPixel(
    float2 PixelXY,
    float4 View_ViewRectMin)
{
    return (uint2)floor(PixelXY) + uint2(View_ViewRectMin.xy);
}

float2 OutputPixelToSceneBufferUV(
    float2 OutputPixel, 
    uint2 OutputSize,
    float4 View_ScreenPositionScaleBias)
{
    return NDCToSceneBufferUV(ViewUVToNDC(OutputPixelToViewUV(OutputPixel, OutputSize)), View_ScreenPositionScaleBias);
}

float2 PixelToScreenPosition(
    float2 pixelPosition,
    float4 View_ViewRectMin,
    float4 View_ViewSizeAndInvSize)
{
    float2 viewPixel = pixelPosition - View_ViewRectMin.xy;
    return float2(
        2.0f * View_ViewSizeAndInvSize.z * viewPixel.x - 1.0f,
        1.0f - 2.0f * View_ViewSizeAndInvSize.w * viewPixel.y);
}

//|||||||||||||||||||||||||||||||||| DEPTH ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| DEPTH ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| DEPTH ||||||||||||||||||||||||||||||||||

float DeviceDepthToWorldDepth(
    float deviceDepth, 
    float4 View_InvDeviceZToWorldZTransform)
{
    //return deviceDepth * View_InvDeviceZToWorldZTransform.x + View_InvDeviceZToWorldZTransform.y + rcp(deviceDepth * View_InvDeviceZToWorldZTransform.z - View_InvDeviceZToWorldZTransform.w);

    //micro optimized!
    float numerator = mad(View_InvDeviceZToWorldZTransform.x, deviceDepth, View_InvDeviceZToWorldZTransform.y);
    float denominator = mad(View_InvDeviceZToWorldZTransform.z, deviceDepth, -View_InvDeviceZToWorldZTransform.w);
    return numerator + rcp(denominator);
}

//|||||||||||||||||||||||||||||||||| WORLD POSITION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| WORLD POSITION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| WORLD POSITION ||||||||||||||||||||||||||||||||||

float3 CalculateWorldPosition(
    float3 vector_worldRayDirection, 
    float deviceDepth,
    float3 View_WorldCameraOrigin,
    float4 View_InvDeviceZToWorldZTransform)
{
    return View_WorldCameraOrigin + vector_worldRayDirection * DeviceDepthToWorldDepth(deviceDepth, View_InvDeviceZToWorldZTransform);
}

float3 CalculateWorldPosition(
    uint2 localPixel, 
    float worldDepth,
    float4 View_ViewSizeAndInvSize,
    float4x4 View_ViewToClip,
    float4x4 View_ScreenToWorld)
{
    float2 pixelCenter = float2(localPixel) + 0.5f;
    float2 screenPosition;
    screenPosition.x = pixelCenter.x * (2.0f * View_ViewSizeAndInvSize.z) - 1.0f;
    screenPosition.y = 1.0f - pixelCenter.y * (2.0f * View_ViewSizeAndInvSize.w);

    //perspective projections need x/y multiplied by linear depth. For an orthographic projection ViewToClip[3][3] is 1, so the multiplier is 1.
    float perspectiveMultiplier = View_ViewToClip[3][3] < 1.0f ? worldDepth : 1.0f;
    float4 screenVector = float4(screenPosition * perspectiveMultiplier, worldDepth, 1.0f);

    return mul(screenVector, View_ScreenToWorld).xyz;
}

float3 CalculateWorldPosition(
    float2 vector_svPosition, 
    float deviceZ,
    float4 View_BufferSizeAndInvSize,
    float4 View_ScreenPositionScaleBias,
    float4x4 View_ClipToWorld)
{
    float2 bufferUV = vector_svPosition * View_BufferSizeAndInvSize.zw;
    float2 ndc = BufferUVToNDC(bufferUV, View_ScreenPositionScaleBias);

    float4 worldPosition = mul(float4(ndc, deviceZ, 1.0f), View_ClipToWorld);
    return worldPosition.xyz / worldPosition.w;
}

float3 CalculateWorldPosition(
    float2 ViewUV, 
    float DeviceZ,
    float4x4 View_ClipToWorld)
{
    float2 NDC = ViewUVToNDC(ViewUV);
    float4 WorldPosition = mul(float4(NDC, DeviceZ, 1.0f), View_ClipToWorld);
    return WorldPosition.xyz / WorldPosition.w;
}

float3 CalculateWorldPosition(
    float4 screenVector, 
    float sceneDepth,
    float4 View_InvDeviceZToWorldZTransform,
    float4x4 View_ViewToClip,
    float4x4 View_ScreenToWorld)
{
    float2 projectionUV = screenVector.xy / screenVector.w;
    float worldDepth = DeviceDepthToWorldDepth(sceneDepth, View_InvDeviceZToWorldZTransform);
    float zScale = (View_ViewToClip[3].w < 1.0) ? worldDepth : 1.0;
    float3 position =
        (zScale * projectionUV.x) * View_ScreenToWorld[0].xyz +
        (zScale * projectionUV.y) * View_ScreenToWorld[1].xyz +
        worldDepth * View_ScreenToWorld[2].xyz +
        View_ScreenToWorld[3].xyz;
    return position;
}

//this is the working deferred-local-light reconstruction, with its interpolated ScreenVector NDC replaced by NDC derived from SV_Position.
float3 CalculateWorldPosition(
    float2 pixelPosition, 
    float deviceZ,
    float4 View_ViewRectMin,
    float4 View_ViewSizeAndInvSize,
    float4 View_InvDeviceZToWorldZTransform,
    float4x4 View_ViewToClip,
    float4x4 View_ScreenToWorld)
{
    float2 projectionUV = PixelToScreenPosition(pixelPosition, View_ViewRectMin, View_ViewSizeAndInvSize);
    float worldDepth = DeviceDepthToWorldDepth(deviceZ, View_InvDeviceZToWorldZTransform);
    float zScale = (View_ViewToClip[3].w < 1.0f) ? worldDepth : 1.0f;

    return
        (zScale * projectionUV.x) * View_ScreenToWorld[0].xyz +
        (zScale * projectionUV.y) * View_ScreenToWorld[1].xyz +
        worldDepth * View_ScreenToWorld[2].xyz +
        View_ScreenToWorld[3].xyz;
}

//|||||||||||||||||||||||||||||||||| TRANSLATED WORLD POSITION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| TRANSLATED WORLD POSITION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| TRANSLATED WORLD POSITION ||||||||||||||||||||||||||||||||||

// World -> TranslatedWorld
float3 WorldToTranslatedWorld(
    float3 WorldPos,
    float3 View_PreViewTranslation)
{
    return WorldPos + View_PreViewTranslation;
}

//use this only when an API genuinely requires absolute-world coordinates.
float3 TranslatedWorldToWorld(
    float3 translatedWorldPosition,
    float3 View_PreViewTranslation)
{
    return translatedWorldPosition - View_PreViewTranslation;
}

// TranslatedWorld -> ViewSpace
float3 TranslatedWorldToViewSpace(
    float3 TWPos,
    float4x4 View_TranslatedWorldToView)
{
    return mul(float4(TWPos, 1.0f), View_TranslatedWorldToView).xyz;
}

// World -> ViewSpace
float3 WorldToViewSpace(
    float3 WorldPos,
    float3 View_PreViewTranslation,
    float4x4 View_TranslatedWorldToView)
{
    return TranslatedWorldToViewSpace(WorldToTranslatedWorld(WorldPos, View_PreViewTranslation), View_TranslatedWorldToView);
}

// ViewSpace direction (no translation needed)
float3 WorldDirToViewDir(
    float3 WorldDir,
    float4x4 View_TranslatedWorldToView)
{
    return mul(WorldDir, (float3x3)View_TranslatedWorldToView);
}

float3 CalculateReconstructTranslatedWorldPosition(
    float2 pixelPosition, 
    float linearDepth,
    float4 View_ViewRectMin,
    float4 View_ViewSizeAndInvSize,
    float4x4 View_ScreenToTranslatedWorld)
{
    float2 viewNdc;
    viewNdc.x = (pixelPosition.x - View_ViewRectMin.x) * View_ViewSizeAndInvSize.z * 2.0f - 1.0f;
    viewNdc.y = 1.0f - (pixelPosition.y - View_ViewRectMin.y) * View_ViewSizeAndInvSize.w * 2.0f;

    float3 screenPosition = linearDepth * float3(viewNdc, 1.0f);
    return mul(float4(screenPosition, 1.0f), View_ScreenToTranslatedWorld).xyz;
}

float3 ReconstructTranslatedWorldVector(
    float2 ndc, 
    float deviceZ,
    float4 View_InvDeviceZToWorldZTransform,
    float4x4 View_ScreenToTranslatedWorld)
{
    //w=0 deliberately omits the translation row. 
	//the DXIL compares two such vectors, so the translation would cancel in the distance test anyway.
    float linearDepth = DeviceDepthToWorldDepth(deviceZ, View_InvDeviceZToWorldZTransform);
    return mul(float4(linearDepth * float3(ndc, 1.0f), 0.0f), View_ScreenToTranslatedWorld).xyz;
}

float3 ReconstructTranslatedCameraRay(
    float2 pixelPosition,
    float4 View_ViewRectMin,
    float4 View_ViewSizeAndInvSize,
    float4x4 View_ScreenToTranslatedWorld)
{
    float2 screenPosition = PixelToScreenPosition(pixelPosition, View_ViewRectMin, View_ViewSizeAndInvSize);
    return mul(float4(screenPosition.x, screenPosition.y, 1.0f, 0.0f), View_ScreenToTranslatedWorld).xyz;
}

float3 ReconstructTranslatedWorldPosition(
    float2 pixelPosition, 
    float deviceZ,
    float4 View_ViewRectMin,
    float4 View_ViewSizeAndInvSize,
    float4x4 View_ScreenToTranslatedWorld,
    float4 View_InvDeviceZToWorldZTransform,
    float3 View_TranslatedWorldCameraOrigin)
{
    float linearViewZ = DeviceDepthToWorldDepth(deviceZ, View_InvDeviceZToWorldZTransform);
    float3 cameraRay = ReconstructTranslatedCameraRay(pixelPosition, View_ViewRectMin, View_ViewSizeAndInvSize, View_ScreenToTranslatedWorld);
    return View_TranslatedWorldCameraOrigin + cameraRay * linearViewZ;
}

//|||||||||||||||||||||||||||||||||| SCENE-BUFFER LAYOUT (DYNAMIC RESOLUTION) ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SCENE-BUFFER LAYOUT (DYNAMIC RESOLUTION) ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| SCENE-BUFFER LAYOUT (DYNAMIC RESOLUTION) ||||||||||||||||||||||||||||||||||

//injector runtime textures follow Unreal's scene-buffer layout: the whole texture spans the game's full-size scene
//buffer (scene UV 0..1), and only the view rectangle (View_ViewRectMin + View_ViewSizeAndInvSize, in buffer pixels)
//holds this frame's image. dynamic resolution shrinks the rectangle while every texture keeps its size, so
//"pixel / textureSize" is a scene UV, never a view UV. these helpers go through scene UV, so they work for a texture
//of any size (full resolution, a downscaled target or a mip).
struct ViewRectangle
{
    float2 rectMin;     //buffer pixels
    float2 rectSize;    //buffer pixels
    float2 bufferSize;  //buffer pixels
};

ViewRectangle MakeViewRectangle(
    float4 View_ViewRectMin,
    float4 View_ViewSizeAndInvSize,
    float4 View_BufferSizeAndInvSize)
{
    ViewRectangle rectangle;
    rectangle.rectMin = View_ViewRectMin.xy;
    rectangle.rectSize = View_ViewSizeAndInvSize.xy;
    rectangle.bufferSize = View_BufferSizeAndInvSize.xy;
    return rectangle;
}

bool ViewRectangleIsValid(ViewRectangle rectangle)
{
    return all(isfinite(float4(rectangle.rectMin, rectangle.rectSize))) && all(isfinite(rectangle.bufferSize)) &&
           all(rectangle.rectSize >= 1.0f) && all(rectangle.bufferSize >= 1.0f);
}

float2 ViewRectangleViewUVToSceneUV(ViewRectangle rectangle, float2 viewUV)
{
    return (rectangle.rectMin + viewUV * rectangle.rectSize) / rectangle.bufferSize;
}

float2 ViewRectangleSceneUVToViewUV(ViewRectangle rectangle, float2 sceneUV)
{
    return (sceneUV * rectangle.bufferSize - rectangle.rectMin) / rectangle.rectSize;
}

bool IsInsideViewUV(float2 viewUV)
{
    return all(viewUV >= 0.0f) && all(viewUV <= 1.0f);
}

//view UV of a texel position (texel centers are at +0.5) in a scene-buffer-layout texture.
float2 ViewRectangleTexturePositionToViewUV(ViewRectangle rectangle, float2 texturePosition, uint2 textureSize)
{
    return ViewRectangleSceneUVToViewUV(rectangle, texturePosition / (float2)max(textureSize, uint2(1u, 1u)));
}

//texture position (texel centers at +0.5) of a view UV in a scene-buffer-layout texture.
float2 ViewRectangleViewUVToTexturePosition(ViewRectangle rectangle, float2 viewUV, uint2 textureSize)
{
    return ViewRectangleViewUVToSceneUV(rectangle, viewUV) * (float2)textureSize;
}

//first and last texel of a texture that the rectangle touches, for Load-based neighborhoods and history taps.
int2 ViewRectangleTexelMin(ViewRectangle rectangle, uint2 textureSize)
{
    float2 scale = (float2)textureSize / max(rectangle.bufferSize, 1.0f);
    return clamp((int2)floor(rectangle.rectMin * scale), int2(0, 0), (int2)max(textureSize, uint2(1u, 1u)) - 1);
}

int2 ViewRectangleTexelMax(ViewRectangle rectangle, uint2 textureSize)
{
    float2 scale = (float2)textureSize / max(rectangle.bufferSize, 1.0f);
    int2 lastTexel = (int2)ceil((rectangle.rectMin + rectangle.rectSize) * scale - 1.0e-3f) - 1;
    return clamp(lastTexel, ViewRectangleTexelMin(rectangle, textureSize), (int2)max(textureSize, uint2(1u, 1u)) - 1);
}

bool ViewRectangleContainsTexel(ViewRectangle rectangle, int2 texel, uint2 textureSize)
{
    return all(texel >= ViewRectangleTexelMin(rectangle, textureSize)) && all(texel <= ViewRectangleTexelMax(rectangle, textureSize));
}

//keep a filtered tap inside the rendered rectangle: texels beside it hold an older, larger view's image.
float2 ClampSceneUVToViewRectangle(ViewRectangle rectangle, float2 sceneUV, uint2 textureSize)
{
    float2 halfTexel = 0.5f / (float2)max(textureSize, uint2(1u, 1u));
    float2 minimumUV = rectangle.rectMin / rectangle.bufferSize + halfTexel;
    float2 maximumUV = (rectangle.rectMin + rectangle.rectSize) / rectangle.bufferSize - halfTexel;
    return clamp(sceneUV, minimumUV, max(minimumUV, maximumUV));
}

//screen motion between two view UVs, measured in texels of a texture following this frame's rectangle.
float ViewRectangleMotionTexels(ViewRectangle rectangle, float2 currentViewUV, float2 previousViewUV, uint2 textureSize)
{
    float2 texelsPerView = rectangle.rectSize * (float2)textureSize / max(rectangle.bufferSize, 1.0f);
    return length((currentViewUV - previousViewUV) * texelsPerView);
}

//|||||||||||||||||||||||||||||||||| VIEW HISTORY ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| VIEW HISTORY ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| VIEW HISTORY ||||||||||||||||||||||||||||||||||

//Unreal's View constants have no previous view rectangle, but dynamic resolution renders consecutive frames at
//different sizes: a history written last frame occupies last frame's rectangle. temporal passes reproject with
//View_ClipToPrevClip into the previous view UV and must map that through the PREVIOUS rectangle. the velocity prepass
//stores each frame's rectangle in a 2x1 History texture (RenderPass_84:ViewHistory); bind it as Previous.
void StoreViewRectangle(RWTexture2D<float4> viewHistory, ViewRectangle rectangle)
{
    viewHistory[uint2(0u, 0u)] = float4(rectangle.rectMin, rectangle.rectSize);
    viewHistory[uint2(1u, 0u)] = float4(rectangle.bufferSize, 1.0f, 0.0f);
}

//returns the stored rectangle, or the fallback (normally this frame's) before one has been written, e.g. the first
//frame, after a reset, or when the velocity prepass is disabled.
ViewRectangle LoadViewRectangle(Texture2D<float4> viewHistory, ViewRectangle fallback)
{
    float4 rectangleData = viewHistory.Load(int3(0, 0, 0));
    float4 bufferData = viewHistory.Load(int3(1, 0, 0));

    ViewRectangle rectangle;
    rectangle.rectMin = rectangleData.xy;
    rectangle.rectSize = rectangleData.zw;
    rectangle.bufferSize = bufferData.xy;

    if (bufferData.z < 0.5f || !ViewRectangleIsValid(rectangle))
        return fallback;

    return rectangle;
}

#endif //LIBRARY_SPACE_CONVERSIONS
