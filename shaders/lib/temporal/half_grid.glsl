#ifndef TEMPORAL_HALF_GRID
#define TEMPORAL_HALF_GRID
// Cycle all four full-resolution positions of a 2x2 footprint.
vec2 halfGridOffset(int frame)
{
    #ifdef TAA_ENABLED
    int phase = frame & 3;
    return vec2(phase & 1, (phase >> 1) ^ (phase & 1)) - 0.5;
    #else
    return vec2(0.5);
    #endif
}

ivec2 halfGridTap(ivec2 pixel, ivec2 size, ivec2 full, int frame)
{
    vec2 p = (vec2(pixel)+0.5)*vec2(full)/vec2(size)+halfGridOffset(frame);
    return clamp(ivec2(p),ivec2(0),full-1);
}

vec2 halfGridPosition(vec2 uv, ivec2 size, ivec2 full, int frame)
{
    return (uv-halfGridOffset(frame)/vec2(full))*vec2(size)-0.5;
}
#endif
