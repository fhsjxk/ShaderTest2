// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/post/bloom.glsl"

// Tent upsample of one bloom level into the next finer one. The finer level
// already holds its own downsample result, so this pass accumulates:
// each invocation reads only its own texel of the destination and adds the
// tent-filtered coarser level, which keeps it race free without blending.
//
// The buffer pair and the dispatch scale are injected by the build; see the note
// in downsample_cs.glsl.
uniform sampler2D BLOOM_SRC;

// Read-write image: not `writeonly` because the accumulation reads the texel
// written by the previous pass.
layout({{RT_BLOOM1_FORMAT}}) uniform image2D BLOOM_DST_IMG;

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
// The destination is one level finer than the source level being read.
const vec2 workGroupsRender = vec2(BLOOM_SCALE, BLOOM_SCALE);

void main()
{
    ivec2 pixelCoordinate = ivec2(gl_GlobalInvocationID.xy);
    ivec2 dstSize = imageSize(BLOOM_DST_IMG);

    // Same cut-off as the downsample side: once the level is a single texel there
    // is nothing left to accumulate into.
    if (max(dstSize.x, dstSize.y) <= 1)
    {
        return;
    }

    if (any(greaterThanEqual(pixelCoordinate, dstSize)))
    {
        return;
    }

    vec2 uv    = (vec2(pixelCoordinate) + 0.5) / vec2(dstSize);
    vec2 texel = 1.0 / vec2(textureSize(BLOOM_SRC, 0)) * max(BLOOM_SPREAD, 1.0);

    vec4 coarse = upsampleTent(BLOOM_SRC, uv, texel);
    vec3 fine = imageLoad(BLOOM_DST_IMG, pixelCoordinate).rgb;
    // A running mean avoids overflow from summing several bright FP16 levels.
    float count = coarse.a + 1.0;
    vec3 mean = mix(fine, coarse.rgb, coarse.a / count);
    imageStore(BLOOM_DST_IMG, pixelCoordinate, vec4(guardHalf(mean), count));
}
#endif
