#ifndef TEMP_CLOUD_ENVIRONMENT
#define TEMP_CLOUD_ENVIRONMENT
#include "/lib/prelude.glsl"
// TEMPORARY. Warped solar-relative clear sky cannot represent asymmetric
// weather. Store the low-frequency result over a full turn in world space.
const ivec2 CLOUD_ENV_SIZE = ivec2({{IMG_CLOUD_ENV_SIZE_X}},{{IMG_CLOUD_ENV_SIZE_Y}}/2);
const float CLOUD_SHADOW_WIDTH_KM = 4.0;

float cloudLongitude(vec3 direction) {
    if (dot(direction.xz,direction.xz)<1e-10) return 0.0;
    return fract(atan(direction.z,direction.x)*(0.5*INV_PI));
}
vec4 cloudEnvironment(sampler2D atlas, vec3 direction, int layer) {
    vec2 uv = vec2(cloudLongitude(direction),acos(clamp(direction.y,-1.0,1.0))*INV_PI);
    vec2 texel = uv*vec2(CLOUD_ENV_SIZE-1) + 0.5;
    texel.y += float(layer*CLOUD_ENV_SIZE.y);
    return textureLod(atlas,texel/vec2(CLOUD_ENV_SIZE*ivec2(1,2)),0.0);
}
#endif
