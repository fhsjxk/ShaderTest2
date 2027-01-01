// 已完成：大气内部直接用 vec4 存储通道。
/// vec34这个名字要改，因为目前这东西只根据ENABLE_SPECTRAL宏来决定是vec3还是vec4，没有通用性，但名字很像通用的东西，这就是一个临时遗留
// 已完成：改用 COMPA 有效波瓣和 Hillaire 传递表。
/// 下面一行代码实际比较hacky的视觉拟合，需要改，但效果是需要的，后期会使用sebh的多重散射lut方案或者预计算方案

#ifndef ATMOSPHERE_SCATTERING
#define ATMOSPHERE_SCATTERING
#include "/lib/atmosphere/medium.glsl"
#include "/lib/atmosphere/transmittance.glsl"
#include "/lib/atmosphere/phase.glsl"
uniform sampler2D sampler_multiscat;
uniform sampler2D phaseLutTex;

vec2 transferUV(float mu,float heightKm)
{
    const vec2 size = vec2({{IMG_MULTISCAT_SIZE_X}}, {{IMG_MULTISCAT_SIZE_Y}}/2);
    vec2 u = vec2(mu*0.5+0.5,sqrt(max(0.0,heightKm/ATMOSPHERE_THICKNESS_KM)));
    return (clamp(u,0.0,1.0)*(size-1.0)+0.5)/(size*vec2(1,2));
}

vec4 diffuseSource(AirSample m,float mu,float h)
{
#ifdef ATM_MULTISCATTERING
    vec2 uv = transferUV(mu,h);
    vec4 source = textureLod(sampler_multiscat,uv,0.0)*(m.ray+m.aerosol);
    #if ATM_MS_MODE == 0
    source -= textureLod(sampler_multiscat,uv+vec2(0,0.5),0.0)*m.aerosol;
    #endif
    return max(source,vec4(0));
#else
    return vec4(0);
#endif
}

// p is the segment midpoint. Keep all channels until the RGB storage boundary.
void integrateAir(sampler2D lut, vec3 sun, vec2 phase, vec3 p, float ds,
                  inout vec4 T, inout vec4 direct, inout vec4 diffuse)
{
    float r = length(p);
    float h = max(0.0,r-PLANET_RADIUS_KM);
    float mu = dot(p/r,sun);
    AirSample m = sampleAir(h);
    vec4 w = T*segmentWeight(m.extinction,ds);
    direct += w*beam(lut,h,mu)*(m.ray*phase.x+m.aerosol*phase.y);
    diffuse += w*diffuseSource(m,mu,h);
    T *= exp(-m.extinction*ds);
}

vec3 skyRadiance(sampler2D lut, vec3 sun, vec3 v, float altitude, out vec3 planet)
{
    planet = vec3(0);
    vec3 p = vec3(0,PLANET_RADIUS_KM+altitude,0);
    vec2 limits = airInterval(altitude,v.y,0.0);
    if (limits.y <= limits.x) return vec3(0);
    vec2 phase = phasePair(phaseLutTex,v,sun);
    vec4 T = vec4(1), direct = vec4(0), diffuse = vec4(0);
    float start = limits.x;
    for (int i=1;i<=48;++i)
    {
        float u = float(i)/48.0;
        float end = mix(limits.x,limits.y,u*u);
        integrateAir(lut,sun,phase,p+v*(0.5*(start+end)),end-start,T,direct,diffuse);
        start = end;
    }
    // Neutral, diffuse planet for rays that hit sea level. Terrain and water
    // continue to provide their own surface shading in the scene.
    if (altitude >= 0.0 && v.y < horizonCos(altitude))
    {
        vec3 airOnly = SUN_IRRADIANCE * projectLight(direct + diffuse);
        vec3 groundNormal = normalize(p + v * limits.y);
        float NoL = max(dot(groundNormal, sun), 0.0);
        float NoV = dot(groundNormal, v);
        const vec4 PLANET_ALBEDO = vec4(0.3, 0.28, 0.2, 0.0);
        direct += T * beam(lut, 0.0, NoL) * (PLANET_ALBEDO * INV_PI * NoL) * (1.0 + NoV)/* Shadow sim */;
        planet = SUN_IRRADIANCE * projectLight(direct + diffuse) - airOnly;
    }
    return SUN_IRRADIANCE*projectLight(direct+diffuse);
}

vec3 skyRadiance(sampler2D lut, vec3 sun, vec3 v, float altitude)
{
    vec3 unused;
    return skyRadiance(lut, sun, v, altitude, unused);
}
#endif
