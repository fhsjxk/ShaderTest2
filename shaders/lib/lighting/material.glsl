#ifndef LIGHTING_MATERIAL
#define LIGHTING_MATERIAL
#include "/lib/materials/vanilla.glsl"
#include "/lib/water/optics.glsl"

// Linear diffuse reflectance, normal-incidence specular reflectance,
// perceptual GGX roughness and the backscattered share of direct diffuse.
struct Material {
    vec3 albedo;
    vec3 f0;
    float roughness;
    float retroWeight;
};

vec3 linearAlbedo(vec3 srgb) {
    return mix(pow((srgb + 0.055)/1.055, vec3(2.4)), srgb/12.92,
               lessThanEqual(srgb, vec3(0.04045)));
}

Material vanillaMaterial(vec3 srgb, int id, float water) {
    vec3 linear = linearAlbedo(srgb);
    VanillaFinish finish = vanillaFinish(id);
    bool metal = id == MAT_IRON || id == MAT_GOLD || id == MAT_COPPER;
    Material m;
    m.albedo = metal ? vec3(0.0) : linear;
    m.f0 = metal ? linear : VANILLA_F0;
    m.roughness = finish.roughness;
    m.retroWeight = id == MAT_GRASS ? GRASS_RETRO_WEIGHT : 0.0;

    #ifdef RAIN_WETNESS
    if (water > 0.0) {
        float film = min(water, 1.0);
        float pool = max(water - 1.0, 0.0);
        // Single-lobe approximation. Keep conductor tint through the film.
        m.albedo *= 1.0 - MATERIAL_WET_DARKENING * finish.porosity * film;
        if (!metal) m.f0 = mix(m.f0, vec3(WATER_F0), film);
        m.roughness *= 1.0 - MATERIAL_WET_SMOOTHING * film;
        m.roughness = mix(m.roughness, PUDDLE_ROUGHNESS, pool);
        m.retroWeight *= 1.0 - pool;
    }
    #endif
    return m;
}
#endif
