//LibraryDepthNormalReconstruction.hlsl

//include guard
#ifndef LIBRARY_DEPTH_NORMAL_RECONSTRUCTION
//[NO CONFIG]
#define LIBRARY_DEPTH_NORMAL_RECONSTRUCTION


//||||||||||||||||||||||||||||||| 1 TAP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| 1 TAP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| 1 TAP |||||||||||||||||||||||||||||||

//NOTE: the space of the "normal" (world/view) depends on the position vector
//the position vector can either be in world or view position, and you will get normals for said space accordingly
//NOTE: ddx is faster than ddx_fine but can introduce pixelation artifacts and is lower precision
float3 ReconstructNormalFromPosition_1Tap(float3 vector_position)
{
    float3 positionDx = ddx(vector_position);
    float3 positionDy = ddy(vector_position);
    return normalize(cross(positionDx, positionDy));
}

//NOTE: the space of the "normal" (world/view) depends on the position vector
//the position vector can either be in world or view position, and you will get normals for said space accordingly
//NOTE: ddx_fine is slightly higher quality/precision than ddx but can still introduce some pixelation artifacts
float3 ReconstructNormalFromPosition_1TapFine(float3 vector_position)
{
    float3 positionDx = ddx_fine(vector_position);
    float3 positionDy = ddy_fine(vector_position);
    return normalize(cross(positionDx, positionDy));
}

/*

//||||||||||||||||||||||||||||||| 2 TAP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| 2 TAP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| 2 TAP |||||||||||||||||||||||||||||||

float3 ReconstructViewNormalFromDepth_2Tap(float2 vector_uv, float2 texelSize)
{
    float3 vector_viewPositionOrigin = SampleAndCalculateViewPosition(vector_uv); //for a 2x2 quad we can pull up and right
    float3 vector_viewPositionShifted = SampleAndCalculateViewPosition(vector_uv + texelSize); //for a 2x2 quad we can pull down and left

    float3 vector_viewPositionRight = QuadReadFloat3AcrossX(vector_viewPositionOrigin, int2(1, 0)); //in 2x2 quad, to get right we just read across X from center
    float3 vector_viewPositionUp = QuadReadFloat3AcrossY(vector_viewPositionOrigin, int2(0, 1)); //in 2x2 quad, to get right we just read across Y from center
    float3 vector_viewPositionLeft = QuadReadFloat3AcrossX(vector_viewPositionShifted, int2(0, 0)); //in 2x2 quad, we read from the shifted view position (down left from center), so to read the quad value we just need to read across x and read the center index
    float3 vector_viewPositionDown = QuadReadFloat3AcrossY(vector_viewPositionShifted, int2(1, 0)); //in 2x2 quad, we read from the shifted view position (down left from center), so to read the quad value we just need to read across y and read the right bottom index
    
    float3 vector_viewPositionLeftDifference = vector_viewPositionOrigin - vector_viewPositionLeft;
    float3 vector_viewPositionRightDifference = vector_viewPositionRight - vector_viewPositionOrigin;
    float3 vector_viewPositionDownDifference = vector_viewPositionDown - vector_viewPositionOrigin;
    float3 vector_viewPositionUpDifference = vector_viewPositionOrigin - vector_viewPositionUp;
    
    float3 vector_viewPositionHorizontalDifference = abs(vector_viewPositionLeftDifference.z) < abs(vector_viewPositionRightDifference.z) ? vector_viewPositionLeftDifference : vector_viewPositionRightDifference;
    float3 vector_viewPositionVerticalDifference = abs(vector_viewPositionDownDifference.z) < abs(vector_viewPositionUpDifference.z) ? vector_viewPositionDownDifference : vector_viewPositionUpDifference;

    return normalize(cross(vector_viewPositionHorizontalDifference, vector_viewPositionVerticalDifference));
}
*/

//||||||||||||||||||||||||||||||| 3 TAP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| 3 TAP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| 3 TAP |||||||||||||||||||||||||||||||

/*
float3 ReconstructViewNormalFromDepth_3Tap(float2 vector_uv, float2 texelSize)
{
    float3 vector_viewPositionOrigin = SampleAndCalculateViewPosition(vector_uv);
    float3 vector_viewPositionRight = SampleAndCalculateViewPosition(vector_uv + float2(1, 0) * texelSize);
    float3 vector_viewPositionUp = SampleAndCalculateViewPosition(vector_uv + float2(0, 1) * texelSize);

    float3 vector_viewPositionHorizontalDifference = vector_viewPositionRight - vector_viewPositionOrigin;
    float3 vector_viewPositionVerticalDifference = vector_viewPositionOrigin - vector_viewPositionUp;

    return normalize(cross(vector_viewPositionHorizontalDifference, vector_viewPositionVerticalDifference));
}
*/

