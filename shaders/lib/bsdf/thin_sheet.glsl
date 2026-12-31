#ifndef BSDF_THIN_SHEET
#define BSDF_THIN_SHEET
#include "/lib/prelude.glsl"

// Thin sheet, both directions outward. The tangent term integrates to zero
// in each projected hemisphere. Its strength is an artistic approximation.
float thinSheetDiffuseBSDF(vec3 N, vec3 V, vec3 L, float transmission)
{
    float mu = dot(N, L);
    float tangent = dot(V, L) - dot(N, V) * mu;
    float share = mu < 0.0 ? transmission : 1.0 - transmission;
    float shape = 1.0 + (mu < 0.0 ? -0.5 : 0.5) * tangent;
    return share * shape * INV_PI;
}
#endif
