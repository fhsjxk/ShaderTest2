#ifndef WATER_OPTICS
#define WATER_OPTICS
#include "/lib/lighting/tuning.glsl"

// Vanilla temperate water tint (#3f76e4) when no interface supplies a biome.
// Treat the tint as a reference transmission, not measured absorption data.
const vec3 DEFAULT_WATER_TINT = vec3(63,118,228)/255.0;

vec3 waterAbsorption(vec3 tint) {
    return -log(clamp(tint,vec3(1.0/255.0),vec3(1.0))) / WATER_TINT_DISTANCE;
}

vec3 waterTransmission(vec3 absorption, float metres) {
    return exp(-(absorption+WATER_SCATTERING) * max(metres,0.0));
}

// Unpolarized power reflectance. The ratio is incident IOR / transmitted IOR.
float waterFresnel(float cosI, bool submerged) {
    float eta = submerged ? WATER_IOR : 1.0/WATER_IOR;
    float sinT2 = eta*eta * max(0.0,1.0-cosI*cosI);
    if (sinT2 >= 1.0) return 1.0;
    float cosT = sqrt(1.0-sinT2);
    float rs = (eta*cosI-cosT)/(eta*cosI+cosT);
    float rp = (cosI-eta*cosT)/(cosI+eta*cosT);
    return 0.5*(rs*rs+rp*rp);
}
#endif
