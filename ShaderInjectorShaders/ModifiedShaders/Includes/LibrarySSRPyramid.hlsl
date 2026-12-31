//LibrarySSRPyramid.hlsl

// Shared code for the guided (geometry-aware) SSR reflection pyramid.
//
// The pyramid filters the *traced reflection result* in receiver space, never the scene color:
// level 0 is the sharp mirror trace after its own temporal filter (both at SSR_FILTERED_DOWNSCALE_FACTOR),
// and every coarser level stores one geometry "cluster" per texel instead of a blind average. The trace
// temporal keeps scene-color instability out of the pyramid; a second temporal runs at full resolution
// after the resolve.
//
// Each downsample picks the dominant surface among its source texels and averages only the texels
// lying on that surface (plane distance + normal agreement). The texel then carries that surface's
// guide (depth, normal) next to its radiance, so the resolve can reject texels belonging to another
// surface and fall back to a finer level. That is what removes the foreground/background bleeding
// of a plain SSR mip chain while keeping its O(1) cost for wide glossy blurs.
//
// Packed texel layout (R32G32B32A32_UINT render target):
//   x = radiance.r | radiance.g
//   y = radiance.b | coverage            (radiance is unpremultiplied, pre-exposed)
//   z = depth (m)  | weight              (weight = fraction of the texel footprint the cluster covers)
//   w = unfolded octahedral normal in three 9-bit fields for levels 1 through 6

#ifndef LIBRARY_SSR_PYRAMID_HLSL
// [NO CONFIG]
#define LIBRARY_SSR_PYRAMID_HLSL

//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||
//|||||||||||||||||||||||||||||||||| CONFIGURATION ||||||||||||||||||||||||||||||||||

//Absolute plane-distance tolerance (Unreal units, cm) when deciding whether two samples lie on the same surface.

//(SSR_FILTERED_ENABLE ONLY)
//how far apart two points can be and still count as the same surface when we blur the reflections, in cm units
//HIGHER VALUES: smoother blur, but reflections can spill onto other objects
//LOWER VALUES: cleaner edges, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 2.0
// [CONFIG RANGE]: [0.1, 50.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
#define SSR_PYRAMID_PLANE_ABSOLUTE_TOLERANCE 2.0

//Plane-distance tolerance relative to the receiver depth. Plane distance (not depth difference) is used so
//slanted floors and walls keep their whole footprint while a different surface at another depth is rejected.

//(SSR_FILTERED_ENABLE ONLY)
//same as SSR_PYRAMID_PLANE_ABSOLUTE_TOLERANCE, but this one grows with distance from the camera (0.02 = 2% of the distance)
//HIGHER VALUES: smoother blur far away, but reflections can spill onto other objects
//LOWER VALUES: cleaner edges far away, but more noise
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.02
// [CONFIG RANGE]: [0.001, 0.25]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
#define SSR_PYRAMID_PLANE_RELATIVE_TOLERANCE 0.02

//Extra relative tolerance per pyramid level; coarse texels average curved surfaces over a wider area.

//(SSR_FILTERED_ENABLE ONLY)
//extra tolerance for really blurry reflections since they cover a bigger area, helps with curved surfaces
//HIGHER VALUES: smoother on curved surfaces, but reflections can spill over edges
//LOWER VALUES: stricter at edges
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 0.5
// [CONFIG RANGE]: [0.0, 4.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
#define SSR_PYRAMID_PLANE_LEVEL_GROWTH 0.5

//Power applied to the normal agreement. Higher values separate creases (floor meeting wall) more strictly.

//(SSR_FILTERED_ENABLE ONLY)
//how strict we are about keeping surfaces that face different directions apart when we blur the reflections (like where a floor meets a wall)
//HIGHER VALUES: cleaner corners, but more noise on bumpy surfaces
//LOWER VALUES: smoother, but reflections can spill around corners
//
//PERFORMANCE IMPACT: None
// [CONFIG TYPE]: float
// [CONFIG DEFAULT]: 8.0
// [CONFIG RANGE]: [1.0, 64.0]
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
#define SSR_PYRAMID_NORMAL_POWER 8.0

