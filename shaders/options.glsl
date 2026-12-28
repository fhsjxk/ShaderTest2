#ifndef OPTIONS
#define OPTIONS

// ── POST ─────────────────────────────────────────────────────
// Native-resolution temporal AA for opaque terrain.
#define ENABLE_TAA
#define TAA_HISTORY_WEIGHT 0.88 // [0.5 0.65 0.75 0.8 0.85 0.88 0.9 0.92 0.95]

// Exposure offset in stops. Zero strength fixes gain at 2^EXPOSURE_EV.
#define EXPOSURE_EV 0.0 // [-6.0 -5.0 -4.0 -3.0 -2.0 -1.5 -1.0 -0.5 0.0 0.5 1.0 1.5 2.0 3.0 4.0 5.0 6.0]
#define EXPOSURE_ADAPT_STRENGTH 0.5 // [0.0 0.25 0.5 0.75 1.0]
#define EXPOSURE_ADAPT_RATE 2.0 // [0.25 0.5 1.0 2.0 4.0 8.0]
#define EXPOSURE_CENTER_FALLOFF 3.0 // [0.0 1.0 2.0 3.0 4.0 6.0 8.0]
#define EXPOSURE_MIN 0.01 // [0.001 0.01 0.05 0.1 0.25 0.5 1.0]
#define EXPOSURE_MAX 30.0 // [1.0 2.0 4.0 8.0 16.0 30.0 64.0 128.0 256.0]

// Vignette strength multiplier; the falloff shape is fixed in final.glsl.
#define VIGNETTE_AMOUNT 0.5 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]
// How the blurred chain is fed and recombined. These are two different looks,
// not two quality levels:
//
//   0  Soft haze / veiling glare. The whole frame (no threshold) is blurred and
//      the final image is lerped toward it, so highlights give up a little
//      energy and shadows pick some up. Closest to what a lens actually does --
//      scattering redistributes energy rather than adding it -- and reads as
//      slightly hazy and warm, which suits Minecraft.
//   1  Cinematic bloom. Only pixels above BLOOM_THRESHOLD enter, and the result
//      is added, so highlights gain energy. Sharper and more film-like.
//
// BLOOM_STRENGTH means different things per mode: the lerp weight in mode 0, the
// additive gain in mode 1.
//
// The pyramid is a *sum* of BLOOM_LEVELS normalised blurs, so in mode 0 a flat
// area leaves the mix at (1 + STRENGTH * (levels - 1)) times its original value:
// 1.40x at 1080p and 1.45x at 4K, because a level that collapses to 1x1 is
// skipped. That count is resolution dependent, so mode 0's overall brightness
// shifts slightly with window size. See docs/DESIGN_GOALS.md §4.4.
#define BLOOM_MODE 0

// Mode 0: fraction of the blurred sum mixed in. Mode 1: gain on the thresholded
// bloom. In mode 1 the values below ~0.1 are a better starting point.
#define BLOOM_STRENGTH 0.05 // [0.00 0.01 0.02 0.03 0.05 0.10 0.20 0.30 0.40 0.50 0.60 0.70 0.80 0.90 1.00 1.20 1.40 1.60 1.80 2.00]
#define BLOOM_MIN_STRENGTH 0.05
// Pixels at or above this display-referred value bloom. The chain runs after the
// exposure, so 1.0 = display white and 3.0 = three stops over.
#define BLOOM_THRESHOLD 5.0 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00]
// Soft-threshold width, as a fraction of BLOOM_THRESHOLD. It defines the lower
// bound of the ramp: threshold * (1 - SMOOTH). 0 = hard cut-off, 1 = everything
// below the threshold still contributes with a linear-ish ramp.
#define BLOOM_THRESHOLD_SMOOTH 0.7 // [0.00 0.05 0.10 0.20 0.30 0.40 0.45 0.50 0.60 0.70 0.80 0.90 1.00]
// Upsample kernel scale. 1.0 = the tent covers one source texel per tap, which
// tops out at roughly half a screen of reach; 2.0 doubles the reach so a light
// on one edge bleeds to the opposite edge.
#define BLOOM_SPREAD 1.0 // [1.0 1.25 1.5 1.75 2.0 2.5 3.0 4.0]
#define GAMMA 2.2 // [2.2]


/// 选项后面的[1.0 1.25 1.5 1.75 2.0 2.5 3.0 4.0]应该允许程序化生成，在构建脚本中添加这个功能，允许选项密度指数级/幂级分布，以及高斯分布、smoothstep分布等

// ── DEV ──────────────────────────────────────────────────────
// Write-side guard level for half-float buffers, see lib/utility/guards.glsl.
//
//   0  off     no guard at all; use when bisecting an artifact
//   1  finite  clamp to the half-float range, NaN passes through   (default)
//   2  full    additionally replace NaN with black
//
// Level 1 exists because the two failures are not equivalent: an overflow is
// invisible where it happens and then poisons every downstream blur and the
// exposure measure, while a NaN *is* the bug and should stay visible.
#define GUARD_LEVEL 1

// ── ATMOSPHERE ───────────────────────────────────────────────
// The RGB coefficients and ocean albedo are generated offline in data.glsl.
// Relative multipliers preserve the reference profile at 1.0.

