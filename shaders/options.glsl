#ifndef OPTIONS
#define OPTIONS

// ── POST ─────────────────────────────────────────────────────
// Native-resolution temporal AA for opaque terrain and visible water.
#define TAA_ENABLED
#define TAA_CAS 0.35 // [0.0 0.15 0.25 0.35 0.5 0.75 1.0]
#define TAA_HISTORY_WEIGHT 0.88 // [0.5 0.65 0.75 0.8 0.85 0.88 0.9 0.92 0.95]

// Exposure offset in stops. Zero strength fixes gain at 2^EXPOSURE_EV.
#define EXPOSURE_EV 0.0 // [-6.0 -5.0 -4.0 -3.0 -2.0 -1.5 -1.0 -0.5 0.0 0.5 1.0 1.5 2.0 3.0 4.0 5.0 6.0]
#define EXPOSURE_ADAPT_STRENGTH 0.5 // [0.0 0.25 0.5 0.75 1.0]
#define EXPOSURE_ADAPT_RATE 2.0 // [0.25 0.5 1.0 2.0 4.0 8.0]
#define EXPOSURE_CENTER_FALLOFF 3.0 // [0.0 1.0 2.0 3.0 4.0 6.0 8.0]
#define EXPOSURE_MIN 0.01 // [0.001 0.01 0.05 0.1 0.25 0.5 1.0]
#define EXPOSURE_MAX 100.0 // [1.0 2.0 4.0 8.0 16.0 30.0 64.0 100.0 128.0 256.0]

// Lens effects. Zero disables the corresponding effect.
#define VIGNETTE_AMOUNT 1.0 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]
#define SUN_FLARE_GAIN 0.16 // [0.0 0.005 0.01 0.02 0.04 0.08 0.16]

// 0 mixes the normalized blur. 1 adds the thresholded pyramid.
#define BLOOM_MODE 0 // [0 1]
// Mode 0 clamps the mixing fraction to one. Mode 1 permits extra gain.
#define BLOOM_STRENGTH 0.2 // [0.00 0.01 0.02 0.03 0.05 0.10 0.20 0.30 0.40 0.50 0.60 0.70 0.80 0.90 1.00 1.20 1.40 1.60 1.80 2.00]
// Threshold in exposed linear units. Each doubling adds one stop.
#define BLOOM_THRESHOLD 5.0 // [0.00 0.05 0.10 0.15 0.20 0.25 0.30 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00 2.0 3.0 4.0 5.0]
// Soft-threshold width, as a fraction of BLOOM_THRESHOLD. It defines the lower
// bound of the ramp: threshold * (1 - SMOOTH). 0 = hard cut-off, 1 = everything
// below the threshold still contributes with a linear-ish ramp.
#define BLOOM_THRESHOLD_SMOOTH 0.7 // [0.00 0.05 0.10 0.20 0.30 0.40 0.45 0.50 0.60 0.70 0.80 0.90 1.00]
// Upsample kernel scale. 1.0 = the tent covers one source texel per tap, which
// tops out at roughly half a screen of reach; 2.0 doubles the reach so a light
// on one edge bleeds to the opposite edge.
#define BLOOM_SPREAD 1.0 // [1.0 1.25 1.5 1.75 2.0 2.5 3.0 4.0]
#define TONEMAP_SRGB
#define TONEMAP_GAMMA 2.2 // [2.2]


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
#define DEBUG_GUARD_LEVEL 1 // [0 1 2]

// ── ATMOSPHERE ───────────────────────────────────────────────
// The RGB coefficients and ocean albedo are generated offline in data.glsl.
// Relative multipliers preserve the reference profile at 1.0.

#define ATM_HUE_1D
//#define ATM_SPECTRAL
#define ATM_MULTISCATTERING
// Fraction of aerial multiple scattering retained in full terrain shadow.
#define ATM_MS_SHADOW_AO
#define ATM_MS_SHADOW_FACTOR 0.4 // [0.0 0.1 0.2 0.25 0.3 0.4 0.5 0.6 0.65 0.7 0.75 0.8 0.85 0.9 0.95 1.0]
#define AEROSOL_DENSITY_MULT 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 2.5 3.0 4.0]
#define AEROSOL_HEIGHT_STRETCH 1.0 // [0.5 0.65 0.8 1.0 1.25 1.5 2.0]
#define ATM_OZONE 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0]
#define ATM_RAYLEIGH 1.0 // [0.0 0.5 0.75 1.0 1.25 1.5 2.0]
#define ATM_SCALE 10.0 // [0.25 0.5 1.0 2.0 3.0 4.0 5.0 8.0 10.0]
#define ATM_SEA_LEVEL 63 // [-64 0 32 63 64 80 96 128 192 256]
// Independent light-to-surface and surface-to-eye transmission.
// The fast paths use the camera beam and the cumulative Froxel transmission.
//#define ATM_PER_PIXEL_LIGHT
//#define ATM_PER_PIXEL_VIEW
// Terrain overrides. Each moves one evaluation to the vertex stage.
// Environment height also applies to forward water.
#define VERTEX_LIGHT_TRANSMISSION
#define VERTEX_VIEW_TRANSMISSION
//#define VERTEX_SKY_DIFFUSE
//#define VERTEX_ENV_HEIGHT
#define ATM_SKYVIEW
#define ATM_TEST_MODEL 0 // [0 1 2]
// 0 hybrid (subtract aerosol-only feedback), 1 full transfer for comparison.
#define ATM_MS_MODE 0 // [0 1]

