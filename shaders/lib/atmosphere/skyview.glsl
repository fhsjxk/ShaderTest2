// Sky-view LUT sampling
//
// Depends on constants and scene (for SKYVIEW_GROUND_FRACTION). The LUT stores
// radiance in colour units, so the sampled value needs no conversion.

#ifndef ATMOSPHERE_SKYVIEW
#define ATMOSPHERE_SKYVIEW

#include "/lib/prelude.glsl"
#include "/lib/atmosphere/constants.glsl"
#include "/lib/atmosphere/scene.glsl"

// Both passes use world directions. The horizon separates the two latitude bands.
vec3 skyViewDirection(vec2 uv)
{
    float h = SKYVIEW_GROUND_FRACTION;
    float latitude = (uv.y - h) / (uv.y < h ? h : 1.0 - h) * (0.5 * PI);
    float phi = (uv.x - 0.5) * (2.0 * PI);
    return vec3(cos(latitude) * cos(phi), sin(latitude), cos(latitude) * sin(phi));
}

vec3 sampleSkyViewLUT(sampler2D skyViewLUT, vec3 dir)
{
    float h = SKYVIEW_GROUND_FRACTION;
    float latitude = asin(clamp(dir.y, -1.0, 1.0)) / (0.5 * PI);
    float v = h + latitude * (latitude < 0.0 ? h : 1.0 - h);
    float u = dot(dir.xz, dir.xz) > 0.0 ? atan(dir.z, dir.x) / (2.0 * PI) + 0.5 : 0.5;
    float halfTexel = 0.5 / float(textureSize(skyViewLUT, 0).y);
    return textureLod(skyViewLUT, vec2(u, clamp(v, halfTexel, 1.0 - halfTexel)), 0.0).rgb;
}

#endif
