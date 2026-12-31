#ifndef LIGHTING_RAW_ENVIRONMENT
#define LIGHTING_RAW_ENVIRONMENT
#include "/lib/atmosphere/skyview.glsl"
#include "/lib/lighting/environment_map.glsl"
#ifdef CLOUD_PROTOTYPE
#include "/lib/clouds/environment.glsl"
uniform sampler2D {{RT_ENVIRONMENT}};
#else
uniform sampler2D sampler_skyview;
#endif

// RGB is sky radiance without discs. Alpha transmits the celestial background.
vec4 sampleRawEnvironment(vec3 direction, int layer, vec3 sun, float altitudeKm)
{
    #ifdef CLOUD_PROTOTYPE
    return cloudEnvironment({{RT_ENVIRONMENT}}, direction, layer);
    #else
    if (layer == 0 && direction.y < 0.0) return vec4(0, 0, 0, 1);
    return vec4(sampleSkyViewLUT(sampler_skyview, direction, sun, altitudeKm, layer), 1);
    #endif
}

// SH quadrature already knows the folded SkyView coordinates. Avoid
// inverting the direction mapping for every clear-sky sample.
vec3 sampleSkyQuadrature(vec3 direction, float meridianU, float signedRow)
{
    #ifdef CLOUD_PROTOTYPE
    return cloudEnvironment({{RT_ENVIRONMENT}}, direction, 1).rgb;
    #else
    float v = 0.5 + 0.5 * sign(signedRow) * sqrt(abs(signedRow));
    return sampleSkyViewUnit(sampler_skyview, vec2(meridianU, v), 1);
    #endif
}
#endif
