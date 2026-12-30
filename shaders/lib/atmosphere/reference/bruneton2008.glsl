#ifndef ATMOSPHERE_REFERENCE_BRUNETON2008
#define ATMOSPHERE_REFERENCE_BRUNETON2008
// ══════════════════════════════════════════════════════════════
// ══════ TEST ONLY: Bruneton & Neyret 2008, brute force ══════
// ══════════════════════════════════════════════════════════════
//
// A reference implementation of the paper's atmospheric model (single scattering,
// no LUTs) placed here so the pack's own model can be validated against it. The
// pass calls it instead of skyRadiance() while ATM_TEST_MODEL is 1.
//
// Everything is self-contained: the constants are the paper's own, not the pack's.
// Visible differences from the production sky are therefore expected and are the
// point -- this is a different atmosphere (physical coefficients, no ozone, no
// ground albedo), not a different integrator for the same one.
//
// Deliberate simplifications against the full paper:
//   * no ground albedo (the paper's Algorithm 2 is pure single scattering too);
//   * no multiple scattering (same reason);
//   * the sun leg is one uniform-density-per-segment march, not the paper's
//     analytic ground/atmosphere transmittance helper.

const float BN08_GROUND_RADIUS_KM      = 6360.0;   // Rg
const float BN08_ATMOSPHERE_RADIUS_KM  = 6420.0;   // Rt
const float BN08_RAYLEIGH_SCALE_KM     = 8.0;      // HR
const float BN08_MIE_SCALE_KM          = 1.2;      // HM
// m^-1 in the paper; here per km.
const vec3  BN08_RAYLEIGH_BETA         = vec3(5.8e-3, 13.5e-3, 33.1e-3);
const vec3  BN08_MIE_EXTINCTION_BETA   = vec3(21e-3);
const vec3  BN08_MIE_SCATTERING_BETA   = BN08_MIE_EXTINCTION_BETA * 0.9;
const float BN08_MIE_G                 = 0.76;

// Step counts. The sun leg is nested inside the view leg, so the cost is the
// product: 64 * 32 = 2048 coefficient evaluations per sky texel.
const int BN08_VIEW_STEPS = 64;
const int BN08_SUN_STEPS  = 32;

// Cornette-Shanks, the Mie phase the paper's reference uses. `mu` is the cosine
// between the incident and the scattered propagation directions, so +1 is the sun
// seen head-on and the lobe peaks there.
float bn08MiePhase(float mu)
{
    float g  = BN08_MIE_G;
    float g2 = g * g;
    float denom = 1.0 + g2 - 2.0 * g * mu;
    return (3.0 / (8.0 * PI)) * ((1.0 - g2) * (1.0 + mu * mu))
           / ((2.0 + g2) * denom * sqrt(denom));
}

// Optical depth from `p` towards `dir` up to the top of the atmosphere. Returns
// zero transmittance when the planet blocks the sun.
vec3 bn08Transmittance(vec3 p, vec3 dir)
{
    // Closest approach of the ray to the planet centre decides occlusion.
    float b    = dot(p, dir);
    float c    = dot(p, p) - BN08_GROUND_RADIUS_KM * BN08_GROUND_RADIUS_KM;
    float disc = b * b - c;
    if (disc >= 0.0 && b < 0.0)
    {
        return vec3(0.0);
    }

    float rt   = BN08_ATMOSPHERE_RADIUS_KM;
    float tMax = -b + sqrt(max(0.0, b * b - (dot(p, p) - rt * rt)));
    if (tMax <= 0.0)
    {
        return vec3(1.0);
    }

    float dt = tMax / float(BN08_SUN_STEPS);
    vec3 tau = vec3(0.0);
    for (int i = 0; i < BN08_SUN_STEPS; ++i)
    {
        vec3 q = p + dir * ((float(i) + 0.5) * dt);
        float h = max(length(q) - BN08_GROUND_RADIUS_KM, 0.0);
        tau += (BN08_RAYLEIGH_BETA * exp(-h / BN08_RAYLEIGH_SCALE_KM)
                + BN08_MIE_EXTINCTION_BETA * exp(-h / BN08_MIE_SCALE_KM)) * dt;
    }

    return exp(-tau);
}

// Single-scattering radiance along a view ray, in the pack's colour units.
vec3 bn08Inscattering(vec3 sunDirection, vec3 viewDirection, float altitude)
{
    vec3 origin = vec3(0.0, BN08_GROUND_RADIUS_KM + altitude, 0.0);

    // Where the view ray leaves the medium: the ground if it hits first.
    float tGround = raySphereIntersect(origin, viewDirection, BN08_GROUND_RADIUS_KM);
    float tTop    = raySphereIntersect(origin, viewDirection, BN08_ATMOSPHERE_RADIUS_KM);
    float tMax    = (tGround > 0.0) ? tGround : tTop;
    if (tMax <= 0.0)
    {
        return vec3(0.0);
    }

    // Scattering cosine: the incident light travels along -sunDirection and leaves
    // towards the viewer along -viewDirection, so the cosine between those two is
    // dot(sunDirection, viewDirection) -- +1 when looking straight at the sun,
    // which is where the Mie lobe peaks.
    float mu = dot(sunDirection, viewDirection);
    float rayleighPhaseVal = (3.0 / (16.0 * PI)) * (1.0 + mu * mu);
    float miePhaseVal      = bn08MiePhase(mu);

    float dt   = tMax / float(BN08_VIEW_STEPS);
    vec3  L    = vec3(0.0);
    vec3  viewT = vec3(1.0);

    for (int i = 0; i < BN08_VIEW_STEPS; ++i)
    {
        vec3  p = origin + viewDirection * ((float(i) + 0.5) * dt);
        float h = max(length(p) - BN08_GROUND_RADIUS_KM, 0.0);

        vec3 densityR = BN08_RAYLEIGH_BETA * exp(-h / BN08_RAYLEIGH_SCALE_KM);
        vec3 densityM = BN08_MIE_SCATTERING_BETA * exp(-h / BN08_MIE_SCALE_KM);
        vec3 sigmaExt = densityR + BN08_MIE_EXTINCTION_BETA * exp(-h / BN08_MIE_SCALE_KM);

        vec3 sunT = bn08Transmittance(p, sunDirection);

        L += viewT * sunT * (densityR * rayleighPhaseVal + densityM * miePhaseVal) * dt;
        viewT *= exp(-sigmaExt * dt);
    }

    // Light source: the pack's solar irradiance keeps the brightness in the same
    // units as the production sky, so the two can be compared directly. The paper
    // uses E = 1 here; drop the factor to get its absolute radiance instead.
    // `.rgb` keeps this valid for both the RGB (vec3) and spectral (vec4) builds.
    return SUN_IRRADIANCE.rgb * L;
}
#endif
