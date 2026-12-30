#ifndef DEFERRED_SKY
#define DEFERRED_SKY
#include "/lib/deferred/bindings.glsl"
uniform sampler2D {{RT_SKY}};
#include "/lib/atmosphere/transmittance.glsl"
#include "/lib/atmosphere/skyview.glsl"
#include "/lib/atmosphere/sun_disc.glsl"
#include "/lib/celestial/lunar_disc.glsl"
#include "/lib/stars/resolve.glsl"
#if defined(ATM_HUE_1D) && !defined(ATM_SPECTRAL) && ATM_TEST_MODEL == 0
#include "/lib/atmosphere/sky_hue.glsl"
#endif

vec3 shadeSky(ivec2 pixelCoordinate, vec2 uv, vec3 viewDir)
{
    float altitude = frameBlock.sunDirection.w;
    vec4 trans = beam(sampler_transmit_lut,altitude,viewDir.y);

    vec3 stars = resolveStars(pixelCoordinate, vec2(viewWidth, viewHeight));

    vec3 sky;
    #if defined(ATM_SKYVIEW) && ATM_TEST_MODEL == 0
    if (altitude < ATMOSPHERE_THICKNESS_KM)
        sky = sampleSkyViewLUT(sampler_skyview,viewDir,frameBlock.sunDirection.xyz,altitude,1);
    else
    #endif
        sky = textureLod({{RT_SKY}},uv,0.0).rgb;
    #if defined(ATM_HUE_1D) && !defined(ATM_SPECTRAL) && ATM_TEST_MODEL == 0
    sky = correctSkyHue(sky);
    #endif
    sky += lunarBackground(viewDir,frameBlock.moonDirection.xyz,
                           trans,stars*projectTransmission(trans));
    sky += visibleSunDisc(viewDir,frameBlock.sunDirection.xyz,trans);
    return guardHalf(sky);
}
#endif
