#ifndef LIGHTING_SURFACE_LIGHT
#define LIGHTING_SURFACE_LIGHT
#include "/lib/lighting/lightmap.glsl"
#include "/lib/lighting/sky_sh.glsl"
#include "/lib/lighting/shadow.glsl"
#include "/lib/atmosphere/transmittance.glsl"
#ifdef CLOUD_PROTOTYPE
#include "/lib/clouds/shadow.glsl"
#endif

vec3 surfaceIrradiance(vec3 offsetM, vec3 L)
{
    #ifdef ATM_PER_PIXEL_LIGHT
    return SUN_IRRADIANCE * frameBlock.directIrradiance.w * surfaceBeam(sampler_transmit_lut, offsetM, L);
    #else
    return frameBlock.directIrradiance.rgb;
    #endif
}

// Only mapped solar occlusion affects sky diffuse. Cloud and contact shadows
// attenuate the direct beam, as does the skylight fallback outside the map.
vec3 attenuateBeam(vec3 irradiance, vec3 viewPosition, vec3 receiver, float skylight,
                   ivec2 pixel, out float solarOcclusion)
{
    solarOcclusion = 0.0;
    if (!any(greaterThan(irradiance, vec3(0)))) return vec3(0);
    ShadowVisibility shadow = directVisibility(viewPosition, receiver, skylight, pixel);
    vec3 sun = frameBlock.sunDirection.xyz;
    vec3 L = frameBlock.directDirection.xyz;
    if (dot(L, sun) > 0.0) solarOcclusion = shadow.mappedOcclusion * smoothstep(0.0, 0.05, sun.y);
    #ifdef CLOUD_PROTOTYPE
    shadow.direct *= cloudShadow(mat3(gbufferModelViewInverse) * viewPosition, L);
    #endif
    return irradiance * shadow.direct;
}

vec3 shadowedSkyIrradiance(vec3 sky, vec3 normal, float transmission, float solarOcclusion)
{
    #ifdef SKY_CIRCUMSOLAR_SH
    if (solarOcclusion > 0.0)
    {
        vec3 aureole = circumsolarIrradiance(normal);
        if (transmission > 0.0)
            aureole = mix(aureole, circumsolarIrradiance(-normal), transmission);
        // Band-limited SH can overshoot the full sky near the terminator.
        sky -= solarOcclusion * min(sky, aureole);
    }
    #endif
    #ifdef SKY_SHADOW_MULTIPLIER
    sky *= mix(1.0, SKY_SHADOW_FACTOR, solarOcclusion);
    #endif
    return sky;
}
#endif
