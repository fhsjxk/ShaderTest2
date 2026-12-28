#ifndef POST_SOLAR_VISIBILITY
#define POST_SOLAR_VISIBILITY
#include "/lib/atmosphere/sun_disc.glsl"
#include "/lib/atmosphere/transmittance.glsl"

uniform mat4 gbufferProjection;
uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform sampler2D depthtex0;
uniform sampler2D sampler_transmit_lut;
#ifdef TEMP_VOLUMETRIC_CLOUDS
uniform sampler2D sampler_volume;
#endif

// Equal-area samples on the full solar disc. Offscreen, occluded and
// below-horizon samples count as zero and stay in the denominator.
vec3 sampleSolarDisc(int index, int count) {
    vec3 sun = normalize(sunPosition);
    if (sun.z >= SUN_SIN_RADIUS) return vec3(0);
    vec3 axis = abs(sun.y) < 0.99 ? vec3(0,1,0) : vec3(1,0,0);
    vec3 right = normalize(cross(sun, axis));
    vec3 up = cross(right, sun);
    float r = SUN_SIN_RADIUS * sqrt((float(index) + 0.5) / float(count));
    float phi = float(index) * 2.39996323;
    vec3 ray = sun * sqrt(1.0 - r*r) + r * (right*cos(phi) + up*sin(phi));
    vec4 clip = gbufferProjection * vec4(ray, 0.0);
    if (clip.w <= 0.0 || any(greaterThanEqual(abs(clip.xy), vec2(clip.w)))) return vec3(0);
    vec2 uv = 0.5 + 0.5 * clip.xy / clip.w;
    ivec2 size = textureSize(depthtex0, 0);
    ivec2 px = min(ivec2(uv * vec2(size)), size - 1);
    if (texelFetch(depthtex0, px, 0).r < 1.0) return vec3(0);

    float mu = (mat3(gbufferModelViewInverse) * ray).y;
    vec3 transmission = projectLight(beam(sampler_transmit_lut, cameraAltitudeKm(), mu));
    #ifdef TEMP_VOLUMETRIC_CLOUDS
    vec2 border = 0.5 / vec2(textureSize(sampler_volume, 0));
    transmission *= textureLod(sampler_volume, clamp(uv, border, 1.0 - border), 0.0).a;
    #endif
    return transmission;
}
#endif
