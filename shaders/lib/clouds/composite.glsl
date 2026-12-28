#ifndef TEMP_CLOUD_COMPOSITE
#define TEMP_CLOUD_COMPOSITE
// TEMPORARY. Reconstruct premultiplied light and transmission together.
// Reject low-res samples from the other side of a depth discontinuity.
uniform sampler2D sampler_cloud_view;
vec3 compositeClouds(vec3 background, vec2 uv, float depth) {
    ivec2 size = textureSize(sampler_cloud_view,0);
    ivec2 full = textureSize(depthtex0,0);
    vec2 p = uv*vec2(size)-0.5;
    vec2 f = fract(p);
    vec4 sum = vec4(0);
    float weight = 0.0;
    for (int i=0; i<4; ++i) {
        ivec2 offset = ivec2(i&1,i>>1);
        ivec2 tap = clamp(ivec2(floor(p))+offset,ivec2(0),size-1);
        ivec2 centre = ivec2((vec2(tap)+0.5)*vec2(full)/vec2(size));
        float z = texelFetch(depthtex0,centre,0).r;
        if ((depth == 1.0) != (z == 1.0)) continue;
        vec2 w = mix(1.0-f,f,vec2(offset));
        float difference = abs(z-depth)/max(1.0-depth,1e-6);
        float a = w.x*w.y / (1.0+64.0*difference*difference);
        sum += a*texelFetch(sampler_cloud_view,tap,0);
        weight += a;
    }
    return weight > EPS ? (sum.rgb+sum.a*background)/weight : background;
}
#endif
