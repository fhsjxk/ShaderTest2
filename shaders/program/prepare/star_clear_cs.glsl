#include "/lib/prelude.glsl"
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
#include "/lib/stars/bins.glsl"
const ivec3 workGroups = ivec3(64, 64, 1);
void main() {
    bins.heads[starTileIndex(ivec2(gl_GlobalInvocationID.xy))] = STAR_END;
}
