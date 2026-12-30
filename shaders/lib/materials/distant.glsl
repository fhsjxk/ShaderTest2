#ifndef MATERIALS_DISTANT
#define MATERIALS_DISTANT
#include "/lib/materials/vanilla.glsl"

// DH exposes broad classes, not the block.properties IDs of vanilla chunks.
int distantMaterial(int category, vec3 normal)
{
    #ifdef DISTANT_HORIZONS
    if (category == DH_BLOCK_GRASS) return terrainMaterial(MAT_GRASS,normal);
    if (category == DH_BLOCK_LEAVES) return MAT_FOLIAGE;
    if (category == DH_BLOCK_WOOD) return MAT_WOOD;
    if (category == DH_BLOCK_METAL) return MAT_IRON;
    if (category == DH_BLOCK_SAND) return MAT_SAND;
    if (category == DH_BLOCK_DIRT || category == DH_BLOCK_TERRACOTTA) return MAT_SOIL;
    if (category == DH_BLOCK_STONE || category == DH_BLOCK_DEEPSLATE ||
        category == DH_BLOCK_NETHER_STONE) return MAT_STONE;
    #endif
    return MAT_TERRAIN;
}
#endif
