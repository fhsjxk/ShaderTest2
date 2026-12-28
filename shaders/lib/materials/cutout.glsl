#ifndef MATERIALS_CUTOUT
#define MATERIALS_CUTOUT
// Author-calibrated texture alpha. Vertex alpha carries AO in the G-buffer.
// Keep camera and shadow coverage identical.
const float ALPHA_TEST_THRESHOLD = 0.52;

bool failsAlphaTest(float textureAlpha) {
    return textureAlpha < ALPHA_TEST_THRESHOLD;
}
#endif
