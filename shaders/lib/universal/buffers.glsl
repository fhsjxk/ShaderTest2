#ifndef UNIVERSAL_BUFFERS
#define UNIVERSAL_BUFFERS

// Shader storage blocks shared across passes. Declare them here only, so every
// pass agrees on the binding index and the field layout.

#include "/lib/prelude.glsl"

// Auto exposure state: written by setup1 (seed) and composite3 (adaptation),
// read by the final pass when applying the exposure.
layout(std430, binding = 0) buffer ExposureBlock
{
    float exposure;
} exposureBlock;

// prepare5 writes the active shadow light, sky irradiance and camera state.
layout(std430, binding = 1) buffer FrameBlock
{
    vec4 directIrradiance;  // camera beam RGB, w = unattenuated light / sun
    vec4 directDirection;   // world direction to light, w = tan(shadow half-angle)
    vec4 sunDirection;       // xyz world, w camera altitude in atmosphere km      // world direction to sun for the sky, even at night
    vec4 skySH[9];           // RGB irradiance polynomial in world space, w unused

    // setup1 invalidates history. prepare5 computes the camera transform and
    // checks the previous stamp. Composite stamps TAA completion. With GI
    // alone, prepare5 stamps camera continuity and GI validates its own texels.
    mat4 previousViewFromView;
    ivec4 historyState;     // frame index, width, height, camera mode
    vec4 temporal;          // current sample offset in UV, history valid, rain
    vec4 moonDirection;      // xyz world, w Moon/Sun illuminance ratio
    vec4 solarProjection;    // xy projected offset in UV, z front-facing, w reserved
    ivec4 cloudClock;        // x wrapped game tick, y signed change, zw reserved
    vec4 lutMedium;         // previous density, stretch, Rayleigh and ozone
    ivec4 lutUpdate;        // x cold (0) or phase (1..4), y remaining frames
    vec4 circumsolarSH[9];  // offset 368, subset of skySH with SKY_CIRCUMSOLAR_SH
} frameBlock;

// One weighted log-luminance sum and weight per fixed metering work group.
layout(std430, binding = 3) buffer MeteringBlock
{
    vec2 partials[128];
} meteringBlock;

#endif
