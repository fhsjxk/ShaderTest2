#ifndef WATER_REFLECTION
#define WATER_REFLECTION
#include "/lib/atmosphere/skyview.glsl"
#include "/lib/atmosphere/transmittance.glsl"
#include "/lib/atmosphere/sun_disc.glsl"
#include "/lib/celestial/lunar_disc.glsl"
#ifdef CLOUD_PROTOTYPE
#include "/lib/clouds/environment.glsl"
uniform sampler2D {{RT_CLOUD_ENV}};
#else
uniform sampler2D sampler_skyview;
#endif
uniform sampler2D sampler_transmit_lut;
#include "/lib/universal/buffers.glsl"

vec3 reflectedSky(vec3 ray, int layer)
{
    if (ray.y < 0.0) layer = 1;
    vec3 sun = frameBlock.sunDirection.xyz;
    float h = layer == 0 ? MIN_ALTITUDE_KM : frameBlock.sunDirection.w;
    #ifdef CLOUD_PROTOTYPE
    vec4 env = cloudEnvironment({{RT_CLOUD_ENV}},ray,layer);
    #else
    vec4 env = vec4(sampleSkyViewLUT(sampler_skyview,ray,sun,h,layer),1);
    #endif
    vec4 trans = beam(sampler_transmit_lut,h,ray.y);
    vec3 moon = frameBlock.moonDirection.xyz;
    vec3 discs = visibleSunDisc(ray,sun,trans)+lunarBackground(ray,moon,trans,vec3(0));
    return env.rgb + env.a*discs;
}

#ifdef WATER_SSR
uniform mat4 gbufferModelView;
uniform mat4 gbufferProjection;

// March from the interface in camera-relative metres. Compare radial ranges,
// rejecting discontinuities larger than a step and all sky samples.
vec4 traceWaterReflection(sampler2D scene, vec3 origin, vec3 ray)
{
    mat3 toView = mat3(gbufferModelView);
    vec3 start = toView*origin;
    vec3 direction = toView*ray;
    float stepM = 0.08;
    float t = 0.0;
    for (int i=0; i<24; ++i)
    {
        t += stepM;
        vec3 point = start + direction*t;
        vec4 clip = gbufferProjection*vec4(point,1.0);
        if (clip.w <= 0.0 || any(greaterThanEqual(abs(clip.xyz),vec3(clip.w)))) break;
        vec2 uv = clip.xy/clip.w*0.5+0.5;
        ivec2 size = textureSize(scene,0);
        vec4 hit = texelFetch(scene,min(ivec2(uv*vec2(size)),size-1),0);
        float delta = length(point)-hit.a;
        if (hit.a > 0.0 && delta >= 0.0 && delta <= min(stepM,0.5))
            return vec4(hit.rgb,t);
        stepM *= 1.2;
    }
    return vec4(0);
}
#endif
#endif