//Filter one pixel of every 2x2 block per frame, a different one each frame, and let the full-resolution temporal filter
//rebuild the full-resolution reflection from them. Saves about 0.35 of 1.3 ms at 1080p on an RTX 3080.
//A still view converges to the full-resolution result; new or fast moving areas are softer for a few frames.

//(SSR_FILTERED_ENABLE ONLY)
//OPTIMIZATION: only does the reflection blur on 1 out of every 4 pixels each frame, and fills in the rest over time
//ON: faster, looks the same when standing still, but a little softer for a moment when things move
//
//PERFORMANCE IMPACT: Moderate
// [CONFIG CATEGORY]: Reflections | Screen Space Reflections | Filtered SSR
//#define SSR_RESOLVE_HALF_RESOLUTION

//|||||||||||||||||||||||||||||||||| CONSTANTS ||||||||||||||||||||||||||||||||||

//full-resolution pixels per texel of the half-resolution resolve.
// [NO CONFIG]
#define SSR_RESOLVE_SCALE 2

//the pixel of each 2x2 block the half-resolution resolve filters in a frame: diagonal pairs first, all four in four frames.
int2 SSRResolveJitter(int frameIndex)
{
    uint phase = (uint)frameIndex & 3u;
    return int2((phase + 1u) >> 1, phase) & 1;
}

//number of coarse levels after the trace (each halves the resolution of the previous one)
// [NO CONFIG]
#define SSR_PYRAMID_LEVEL_COUNT 6

static const float SSR_PYRAMID_METERS_PER_UNIT = 0.01f;
static const float SSR_PYRAMID_UNITS_PER_METER = 100.0f;

//|||||||||||||||||||||||||||||||||| TEXEL ||||||||||||||||||||||||||||||||||

struct SSRPyramidTexel
{
    float3 Color;       //unpremultiplied pre-exposed radiance
    float  Coverage;    //fraction of the cluster with a valid reflection
    float  Depth;       //linear world depth (Unreal units), 0 = no geometry
    float  Weight;      //fraction of the footprint the cluster occupies
    float3 Normal;      //world normal of the cluster
    float  RayDistance; //mean hit distance in full-resolution pixels, 0 = unknown
};

uint SSRPyramidPackHalf2(float a, float b)
{
    return f32tof16(a) | (f32tof16(b) << 16);
}

float2 SSRPyramidUnpackHalf2(uint packed)
{
    return float2(f16tof32(packed & 0xffffu), f16tof32(packed >> 16));
}

float2 SSRPyramidSignNotZero(float2 value)
{
    return float2(value.x >= 0.0f ? 1.0f : -1.0f, value.y >= 0.0f ? 1.0f : -1.0f);
}

uint SSRPyramidPackNormal(float3 normal)
{
    normal /= max(abs(normal.x) + abs(normal.y) + abs(normal.z), 1.0e-6f);
    float2 oct = normal.z >= 0.0f ? normal.xy : (1.0f - abs(normal.yx)) * SSRPyramidSignNotZero(normal.xy);
    uint2 bits = (uint2)round(saturate(oct * 0.5f + 0.5f) * 255.0f);
    return bits.x | (bits.y << 8);
}

float3 SSRPyramidUnpackNormal(uint packed)
{
    float2 oct = float2(packed & 0xffu, (packed >> 8) & 0xffu) / 255.0f * 2.0f - 1.0f;
    float3 normal = float3(oct, 1.0f - abs(oct.x) - abs(oct.y));
    if (normal.z < 0.0f)
        normal.xy = (1.0f - abs(normal.yx)) * SSRPyramidSignNotZero(normal.xy);
    return normalize(normal);
}

//only level zero supplies ray distances for the blur footprint, so higher levels can cache the unfolded direction
//keep the original 8-bit octahedral grid and do the hemisphere fold once per producer instead of once per filter tap
uint SSRPyramidPackGuide(float3 normal)
{
    uint packedNormal = SSRPyramidPackNormal(normal);
    int2 octahedral = int2(packedNormal & 255u, packedNormal >> 8) * 2 - 255;
    int3 direction = int3(octahedral, 255 - abs(octahedral.x) - abs(octahedral.y));

    if (direction.z < 0)
        direction.xy = (255 - abs(octahedral.yx)) * sign(octahedral);

    uint3 positive = uint3(direction + 255);

    return positive.x | (positive.y << 9) | (positive.z << 18);
}

