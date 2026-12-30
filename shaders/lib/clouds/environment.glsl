#ifndef CLOUDS_ENVIRONMENT
#define CLOUDS_ENVIRONMENT
#include "/lib/lighting/environment_map.glsl"
const ivec2 CLOUD_ENV_SIZE = ivec2({{RT_CLOUD_ENV_SIZE_X}},{{RT_CLOUD_ENV_SIZE_Y}});
const int CLOUD_SEA_SIDE = CLOUD_ENV_SIZE.y-CLOUD_ENV_SIZE.x;
const float CLOUD_SHADOW_WIDTH_KM = 4.0;

vec4 cloudEnvironment(sampler2D atlas, vec3 direction, int layer) {
    if (layer == 0 && direction.y < 0.0) return vec4(0,0,0,1);
    int side = layer == 0 ? CLOUD_SEA_SIDE : CLOUD_ENV_SIZE.x;
    vec2 texel = environmentTexel(environmentUV(direction,layer),side,layer*CLOUD_SEA_SIDE);
    return textureLod(atlas,texel/vec2(CLOUD_ENV_SIZE),0.0);
}
#endif