// TEMPORARY volumetric cloud prototype. One wind-driven spherical layer.
#define CLOUD_PROTOTYPE
#define CLOUD_GAME_TIME
#define CLOUD_COVERAGE 0.0 // [0.0 0.1 0.2 0.25 0.3 0.31 0.35 0.4 0.5 0.6 0.7 0.8 0.9 1.0]
#define CLOUD_DENSITY 1.0 // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0]
#define CLOUD_BASE_M 512.0 // [128.0 256.0 512.0 750.0 1000.0 1350.0 1600.0 2000.0 2500.0]
// Shared volume transport. Distances are in world metres.
#define VOLUME_FOG_STEPS 6 // [0 4 6 8 12]
#define VOLUME_HEIGHT_FOG
#define VOLUME_WATER_STEPS 8 // [4 6 8 12 16]
#define VOLUME_HISTORY_WEIGHT 0.85 // [0.0 0.5 0.7 0.8 0.85 0.9 0.95]
#define CLOUD_STEPS 40 // [20 28 40 56 72]

// Screen-space sky visibility. Temporal sampling requires terrain TAA.
// Independent deferred sky diffuse controls.
#define RSM_GI
#define RSM_FAR
#define RSM_TEMPORAL
//#define LIGHTING_DIRECT_SPECULAR
//#define LIGHTING_INDIRECT_SPECULAR
#define SKY_SHADOW_MULTIPLIER
#define SKY_CIRCUMSOLAR_SH
#define SKY_LIGHT_EXPONENT 3.0 // [1.0 1.5 2.0 2.2 2.5 3.0 3.5 4.0 5.0 6.0]
#define SKY_SHADOW_FACTOR 0.7 // [0.0 0.25 0.5 0.6 0.7 0.75 0.8 0.85 0.9 0.95 1.0]

#define VANILLA_AO_STRENGTH 0.5 // [0.0 0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0]
// Sky diffuse visibility: minimum, smooth minimum, product.
#define GTAO_BLEND_MODE 0 // [0 1 2]
#define GTAO_ENABLED
#define GTAO_RADIUS 3.0 // [0.5 1.0 1.5 2.0 3.0]
#define GTAO_HISTORY_WEIGHT 0.85 // [0.0 0.5 0.7 0.8 0.85 0.9 0.95]
// Vanilla material estimates, not measured optical constants.
#define MATERIAL_ROUGHNESS 0.75 // [0.4 0.5 0.6 0.7 0.75 0.8 0.9 1.0]
#define MATERIAL_IOR 1.5 // [1.3 1.33 1.4 1.45 1.5 1.55 1.6 1.7]
#define MATERIAL_WET_DARKENING 0.45 // [0.0 0.2 0.3 0.4 0.45 0.5 0.6 0.8]
#define MATERIAL_WET_SMOOTHING 0.32 // [0.0 0.16 0.24 0.32 0.4 0.5 0.6]
#define PUDDLE_ROUGHNESS 0.10 // [0.04 0.06 0.08 0.10 0.15 0.2 0.3]
#define BLOCK_LIGHT_LUX 0.0 // [0.0 20.0 100.0 500.0 1000.0 2000.0 5000.0 10000.0]

// Opaque terrain. Retroreflection redistributes a fraction of diffuse light.
#define GRASS_RETRO_WEIGHT 0.2 // [0.0 0.02 0.04 0.06 0.08 0.10 0.12 0.16 0.2 0.3]
#define GRASS_ALBEDO_SCALE 1.65 // [1.0 1.1 1.2 1.3 1.4 1.5 1.75 2.0]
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
//#define FAKE_GI_ENABLED
#define FAKE_GI_GAIN 1.0 // [0.0 0.25 0.5 0.75 1.0 1.5 2.0]
#define FAKE_GI_SATURATION 0.05 // [0.0 0.05 0.1 0.2 0.4]

// SDR curves: ACES fit, GT7, linear midtones with a hue-preserving shoulder.
#define TONEMAP_OPERATOR 1 // [0 1 2 3 4]

// Water. Reference path length in world metres, independent of ATM_SCALE.
#define WATER_WAVE_PROTOTYPE
#define WATER_SSR
#define WATER_SCATTERING 0.045 // [0.0 0.015 0.03 0.045 0.06 0.09 0.12]
#define WATER_CAUSTICS
#define WATER_TINT_DISTANCE 8.0 // [2.0 4.0 8.0 16.0 32.0]

// ── DEBUG ────────────────────────────────────────────────────
//#define DEBUG_VIEW
//#define TAA_MOTION_VIEW
// 0 normal, 1 last passing interface, 2 source-over draw order
#define TRANSPARENCY_VIEW 0 // [0 1 2]

#endif
