#ifndef BSDF_DIFFUSE
#define BSDF_DIFFUSE
#include "/lib/prelude.glsl"

// Both directions point away from the surface. The peak follows L = V,
// independent of the specular half-vector. Integrating this cosine-power
// lobe over its hemisphere gives 1 before the surface cosine and clipping.
float diffuseBRDF(float VoL, float retroWeight)
{
    if (retroWeight <= 0.0) return INV_PI;
    const float exponent = 3.0;
    float retro = (exponent + 1.0) * 0.5 * INV_PI * pow(saturate(VoL), exponent);
    return mix(INV_PI, retro, retroWeight);
}

// Canopy approximation. Vertical blades have less projected area
// under vertical light and present less area to a vertical observer.
// Both factors and the retro lobe stay within [0,1], bounding the entire
// BRDF by 1/pi and its cosine-weighted hemispherical integral by one.
float grassCanopyBRDF(float NoL, float NoV, float VoL, float retroWeight)
{
    float incident = 1.0 - 0.3 * NoL * NoL;
    float outgoing = 1.0 - 0.3 * NoV * NoV;
    float weight = saturate(retroWeight);
    float retro = 2.0 * pow(saturate(VoL), 3.0);
    return INV_PI * incident * outgoing * mix(1.0, retro, weight) / (1.0 + weight);
}
#endif
