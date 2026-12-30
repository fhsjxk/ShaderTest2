#ifndef ATMOSPHERE_MEDIUM
#define ATMOSPHERE_MEDIUM
#include "/lib/atmosphere/constants.glsl"

float densityGate(float x)
{
    return 1.0 / (1.0 + exp(clamp(-x,-80.0,80.0)));
}

// OPAC extinction fit normalized at sea level. Height stretch changes column mass.
float aerosolDensityProfile(float h)
{
    float a = AEROSOL_LOW.x, b = AEROSOL_LOW.y, k = AEROSOL_LOW.z, s = AEROSOL_LOW.w;
    float t = AEROSOL_TAIL.x, c = AEROSOL_TAIL.y, d = AEROSOL_TAIL.z;
    float boundary = exp(-a*h) * densityGate((b-h)/k) / densityGate(b/k);
    float freeAir = exp(-h/8.0) * densityGate((11.5-h)/0.28);
    float upper = exp(-h/c) * densityGate((h-11.5)/d);
    return ((1.0-s)*boundary + s*freeAir + t*upper)
         / (1.0-s + s*densityGate(11.5/0.28) + t*densityGate(-11.5/d));
}

struct AirSample
{
    vec4 ray;
    vec4 aerosol;
    vec4 extinction;
};

AirSample sampleAir(float heightKm)
{
    float h = max(heightKm, 0.0);
    float density = AEROSOL_DENSITY_MULT * aerosolDensityProfile(h / AEROSOL_HEIGHT_STRETCH);
    vec4 ray = AIR_RAY * (ATM_RAYLEIGH * exp(-h / AIR_HEIGHTS.x));
    vec4 ozone = AIR_OZONE * ATM_OZONE * max(0.0, 1.0-abs(h-AIR_HEIGHTS.y)/(0.5*AIR_HEIGHTS.z));
    vec4 aerosol = AEROSOL_SCA * density;
    return AirSample(ray, aerosol, ray + aerosol + ozone + AEROSOL_ABS*density);
}

// Analytic integration of a constant source over a segment, including vacuum.
vec4 segmentWeight(vec4 extinction, float ds)
{
    vec4 x = extinction * ds;
    return ds * mix((1.0-exp(-x))/max(x,vec4(1e-9)), 1.0-0.5*x, lessThan(x,vec4(0.001)));
}
#endif
