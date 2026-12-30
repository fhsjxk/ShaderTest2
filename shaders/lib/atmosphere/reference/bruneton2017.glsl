#ifndef ATMOSPHERE_REFERENCE_BRUNETON2017
#define ATMOSPHERE_REFERENCE_BRUNETON2017
// ══════════════════════════════════════════════════════════════
// ══════ TEST ONLY: Bruneton 2017, brute force ══════
// ══════════════════════════════════════════════════════════════
//
// Second reference model, same shape as the BN08 one above: single scattering, no
// LUTs, the sun leg marched in a nested loop. What differs from BN08 is the
// atmosphere itself -- the Earth parameter set Bruneton published in 2017 (the one
// Hillaire's 2020 paper tabulates and the pack's constants.glsl cites), which adds
// an ozone layer and drops the Mie coefficients by a factor of five.
//
//   beta_R  (5.802, 13.558, 33.1)e-3 /km, H_R 8 km
//   beta_Ms 3.996e-3 /km, beta_Me 4.4e-3 /km, H_M 1.2 km, g 0.8
//   beta_O3 (0.650, 1.881, 0.085)e-3 /km, tent centred at 25 km, half-width 15 km
//
// As with BN08: no ground albedo (pure single scattering) and no multiple
// scattering, so the two references differ only in their atmosphere.

const float BN17_GROUND_RADIUS_KM     = 6360.0;   // Rg
const float BN17_ATMOSPHERE_RADIUS_KM = 6420.0;   // Rt
const float BN17_RAYLEIGH_SCALE_KM    = 8.0;      // H_R
const float BN17_MIE_SCALE_KM         = 1.2;      // H_M
const float BN17_OZONE_CENTER_KM      = 25.0;
const float BN17_OZONE_HALF_WIDTH_KM  = 15.0;

// m^-1 in the literature; here per km.
const vec3  BN17_RAYLEIGH_BETA         = vec3(5.802e-3, 13.558e-3, 33.1e-3);
const vec3  BN17_MIE_SCATTERING_BETA   = vec3(3.996e-3);
const vec3  BN17_MIE_EXTINCTION_BETA   = vec3(4.4e-3);
const vec3  BN17_OZONE_EXTINCTION_BETA = vec3(0.650e-3, 1.881e-3, 0.085e-3);
const float BN17_MIE_G                 = 0.8;

const int BN17_VIEW_STEPS = 64;
const int BN17_SUN_STEPS  = 32;

// Extinction per km at altitude h, all three layers at once. Ozone absorbs but
// does not scatter, so it appears here and nowhere in the scattering term.
vec3 bn17Extinction(float h)
{
    float ozoneDensity = max(0.0, 1.0 - abs(h - BN17_OZONE_CENTER_KM) / BN17_OZONE_HALF_WIDTH_KM);
    return BN17_RAYLEIGH_BETA * exp(-h / BN17_RAYLEIGH_SCALE_KM)
         + BN17_MIE_EXTINCTION_BETA * exp(-h / BN17_MIE_SCALE_KM)
         + BN17_OZONE_EXTINCTION_BETA * ozoneDensity;
}

// Cornette-Shanks. `mu` is the cosine between the incident and the scattered
// propagation directions, so +1 is the sun seen head-on.
float bn17MiePhase(float mu)
{
    float g  = BN17_MIE_G;
    float g2 = g * g;
    float denom = 1.0 + g2 - 2.0 * g * mu;
    return (3.0 / (8.0 * PI)) * ((1.0 - g2) * (1.0 + mu * mu))
           / ((2.0 + g2) * denom * sqrt(denom));
}

// Optical depth from `p` towards `dir` up to the top of the atmosphere; zero
// transmittance when the planet blocks the sun.
vec3 bn17Transmittance(vec3 p, vec3 dir)
{
    float b    = dot(p, dir);
    float c    = dot(p, p) - BN17_GROUND_RADIUS_KM * BN17_GROUND_RADIUS_KM;
    float disc = b * b - c;
    if (disc >= 0.0 && b < 0.0)
    {
        return vec3(0.0);
    }

    float rt   = BN17_ATMOSPHERE_RADIUS_KM;
    float tMax = -b + sqrt(max(0.0, b * b - (dot(p, p) - rt * rt)));
    if (tMax <= 0.0)
    {
        return vec3(1.0);
    }

    float dt = tMax / float(BN17_SUN_STEPS);
    vec3 tau = vec3(0.0);
    for (int i = 0; i < BN17_SUN_STEPS; ++i)
    {
        vec3 q = p + dir * ((float(i) + 0.5) * dt);
        float h = max(length(q) - BN17_GROUND_RADIUS_KM, 0.0);
        tau += bn17Extinction(h) * dt;
    }

    return exp(-tau);
}

// Single-scattering radiance along a view ray, in the pack's colour units.
vec3 bn17Inscattering(vec3 sunDirection, vec3 viewDirection, float altitude)
{
    vec3 origin = vec3(0.0, BN17_GROUND_RADIUS_KM + altitude, 0.0);

    float tGround = raySphereIntersect(origin, viewDirection, BN17_GROUND_RADIUS_KM);
    float tTop    = raySphereIntersect(origin, viewDirection, BN17_ATMOSPHERE_RADIUS_KM);
    float tMax    = (tGround > 0.0) ? tGround : tTop;
    if (tMax <= 0.0)
    {
        return vec3(0.0);
    }

    // +1 when looking straight at the sun, which is where the Mie lobe peaks.
    float mu = dot(sunDirection, viewDirection);
    float rayleighPhaseVal = (3.0 / (16.0 * PI)) * (1.0 + mu * mu);
    float miePhaseVal      = bn17MiePhase(mu);

    float dt    = tMax / float(BN17_VIEW_STEPS);
    vec3  L     = vec3(0.0);
    vec3  viewT = vec3(1.0);

    for (int i = 0; i < BN17_VIEW_STEPS; ++i)
    {
        vec3  p = origin + viewDirection * ((float(i) + 0.5) * dt);
        float h = max(length(p) - BN17_GROUND_RADIUS_KM, 0.0);

        vec3 densityR = BN17_RAYLEIGH_BETA * exp(-h / BN17_RAYLEIGH_SCALE_KM);
        vec3 densityM = BN17_MIE_SCATTERING_BETA * exp(-h / BN17_MIE_SCALE_KM);

        vec3 sunT = bn17Transmittance(p, sunDirection);

        L     += viewT * sunT * (densityR * rayleighPhaseVal + densityM * miePhaseVal) * dt;
        viewT *= exp(-bn17Extinction(h) * dt);
    }

    // Same colour-unit source as the production sky, so the two are comparable.
    return SUN_IRRADIANCE.rgb * L;
}
#endif
