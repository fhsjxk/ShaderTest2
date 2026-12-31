// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/prelude.glsl"
#include "/lib/utility/color.glsl"
#include "/lib/post/exposure.glsl"
#include "/lib/post/scene.glsl"
#include "/lib/universal/buffers.glsl"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = ivec3(16, 8, 1);
const int MEASURE_TAPS = 4;
shared vec2 groupValues[64];

void main()
{
    if (EXPOSURE_ADAPT_STRENGTH == 0.0) return;

    // Match the former 1/32-resolution metering grid, while a fixed dispatch
    // and strided traversal keep the SSBO size independent of resolution.
    ivec2 lumSize = max(sceneSize() / 32, ivec2(1));
    ivec2 first = ivec2(gl_GlobalInvocationID.xy);
    ivec2 stepSize = ivec2(gl_NumWorkGroups.xy * gl_WorkGroupSize.xy);
    vec2 partial = vec2(0.0);
    for (int y = first.y; y < lumSize.y; y += stepSize.y)
    {
        for (int x = first.x; x < lumSize.x; x += stepSize.x)
        {
            vec2 uv = (vec2(x, y) + 0.5) / vec2(lumSize);
            vec2 blockUv = 1.0 / vec2(lumSize);
            float logSum = 0.0;
            for (int tapY = 0; tapY < MEASURE_TAPS; ++tapY)
            {
                for (int tapX = 0; tapX < MEASURE_TAPS; ++tapX)
                {
                    vec2 offset = (vec2(tapX, tapY) + 0.5) / float(MEASURE_TAPS) - 0.5;
                    float luma = getBrightness(sampleScene(uv + offset * blockUv));
                    logSum += log2(max(luma, EPS));
                }
            }
            float weight = meteringWeight(uv);
            partial += vec2(logSum / float(MEASURE_TAPS * MEASURE_TAPS) * weight, weight);
        }
    }

    uint tid = gl_LocalInvocationIndex;
    groupValues[tid] = partial;
    barrier();
    for (uint stride = 32u; stride > 0u; stride >>= 1u)
    {
        if (tid < stride) groupValues[tid] += groupValues[tid + stride];
        barrier();
    }
    if (tid == 0u)
    {
        uint index = gl_WorkGroupID.y * gl_NumWorkGroups.x + gl_WorkGroupID.x;
        meteringBlock.partials[index] = groupValues[0];
    }
}
#endif
