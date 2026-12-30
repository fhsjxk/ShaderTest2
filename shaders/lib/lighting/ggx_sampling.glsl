#ifndef LIGHTING_GGX_SAMPLING
#define LIGHTING_GGX_SAMPLING
#include "/lib/lighting/brdf.glsl"

#include "/lib/utility/sampling.glsl"
vec3 sampleGGXHalf(vec2 xi, float alpha2)
{
    float phi = 2.0*PI*xi.y;
    float cos2 = (1.0-xi.x) / ((1.0-xi.x)+alpha2*xi.x);
    return vec3(vec2(cos(phi),sin(phi))*sqrt(max(0.0,1.0-cos2)),sqrt(cos2));
}
#endif
