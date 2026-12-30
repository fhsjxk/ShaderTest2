#ifndef WATER_OPTICS
#define WATER_OPTICS
#include "/lib/prelude.glsl"

// Air to liquid water, shared by puddles and the forward water surface.
const float WATER_IOR = 1.333;
const float WATER_R0 = (WATER_IOR - 1.0) / (WATER_IOR + 1.0);
const float WATER_F0 = WATER_R0 * WATER_R0;

// Vanilla temperate water tint (#3f76e4) when no interface supplies a biome.
// Treat the tint as a reference transmission, not measured absorption data.
const vec3 DEFAULT_WATER_TINT = vec3(63,118,228)/255.0;

vec3 waterAbsorption(vec3 tint)
{
    return -log(clamp(tint,vec3(1.0/255.0),vec3(1.0))) / WATER_TINT_DISTANCE;
}

vec3 waterTransmission(vec3 absorption, float metres)
{
    return exp(-(absorption+WATER_SCATTERING) * max(metres,0.0));
}

// Snell refraction through a locally horizontal interface. Both vectors
// point toward the source. Dividing vertical depth by the returned Y
// gives the underwater light path in metres.
vec3 waterLightDirection(vec3 direction)
{
    vec2 lateral = direction.xz / WATER_IOR;
    return vec3(lateral.x, sqrt(max(0.0,1.0-dot(lateral,lateral))), lateral.y);
}

// Unpolarized power reflectance. The ratio is incident IOR / transmitted IOR.
float waterFresnel(float cosI, bool submerged)
{
    float eta = submerged ? WATER_IOR : 1.0/WATER_IOR;
    float sinT2 = eta*eta * max(0.0,1.0-cosI*cosI);
    if (sinT2 >= 1.0) return 1.0;
    float cosT = sqrt(1.0-sinT2);
    float rs = (eta*cosI-cosT)/(eta*cosI+cosT);
    float rp = (cosI-eta*cosT)/(cosI+eta*cosT);
    return 0.5*(rs*rs+rp*rp);
}
#endif
