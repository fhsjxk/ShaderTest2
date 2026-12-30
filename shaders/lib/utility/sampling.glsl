#ifndef UTILITY_SAMPLING
#define UTILITY_SAMPLING

const float GOLDEN_ANGLE = 2.39996323;

// Frame 0 keeps the spatial seed. The second dimension decorrelates GTAO radii.
vec2 temporalSequence(float seed, int frame)
{
    return fract(seed + float(frame & 63)*vec2(0.61803399,0.754878));
}

// Hammersley points. The first coordinate samples the GGX polar CDF.
vec2 hammersley2D(int index, int count)
{
    return vec2((float(index)+0.5)/float(count),
                float(bitfieldReverse(uint(index))) * (1.0/4294967296.0));
}

// Halton(2,3), indices 1..8. Subtract the finite cycle's centroid
// so that the reconstructed image has no persistent subpixel shift.
vec2 haltonJitterUV(int frame, vec2 size)
{
    const vec2 digits[8] = vec2[8](
        vec2(8,3), vec2(4,6), vec2(12,1), vec2(2,4),
        vec2(10,7), vec2(6,2), vec2(14,5), vec2(1,8));
    vec2 sampleUV = digits[frame & 7] / vec2(16.0,9.0);
    return (sampleUV - vec2(57.0/128.0,0.5)) / size;
}

#endif
