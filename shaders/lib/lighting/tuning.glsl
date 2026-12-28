#ifndef LIGHTING_TUNING
#define LIGHTING_TUNING

// Vanilla fallback values. Solar and diffuse sky lighting come from prepare5.
/// 这些值最终应该暴露给用户调整，所以迁移到shaders/options.glsl中

// 已完成：移除固定天空照度。
/// 临时

// Provisional calibration at maximum block light. The lightmap has no SI unit.
const float BLOCK_LIGHT_ILLUMINANCE_LUX = 20.0;

// Unclassified vanilla surfaces use a dielectric with relative IOR 1.5.
const float VANILLA_ROUGHNESS = 0.75; /// 临时
const float VANILLA_IOR = 1.5;
const float VANILLA_R0 = (VANILLA_IOR-1.0)/(VANILLA_IOR+1.0);
const vec3 VANILLA_F0 = vec3(VANILLA_R0*VANILLA_R0); /// 临时
// 已完成：介电材质的掠射菲涅耳极限统一为 1。
/// 临时

// Air to liquid water, shared by puddles and the forward water surface.
const float WATER_IOR = 1.333;
const float WATER_R0 = (WATER_IOR - 1.0) / (WATER_IOR + 1.0);
const float WATER_F0 = WATER_R0 * WATER_R0;

// Optional approximation for the lower presets.
#ifdef FAKE_GI
const float FAKE_GI_GAIN       = 1.0;
const float FAKE_GI_SATURATION = 0.05;
#endif
#endif
