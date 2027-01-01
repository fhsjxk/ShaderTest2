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

#ifdef RSM_GI
uniform sampler2D {{RT_PLANET}};
#endif

// SH quadrature already knows the folded SkyView coordinates. Avoid
// inverting the direction mapping for every clear-sky sample.
vec3 sampleSkyQuadrature(vec3 direction, float meridianU, float signedRow)
{
    float v = 0.5 + 0.5 * sign(signedRow) * sqrt(abs(signedRow));
    #ifdef CLOUD_PROTOTYPE
    vec4 env = cloudEnvironment({{RT_ENVIRONMENT}}, direction, 1);
    #else
    vec4 env = vec4(sampleSkyViewUnit(sampler_skyview, vec2(meridianU, v), 1), 1);
    #endif
    #ifdef RSM_GI
    if (signedRow > 0.0)
    {
        // Match SkyView's texel centres. Cloud alpha approximates the
        // surviving ground contribution through the low-frequency cloud layer.
        vec2 texel = vec2(meridianU, v) * vec2(SKY_SIZE - 1) + 0.5;
        texel.y -= float(SKY_SIZE.y / 2);
        vec2 size = vec2(textureSize({{RT_PLANET}}, 0));
        vec2 uv = clamp(texel, vec2(0.5), size - 0.5) / size;
        env.rgb = max(env.rgb - env.a * textureLod({{RT_PLANET}}, uv, 0.0).rgb, vec3(0));
    }
    #endif
    return env.rgb;
}
#endif
