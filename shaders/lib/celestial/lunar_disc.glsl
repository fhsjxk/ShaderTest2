#ifndef CELESTIAL_LUNAR_DISC
#define CELESTIAL_LUNAR_DISC
#include "/lib/celestial/moon.glsl"
uniform sampler2D {{RT_CELESTIAL}};

vec3 lunarBackground(vec3 ray, vec3 moon, vec4 trans, vec3 background) {
    if (dot(ray,moon) <= 0.0) return background;
    vec3 offset = cross(ray,moon)/MOON_SIN_RADIUS;
    if (dot(offset,offset) >= 1.0) return background;
    vec2 p = (ray*lunarBasis(moon)).xy/MOON_SIN_RADIUS;
    vec2 uv = clamp(p*0.5+0.5,0.5/512.0,1.0-0.5/512.0);
    vec4 disc = textureLod({{RT_CELESTIAL}},uv*vec2(0.5,1.0),0.0);
    return disc.rgb*projectLight(trans) + (1.0-disc.a)*background;
}
#endif
