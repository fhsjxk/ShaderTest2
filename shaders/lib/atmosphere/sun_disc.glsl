#ifndef ATMOSPHERE_SUN_DISC
#define ATMOSPHERE_SUN_DISC
#include "/lib/atmosphere/constants.glsl"

// Only the rendered disc uses this artistic radius multiplier.
const float SUN_SIN_RADIUS = sin(SUN_ANGULAR_RADIUS_RAD * SUN_DISC_RADIUS_SCALE);

// Approximate RGB limb darkening at 680, 550 and 440 nm. The extra exponent
// multiplier is the pack's artistic adjustment. Profile model from
// http://www.physics.hmc.edu/faculty/esin/a101/limbdarkening.pdf
const float SUN_LIMB_STRENGTH = 1.5;
const vec3 SUN_LIMB_POWER = vec3(0.397, 0.503, 0.652) * SUN_LIMB_STRENGTH;

// Display compensation stays out of direct, diffuse and prefiltered lighting.
const float SUN_DISC_RENDER_SCALE = 1.0 / 8.0;

vec3 visibleSunDisc(vec3 direction, vec3 sun, vec4 transmittance)
{
    if (dot(direction,sun) <= 0.0) return vec3(0);
    // A cross product retains precision close to the centre of the tiny disc.
    vec3 offset = cross(direction,sun);
    float rho2 = dot(offset,offset)/(SUN_SIN_RADIUS*SUN_SIN_RADIUS);
    if (rho2 >= 1.0) return vec3(0);

    // Integral of mu^a over the projected disc is pi*sin(radius)^2 / (1+a/2).
    // Normalizing each channel keeps the source illuminance fixed as a changes.
    vec3 profile = pow(vec3(1.0-rho2),0.5*SUN_LIMB_POWER);
    vec3 normalization = (1.0+0.5*SUN_LIMB_POWER)/(PI*SUN_SIN_RADIUS*SUN_SIN_RADIUS);
    return SUN_IRRADIANCE * projectLight(transmittance) * profile
         * normalization * SUN_DISC_RENDER_SCALE;
}
#endif
