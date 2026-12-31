#ifndef MATERIALS_VANILLA_MATERIAL
#define MATERIALS_VANILLA_MATERIAL
#include "/lib/materials/material.glsl"
#include "/lib/bsdf/fresnel.glsl"
#include "/lib/materials/vanilla.glsl"
#include "/lib/utility/color.glsl"
#include "/lib/water/optics.glsl"

Material vanillaMaterial(vec3 srgb, int id, float water)
{
    vec3 linear = srgbToLinear(srgb);
    if (id == MAT_GRASS || id == MAT_GRASS_BLADE)
    {
        // Artistic compensation in linear reflectance, preserving RGB ratios.
        linear *= GRASS_ALBEDO_SCALE;
        linear /= max(1.0, max(linear.r, max(linear.g, linear.b)));
    }
    VanillaFinish finish = vanillaFinish(id);
    bool metal = id == MAT_IRON || id == MAT_GOLD || id == MAT_COPPER;
    Material m;
    m.scatteringModel = id == MAT_GRASS_BLADE ? BSDF_THIN_SHEET
                      : id == MAT_GRASS ? BSDF_GRASS : BSDF_STANDARD;
    m.transmission = id == MAT_GRASS_BLADE ? 0.40 : 0.0;
    m.albedo = metal ? vec3(0.0) : linear;
    m.f0 = metal ? linear : vec3(fresnelDielectricF0(VANILLA_IOR));
    m.roughness = finish.roughness;
    m.retroWeight = id == MAT_GRASS ? GRASS_RETRO_WEIGHT : 0.0;

    #ifdef RAIN_WETNESS
    if (water > 0.0)
    {
        float film = min(water, 1.0);
        float pool = max(water - 1.0, 0.0);
        // Single-lobe approximation. Keep conductor tint through the film.
        m.albedo *= 1.0 - MATERIAL_WET_DARKENING * finish.porosity * film;
        if (!metal) m.f0 = mix(m.f0, vec3(fresnelDielectricF0(WATER_IOR)), film);
        m.roughness *= 1.0 - MATERIAL_WET_SMOOTHING * film;
        m.roughness = mix(m.roughness, PUDDLE_ROUGHNESS, pool);
        m.retroWeight *= 1.0 - pool;
    }
    #endif
    return m;
}
#endif
