/// 气溶胶常量最终为基准值，最终实际值会随天气变化，暂时不用动，这些值也需要暴露给用户调整
/// 目前各种宏的命名比较乱，比如“ENABLE_SPECTRAL”和“PHYSICAL_PARAM”（不仅这个例子）命名规则不统一，需要调整这些，需要可以从命名看出属于哪个部分
// 已完成：统一相对高度与视线距离的大气倍率。
/// 这是一个大气比例缩放，而非km每方块，每方块总是是1m，将其与FOG_DISTANCE_SCALE统一成一个参数

#ifndef ATMOSPHERE_CONSTANTS
#define ATMOSPHERE_CONSTANTS
#include "/lib/prelude.glsl"
#include "/lib/utility/color.glsl"
#include "/lib/atmosphere/data.glsl"
const float PLANET_RADIUS_KM = 6360.0;
const float ATMOSPHERE_THICKNESS_KM = 84.852;
const float ATMOSPHERE_RADIUS_KM = PLANET_RADIUS_KM + ATMOSPHERE_THICKNESS_KM;
const float MIN_ALTITUDE_KM = 0.001;
const float ATM_KM_PER_BLOCK = 0.001 * ATM_SCALE;
const float SUN_ANGULAR_RADIUS_RAD = 0.00465;
const float SUN_ILLUMINANCE_LUX = 130000.0;
const vec3 SUN_IRRADIANCE = vec3(SUN_ILLUMINANCE_LUX / NITS_PER_UNIT);
uniform float eyeAltitude;
float cameraAltitudeKm()
{
    return max((eyeAltitude - float(ATM_SEA_LEVEL)) * ATM_KM_PER_BLOCK, MIN_ALTITUDE_KM);
}

// Original four-sample path from https://www.shadertoy.com/view/msXXDS
// https://fgarlin.com/blog/spectral-sky/ (Fernando García Liñán)
#ifdef ATM_SPECTRAL
const vec4 AIR_RAY = vec4(6.605e-3, 1.067e-2, 1.842e-2, 3.156e-2);
const vec4 AIR_OZONE = vec4(3.472e-3, 3.914e-3, 1.349e-3, 11.03e-5) * 0.5;
const vec3 AIR_HEIGHTS = vec3(8.5, 22.35, 35.66);
const vec4 SOLAR_SAMPLES = vec4(1.68, 1.83, 1.99, 1.31);
const mat4x3 SPECTRAL_TO_RGB = mat4x3(
    137.672389239975, -8.632904716299537, -1.7181567391931372,
    32.549094028629234, 91.29801417199785, -12.005406444382531,
    -38.91428392614275, 34.31665471469816, 29.89044807197628,
    8.572844237945445, -11.103384660054624, 117.47585277566478
);
const vec3 SOLAR_RGB = SPECTRAL_TO_RGB * SOLAR_SAMPLES;
vec3 projectLight(vec4 value)
{
    return max((SPECTRAL_TO_RGB * (value * SOLAR_SAMPLES)) /
               getBrightness(SOLAR_RGB),vec3(0));
}
vec3 projectTransmission(vec4 value)
{
    return clamp((SPECTRAL_TO_RGB * (value * SOLAR_SAMPLES)) / SOLAR_RGB,0.0,1.0);
}
#else
vec3 projectLight(vec4 value)
{
    return value.rgb;
}
vec3 projectTransmission(vec4 value)
{
    return value.rgb;
}
#endif
#endif
