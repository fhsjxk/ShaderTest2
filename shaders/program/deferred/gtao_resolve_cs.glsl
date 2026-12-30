#include "/lib/prelude.glsl"
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
#ifdef USE_GTAO
#include "/lib/temporal/gtao.glsl"
const vec2 workGroupsRender = vec2(1.0,1.0);

void main()
{
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = textureSize(depthtex0,0);
    if (any(greaterThanEqual(pixel,size))) return;
    vec4 result = resolveGTAO(pixel,size);
    if ((frameCounter&1)==0) imageStore(img_gtao_even,pixel,result);
    else                    imageStore(img_gtao_odd,pixel,result);
}
#else
const ivec3 workGroups = ivec3(1,1,1);
void main()
{
}
#endif
