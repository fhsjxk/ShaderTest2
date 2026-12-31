#ifndef BSDF_ENVIRONMENT_BRDF
#define BSDF_ENVIRONMENT_BRDF
#include "/lib/prelude.glsl"
#include "/lib/bsdf/fresnel.glsl"
#include "/lib/bsdf/ggx.glsl"
#include "/lib/utility/sampling.glsl"

// Split Schlick's GGX directional albedo into F0 * A + B.
vec2 integrateEnvironmentBRDF(float NoV, float roughness)
{
    float alpha2 = ggxAlpha2(roughness);
    vec3 V = vec3(sqrt(1.0 - NoV * NoV), 0.0, NoV);
    const int SAMPLES = 512;
    vec2 ab = vec2(0);
    for (int i = 0; i < SAMPLES; ++i)
    {
        vec3 H = sampleGGXHalf(hammersley2D(i, SAMPLES), alpha2);
        float VoH = dot(V, H);
        float NoL = 2.0 * VoH * H.z - NoV;
        if (NoL <= 0.0) continue;
        // Divide by p(L) = D * NoH / (4 * VoH). D cancels exactly.
        float weight = visibilityGGX(NoV, NoL, alpha2) * 4.0 * NoL * VoH / H.z;
        float f = fresnelSchlickWeight(VoH);
        ab += vec2(1.0 - f, f) * weight;
    }
    return ab / float(SAMPLES);
}

vec3 integratedSpecularReflectance(sampler2D lut, vec3 f0, float NoV, float roughness)
{
    // The DFG table stores texel centres. Avoid sampling across the wrap seam.
    vec2 border = 0.5 / vec2(textureSize(lut, 0));
    vec2 uv = clamp(vec2(NoV, roughness), border, 1.0 - border);
    vec2 ab = textureLod(lut, uv, 0.0).rg;
    return saturate(f0 * ab.x + ab.y);
}
#endif
