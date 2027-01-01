#include "/lib/gi/visibility.glsl"

#ifdef RSM_GI
layout(local_size_x = 128, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(768, 1, 1);

void main()
{
    uint index = gl_GlobalInvocationID.x;
    if (index < giGrid.occupied.length()) giGrid.occupied[index] = 0u;
}
#else
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

void main()
{
}
#endif
