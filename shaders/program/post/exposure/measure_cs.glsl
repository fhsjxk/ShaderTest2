// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/prelude.glsl"
#include "/lib/utility/color.glsl"
#include "/lib/post/exposure.glsl"

#include "/lib/post/scene.glsl"

// One texel holds the average of a screen block: .r = log2(luma),
// .g = centre weight. adapt_cs reduces these into a single multiplier.
layout({{RT_LUM_FORMAT}}) uniform writeonly image2D {{RT_LUM_IMG}};
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2({{RT_LUM_SIZE_X}}, {{RT_LUM_SIZE_Y}});

// Sampling density per block. Deliberately sparse: the block is ~32x32 screen
// pixels, so 16 taps is a sample rather than an average, which is fine because
// adapt_cs then averages ~2000 blocks. Raise it only if the adaptation is noisy.
const int MEASURE_TAPS = 4;

void main()
{
    if (EXPOSURE_ADAPT_STRENGTH == 0.0) return;
    ivec2 pixelCoordinate = ivec2(gl_GlobalInvocationID.xy);
    ivec2 lumSize = imageSize({{RT_LUM_IMG}});
    if (any(greaterThanEqual(pixelCoordinate, lumSize)))
    {
        return;
    }

    vec2 uv      = (vec2(pixelCoordinate) + 0.5) / vec2(lumSize);
    vec2 blockUv = 1.0 / vec2(lumSize);

    float logSum = 0.0;
    for (int y = 0; y < MEASURE_TAPS; ++y)
    {
        for (int x = 0; x < MEASURE_TAPS; ++x)
        {
            vec2 offset = (vec2(x, y) + 0.5) / float(MEASURE_TAPS) - 0.5;
            float Y = getBrightness(sampleScene(uv + offset * blockUv));
            logSum += log2(max(Y,EPS));
        }
    }
    float meanLog = logSum / float(MEASURE_TAPS * MEASURE_TAPS);
    imageStore({{RT_LUM_IMG}},pixelCoordinate,vec4(meanLog,meteringWeight(uv),0,1));
}
#endif
