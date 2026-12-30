#ifndef UTILITY_COLOR
#define UTILITY_COLOR

vec3 srgbToLinear(vec3 srgb)
{
    return mix(pow((srgb + 0.055)/1.055, vec3(2.4)), srgb/12.92,
               lessThanEqual(srgb, vec3(0.04045)));
}

// IEC 61966-2-1 transfer function for display-linear RGB in [0, 1].
vec3 linearToSrgb(vec3 c)
{
    return mix(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, 12.92 * c,
               lessThanEqual(c, vec3(0.0031308)));
}

// Rec.709 luma.
float getBrightness(vec3 color)
{
    return dot(color, vec3(0.2126, 0.7152, 0.0722));
}

// Cheap saturation change around the channel average (not luma preserving).
vec3 adjustSaturationFast(vec3 color, float s)
{
    float luma = (color.r + color.g + color.b) * 0.3333;
    return mix(vec3(luma), color, s);
}

#endif
