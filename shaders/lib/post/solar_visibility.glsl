#ifndef POST_SOLAR_VISIBILITY
#define POST_SOLAR_VISIBILITY
#include "/lib/atmosphere/sun_disc.glsl"
#include "/lib/atmosphere/transmittance.glsl"

uniform mat4 gbufferProjection;
uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform sampler2D depthtex0;
#ifdef DISTANT_HORIZONS
uniform sampler2D sampler_opaque;
#endif
uniform sampler2D sampler_transmit_lut;
#ifdef CLOUD_PROTOTYPE
uniform sampler2D {{RT_HALF}};
#endif

vec3 sampleSolarDisc(vec2 p) {
    vec3 sun = normalize(sunPosition);
    if (sun.z >= SUN_SIN_RADIUS) return vec3(0);
    vec3 axis = abs(sun.y) < 0.99 ? vec3(0,1,0) : vec3(1,0,0);
    vec3 right = normalize(cross(sun, axis));
    vec3 up = cross(right, sun);
    vec2 q = p*SUN_SIN_RADIUS;
    vec3 ray = sun*sqrt(1.0-dot(q,q)) + right*q.x + up*q.y;
    vec4 clip = gbufferProjection * vec4(ray, 0.0);
    if (clip.w <= 0.0 || any(greaterThanEqual(abs(clip.xy), vec2(clip.w)))) return vec3(0);
    vec2 uv = 0.5 + 0.5 * clip.xy / clip.w;
    ivec2 size = textureSize(depthtex0, 0);
    ivec2 px = min(ivec2(uv * vec2(size)), size - 1);
    if (texelFetch(depthtex0, px, 0).r < 1.0) return vec3(0);

    #ifdef DISTANT_HORIZONS
    if (texelFetch(sampler_opaque,px,0).a > 0.0) return vec3(0);
    #endif
    float mu = (mat3(gbufferModelViewInverse) * ray).y;
    vec3 transmission = projectLight(beam(sampler_transmit_lut, cameraAltitudeKm(), mu));
    #ifdef CLOUD_PROTOTYPE
    vec2 border = 0.5 / vec2(textureSize({{RT_HALF}}, 0));
    transmission *= textureLod({{RT_HALF}}, clamp(uv, border, 1.0 - border), 0.0).a;
    #endif
    return transmission;
}
#endif
