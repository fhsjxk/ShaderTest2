// 已完成：改用 COMPA 有效波瓣和 Hillaire 传递表。
/// ！！这玩意临时补偿多重散射用的，看到这里那么修正注释

#ifndef ATMOSPHERE_PHASE
#define ATMOSPHERE_PHASE
#include "/lib/atmosphere/constants.glsl"

// The effective phase already includes fixed-path aerosol scattering orders.
// Do not divide by 4 pi or apply an additional gain to either medium.
float aerosolPhase(sampler2D phaseLutTex, vec3 viewDir, vec3 sunDir)
{
    int last = textureSize(phaseLutTex,0).x-1;
    float x = float(last) * sqrt(clamp(0.5*length(viewDir-sunDir),0.0,1.0));
    int i = min(last-1,int(x));
    ivec2 pos = ivec2(i,0);
    vec4 p = mix(texelFetch(phaseLutTex,pos,0),texelFetch(phaseLutTex,pos+ivec2(1,0),0),x-float(i));
    float c = clamp(AEROSOL_DENSITY_MULT,0.5,4.0);
    if (c <= 1.0) return mix(p.r,p.g,2.0*c-1.0);
    if (c <= 2.0) return mix(p.g,p.b,c-1.0);
    return mix(p.b,p.a,0.5*c-1.0);
}

// Both directions point away from the scattering point. For g > 0,
// forward scattering peaks at cosTheta = -1 (toward the light on screen).
float hgPhase(float cosTheta, float g)
{
    float g2 = g * g;
    float denom = 1.0 + g2 + 2.0 * g * clamp(cosTheta,-1.0,1.0);
    return INV_4PI * (1.0 - g2) / (denom * sqrt(denom));
}

float rayleighPhase(float cosTheta)
{
    return (3.0 / (16.0 * PI)) * (1.0 + cosTheta * cosTheta);
}

vec2 phasePair(sampler2D phaseLutTex, vec3 viewDir, vec3 sunDir)
{
    return vec2(rayleighPhase(dot(viewDir,sunDir)),aerosolPhase(phaseLutTex,viewDir,sunDir));
}
#endif
