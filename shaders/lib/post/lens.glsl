#ifndef POST_LENS
#define POST_LENS
#include "/lib/universal/buffers.glsl"
#include "/lib/atmosphere/constants.glsl"

// Positions and radii use screen height as the unit.
vec2 solarAxisOnScreen(float aspect)
{
    return frameBlock.solarProjection.xy*vec2(aspect,1.0);
}

uniform sampler2D {{RT_CELESTIAL}};

vec3 flareRadiance()
{
    // Level 9 is 2x1. Level 10 would average the Sun with the Moon.
    vec4 disc = texelFetch({{RT_CELESTIAL}},ivec2(1,0),9);
    vec3 visible = disc.rgb/max(disc.a,EPS);
    return frameBlock.solarProjection.z > 0.0 ? SUN_IRRADIANCE*visible*SUN_FLARE_GAIN : vec3(0);
}

vec3 solarHalo(vec2 uv, float aspect)
{
    vec3 light = flareRadiance();
    if (!any(greaterThan(light,vec3(0)))) return vec3(0);
    vec2 delta = (uv-0.5)*vec2(aspect,1.0)-solarAxisOnScreen(aspect);
    return light/(1.0+320.0*dot(delta,delta));
}

float lensTransmission(vec2 uv)
{
    float mask = 1.0 - smoothstep(0.3, 1.7, length(uv - 0.5)) * VIGNETTE_AMOUNT;
    return mask * mask;
}
#endif
