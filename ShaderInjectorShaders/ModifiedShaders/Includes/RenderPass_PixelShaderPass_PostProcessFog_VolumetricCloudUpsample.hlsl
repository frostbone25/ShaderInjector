//reconstruct the half-resolution temporal cloud history at full resolution with a Catmull-Rom filter (five bilinear
//fetches), clamped to the nearest source texels so the sharpening never rings past real values.
//geometry visibility is resolved in the sky composite.
SamplerState View_SharedBilinearClampedSampler : register(s1, space0);
Texture2D<float4> InputVolumetricCloudLayer : register(t0, space0);

struct VolumetricCloudUpsamplePixelInput
{
    float4 position : SV_Position;
    float2 viewUV : TEXCOORD0;
};

float4 main(VolumetricCloudUpsamplePixelInput input) : SV_Target0
{
    uint sourceWidth;
    uint sourceHeight;
    InputVolumetricCloudLayer.GetDimensions(sourceWidth, sourceHeight);
    float2 sourceSize = float2(sourceWidth, sourceHeight);
    float2 sourceTexelSize = rcp(sourceSize);

    float2 samplePosition = input.viewUV * sourceSize;
    float2 texelCenter = floor(samplePosition - 0.5) + 0.5;
    float2 fraction = samplePosition - texelCenter;

    //Catmull-Rom weights for the four texels along each axis.
    float2 weight0 = fraction * (-0.5 + fraction * (1.0 - 0.5 * fraction));
    float2 weight1 = 1.0 + fraction * fraction * (-2.5 + 1.5 * fraction);
    float2 weight2 = fraction * (0.5 + fraction * (2.0 - 1.5 * fraction));
    float2 weight3 = fraction * fraction * (-0.5 + 0.5 * fraction);

    //merge the middle two texels into one bilinear fetch.
    float2 weight12 = weight1 + weight2;
    float2 offset12 = weight2 / weight12;

    float2 uv0 = (texelCenter - 1.0) * sourceTexelSize;
    float2 uv12 = (texelCenter + offset12) * sourceTexelSize;
    float2 uv3 = (texelCenter + 2.0) * sourceTexelSize;

    float4 reconstructed = 0.0;
    reconstructed += InputVolumetricCloudLayer.SampleLevel(View_SharedBilinearClampedSampler, float2(uv12.x, uv0.y), 0) * (weight12.x * weight0.y);
    reconstructed += InputVolumetricCloudLayer.SampleLevel(View_SharedBilinearClampedSampler, float2(uv0.x, uv12.y), 0) * (weight0.x * weight12.y);
    reconstructed += InputVolumetricCloudLayer.SampleLevel(View_SharedBilinearClampedSampler, float2(uv12.x, uv12.y), 0) * (weight12.x * weight12.y);
    reconstructed += InputVolumetricCloudLayer.SampleLevel(View_SharedBilinearClampedSampler, float2(uv3.x, uv12.y), 0) * (weight3.x * weight12.y);
    reconstructed += InputVolumetricCloudLayer.SampleLevel(View_SharedBilinearClampedSampler, float2(uv12.x, uv3.y), 0) * (weight12.x * weight3.y);

    //the five-tap form drops the four corner taps; renormalise by the weights actually used.
    float usedWeight = weight12.x * weight0.y + weight0.x * weight12.y + weight12.x * weight12.y + weight3.x * weight12.y + weight12.x * weight3.y;
    reconstructed /= max(usedWeight, 1.0e-4);

    //clamp to the 2x2 bilinear footprint to suppress ringing around bright cloud edges against the sky.
    int2 baseTexel = int2(floor(samplePosition - 0.5));
    int2 maximumTexel = int2(sourceWidth, sourceHeight) - 1;
    float4 texel00 = InputVolumetricCloudLayer.Load(int3(clamp(baseTexel, int2(0, 0), maximumTexel), 0));
    float4 texel10 = InputVolumetricCloudLayer.Load(int3(clamp(baseTexel + int2(1, 0), int2(0, 0), maximumTexel), 0));
    float4 texel01 = InputVolumetricCloudLayer.Load(int3(clamp(baseTexel + int2(0, 1), int2(0, 0), maximumTexel), 0));
    float4 texel11 = InputVolumetricCloudLayer.Load(int3(clamp(baseTexel + int2(1, 1), int2(0, 0), maximumTexel), 0));
    float4 footprintMinimum = min(min(texel00, texel10), min(texel01, texel11));
    float4 footprintMaximum = max(max(texel00, texel10), max(texel01, texel11));
    reconstructed = clamp(reconstructed, footprintMinimum, footprintMaximum);

    reconstructed.a = saturate(reconstructed.a);

    return reconstructed;
}