// Use the screen-space star catalog instead of skybasic GS sprites.
#define COMPUTE_STARS
#define SKY_HUE_1D
//#define ENABLE_SPECTRAL
#define MULTISCATTERING
#define AEROSOL_DENSITY_MULT 0.5 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 2.5 3.0 4.0]
#define AEROSOL_HEIGHT_STRETCH 1.0 // [0.5 0.65 0.8 1.0 1.25 1.5 2.0]
#define ATM_OZONE 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0]
#define ATM_RAYLEIGH 1.0 // [0.0 0.5 0.75 1.0 1.25 1.5 2.0]
#define ATM_SCALE 1.0 // [0.25 0.5 1.0 2.0 3.0 4.0 5.0 8.0 10.0]
#define ATM_SEA_LEVEL 64 // [-64 0 32 63 64 80 96 128 192 256]
// Independent light-to-surface and surface-to-eye transmission.
// The fast paths use the camera beam and the cumulative Froxel transmission.
//#define ATM_PER_PIXEL_LIGHT
//#define ATM_PER_PIXEL_VIEW
// Terrain overrides. Each moves one evaluation to the vertex stage.
// Environment height also applies to forward water.
//#define VERTEX_LIGHT_TRANSMISSION
//#define VERTEX_VIEW_TRANSMISSION
//#define VERTEX_SKY_DIFFUSE
//#define VERTEX_ENV_HEIGHT
#if defined(VERTEX_LIGHT_TRANSMISSION) || defined(VERTEX_VIEW_TRANSMISSION) || defined(VERTEX_SKY_DIFFUSE)
#define USE_VERTEX_LIGHT_BUFFER
#endif
#define ATM_SKYVIEW
#define SKY_TEST_MODEL 0 // [0 1 2]
// 0 hybrid (subtract aerosol-only feedback), 1 full transfer for comparison.
#define ATM_MS_MODE 0 // [0 1]

// TEMPORARY volumetric cloud prototype. One wind-driven spherical layer.
#define TEMP_VOLUMETRIC_CLOUDS
#define CLOUD_COVERAGE 0.4 // [0.0 0.1 0.2 0.25 0.3 0.31 0.35 0.4 0.5 0.6 0.7 0.8 0.9 1.0]
#define CLOUD_DENSITY 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0]
#define CLOUD_BASE_M 1350.0 // [128.0 256.0 512.0 750.0 1000.0 1350.0 1600.0 2000.0 2500.0]
#define CLOUD_STEPS 40 // [20 28 40 56 72]

// Opaque terrain. Retroreflection redistributes a fraction of diffuse light.
#define GRASS_RETRO_WEIGHT 0.3 // [0.0 0.02 0.04 0.06 0.08 0.10 0.12 0.16]
#define RAIN_WETNESS
#define PUDDLE_COVERAGE 0.5 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]
#define RAIN_RIPPLES

// Directional light and shadows. Visual radius does not change the filter.
#define SUN_DISC_RADIUS_SCALE 1.0 // [0.5 0.75 1.0 1.25 1.5 2.0 3.0 4.0]
#define SHADOW_ANGLE_SCALE 1.0 // [0.0 0.5 0.75 1.0 1.25 1.5 2.0 3.0 4.0]
#define SHADOW_PCF_SAMPLES 12 // [4 8 12 16 24 32]
#define SHADOW_BIAS_SCALE 1.0 // [0.25 0.5 0.75 1.0 1.25 1.5 2.0]
// Fixed PCF assumes this caster separation in blocks. PCSS estimates it instead.
#define SHADOW_PCF_DISTANCE 16.0 // [2.0 4.0 8.0 16.0 24.0 32.0 48.0 64.0]
//#define SHADOW_HARDWARE_PCF
#define SHADOW_PCSS
//#define SHADOW_CONTACT
#define SHADOW_CONTACT_LENGTH 0.75 // [0.25 0.5 0.75 1.0 1.5 2.0]

// Optional approximation for lower quality presets.
//#define FAKE_GI

// ── Tone mapping ─────────────────────────────────
// Applied in the final pass to the display-referred radiance (scene radiance times
// the auto-exposure).
//   0  ACES, Narkowicz fit -- long filmic shoulder, slightly desaturated highlights
//   1  GT7 (Gran Turismo 7) -- linear up to 0.76, rational shoulder above it,
//      highlights pushed towards white. Brighter at the white point (0.869 vs
//      0.804 at 1.0), so switching may want a lower EXPOSURE_TARGET.
#define TONEMAP_OPERATOR 0 // [0 1]

// Water. Reference path length in world metres, independent of ATM_SCALE.
#define WATER_SSR
#define WATER_SCATTERING 0.045 // [0.0 0.015 0.03 0.045 0.06 0.09 0.12]
#define WATER_CAUSTICS
#define WATER_TINT_DISTANCE 8.0 // [2.0 4.0 8.0 16.0 32.0]

// ── DEBUG ────────────────────────────────────────────────────
//#define DEBUG_VIEW
// 0 normal, 1 last passing interface, 2 source-over draw order
#define TRANSPARENCY_VIEW 0 // [0 1 2]

#endif
