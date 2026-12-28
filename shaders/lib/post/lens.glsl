#ifndef POST_LENS
#define POST_LENS
#include "/lib/universal/buffers.glsl"
#include "/lib/atmosphere/constants.glsl"
uniform mat4 gbufferProjection;
uniform vec3 sunPosition;

// Artistic lens response in screen-height units. Only the projected Sun
// drives the halo and the two internal reflections.
vec3 solarFlare(vec2 uv, float aspect) {
    vec3 visible = vec3(exposureBlock.flareR, exposureBlock.flareG, exposureBlock.flareB);
    if (sunPosition.z >= 0.0 || !any(greaterThan(visible, vec3(0)))) return vec3(0);
    vec4 clip = gbufferProjection * vec4(sunPosition, 0.0);
    vec2 axis = 0.5 * clip.xy / clip.w * vec2(aspect, 1.0);
    vec2 point = (uv - 0.5) * vec2(aspect, 1.0);
    vec2 delta = point - axis;
    float halo = 1.0 / (1.0 + 320.0 * dot(delta, delta));
    float inner = 1.0 - smoothstep(0.012, 0.036, length(point + 0.38 * axis));
    float outer = 1.0 - smoothstep(0.05, 0.085, length(point + 0.85 * axis));
    vec3 response = vec3(halo) + inner * vec3(0.11,0.16,0.14) + outer * vec3(0.06,0.04,0.03);
    return SUN_IRRADIANCE * visible * response * SUN_FLARE_GAIN;
}

float lensTransmission(vec2 uv) {
    float mask = 1.0 - smoothstep(0.3, 1.7, length(uv - 0.5)) * VIGNETTE_AMOUNT;
    return mask * mask;
}
#endif
