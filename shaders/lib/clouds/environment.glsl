#ifndef CLOUDS_ENVIRONMENT
#define CLOUDS_ENVIRONMENT
#include "/lib/lighting/environment_map.glsl"
const float CLOUD_SHADOW_WIDTH_KM = 4.0;

vec4 cloudEnvironment(sampler2D atlas, vec3 direction, int layer)
{
    if (layer == 0 && direction.y < 0.0) return vec4(0,0,0,1);
    int side = layer == 0 ? CLOUD_SEA_SIDE : CLOUD_CAMERA_SIDE;
    vec2 texel = environmentTexel(environmentUV(direction,layer),side,layer*CLOUD_SEA_SIDE);
    return textureLod(atlas,texel/vec2(ENVIRONMENT_ATLAS_SIZE),0.0);
}
#endif
