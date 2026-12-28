#ifndef MATERIALS_RAIN
#define MATERIALS_RAIN
#include "/lib/prelude.glsl"
#include "/lib/materials/vanilla.glsl"

uniform ivec3 cameraPositionInt;
uniform vec3 cameraPositionFract;
uniform int biome_precipitation;
uniform float wetness;
uniform sampler2D noisetex;

// Both wavelengths divide the 1024 m wrap period of the world coordinates.
// Offset each elevation so overhangs do not duplicate the pavement below.
float basinNoise(vec2 p, float wavelength) {
    vec2 cell = p / wavelength;
    vec2 f = fract(cell);
    vec2 uv = floor(cell) + smoothstep(vec2(0), vec2(1), f) + 0.5;
    return textureLod(noisetex, uv / vec2(textureSize(noisetex, 0)), 0.0).r;
}

float puddleMask(vec3 position, float water, float pooling) {
    vec2 p = position.xz + floor(position.y + 0.01) * vec2(13.0, 7.0);
    float basin = mix(basinNoise(p, 2.0), basinNoise(p, 0.5), 0.28);
    float fill = PUDDLE_COVERAGE * pooling * smoothstep(0.5, 1.0, water);
    // A continuous water line keeps the pools connected as they dry out.
    return smoothstep(0.0, 0.12, fill - basin);
}

#ifdef RAIN_RIPPLES
uniform sampler2D rainRipplesTex;
uniform float frameTimeCounter;
uniform float rainStrength;

const int RIPPLE_GRID = 8;
const float RIPPLE_TILE_M = 2.0;
const float RIPPLE_FPS = 16.0;

vec2 rippleSlope(int frame, vec2 uv) {
    ivec2 tile = ivec2(frame % RIPPLE_GRID, frame / RIPPLE_GRID);
    vec2 size = vec2(textureSize(rainRipplesTex, 0)) / float(RIPPLE_GRID);
    // Keep the bilinear footprint in this frame even at the atlas edges.
    vec2 pixel = vec2(tile) * size + clamp(uv * size, vec2(0.5), size - 0.5);
    vec3 n = textureLod(rainRipplesTex, pixel / (size * float(RIPPLE_GRID)), 0.0).rgb;
    // The generator truncates neutral XY to 127 and stores positive dH/dv in G.
    return (n.rg - 127.0 / 255.0) * vec2(1.0, -1.0) / max(n.b - 0.5, EPS);
}

vec2 animatedSlope(vec2 tilePosition, float phase) {
    const int frames = RIPPLE_GRID * RIPPLE_GRID;
    int i = int(phase) % frames;
    vec2 uv = fract(tilePosition);
    return mix(rippleSlope(i, uv), rippleSlope((i+1) % frames, uv), fract(phase));
}

vec2 rainSlope(vec2 position, float footprint) {
    // Fade sub-pixel waves before they turn into specular scintillation.
    float texels = footprint * float(textureSize(rainRipplesTex, 0).x / RIPPLE_GRID) / RIPPLE_TILE_M;
    float strength = rainStrength * (1.0 - smoothstep(0.65, 2.0, texels));
    if (strength <= 0.0) return vec2(0);
    // Stagger the blends by half a frame so all pools do not pulse in sync.
    // Rotating the second tile requires rotating its slope back to world XZ.
    float phase = frameTimeCounter * RIPPLE_FPS;
    vec2 uv = position / RIPPLE_TILE_M;
    vec2 a = animatedSlope(uv, phase);
    vec2 b = animatedSlope(vec2(-uv.y, uv.x) * 0.75, phase + 21.5);
    return strength * (0.8 * a + 0.6 * vec2(b.y, -b.x));
}
#endif

// RT_LIGHTMAP.a stores two consecutive intervals. Pools can only form once
// the substrate is fully wet, so we can store both masks in one scalar.
float terrainWater(int id, vec3 relative, float sky, float footprint, inout vec3 normal) {
    if (biome_precipitation != 1 || wetness <= 0.0 || id == MAT_FROZEN) return 0.0;
    float exposure = smoothstep(0.72, 0.98, sky);
    float facing = smoothstep(-0.1, 0.1, normal.y) * (0.35 + 0.65 * max(normal.y, 0.0));
    float water = wetness * exposure * facing;
    float film = smoothstep(0.0, 0.5, water);
    if (water <= 0.5 || normal.y < 0.999 || PUDDLE_COVERAGE <= 0.0) return film;
    float pooling = vanillaFinish(id).pooling;
    if (pooling <= 0.0) return film;

    vec3 p = vec3(cameraPositionInt & ivec3(1023)) + cameraPositionFract + relative;
    float pool = puddleMask(p, water, pooling);
    #ifdef RAIN_RIPPLES
    if (pool > 0.0) {
        vec2 slope = pool * rainSlope(p.xz, footprint);
        normal = normalize(vec3(slope.x, 1.0, slope.y));
    }
    #endif
    return film + pool;
}
#endif
