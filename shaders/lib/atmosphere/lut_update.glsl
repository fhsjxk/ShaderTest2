#ifndef ATMOSPHERE_LUT_UPDATE
#define ATMOSPHERE_LUT_UPDATE
#include "/lib/universal/buffers.glsl"

// Both producers read the same snapshot. Only prepare5 advances it, after
// prepare1 and prepare2 have completed. No dependency on TAA or world time.
const int LUT_PHASES = 4;

vec4 mediumKey()
{
    return vec4(AEROSOL_DENSITY_MULT, AEROSOL_HEIGHT_STRETCH, ATM_RAYLEIGH, ATM_OZONE);
}

int remainingLutFrames()
{
    // The final transmission refresh can feed the first of four exact
    // multiple-scattering phases in the same frame.
    if (any(notEqual(frameBlock.lutMedium, mediumKey()))) return 2*LUT_PHASES-1;
    return frameBlock.lutUpdate.y;
}

// Half-open phase interval. A cold cache must fill every texel before use.
ivec2 lutPhases(bool multiple)
{
    if (frameBlock.lutUpdate.x == 0) return ivec2(0, LUT_PHASES);
    int remaining = remainingLutFrames();
    if (remaining <= (multiple ? 0 : LUT_PHASES-1)) return ivec2(0);
    int phase = frameBlock.lutUpdate.x-1;
    return ivec2(phase, phase+1);
}

ivec2 lutPixel(ivec2 cell, int phase)
{
    return cell*2 + ivec2(phase & 1, phase >> 1);
}

void advanceLutUpdate()
{
    bool cold = frameBlock.lutUpdate.x == 0;
    int remaining = cold ? 0 : max(remainingLutFrames()-1, 0);
    int next = frameBlock.lutUpdate.x % LUT_PHASES + 1;
    frameBlock.lutMedium = mediumKey();
    frameBlock.lutUpdate = ivec4(next, remaining, 0, 0);
}
#endif
