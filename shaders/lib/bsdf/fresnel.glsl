#ifndef BSDF_FRESNEL
#define BSDF_FRESNEL
#include "/lib/prelude.glsl"

float fresnelSchlickWeight(float cosine)
{
    float x = 1.0 - saturate(cosine);
    float x2 = x * x;
    return x2 * x2 * x;
}

vec3 fresnelSchlick(vec3 f0, float cosine)
{
    return mix(f0, vec3(1), fresnelSchlickWeight(cosine));
}

// Normal-incidence reflectance for the relative IOR of two dielectrics.
float fresnelDielectricF0(float relativeIor)
{
    float r = (relativeIor - 1.0) / (relativeIor + 1.0);
    return r * r;
}

// Unpolarized power reflectance. cosI is measured on the incident side.
float fresnelDielectric(float cosI, float incidentIor, float transmittedIor)
{
    if (incidentIor == transmittedIor) return 0.0;
    float eta = incidentIor / transmittedIor;
    float sinT2 = eta * eta * max(0.0, 1.0 - cosI * cosI);
    if (sinT2 >= 1.0) return 1.0;
    float cosT = sqrt(1.0 - sinT2);
    float rs = (eta * cosI - cosT) / (eta * cosI + cosT);
    float rp = (cosI - eta * cosT) / (cosI + eta * cosT);
    return 0.5 * (rs * rs + rp * rp);
}
#endif
