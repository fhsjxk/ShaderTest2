#ifndef UNIVERSAL_SCREEN
#define UNIVERSAL_SCREEN
#include "/lib/prelude.glsl"

// Shared by opaque reconstruction, contact shadows and cloud upsampling.
uniform sampler2D depthtex0;
uniform sampler2D {{RT_NORMAL}};
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
#endif
