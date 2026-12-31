// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/prelude.glsl"
#include "/lib/post/bloom.glsl"
#include "/lib/universal/buffers.glsl"

// 13-tap downsample (COD:AW kernel). Level 0 reads the scene and applies the
// bright-pass prefilter; every other level reads the previous, larger level.
//
// The buffer pair and the dispatch scale are injected by the build, because one
// source serves every level and a single source cannot name the slots
// dynamically. BLOOM_LEVEL is only used for the level-0 prefilter below.
#if BLOOM_LEVEL == 0
#include "/lib/post/scene.glsl"
#else
uniform sampler2D BLOOM_SRC;
#endif
layout({{RT_HALF_FORMAT}}) uniform writeonly image2D BLOOM_DST_IMG;

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
// Relative dispatch size. Iris reads this from the *preprocessed* source with a
// plain float parse, so both components have to be numeric literals. An
// expression such as vec2(0.5 / float(1 << BLOOM_LEVEL)) is silently ignored and
// the pass quietly dispatches at full screen resolution instead.
const vec2 workGroupsRender = vec2(BLOOM_SCALE, BLOOM_SCALE);

void main()
{
    ivec2 pixelCoordinate = ivec2(gl_GlobalInvocationID.xy);
    ivec2 dstSize = imageSize(BLOOM_DST_IMG);

    if (any(greaterThanEqual(pixelCoordinate, dstSize))) return;
    // Explicitly mark a collapsed level absent, independent of Iris clear alpha.
    if (max(dstSize.x, dstSize.y) <= 1)
    {
        imageStore(BLOOM_DST_IMG, pixelCoordinate, vec4(0.0));
        return;
    }

    vec2 uv    = (vec2(pixelCoordinate) + 0.5) / vec2(dstSize);
    #if BLOOM_LEVEL == 0
    vec2 texel = 1.0 / vec2(sceneSize());
    vec3 color = downsample13({{RT_HDR}}, uv, texel);
    color = guardHalf(color * exposureBlock.exposure);
    #if BLOOM_MODE == 1
    color = bloomPrefilter(color);
    #endif
    #else
    vec2 texel = 1.0 / vec2(textureSize(BLOOM_SRC, 0));
    vec3 color = downsample13(BLOOM_SRC, uv, texel);
    #endif

    imageStore(BLOOM_DST_IMG, pixelCoordinate, vec4(color, 1.0));
}
#endif
