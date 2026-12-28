#ifndef DEBUG_TRANSPARENCY
#define DEBUG_TRANSPARENCY
#include "/lib/prelude.glsl"
#include "/lib/materials/vanilla.glsl"

// The existing HDR blend overwrites with alpha 1, or weights later draws
// more heavily with alpha 0.5. Only fragments passing depth tests contribute.
vec4 interfaceColor(int id, bool front, bool hand) {
    vec3 tint = vec3(1.0,0.0,1.0);
    if (hand) tint = vec3(1.0,0.1,0.1);
    else if (id == MAT_WATER) tint = vec3(0.0,0.55,1.0);
    else if (id == MAT_GLASS) tint = vec3(1.0,0.8,0.0);
    return vec4(front ? tint : tint * 0.35, TRANSPARENCY_VIEW == 1 ? 1.0 : 0.5);
}
#endif
