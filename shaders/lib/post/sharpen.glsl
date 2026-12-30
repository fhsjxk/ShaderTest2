#ifndef POST_SHARPEN
#define POST_SHARPEN
#include "/lib/post/scene.glsl"

// Five-point contrast-adaptive sharpening in scene space. Attenuate at
// high contrast and bound overshoot before bloom and display encoding.
vec3 sharpenScene(ivec2 pixel, vec3 centre)
{
    ivec2 end = sceneSize() - 1;
    vec3 n = sceneTexel(min(pixel + ivec2(0, 1), end));
    vec3 e = sceneTexel(min(pixel + ivec2(1, 0), end));
    vec3 s = sceneTexel(max(pixel - ivec2(0, 1), ivec2(0)));
    vec3 w = sceneTexel(max(pixel - ivec2(1, 0), ivec2(0)));
    vec3 lo = min(centre, min(min(n, s), min(e, w)));
    vec3 hi = max(centre, max(max(n, s), max(e, w)));
    vec3 gain = 0.18 * TAA_CAS * sqrt(max(lo, vec3(0)) / max(hi, vec3(1e-6)));
    vec3 sharp = (centre - gain * (n + e + s + w)) / (1.0 - 4.0 * gain);
    vec3 margin = 0.1 * (hi - lo);
    return clamp(sharp, max(lo - margin, vec3(0)), hi + margin);
}
#endif
