#ifndef LIGHTING_BRDF
#define LIGHTING_BRDF
#include "/lib/prelude.glsl"

float schlickWeight(float cosine) {
    float x = 1.0 - saturate(cosine);
    float x2 = x*x;
    return x2*x2*x;
}

float fresnelSchlick(float cosine, float f0) {
    return mix(f0, 1.0, schlickWeight(cosine));
}

// Both directions point away from the surface. The peak follows L = V,
// independent of the specular half-vector. Integrating this cosine-power
// lobe over its hemisphere gives 1 before the surface cosine and clipping.
float diffuseBRDF(float VoL, float retroWeight) {
    if (retroWeight <= 0.0) return INV_PI;
    const float exponent = 2.0;
    float retro = (exponent + 1.0) * 0.5 * INV_PI * pow(saturate(VoL), exponent);
    return mix(INV_PI, retro, retroWeight);
}

// GGX with perceptual roughness r, alpha = r^2. Avoid a singular normal
// distribution at the mirror limit when evaluating a finite direct lobe.
float ggxAlpha2(float roughness) {
    float alpha = max(roughness*roughness, 0.001);
    return alpha*alpha;
}

float distributionGGX(float NoH, float alpha2) {
    float d = (1.0-NoH*NoH) + NoH*NoH*alpha2;
    return alpha2 / (PI*d*d);
}

// Height-correlated Smith G2 / (4 NoV NoL), shared by the sun and DFG table.
float visibilityGGX(float NoV, float NoL, float alpha2) {
    float v = NoL * sqrt(mix(NoV*NoV, 1.0, alpha2));
    float l = NoV * sqrt(mix(NoL*NoL, 1.0, alpha2));
    return 0.5 / max(v+l, EPS);
}
#endif
