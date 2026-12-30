#include "/lib/prelude.glsl"
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
#ifdef USE_GTAO
#include "/lib/temporal/half_grid.glsl"
#include "/lib/lighting/gtao.glsl"
layout(rgba16f) uniform writeonly image2D {{RT_HALF_IMG}};
const vec2 workGroupsRender = vec2({{RT_HALF_SIZE_X}}, {{RT_HALF_SIZE_Y}});

void main()
{
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = imageSize({{RT_HALF_IMG}});
    if (any(greaterThanEqual(pixel,size))) return;
    ivec2 full = textureSize(depthtex0,0);
    ivec2 tap = halfGridTap(pixel,size,full,frameCounter);
    imageStore({{RT_HALF_IMG}},pixel,integrateGTAO(tap,full));
}
#else
const ivec3 workGroups = ivec3(1,1,1);
void main()
{
}
#endif