float3 SSRPyramidUnpackGuide(uint packedGuide)
{
    uint3 positive = uint3(packedGuide & 511u, (packedGuide >> 9) & 511u, packedGuide >> 18);

    return normalize(float3(positive) - 255.0f);
}

uint4 SSRPyramidPack(SSRPyramidTexel texel)
{
    //clamp to the half-float range so a hot pixel cannot become infinity in a coarse level.
    float3 color = min(max(texel.Color, 0.0f), 65000.0f);
    uint4 packed;
    packed.x = SSRPyramidPackHalf2(color.r, color.g);
    packed.y = SSRPyramidPackHalf2(color.b, saturate(texel.Coverage));
    packed.z = SSRPyramidPackHalf2(texel.Depth * SSR_PYRAMID_METERS_PER_UNIT, saturate(texel.Weight));
    packed.w = SSRPyramidPackGuide(texel.Normal);
    return packed;
}

SSRPyramidTexel SSRPyramidUnpack(uint4 packed)
{
    SSRPyramidTexel texel;
    float2 rg = SSRPyramidUnpackHalf2(packed.x);
    float2 bCoverage = SSRPyramidUnpackHalf2(packed.y);
    float2 depthWeight = SSRPyramidUnpackHalf2(packed.z);
    texel.Color = float3(rg, bCoverage.x);
    texel.Coverage = bCoverage.y;
    texel.Depth = depthWeight.x * SSR_PYRAMID_UNITS_PER_METER;
    texel.Weight = depthWeight.y;
    texel.Normal = SSRPyramidUnpackGuide(packed.w);
    texel.RayDistance = 0.0f;
    return texel;
}

SSRPyramidTexel SSRPyramidEmptyTexel()
{
    SSRPyramidTexel texel = (SSRPyramidTexel)0;
    texel.Normal = float3(0.0f, 0.0f, 1.0f);
    return texel;
}

//|||||||||||||||||||||||||||||||||| GEOMETRY ||||||||||||||||||||||||||||||||||

//full-resolution pixels per texel of a texture downscaled by a power of two from the scene buffer.
//textures are ceil(buffer / factor) wide, so rounding log2 of the ratio recovers the exact factor.
uint SSRPyramidTexelScale(uint textureWidth, float bufferWidth)
{
    float ratio = bufferWidth / (float)max(textureWidth, 1u);
    return 1u << (uint)clamp(round(log2(max(ratio, 1.0f))), 0.0f, 10.0f);
}

//similarity tolerance growth index: 0 for texels of up to 2 full-resolution pixels, +1 per halving after that.
uint SSRPyramidToleranceLevel(uint texelScale)
{
    return (uint)max((int)firstbithigh(max(texelScale, 1u)) - 1, 0);
}

//full-resolution pixel position (pixel centre) of a texel covering texelScale full-resolution pixels per axis.
float2 SSRPyramidTexelPixelPosition(float2 texel, uint texelScale, float4 viewRectMin)
{
    return viewRectMin.xy + (texel + 0.5f) * (float)texelScale;
}

//|||||||||||||||||||||||||||||||||| TRACE TEMPORAL HISTORY ||||||||||||||||||||||||||||||||||

// Packed texel of the trace-resolution temporal filter (R32G32B32A32_UINT render target):
//   x = radiance.r | radiance.g        (halves, unpremultiplied, pre-exposed)
//   y = radiance.b | coverage          (halves; coverage becomes continuous through accumulation)
//   z = ray distance | frame count     (halves; ray distance in full-resolution pixels, 0 = unknown)
//   w = normal oct 8:8 | depth (m)     (geometry of the history texel for reprojection rejection)
// It is level 0 of the pyramid: Pyramid_1 and the resolve read it instead of the raw trace.

struct SSRTraceHistoryTexel
{
    float3 Color;
    float  Coverage;
    float  RayDistance;
    float  Frames;      //0 = invalid history
    float3 Normal;
    float  Depth;       //linear world depth (Unreal units), 0 = no geometry
};

