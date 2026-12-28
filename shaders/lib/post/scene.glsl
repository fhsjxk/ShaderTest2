#ifndef POST_SCENE
#define POST_SCENE
#include "/lib/prelude.glsl"

// Metering, the first bloom level and final output consume the same linear,
// unexposed scene. Neither history texture is bound with temporal AA off.
#ifdef ENABLE_TAA
uniform int frameCounter;
uniform sampler2D sampler_taa_even;
uniform sampler2D sampler_taa_odd;

ivec2 sceneSize() {
    return textureSize(sampler_taa_even,0);
}

vec3 sceneTexel(ivec2 pixel) {
    return (frameCounter & 1) == 0 ? texelFetch(sampler_taa_even,pixel,0).rgb
                                  : texelFetch(sampler_taa_odd,pixel,0).rgb;
}

vec3 sampleScene(vec2 uv) {
    vec2 border = 0.5 / vec2(sceneSize());
    uv = clamp(uv,border,1.0-border);
    return (frameCounter & 1) == 0 ? textureLod(sampler_taa_even,uv,0.0).rgb
                                  : textureLod(sampler_taa_odd,uv,0.0).rgb;
}
#else
uniform sampler2D {{RT_HDR}};

ivec2 sceneSize() { return textureSize({{RT_HDR}},0); }
vec3 sceneTexel(ivec2 pixel) { return texelFetch({{RT_HDR}},pixel,0).rgb; }
vec3 sampleScene(vec2 uv) { return textureLod({{RT_HDR}},uv,0.0).rgb; }
#endif
#endif
