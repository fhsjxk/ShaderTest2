#ifndef UTILITY_NOISE
#define UTILITY_NOISE

float interleavedGradientNoise(vec2 pixel) {
    return fract(52.9829189*fract(dot(pixel,vec2(0.06711056,0.00583715))));
}

float noiseTexel(sampler2D source, ivec2 pixel) {
    return texelFetch(source,pixel%textureSize(source,0),0).r;
}

float valueNoise2D(sampler2D source, vec2 cell) {
    vec2 f = fract(cell);
    vec2 uv = floor(cell) + smoothstep(vec2(0), vec2(1), f) + 0.5;
    return textureLod(source, uv / vec2(textureSize(source, 0)), 0.0).r;
}

// Smooth 3D value noise with staggered slices of the pack's 256x256 noise.
float valueNoise3D(sampler2D source, vec3 p) {
    vec3 cell = floor(p);
    vec3 f = fract(p);
    f = f*f*(3.0-2.0*f);
    const vec2 shift = vec2(37,17);
    vec2 uv = cell.xz + f.xz + shift*cell.y + 0.5;
    return mix(textureLod(source,uv/vec2(textureSize(source,0)),0.0).r,
               textureLod(source,(uv+shift)/vec2(textureSize(source,0)),0.0).r,f.y);
}

#endif
