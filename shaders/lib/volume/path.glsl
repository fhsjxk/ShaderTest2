#ifndef VOLUME_PATH
#define VOLUME_PATH
#include "/lib/volume/interface.glsl"
#include "/lib/utility/projection.glsl"
#include "/lib/universal/buffers.glsl"

uniform sampler2D sampler_opaque;
uniform sampler2D {{RT_LIGHTMAP}};
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;
uniform int frameCounter;
uniform int isEyeInWater;

// Signed first boundary in metres: positive terrain, zero sky, negative water.
float volumeBoundary(float bottom, float interfaceCode)
{
    return interfaceCode < 0.0 ? interfaceCode : bottom;
}

vec3 viewRay(vec2 uv)
{
    return normalize(viewRayVector(gbufferProjectionInverse,uv));
}

#include "/lib/temporal/half_grid.glsl"

#include "/lib/utility/sampling.glsl"
#include "/lib/utility/noise.glsl"
float volumeJitter(ivec2 pixel)
{
    float noise = interleavedGradientNoise(vec2(pixel));
    #ifdef TAA_ENABLED
    noise = temporalSequence(noise,frameCounter).x;
    #endif
    return noise;
}
#endif
