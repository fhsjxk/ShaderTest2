#ifndef LIGHTING_GGX_SAMPLING
#define LIGHTING_GGX_SAMPLING
#include "/lib/lighting/brdf.glsl"

// Hammersley points. The first coordinate samples the GGX polar CDF.
vec2 ggxSequence(int index, int count) {
    return vec2((float(index)+0.5)/float(count),
                float(bitfieldReverse(uint(index))) * (1.0/4294967296.0));
}

vec3 sampleGGXHalf(vec2 xi, float alpha2) {
    float phi = 2.0*PI*xi.y;
    float cos2 = (1.0-xi.x) / ((1.0-xi.x)+alpha2*xi.x);
    return vec3(vec2(cos(phi),sin(phi))*sqrt(max(0.0,1.0-cos2)),sqrt(cos2));
}
#endif
