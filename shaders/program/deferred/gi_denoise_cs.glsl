#include "/lib/prelude.glsl"
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
#ifdef RSM_GI
#include "/lib/gi/denoise.glsl"
layout(rgba16f) uniform writeonly image2D {{RT_GI_HISTORY_IMG}};
#ifdef USE_RSM_TEMPORAL
uniform int frameCounter;
layout(rgba8) uniform writeonly image2D {{RT_GI_METADATA_IMG}};
#endif
const vec2 workGroupsRender = vec2({{RT_GI_HISTORY_SIZE_X}}, {{RT_GI_HISTORY_SIZE_Y}});

void main()
{
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = imageSize({{RT_GI_HISTORY_IMG}});
    if (any(greaterThanEqual(pixel, size))) return;
    vec4 metadata;
    vec4 filtered = denoiseGI(pixel, size, metadata);
    imageStore({{RT_GI_HISTORY_IMG}}, pixel, filtered);
    #ifdef USE_RSM_TEMPORAL
    metadata.a = float(frameCounter & 255) / 255.0;
    imageStore({{RT_GI_METADATA_IMG}}, pixel, metadata);
    #endif
}
#else
const ivec3 workGroups = ivec3(1, 1, 1);
void main()
{
}
#endif