/*
//||||||||||||||||||||||||||||||| 4 TAP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| 4 TAP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| 4 TAP |||||||||||||||||||||||||||||||

float3 ReconstructViewNormalFromDepth_4Tap(float2 vector_uv, float2 texelSize)
{    
    float3 vector_viewPositionLeft = SampleAndCalculateViewPosition(vector_uv + float2(-1, 0) * texelSize);
    float3 vector_viewPositionRight = SampleAndCalculateViewPosition(vector_uv + float2(1, 0) * texelSize);
    float3 vector_viewPositionDown = SampleAndCalculateViewPosition(vector_uv + float2(0, -1) * texelSize);
    float3 vector_viewPositionUp = SampleAndCalculateViewPosition(vector_uv + float2(0, 1) * texelSize);

    float3 vector_viewPositionHorizontalDifference = vector_viewPositionRight - vector_viewPositionLeft;
    float3 vector_viewPositionVerticalDifference = vector_viewPositionDown - vector_viewPositionUp;

    return normalize(cross(vector_viewPositionHorizontalDifference, vector_viewPositionVerticalDifference));
}

//||||||||||||||||||||||||||||||| 5 TAP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| 5 TAP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| 5 TAP |||||||||||||||||||||||||||||||

float3 ReconstructViewNormalFromDepth_5Tap(float2 vector_uv, float2 texelSize)
{
    float3 vector_viewPositionCenter = SampleAndCalculateViewPosition(vector_uv);

    // Sample the neighbour fragments
    float2 vector_leftUV = float2(-texelSize.x, 0.0);
    float2 vector_rightUV = float2(texelSize.x, 0.0);
    float2 vector_upUV = float2(0.0, texelSize.y);
    float2 vector_downUV = float2(0.0, -texelSize.y);

    float3 l1 = float3(vector_uv + vector_leftUV, 0.0);
    l1.z = SampleLinearEyeDepth(l1.xy); // Left1
    float3 r1 = float3(vector_uv + vector_rightUV, 0.0);
    r1.z = SampleLinearEyeDepth(r1.xy); // Right1
    float3 u1 = float3(vector_uv + vector_upUV, 0.0);
    u1.z = SampleLinearEyeDepth(u1.xy); // Up1
    float3 d1 = float3(vector_uv + vector_downUV, 0.0);
    d1.z = SampleLinearEyeDepth(d1.xy); // Down1
    
    // Determine the closest horizontal and vertical pixels...
    // horizontal: left = 0.0 right = 1.0
    // vertical  : down = 0.0    up = 1.0
    uint closest_horizontal = l1.z > r1.z ? 0 : 1;
    uint closest_vertical   = d1.z > u1.z ? 0 : 1;

    // Calculate the triangle, in a counter-clockwize order, to
    // use based on the closest horizontal and vertical depths.
    // h == 0.0 && v == 0.0: p1 = left,  p2 = down
    // h == 1.0 && v == 0.0: p1 = down,  p2 = right
    // h == 1.0 && v == 1.0: p1 = right, p2 = up
    // h == 0.0 && v == 1.0: p1 = up,    p2 = left
    // Calculate the view space positions for the three points...
    float3 P1;
    float3 P2;
    
    if (closest_vertical == 0)
    {
        P1 = float3(closest_horizontal == 0 ? l1 : d1);
        P2 = float3(closest_horizontal == 0 ? d1 : r1);
    }
    else
    {
        P1 = float3(closest_horizontal == 0 ? u1 : r1);
        P2 = float3(closest_horizontal == 0 ? l1 : u1);
    }

    // Use the cross product to calculate the normal...
    return normalize(cross(CalculateViewPosition(P2.xy, P2.z) - vector_viewPositionCenter, CalculateViewPosition(P1.xy, P1.z) - vector_viewPositionCenter));
}

float3 ReconstructViewNormalFromDepth_5TapImproved(float2 vector_uv, float2 texelSize)
{
    float3 vector_viewPositionCenter = SampleAndCalculateViewPosition(vector_uv);
    float3 vector_viewPositionLeft = SampleAndCalculateViewPosition(vector_uv + float2(-1, 0) * texelSize);
    float3 vector_viewPositionRight = SampleAndCalculateViewPosition(vector_uv + float2(1, 0) * texelSize);
    float3 vector_viewPositionDown = SampleAndCalculateViewPosition(vector_uv + float2(0, -1) * texelSize);
    float3 vector_viewPositionUp = SampleAndCalculateViewPosition(vector_uv + float2(0, 1) * texelSize);

    float3 vector_viewPositionLeftDifference = vector_viewPositionCenter - vector_viewPositionLeft;
    float3 vector_viewPositionRightDifference = vector_viewPositionRight - vector_viewPositionCenter;
    float3 vector_viewPositionDownDifference = vector_viewPositionDown - vector_viewPositionCenter;
    float3 vector_viewPositionUpDifference = vector_viewPositionCenter - vector_viewPositionUp;

    float3 vector_viewPositionHorizontalDifference = abs(vector_viewPositionLeftDifference.z) < abs(vector_viewPositionRightDifference.z) ? vector_viewPositionLeftDifference : vector_viewPositionRightDifference;
    float3 vector_viewPositionVerticalDifference = abs(vector_viewPositionDownDifference.z) < abs(vector_viewPositionUpDifference.z) ? vector_viewPositionDownDifference : vector_viewPositionUpDifference;

    return normalize(cross(vector_viewPositionHorizontalDifference, vector_viewPositionVerticalDifference));
}

//||||||||||||||||||||||||||||||| 9 TAP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| 9 TAP |||||||||||||||||||||||||||||||
//||||||||||||||||||||||||||||||| 9 TAP |||||||||||||||||||||||||||||||

float3 ReconstructViewNormalFromDepth_9Tap(float2 vector_uv, float2 texelSize)
{
    float2 vector_leftUV = vector_uv + float2(-texelSize.x, 0.0);
    float2 vector_rightUV = vector_uv + float2(texelSize.x, 0.0);
    float2 vector_upUV = vector_uv + float2(0.0, texelSize.y);
    float2 vector_downUV = vector_uv + float2(0.0, -texelSize.y);
    
    //sample depth values at the required intervals (9 texel fetches)
    float rawDepthCenter = SampleDepth(vector_uv);
    float rawDepthLeft1 = SampleDepth(vector_leftUV);
    float rawDepthRight1 = SampleDepth(vector_rightUV);
    float rawDepthDown1 = SampleDepth(vector_downUV);
    float rawDepthUp1 = SampleDepth(vector_upUV);
    float rawDepthLeft2 = SampleDepth(vector_uv + float2(-2.0, 0.0) * texelSize);
    float rawDepthRight2 = SampleDepth(vector_uv + float2(2.0, 0.0) * texelSize);
    float rawDepthDown2 = SampleDepth(vector_uv + float2(0.0, -2.0) * texelSize);
    float rawDepthUp2 = SampleDepth(vector_uv + float2(0.0, 2.0) * texelSize);
    
    // get current pixel's view space position
    float3 vector_viewPositionCenter = CalculateViewPosition(vector_uv, RawDepthToLinearEyeDepth(rawDepthCenter));

    // get view space position at 1 pixel offsets in each major direction
    float3 vector_viewPositionLeft = CalculateViewPosition(vector_leftUV, RawDepthToLinearEyeDepth(rawDepthLeft1));
    float3 vector_viewPositionRight = CalculateViewPosition(vector_rightUV, RawDepthToLinearEyeDepth(rawDepthRight1));
    float3 vector_viewPositionDown = CalculateViewPosition(vector_downUV, RawDepthToLinearEyeDepth(rawDepthDown1));
    float3 vector_viewPositionUp = CalculateViewPosition(vector_upUV, RawDepthToLinearEyeDepth(rawDepthUp1));

    // get the difference between the current and each offset position
    float3 vector_viewPositionLeftDifference = vector_viewPositionCenter - vector_viewPositionLeft;
    float3 vector_viewPositionRightDifference = vector_viewPositionRight - vector_viewPositionCenter;
    float3 vector_viewPositionDownDifference = vector_viewPositionCenter - vector_viewPositionDown;
    float3 vector_viewPositionUpDifference = vector_viewPositionUp - vector_viewPositionCenter;

    // get depth values at 1 & 2 pixels offsets from current along the horizontal axis
    float4 horizontalDepthValues = float4(rawDepthLeft1, rawDepthRight1, rawDepthLeft2, rawDepthRight2);

    // get depth values at 1 & 2 pixels offsets from current along the vertical axis
    float4 verticalDepthValues = float4(rawDepthDown1, rawDepthUp1, rawDepthDown2, rawDepthUp2);

    // current pixel's depth difference from slope of offset depth samples
    // differs from original article because we're using non-linear depth values
    // see article's comments
    float2 horizontalDepthError = abs((2 * horizontalDepthValues.xy - horizontalDepthValues.zw) - rawDepthCenter);
    float2 verticalDepthError = abs((2 * verticalDepthValues.xy - verticalDepthValues.zw) - rawDepthCenter);

    // pick horizontal and vertical diff with the smallest depth difference from slopes
    float3 vector_viewPositionHorizontalDifference = horizontalDepthError.x < horizontalDepthError.y ? vector_viewPositionLeftDifference : vector_viewPositionRightDifference;
    float3 vector_viewPositionVerticalDifference = verticalDepthError.x < verticalDepthError.y ? vector_viewPositionDownDifference : vector_viewPositionUpDifference;

    // get view space normal from the cross product of the best derivatives
    return normalize(cross(vector_viewPositionVerticalDifference, vector_viewPositionHorizontalDifference));
}
*/

#endif //LIBRARY_DEPTH_NORMAL_RECONSTRUCTION