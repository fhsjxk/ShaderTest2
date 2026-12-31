#ifndef MATERIALS_MATERIAL
#define MATERIALS_MATERIAL

const int BSDF_STANDARD = 0;
const int BSDF_THIN_SHEET = 1;
const int BSDF_GRASS = 2;

// Albedo and F0 are linear RGB. Transmission splits the diffuse budget
// between hemispheres. Retroreflection is a continuous front-lobe weight.
struct Material
{
    vec3 albedo;
    vec3 f0;
    float roughness;
    float retroWeight;
    float transmission;
    int scatteringModel;
};

bool isThinSheet(const Material material)
{
    return material.scatteringModel == BSDF_THIN_SHEET;
}
#endif
