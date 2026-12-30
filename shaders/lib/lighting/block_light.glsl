#ifndef LIGHTING_BLOCK_LIGHT
#define LIGHTING_BLOCK_LIGHT
#include "/lib/prelude.glsl"

// User calibration at maximum block light. The lightmap has no SI unit.

float blockIrradiance(float level)
{
    return luxToUnits(BLOCK_LIGHT_LUX) * level;
}
#endif