SSRTraceHistoryTexel SSRTraceHistoryEmpty()
{
    SSRTraceHistoryTexel texel = (SSRTraceHistoryTexel)0;
    texel.Normal = float3(0.0f, 0.0f, 1.0f);
    return texel;
}

uint4 SSRTraceHistoryPack(SSRTraceHistoryTexel texel)
{
    float3 color = min(max(texel.Color, 0.0f), 65000.0f);
    uint4 packed;
    packed.x = SSRPyramidPackHalf2(color.r, color.g);
    packed.y = SSRPyramidPackHalf2(color.b, saturate(texel.Coverage));
    packed.z = SSRPyramidPackHalf2(clamp(texel.RayDistance, 0.0f, 65000.0f), clamp(texel.Frames, 0.0f, 65000.0f));
    packed.w = SSRPyramidPackNormal(texel.Normal) | (f32tof16(min(texel.Depth * SSR_PYRAMID_METERS_PER_UNIT, 65000.0f)) << 16);
    return packed;
}

SSRTraceHistoryTexel SSRTraceHistoryUnpack(uint4 packed)
{
    SSRTraceHistoryTexel texel;
    float2 rg = SSRPyramidUnpackHalf2(packed.x);
    float2 bCoverage = SSRPyramidUnpackHalf2(packed.y);
    float2 distanceFrames = SSRPyramidUnpackHalf2(packed.z);
    texel.Color = float3(rg, bCoverage.x);
    texel.Coverage = bCoverage.y;
    texel.RayDistance = distanceFrames.x;
    texel.Frames = distanceFrames.y;
    texel.Normal = SSRPyramidUnpackNormal(packed.w & 0xffffu);
    texel.Depth = f16tof32(packed.w >> 16) * SSR_PYRAMID_UNITS_PER_METER;
    return texel;
}

//one temporally filtered trace texel as a level-0 pyramid texel.
//depthNormal is the current DepthNormals sample at the trace resolution; isSurface excludes sky and unlit receivers.
SSRPyramidTexel SSRPyramidTraceTexel(SSRTraceHistoryTexel trace, float4 depthNormal, float linearDepth, bool isSurface)
{
    SSRPyramidTexel texel = SSRPyramidEmptyTexel();

    if (!isSurface)
        return texel;

    bool valid = all(isfinite(trace.Color)) && isfinite(trace.Coverage) && trace.Coverage > 0.0f;
    texel.Depth = linearDepth;
    texel.Normal = normalize(depthNormal.xyz);
    texel.Weight = 1.0f;
    texel.Coverage = valid ? saturate(trace.Coverage) : 0.0f;
    texel.Color = valid ? max(trace.Color, 0.0f) : 0.0f;
    texel.RayDistance = valid && isfinite(trace.RayDistance) ? max(trace.RayDistance, 0.0f) : 0.0f;
    return texel;
}

//one temporally filtered trace texel as a level-0 pyramid texel, using the receiver geometry the trace temporal pass
//stored in it (current frame, trace resolution; depth 0 = sky or unlit). Saves a DepthNormals and a GBuffer load per tap.
SSRPyramidTexel SSRPyramidTraceHistoryTexel(SSRTraceHistoryTexel trace)
{
    SSRPyramidTexel texel = SSRPyramidEmptyTexel();

    if (trace.Depth <= 0.0f)
        return texel;

    //SSRTraceHistoryPack already clamps every field to a finite, non-negative range (NaN packs as 0), so no per-tap checks.
    bool valid = trace.Coverage > 0.0f;
    texel.Depth = trace.Depth;
    texel.Normal = trace.Normal;
    texel.Weight = 1.0f;
    texel.Coverage = trace.Coverage;
    texel.Color = valid ? trace.Color : 0.0f;
    texel.RayDistance = valid ? trace.RayDistance : 0.0f;
    return texel;
}

