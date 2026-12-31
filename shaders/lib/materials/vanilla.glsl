#ifndef MATERIALS_VANILLA
#define MATERIALS_VANILLA
#include "/lib/prelude.glsl"

/// 这些值最终应该暴露给用户调整，所以迁移到shaders/options.glsl中

// 已完成：移除固定天空照度。
/// 临时

// Unclassified vanilla surfaces use the configured dielectric IOR (air = 1).
const float VANILLA_ROUGHNESS = MATERIAL_ROUGHNESS; /// 临时
const float VANILLA_IOR = MATERIAL_IOR;
// Normal-incidence reflectance is derived when the material is constructed.
/// 临时
// 已完成：介电材质的掠射菲涅耳极限统一为 1。
/// 临时

// One byte in RT_NORMAL.a. Zero is unclassified terrain. Other programs
// keep the original opaque alpha and never participate in terrain weather.
const int MAT_TERRAIN = 0;
const int MAT_GRASS = 1;
const int MAT_SOIL = 2;
const int MAT_SAND = 3;
const int MAT_STONE = 4;
const int MAT_POLISHED = 5;
const int MAT_WOOD = 6;
const int MAT_FOLIAGE = 7;
const int MAT_IRON = 8;
const int MAT_GOLD = 9;
const int MAT_COPPER = 10;
const int MAT_FROZEN = 11;
const int MAT_WATER = 12;
const int MAT_GLASS = 13;
const int MAT_GRASS_BLADE = 14;
const int MAT_OTHER = 255;

// Only terrain can reuse the camera transform without an object correction.
bool usesTerrainHistory(int id)
{
    return id <= MAT_FROZEN && id != MAT_FOLIAGE;
}

bool isOpaqueTerrain(int id)
{
    return (id >= 0 && id <= MAT_FROZEN) || id == MAT_GRASS_BLADE;
}

int terrainMaterial(int blockId, vec3 geometricNormal)
{
    if (blockId == MAT_GRASS && geometricNormal.y < 0.999) return MAT_SOIL;
    return isOpaqueTerrain(blockId) ? blockId : MAT_TERRAIN;
}

// Author estimates for vanilla textures. Porosity controls wet darkening,
// pooling controls the fraction of the top face that can hold standing water.
struct VanillaFinish
{
    float roughness;
    float porosity;
    float pooling;
};

VanillaFinish vanillaFinish(int id)
{
    if (id == MAT_GRASS)    return VanillaFinish(0.90, 0.65, 0.32);
    if (id == MAT_SOIL)     return VanillaFinish(0.93, 0.95, 0.58);
    if (id == MAT_SAND)     return VanillaFinish(0.96, 1.00, 0.00);
    if (id == MAT_STONE)    return VanillaFinish(0.76, 0.55, 0.88);
    if (id == MAT_POLISHED) return VanillaFinish(0.34, 0.20, 1.00);
    if (id == MAT_WOOD)     return VanillaFinish(0.64, 0.65, 0.60);
    if (id == MAT_FOLIAGE || id == MAT_GRASS_BLADE) return VanillaFinish(0.55, 0.35, 0.00);
    if (id == MAT_IRON)     return VanillaFinish(0.32, 0.00, 0.85);
    if (id == MAT_GOLD)     return VanillaFinish(0.24, 0.00, 0.85);
    if (id == MAT_COPPER)   return VanillaFinish(0.36, 0.00, 0.85);
    if (id == MAT_FROZEN)   return VanillaFinish(0.84, 0.00, 0.00);
    return VanillaFinish(VANILLA_ROUGHNESS, 0.40, 0.00);
}
#endif
