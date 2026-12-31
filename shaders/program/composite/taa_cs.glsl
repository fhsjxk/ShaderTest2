#include "/lib/prelude.glsl"
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
#ifdef TAA_ENABLED
const vec2 workGroupsRender = vec2(1.0, 1.0);
#include "/lib/temporal/resolve.glsl"
layout(rg16f) uniform writeonly image2D img_velocity;

void main()
{
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = textureSize({{RT_HDR}},0);
    if (any(greaterThanEqual(pixel,size))) return;

    vec4 current = texelFetch({{RT_HDR}},pixel,0);
    current.a = temporalDepth(pixel, size, current.a);
    vec2 velocity;
    vec3 color = resolveTemporal(pixel,size,current,velocity);
    imageStore(img_velocity,pixel,vec4(velocity,0,0));
    vec4 result = vec4(guardHalf(color),current.a);
    if ((frameCounter & 1) == 0) imageStore(img_taa_even,pixel,result);
    else                         imageStore(img_taa_odd,pixel,result);

    if (all(equal(pixel,ivec2(0)))) frameBlock.historyState.x = frameCounter;
}
#else
const ivec3 workGroups = ivec3(1,1,1);
void main()
{
}
#endif