//reciprocal of the plane-distance tolerance for a receiver depth and tolerance level, scaled by sqrt(log2(e)) so
//exp(-(d / tolerance)^2) becomes exp2(-(d * scale)^2).
float SSRPyramidPlaneScale(float receiverDepth, uint level)
{
    float relativeTolerance = SSR_PYRAMID_PLANE_RELATIVE_TOLERANCE * (1.0f + SSR_PYRAMID_PLANE_LEVEL_GROWTH * (float)level);
    float tolerance = max(SSR_PYRAMID_PLANE_ABSOLUTE_TOLERANCE, receiverDepth * relativeTolerance);
    return 1.2011224f / tolerance; //sqrt(1 / ln 2)
}

//similarity from a precomputed plane distance and tolerance scale (SSRPyramidPlaneScale).
//exp2(-d^2) * c^p is evaluated as exp2(p * log2(c) - d^2): one exponential per tap instead of two. log2(0) is -infinity,
//so a back-facing candidate still gets exactly 0.
float SSRPyramidSimilarityFromPlane(float planeDistance, float planeScale, float normalCosine)
{
    float planeRatio = planeDistance * planeScale;
    return exp2(mad(log2(saturate(normalCosine)), SSR_PYRAMID_NORMAL_POWER, -planeRatio * planeRatio));
}

//1 when the candidate lies on the receiver's surface, falling off smoothly with plane distance and normal disagreement.
float SSRPyramidSurfaceSimilarity(
    float3 receiverPosition, float3 receiverNormal, float receiverDepth,
    float3 candidatePosition, float3 candidateNormal, uint level)
{
    float planeDistance = abs(dot(receiverNormal, candidatePosition - receiverPosition));
    return SSRPyramidSimilarityFromPlane(planeDistance, SSRPyramidPlaneScale(receiverDepth, level), dot(receiverNormal, candidateNormal));
}

//|||||||||||||||||||||||||||||||||| RECEIVER PLANE ||||||||||||||||||||||||||||||||||

// The signed distance of a reconstructed position to the receiver's plane is linear in the candidate's linear depth and
// in its pixel position: dot(N, P(pixel, depth) - Pr) = depth * (a + px * bx + py * by) + c, where P is
// CalculateReconstructTranslatedWorldPosition. Precomputing a, bx, by, c once per receiver turns every tap's
// matrix multiply + dot product into three multiply-adds.

struct SSRPyramidReceiverPlane
{
    float A;  //ray term at pixel (0, 0) of the view rectangle origin
    float Bx; //per full-resolution pixel in x
    float By; //per full-resolution pixel in y
    float C;  //-dot(N, receiver position) + dot(N, matrix translation)
};

SSRPyramidReceiverPlane SSRPyramidMakeReceiverPlane(
    float3 receiverNormal, float3 receiverPosition,
    float4 viewRectMin, float4 viewSizeAndInvSize, float4x4 screenToTranslatedWorld)
{
    float n0 = dot(receiverNormal, screenToTranslatedWorld[0].xyz);
    float n1 = dot(receiverNormal, screenToTranslatedWorld[1].xyz);
    float n2 = dot(receiverNormal, screenToTranslatedWorld[2].xyz);
    float n3 = dot(receiverNormal, screenToTranslatedWorld[3].xyz);

    //ndc.x = (px - rectMin.x) * 2 / width - 1, ndc.y = 1 - (py - rectMin.y) * 2 / height.
    float kx = 2.0f * viewSizeAndInvSize.z;
    float ky = 2.0f * viewSizeAndInvSize.w;

    SSRPyramidReceiverPlane plane;
    plane.Bx = kx * n0;
    plane.By = -ky * n1;
    plane.A = n2 + (-viewRectMin.x * kx - 1.0f) * n0 + (1.0f + viewRectMin.y * ky) * n1;
    plane.C = n3 - dot(receiverNormal, receiverPosition);
    return plane;
}

//absolute distance to the receiver plane of a candidate at a full-resolution pixel position and linear depth.
float SSRPyramidReceiverPlaneDistance(SSRPyramidReceiverPlane plane, float2 pixelPosition, float linearDepth)
{
    float rayTerm = mad(pixelPosition.y, plane.By, mad(pixelPosition.x, plane.Bx, plane.A));
    return abs(mad(linearDepth, rayTerm, plane.C));
}

#endif //LIBRARY_SSR_PYRAMID_HLSL
