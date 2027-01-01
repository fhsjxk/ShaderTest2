#include "/lib/gi/visibility.glsl"

#ifdef RSM_GI
layout(local_size_x = 8, local_size_y = 4, local_size_z = 4) in;
const ivec3 workGroups = ivec3(8, 8, 16);

void main()
{
    ivec3 cell = ivec3(gl_GlobalInvocationID);
    if (!insideGIGrid(cell)) return;
    giGrid.distances[giCellIndex(cell)] = buildGIDistances(cell);
}
#else
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

void main()
{
}
#endif
