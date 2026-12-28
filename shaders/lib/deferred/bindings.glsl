#ifndef DEFERRED_BINDINGS
#define DEFERRED_BINDINGS
#include "/lib/universal/screen.glsl"
#include "/lib/universal/buffers.glsl"

// Shared camera and sky resources of the deferred lighting pass.
uniform sampler2D sampler_transmit_lut;
uniform sampler2D sampler_skyview;
uniform float viewWidth;
uniform float viewHeight;
#endif
