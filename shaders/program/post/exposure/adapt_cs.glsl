// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/prelude.glsl"
#include "/lib/universal/buffers.glsl"
#include "/lib/post/exposure.glsl"
#include "/lib/post/solar_visibility.glsl"

uniform sampler2D {{RT_LUM}};
uniform float frameTime;

layout(local_size_x = 256, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

// One work group in one dispatch: the blocks are strided across the invocations
// and reduced through shared memory. The previous single-invocation loop was
// fine at 1080p (1980 blocks) but put every fetch on one dependency chain, and
// at 4K the buffer holds 8040 blocks.
shared float blockSum[256];
shared float blockWeight[256];

const int REDUCE_GROUP = int(gl_WorkGroupSize.x);
shared vec3 solarSamples[REDUCE_GROUP];

void measureSun(int tid) {
    solarSamples[tid] = sampleSolarDisc(tid, REDUCE_GROUP);
    barrier();
    for (int stride = REDUCE_GROUP / 2; stride > 0; stride >>= 1) {
        if (tid < stride) solarSamples[tid] += solarSamples[tid + stride];
        barrier();
    }
    if (tid == 0) {
        vec3 visible = solarSamples[0] / float(REDUCE_GROUP);
        exposureBlock.flareR = visible.r;
        exposureBlock.flareG = visible.g;
        exposureBlock.flareB = visible.b;
    }
}

void main()
{
    int tid = int(gl_LocalInvocationID.x);
    if (SUN_FLARE_GAIN > 0.0) measureSun(tid);
    if (EXPOSURE_ADAPT_STRENGTH == 0.0) {
        if (tid == 0) exposureBlock.exposure = exp2(EXPOSURE_EV);
        return;
    }
    ivec2 lumSize = textureSize({{RT_LUM}}, 0);
    int total = lumSize.x * lumSize.y;

    // Weighted sum of the per-block log2(luma). Consecutive invocations read
    // consecutive texels, so the fetches coalesce.
    float localSum = 0.0;
    float localWeight = 0.0;
    for (int i = tid; i < total; i += REDUCE_GROUP)
    {
        vec2 value = texelFetch({{RT_LUM}}, ivec2(i % lumSize.x, i / lumSize.x), 0).rg;
        localSum    += value.x * value.y;
        localWeight += value.y;
    }

    blockSum[tid] = localSum;
    blockWeight[tid] = localWeight;
    barrier();

    // Fixed-order tree reduction: the sum is then bit-identical every frame,
    // which matters because a slightly different average would show up as
    // exposure shimmer.
    for (int stride = REDUCE_GROUP / 2; stride > 0; stride >>= 1)
    {
        if (tid < stride)
        {
            blockSum[tid]    += blockSum[tid + stride];
            blockWeight[tid] += blockWeight[tid + stride];
        }
        barrier();
    }

    if (tid != 0)
    {
        return;
    }

    float averageLog = blockSum[0] / max(blockWeight[0], EPS);
    exposureBlock.exposure = adaptExposure(exposureBlock.exposure,averageLog,frameTime);
}
#endif
