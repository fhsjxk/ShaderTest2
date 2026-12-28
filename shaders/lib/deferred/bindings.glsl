#ifndef DEFERRED_BINDINGS
#define DEFERRED_BINDINGS
#include "/lib/prelude.glsl"
#include "/lib/universal/buffers.glsl"

// Shared camera and sky resources of the deferred lighting pass.
uniform sampler2D sampler_transmit_lut;
uniform sampler2D sampler_skyview;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform float viewWidth;
uniform float viewHeight;
#endif
