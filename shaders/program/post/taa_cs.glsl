#include "/lib/prelude.glsl"
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
#ifdef ENABLE_TAA
#include "/lib/universal/buffers.glsl"
uniform sampler2D {{RT_HDR}};
uniform int frameCounter;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferPreviousProjection;
layout(rgba16f) uniform image2D img_taa_even;
layout(rgba16f) uniform image2D img_taa_odd;
const vec2 workGroupsRender = vec2(1.0, 1.0);

// Opposite parity is read-only for the entire dispatch. The current HDR
// source also stays immutable while neighbouring groups read its texels.
vec4 previousTexel(ivec2 pixel) {
    return (frameCounter & 1) == 0 ? imageLoad(img_taa_odd,pixel)
                                  : imageLoad(img_taa_even,pixel);
}

#include "/lib/temporal/resolve.glsl"

void main() {
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = textureSize({{RT_HDR}},0);
    if (any(greaterThanEqual(pixel,size))) return;

    vec4 current = texelFetch({{RT_HDR}},pixel,0);
    vec3 color = resolveTerrain(pixel,size,current);
    vec4 result = vec4(guardHalf(color),current.a);
    if ((frameCounter & 1) == 0) imageStore(img_taa_even,pixel,result);
    else                         imageStore(img_taa_odd,pixel,result);

    if (all(equal(pixel,ivec2(0)))) frameBlock.historyState.x = frameCounter;
}
#else
const ivec3 workGroups = ivec3(1,1,1);
void main() {}
#endif
