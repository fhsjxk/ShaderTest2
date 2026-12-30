#ifndef VOLUME_HEIGHT_FOG_GLSL
#define VOLUME_HEIGHT_FOG_GLSL
#include "/lib/lighting/sky_sh.glsl"
#include "/lib/atmosphere/phase.glsl"

uniform float morningFogStrength;

// Match the atmospheric curvature while keeping fog parameters in world metres.
const float FOG_RADIUS_M = PLANET_RADIUS_KM / ATM_KM_PER_BLOCK;
const float FOG_HEIGHT_M = 12.0;
const float FOG_PEAK_M_INV = 0.005;

// Thin-shell Chapman column to infinity on the outward half of a chord.
// radialM is the absolute distance along the chord from its tangent point.
// Evaluate erfcx directly (A&S 7.1.26 without exp(-x*x)) to avoid overflow.
float chapmanOutward(float h, float radialM)
{
    float r = FOG_RADIUS_M + h;
    float x = radialM * inversesqrt(2.0*r*FOG_HEIGHT_M);
    float t = 1.0 / (1.0 + 0.3275911*x);
    float erfcx = t*(0.254829592 + t*(-0.284496736 + t*(1.421413741
                  + t*(-1.453152027 + t*1.061405429))));
    if (x > 4.0)
    {
        float u = 0.5/(x*x);
        erfcx = (1.0 - u*(1.0 - u*(3.0 - 15.0*u))) / (sqrt(PI)*x);
    }
    return exp(-h/FOG_HEIGHT_M) * sqrt(0.5*PI*r*FOG_HEIGHT_M) * erfcx;
}

// Below sea level the density is capped. Add the constant-density part
// up to the sphere exit, then continue with the exterior Chapman column.
float fogColumn(float h, float radialM)
{
    if (h >= 0.0) return chapmanOutward(h,radialM);
    float deficit = -h*(2.0*FOG_RADIUS_M+h);
    float exitM = sqrt(radialM*radialM + deficit);
    return deficit/(exitM+radialM) + chapmanOutward(0.0,exitM);
}

float fogTransmission(float altitudeM, float mu, float distanceM, float strength)
{
    float r = FOG_RADIUS_M + altitudeM;
    float a = r*mu;
    float b = a + distanceM;
    // Rationalized radius difference keeps metre-scale changes at planetary radii.
    float delta = distanceM*(a+b);
    float endH = altitudeM + delta/(r+sqrt(max(r*r+delta,0.0)));
    float column = distanceM;
    if (altitudeM > 0.0 || endH > 0.0)
    {
        float start = fogColumn(altitudeM,abs(a));
        float end = fogColumn(endH,abs(b));
        if (a < 0.0 && b > 0.0)
        {
            float tangentH = altitudeM - a*a/(r+sqrt(max(r*r-a*a,0.0)));
            column = 2.0*fogColumn(tangentH,0.0) - start - end;
        }
        else
        {
            column = a < 0.0 ? end-start : start-end;
        }
    }
    return exp(-FOG_PEAK_M_INV * strength * clamp(column,0.0,distanceM));
}

vec3 fogRadiance(vec3 rayDir, vec3 sun, float opacity, float blocked)
{
    float fogLobe = mix(hgPhase(-dot(rayDir,sun), -0.2), hgPhase(-dot(rayDir,sun), 0.7), 0.4) * 1.3; // Fake multiscattering
    vec3 ambient = meanSkyRadiance();
    return ambient * opacity + frameBlock.directIrradiance.rgb * fogLobe * max(opacity-blocked,0.0);
}

#endif
