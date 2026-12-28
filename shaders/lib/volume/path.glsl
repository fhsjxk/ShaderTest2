#ifndef VOLUME_PATH
#define VOLUME_PATH
#include "/lib/volume/interface.glsl"
#include "/lib/universal/buffers.glsl"

uniform sampler2D sampler_opaque;
uniform sampler2D {{RT_LIGHTMAP}};
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;
uniform int frameCounter;
uniform int isEyeInWater;

// Signed first boundary in metres: positive terrain, zero sky, negative water.
float volumeBoundary(float bottom, float interfaceCode) {
    return interfaceCode < 0.0 ? interfaceCode : bottom;
}

vec3 viewRay(vec2 uv) {
    return normalize((gbufferProjectionInverse * vec4(uv * 2.0 - 1.0, 0.0, 1.0)).xyz);
}

// Cycle all four full-resolution positions of a 2x2 footprint.
vec2 volumeOffset() {
    #ifdef ENABLE_TAA
    int phase = frameCounter & 3;
    return vec2(phase & 1, (phase >> 1) ^ (phase & 1)) - 0.5;
    #else
    return vec2(0.5);
    #endif
}

float volumeJitter(ivec2 pixel) {
    float seed = fract(dot(vec2(pixel), vec2(0.06711056, 0.00583715)));
    float noise = fract(52.9829189 * seed);
    #ifdef ENABLE_TAA
    noise = fract(noise + float(frameCounter & 63) * 0.61803399);
    #endif
    return noise;
}
#endif
