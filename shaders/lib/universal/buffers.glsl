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
    float flareR;
    float flareG;
    float flareB;
} exposureBlock;

// prepare5 writes the active shadow light, sky irradiance and camera state.
layout(std430, binding = 1) buffer FrameBlock
{
    vec4 directIrradiance;  // camera beam RGB, w = unattenuated light / sun
    vec4 directDirection;   // world direction to light, w = tan(shadow half-angle)
    vec4 sunDirection;      // world direction to sun for the sky, even at night
    vec4 skySH[9];           // RGB irradiance polynomial in world space, w unused

    // setup1 invalidates history. prepare5 computes the camera transform and
    // checks the previous stamp. Only composite can mark a frame as completed.
    mat4 previousViewFromView;
    ivec4 historyState;     // frame index, width, height, camera mode
    vec4 temporal;          // current sample offset in UV, history valid, rain
} frameBlock;

#endif
