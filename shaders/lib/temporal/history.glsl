#ifndef TEMPORAL_HISTORY
#define TEMPORAL_HISTORY
#include "/lib/universal/buffers.glsl"
uniform sampler2D {{RT_HDR}};
uniform int frameCounter;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferPreviousProjection;
layout(rgba16f) uniform image2D img_taa_even;
layout(rgba16f) uniform image2D img_taa_odd;

// Opposite parity is read-only for the entire dispatch. The current HDR
// source also stays immutable while neighbouring groups read its texels.
vec4 previousTexel(ivec2 pixel) {
    return (frameCounter & 1) == 0 ? imageLoad(img_taa_odd,pixel)
                                  : imageLoad(img_taa_even,pixel);
}
#endif
