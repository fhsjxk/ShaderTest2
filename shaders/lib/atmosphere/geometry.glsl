#ifndef ATMOSPHERE_GEOMETRY
#define ATMOSPHERE_GEOMETRY

#include "/lib/prelude.glsl"
#include "/lib/atmosphere/constants.glsl"

// Shared by the transmittance and SkyView parameterizations.
float horizonCos(float h)
{
    return -sqrt(max(0.0,h*(2.0*PLANET_RADIUS_KM+h))) / (PLANET_RADIUS_KM+h);
}
// Distances in atmosphere kilometres from a camera at height h. Vacuum
// before entry and the portion below the requested floor contribute nothing.
// Use products of radius differences and conjugate roots near either sphere.
vec2 airInterval(float h, float mu, float floorKm)
{
    float r = PLANET_RADIUS_KM + h;
    float b = r * mu;
    float top = (ATMOSPHERE_THICKNESS_KM - h) * (ATMOSPHERE_RADIUS_KM + r);
    float disc = b*b + top;
    if (disc <= 0.0) return vec2(0);
    float root = sqrt(disc);
    float end = b > 0.0 ? top / (root + b) : root - b;
    if (end <= 0.0) return vec2(0);
    float start = clamp(-top / end,0.0,end);

    float ground = (h-floorKm) * (r + PLANET_RADIUS_KM+floorKm);
    float groundDisc = b*b - ground;
    if (b < 0.0 && groundDisc > 0.0)
        end = min(end, ground / (sqrt(groundDisc) - b));
    return vec2(start, max(start,end));
}

// Scene rays can continue through sea level. Keep the cutoff at 5000
// world metres below sea level even when the atmosphere is stylized.
const float SCENE_FLOOR_KM = -5000.0 * ATM_KM_PER_BLOCK;

float sceneAltitudeKm()
{
    return max((eyeAltitude-float(ATM_SEA_LEVEL))*ATM_KM_PER_BLOCK,SCENE_FLOOR_KM+0.001);
}

vec2 sceneAirInterval(float h, float mu)
{
    return airInterval(h,mu,SCENE_FLOOR_KM);
}

// Preserve sub-metre relative height instead of subtracting two planet radii.
float airHeightAt(float h, vec3 offsetKm)
{
    float y = PLANET_RADIUS_KM + h + offsetKm.y;
    float horizontal2 = dot(offsetKm.xz,offsetKm.xz);
    float curvature = horizontal2 / max(sqrt(horizontal2+y*y)+y,EPS);
    return max(0.0,h+offsetKm.y+curvature);
}

vec3 zenithDirection(float mu)
{
    return vec3(sqrt(max(0.0,1.0-mu*mu)),mu,0.0);
}

float distanceToTopAtmosphereBoundary(float r, float mu)
{
    float discriminant = r * r * (mu * mu - 1.0) + ATMOSPHERE_RADIUS_KM * ATMOSPHERE_RADIUS_KM;
    return clamp(-r * mu + sqrt(max(0.0, discriminant)), 0.0, 1e6);
}

// Returns the nearest positive intersection distance, or -1.0 when the ray misses.
float raySphereIntersect(vec3 origin, vec3 dir, float radius)
{
    float b = dot(origin, dir);
    float r = length(origin);
    float c = (r - radius) * (r + radius);
    float disc = b * b - c;
    if (disc < 0.0) return -1.0;
    float sqrtDisc = sqrt(disc);
    float t0 = -b - sqrtDisc;
    float t1 = -b + sqrtDisc;
    return (t0 >= 0.0) ? t0 : ((t1 >= 0.0) ? t1 : -1.0);
}

#endif
