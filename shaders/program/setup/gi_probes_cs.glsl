#include "/lib/prelude.glsl"
#ifdef USE_RSM_FAR
#include "/lib/gi/probes.glsl"
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;
const ivec3 workGroups = ivec3(8, 4, 8);

void main()
{
    giProbes.cells[probeIndex(ivec3(gl_GlobalInvocationID))] = uvec4(0);
}
#else
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);
void main()
{
}
#endif
