#ifndef ATMOSPHERE_LUT_INTEGRATION
#define ATMOSPHERE_LUT_INTEGRATION
#include "/lib/atmosphere/medium.glsl"
#include "/lib/atmosphere/transmittance.glsl"

vec4 integrateTransmission(ivec2 pixel)
{
    vec2 uv = vec2(pixel) / vec2(TRANS_SIZE-1);
    float h = ATMOSPHERE_THICKNESS_KM*uv.y*uv.y;
    float mu = mix(horizonCos(h),1.0,uv.x*uv.x);
    vec3 dir = zenithDirection(mu);
    vec3 p = vec3(0,PLANET_RADIUS_KM+h,0);
    float b = p.y*mu;
    float dist = sqrt(max(0.0,b*b+(ATMOSPHERE_THICKNESS_KM-h)*(ATMOSPHERE_RADIUS_KM+p.y)))-b;
    float ds = dist/64.0;
    vec4 tau = vec4(0);
    for (int i=0;i<64;++i)
    {
        float altitude = length(p+dir*((float(i)+0.5)*ds))-PLANET_RADIUS_KM;
        tau += sampleAir(altitude).extinction*ds;
    }
    return exp(-tau);
}

// Hillaire source and feedback for the full medium and aerosol-only term.
struct ScatterIntegral
{
    vec4 L;
    vec4 F;
    vec4 La;
    vec4 Fa;
};

ScatterIntegral integrateScatterDirection(sampler2D lut, vec2 uv, int i)
{
    // The Sun is in the XY plane. Mirroring Z leaves height, beam angle
    // and the ocean boundary unchanged. Four azimuths represent all eight.
    const vec2 azimuth[4] = vec2[4](
        vec2( 0.923879533, 0.382683432), vec2( 0.382683432, 0.923879533),
        vec2(-0.382683432, 0.923879533), vec2(-0.923879533, 0.382683432));
    ScatterIntegral result = ScatterIntegral(vec4(0),vec4(0),vec4(0),vec4(0));
    float altitude = max(0.01,uv.y*uv.y*ATMOSPHERE_THICKNESS_KM);
    vec3 p = vec3(0,PLANET_RADIUS_KM+altitude,0);
    vec3 sun = zenithDirection(2.0*uv.x-1.0);
    vec3 v = zenithDirection(1.0-2.0*(float(i%8)+0.5)/8.0);
    v.xz = v.x*azimuth[i/8];
    float end = raySphereIntersect(p,v,PLANET_RADIUS_KM);
    bool ground = end > 0.0;
    if (!ground) end = distanceToTopAtmosphereBoundary(p.y,v.y);
    float ds = end/20.0;
    vec4 T = vec4(1);
    for (int j=0;j<20;++j)
    {
        vec3 q = p+v*((float(j)+0.5)*ds);
        float h = max(0.0,length(q)-PLANET_RADIUS_KM);
        AirSample m = sampleAir(h);
        vec4 direct = beam(lut,h,dot(normalize(q),sun))*INV_4PI;
        vec4 w = T*segmentWeight(m.extinction,ds);
        vec4 allScatter = w*(m.ray+m.aerosol);
        vec4 aerosolOnly = w*m.aerosol;
        result.L += allScatter*direct;
        result.F += allScatter;
        result.La += aerosolOnly*direct;
        result.Fa += aerosolOnly;
        T *= exp(-m.extinction*ds);
    }
    if (ground)
    {
        float mu = max(0.0,dot(normalize(p+v*end),sun));
        result.L += T*beam(lut,0.0,mu)*GROUND*(mu/PI);
    }
    return result;
}
#endif
