#ifndef DEFERRED_SKY
#define DEFERRED_SKY
#include "/lib/deferred/bindings.glsl"
uniform sampler2D {{RT_HDR}};
uniform sampler2D sampler_sky;
#include "/lib/atmosphere/transmittance.glsl"
#include "/lib/atmosphere/skyview.glsl"
#include "/lib/atmosphere/sun_disc.glsl"
#include "/lib/celestial/lunar_surface.glsl"
#ifdef COMPUTE_STARS
#include "/lib/stars/resolve.glsl"
#endif
#if defined(SKY_HUE_1D) && !defined(ENABLE_SPECTRAL) && SKY_TEST_MODEL == 0
#include "/lib/atmosphere/sky_hue.glsl"
#endif

vec3 shadeSky(ivec2 pixelCoordinate, vec2 uv, vec3 viewDir)
{
    float altitude = cameraAltitudeKm();
    vec4 trans = beam(sampler_transmit_lut,altitude,viewDir.y);

    #ifdef COMPUTE_STARS
    vec3 stars = resolveStars(pixelCoordinate);
    #else
    vec3 stars = texelFetch({{RT_HDR}}, pixelCoordinate, 0).rgb;
    #endif

    vec3 sky;
    #if defined(ATM_SKYVIEW) && SKY_TEST_MODEL == 0
    if (altitude < ATMOSPHERE_THICKNESS_KM)
        sky = sampleSkyViewLUT(sampler_skyview,viewDir,frameBlock.sunDirection.xyz,altitude,1);
    else
    #endif
        sky = textureLod(sampler_sky,uv,0.0).rgb;
    #if defined(SKY_HUE_1D) && !defined(ENABLE_SPECTRAL) && SKY_TEST_MODEL == 0
    sky = correctSkyHue(sky);
    #endif
    sky += lunarBackground(viewDir,worldMoonDirection(gbufferModelViewInverse),
                           frameBlock.sunDirection.xyz,trans,stars*projectTransmission(trans));
    sky += visibleSunDisc(viewDir,frameBlock.sunDirection.xyz,trans);
    return guardHalf(sky);
}
#endif
