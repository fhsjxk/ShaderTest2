// Radiometric units
//
// One colour unit is NITS_PER_UNIT cd/m². With the current 5000 cd/m² scale,
// 1.0 scene unit corresponds to 5000 cd/m²; the historical 20000 cd/m² anchor
// described a previous calibration and no longer matches this constant. This
// scene scale remains independent of display white. The sun disc, bright sky,
// and specular highlights can exceed 1.0 and use the HDR range before exposure
// and tone mapping.
//
// Conversions:
//   radiance      L [cd/m²]  -> L / NITS_PER_UNIT
//   illuminance   E [lux]    -> E / NITS_PER_UNIT
//
// The illuminance case works because a Lambertian surface returns
// L = rho * E / PI: dividing both L and E by the same constant leaves the
// equation intact, so the same divisor converts an irradiance into the units
// the outgoing radiance is expressed in.

#ifndef UTILITY_UNITS
#define UTILITY_UNITS

const float NITS_PER_UNIT = 5000.0;

float luxToUnits(float lux)
{
    return lux / NITS_PER_UNIT;
}
float nitsToUnits(float nits)
{
    return nits / NITS_PER_UNIT;
}
vec2  nitsToUnits(vec2 nits)
{
    return nits / NITS_PER_UNIT;
}
vec3  nitsToUnits(vec3 nits)
{
    return nits / NITS_PER_UNIT;
}

float unitsToNits(float units)
{
    return units * NITS_PER_UNIT;
}
vec2  unitsToNits(vec2 units)
{
    return units * NITS_PER_UNIT;
}
vec3  unitsToNits(vec3 units)
{
    return units * NITS_PER_UNIT;
}

#endif
