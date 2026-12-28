#ifndef DEBUG_DEPTH_PANELS
#define DEBUG_DEPTH_PANELS
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform sampler2D depthtex2;
uniform mat4 gbufferProjectionInverse;
#ifdef ENABLE_TAA
uniform sampler2D {{RT_HDR}};
#endif

// Sample raw HDR before history and display transforms. Keep identical UVs
// across the four panels so edges line up even at discontinuities.
vec3 transparencyPanels(vec2 uv) {
    vec2 local = fract(uv * 2.0);
    ivec2 pixel = ivec2(local * vec2(textureSize(depthtex0,0)));
    if (uv.y >= 0.5 && uv.x < 0.5) return texelFetch({{RT_HDR}},pixel,0).rgb;
    float depth;
    if (uv.y >= 0.5) depth = texelFetch(depthtex0,pixel,0).r;
    else if (uv.x < 0.5) depth = texelFetch(depthtex1,pixel,0).r;
    else depth = texelFetch(depthtex2,pixel,0).r;
    if (depth >= 1.0) return vec3(0);
    vec4 view = gbufferProjectionInverse * vec4(local*2.0-1.0,depth*2.0-1.0,1.0);
    float z = max(-view.z/view.w,0.0);
    return vec3(1.0/(1.0+log2(1.0+z)));
}
#endif
