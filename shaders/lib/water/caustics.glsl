#ifndef WATER_CAUSTIC_PATTERN
#define WATER_CAUSTIC_PATTERN
#ifdef WATER_CAUSTICS
uniform sampler2D causticShallowTex;
// Hardware PCSS uses both shadow samplers. Stay within 16 in deferred2.
#if !defined(SHADER_COMP) || !defined(USE_SHADOW_COMPARISON) || !defined(SHADOW_PCSS)
#define WATER_DEEP_PATTERN
uniform sampler2D causticDeepTex;
#endif
uniform ivec3 cameraPositionInt;
uniform vec3 cameraPositionFract;
uniform float frameTimeCounter;

// Periodic world coordinates, two moving lookups. Red-channel means were
// measured on the original PNGs. Normalization keeps the mean gain near one.
float bottomCaustic(vec3 point, float depthM, vec3 lightInWater) {
    vec2 p = vec2(cameraPositionInt.xz & ivec2(255)) + cameraPositionFract.xz
           + point.xz + depthM*lightInWater.xz/lightInWater.y;
    float t = frameTimeCounter/3600.0;
    vec2 uv = p/4.0 + vec2(31,-19)*t;
    float a = textureLod(causticShallowTex,uv,0.0).r * (255.0/62.72421);
    vec2 second = p.yx/8.0 + vec2(-17,23)*t + (a-1.0)*0.018;
    #ifdef WATER_DEEP_PATTERN
    float b = textureLod(causticDeepTex,second,0.0).r * (255.0/59.32312);
    #else
    float b = textureLod(causticShallowTex,second,0.0).r * (255.0/62.72421);
    #endif
    float pattern = mix(a,b,smoothstep(0.5,6.0,depthM));
    return mix(1.0,pattern,smoothstep(0.0,0.4,depthM)*exp(-0.10*depthM));
}
#endif
#endif
