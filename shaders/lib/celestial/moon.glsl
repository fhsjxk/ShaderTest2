#ifndef CELESTIAL_MOON
#define CELESTIAL_MOON
#include "/lib/atmosphere/constants.glsl"
uniform vec3 moonPosition;

// NASA Moon Fact Sheet: geometric albedo, mean radius and orbital distance.
// https://nssdc.gsfc.nasa.gov/planetary/factsheet/moonfact.html
const float MOON_ALBEDO = 0.12;
const float MOON_SIN_RADIUS = 1737.4 / 384400.0;

vec3 worldMoonDirection(mat4 inverseView) {
    return normalize(mat3(inverseView)*moonPosition);
}

// Analytic sphere approximation for scene illuminance. The disc itself
// uses the mapped normal and the same geometric Sun-Moon angle.
float moonToSunRatio(vec3 moon, vec3 sun) {
    float cosine = clamp(dot(-moon,sun),-1.0,1.0);
    float angle = acos(cosine);
    float fraction = (sin(angle)+(PI-angle)*cosine)*INV_PI;
    return MOON_ALBEDO*MOON_SIN_RADIUS*MOON_SIN_RADIUS*saturate(fraction);
}
#endif
