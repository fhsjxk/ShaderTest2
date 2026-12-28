#ifndef LIGHTING_BLOCK_LIGHT
#define LIGHTING_BLOCK_LIGHT
#include "/lib/prelude.glsl"

// Provisional calibration at maximum block light. The lightmap has no SI unit.
const float BLOCK_LIGHT_ILLUMINANCE_LUX = 5000.0;

float blockIrradiance(float level) {
    return luxToUnits(BLOCK_LIGHT_ILLUMINANCE_LUX) * level;
}
#endif
