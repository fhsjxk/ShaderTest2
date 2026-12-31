#ifndef BSDF_GGX
#define BSDF_GGX
#include "/lib/prelude.glsl"

// Perceptual roughness r gives alpha = r^2. Keep the mirror limit finite.
float ggxAlpha2(float roughness)
{
    float alpha = max(roughness * roughness, 0.001);
    return alpha * alpha;
}

float distributionGGX(float NoH, float alpha2)
{
    float d = (1.0 - NoH * NoH) + NoH * NoH * alpha2;
    return alpha2 / (PI * d * d);
}

// Height-correlated Smith G2 / (4 NoV NoL).
float visibilityGGX(float NoV, float NoL, float alpha2)
{
    float v = NoL * sqrt(mix(NoV * NoV, 1.0, alpha2));
    float l = NoV * sqrt(mix(NoL * NoL, 1.0, alpha2));
    return 0.5 / max(v + l, EPS);
}

// Sample D(H) * NoH in the local frame with N along +Z.
vec3 sampleGGXHalf(vec2 xi, float alpha2)
{
    float phi = 2.0 * PI * xi.y;
    float cos2 = (1.0 - xi.x) / ((1.0 - xi.x) + alpha2 * xi.x);
    return vec3(vec2(cos(phi), sin(phi)) * sqrt(max(0.0, 1.0 - cos2)), sqrt(cos2));
}
#endif
