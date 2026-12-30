#ifndef ATMOSPHERE_TRANSMITTANCE
#define ATMOSPHERE_TRANSMITTANCE
#include "/lib/atmosphere/geometry.glsl"

// Match the nonlinear SkyLab mapping at texel centers.
const ivec2 TRANS_SIZE = ivec2({{IMG_TRANSMIT_LUT_SIZE_X}}, {{IMG_TRANSMIT_LUT_SIZE_Y}});
vec4 beam(sampler2D lut, float h, float mu)
{
    h = max(h,0.0);
    float cut = horizonCos(h);
    // The LUT starts at the horizon. Reject blocked rays before fetching it.
    if (mu < cut) return vec4(0.0);
    if (h > ATMOSPHERE_THICKNESS_KM)
    {
        float r = PLANET_RADIUS_KM+h;
        float chord2 = ATMOSPHERE_RADIUS_KM*ATMOSPHERE_RADIUS_KM - r*r*(1.0-mu*mu);
        if (mu >= 0.0 || chord2 <= 0.0) return vec4(1.0);
        mu = -sqrt(chord2)/ATMOSPHERE_RADIUS_KM;
        h = ATMOSPHERE_THICKNESS_KM;
        cut = horizonCos(h);
    }
    vec2 unit = sqrt(clamp(vec2((mu-cut)/(1.0-cut),h/ATMOSPHERE_THICKNESS_KM),0.0,1.0));
    vec2 local = (unit*(vec2(TRANS_SIZE)-1.0)+0.5)/vec2(TRANS_SIZE);
    return textureLod(lut,local,0.0);
}
// Camera-relative world metres. Shared by the terrain and deferred paths.
vec3 surfaceBeam(sampler2D lut, vec3 offsetM, vec3 L)
{
    float h = cameraAltitudeKm();
    vec3 offset = offsetM * ATM_KM_PER_BLOCK;
    vec3 up = normalize(vec3(0,PLANET_RADIUS_KM+h,0)+offset);
    return projectLight(beam(lut,airHeightAt(h,offset),dot(up,L)));
}
#endif
