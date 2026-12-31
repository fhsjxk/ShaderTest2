#ifndef LIGHTING_SKY_SH
#define LIGHTING_SKY_SH
#include "/lib/universal/buffers.glsl"

// Real spherical harmonics through degree two. Y is world up. The squared
// normalization of each polynomial is folded into the projection below.
void skyBasis(vec3 v, out float b[9])
{
    b[0] = 1.0;
    b[1] = v.x;
    b[2] = v.y;
    b[3] = v.z;
    b[4] = v.x*v.y;
    b[5] = v.y*v.z;
    b[6] = v.z*v.x;
    b[7] = v.x*v.x - v.z*v.z;
    b[8] = 3.0*v.y*v.y - 1.0;
}

// Squared SH normalization times the clamped-cosine kernel (pi, 2pi/3, pi/4).
// A constant radiance L therefore produces irradiance pi*L on every normal.
const float SKY_COSINE_WEIGHTS[9] = float[9](
    1.0/4.0, 1.0/2.0, 1.0/2.0, 1.0/2.0,
    15.0/16.0, 15.0/16.0, 15.0/16.0, 15.0/64.0, 5.0/64.0
);

vec3 evaluateSkyIrradiance(const vec4 coefficients[9], vec3 normal)
{
    float b[9];
    skyBasis(normal, b);
    vec3 E = vec3(0);
    for (int i = 0; i < 9; ++i) E += coefficients[i].rgb * b[i];
    return max(E, vec3(0)); // Suppress negative lobes only after reconstruction.
}

vec3 skyDiffuseIrradiance(vec3 normal)
{
    return evaluateSkyIrradiance(frameBlock.skySH, normal);
}

#ifdef SKY_CIRCUMSOLAR_SH
vec3 circumsolarIrradiance(vec3 normal)
{
    return evaluateSkyIrradiance(frameBlock.circumsolarSH, normal);
}
#endif

// Approximate the full-sphere mean with a uniform upper sky and black ground.
vec3 meanSkyRadiance()
{
    return skyDiffuseIrradiance(vec3(0,1,0)) * (0.5 * INV_PI);
}
#endif
