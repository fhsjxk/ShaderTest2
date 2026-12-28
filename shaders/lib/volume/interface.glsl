#ifndef VOLUME_INTERFACE
#define VOLUME_INTERFACE
#include "/lib/prelude.glsl"

// RGBA16F supports exact integers through 2048. Two 5-bit values per
// channel preserve tint and the fraction entering the transmitted ray.
// A negative R distinguishes an interface from the original lightmap.
vec4 encodeWaterPath(float distanceM, vec3 tint, float through) {
    vec4 q = round(clamp(vec4(tint, through), 0.0, 1.0) * 31.0);
    return vec4(-min(distanceM, HALF_MAX), q.xz * 32.0 + q.yw, 1.0);
}

vec4 decodeWaterPath(vec2 packedPath) {
    vec2 high = floor(packedPath / 32.0);
    vec2 low = packedPath - 32.0 * high;
    return vec4(high.x, low.x, high.y, low.y) / 31.0;
}
#endif
