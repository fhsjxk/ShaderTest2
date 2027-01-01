#ifndef SETTINGS
#define SETTINGS

#ifdef RSM_GI
#undef FAKE_GI_ENABLED
#ifdef RSM_FAR
#define USE_RSM_FAR
#endif
#ifdef RSM_TEMPORAL
#define USE_RSM_TEMPORAL
#endif
#endif

// Iris built-in constants. Values that must agree with the pack layout live in
// build.py (RENDER_TARGETS) and shaders.properties (custom images).

#if defined(VERTEX_LIGHT_TRANSMISSION) || defined(VERTEX_VIEW_TRANSMISSION) || defined(VERTEX_SKY_DIFFUSE)
#define USE_VERTEX_LIGHT_BUFFER
#endif

#ifdef GTAO_ENABLED
#ifdef TAA_ENABLED
#define USE_GTAO
#endif
#endif

const float sunPathRotation = -20.0;

const int shadowMapResolution = 2048; // [1024 2048 4096 8192]
const float shadowDistance = 128.0; // [64.0 96.0 128.0 160.0 192.0 256.0 320.0]

#ifdef SHADOW_HARDWARE_PCF
#ifdef IRIS_FEATURE_SEPARATE_HARDWARE_SAMPLERS
const bool shadowHardwareFiltering = true;
#define USE_SHADOW_COMPARISON
#endif
#endif

const vec4 {{RT_HDR}}ClearColor = vec4(0.0, 0.0, 0.0, 1.0);

#ifdef RSM_GI
const float voxelDistance = 64.0;
/*
const int shadowcolor0Format = RGBA8;
const int shadowcolor1Format = RG8;
*/
const vec4 shadowcolor0ClearColor = vec4(0.0, 0.0, 0.0, 0.0);
#endif
const float shadowDistanceRenderMul = 1.0;

#endif
