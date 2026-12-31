// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/prelude.glsl"
#include "/lib/universal/buffers.glsl"
#include "/lib/post/exposure.glsl"

uniform float frameTime;

layout(local_size_x = 128, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

// Reduce the fixed set of per-work-group weighted sums.
shared vec2 totals[128];

const int REDUCE_GROUP = int(gl_WorkGroupSize.x);

void main()
{
    int tid = int(gl_LocalInvocationID.x);
    if (EXPOSURE_ADAPT_STRENGTH == 0.0)
    {
        if (tid == 0) exposureBlock.exposure = exp2(EXPOSURE_EV);
        return;
    }
    totals[tid] = meteringBlock.partials[tid];
    barrier();

    // Fixed-order tree reduction: the sum is then bit-identical every frame,
    // which matters because a slightly different average would show up as
    // exposure shimmer.
    for (int stride = REDUCE_GROUP / 2; stride > 0; stride >>= 1)
    {
        if (tid < stride)
        {
            totals[tid] += totals[tid + stride];
        }
        barrier();
    }

    if (tid != 0)
    {
        return;
    }

    float averageLog = totals[0].x / max(totals[0].y, EPS);
    exposureBlock.exposure = adaptExposure(exposureBlock.exposure,averageLog,frameTime);
}
#endif
