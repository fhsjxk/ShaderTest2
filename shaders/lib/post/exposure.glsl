#ifndef POST_EXPOSURE
#define POST_EXPOSURE
#include "/lib/prelude.glsl"

// Log2 of linear scene luminance. The reference is 0.1 scene units.
const float EXPOSURE_REFERENCE_LUMA = 0.1;

float meteringWeight(vec2 uv) {
    vec2 r = uv-0.5;
    return exp(-dot(r,r)*EXPOSURE_CENTER_FALLOFF);
}

float exposureStops(float averageLogLuma) {
    if (EXPOSURE_ADAPT_STRENGTH == 0.0) return EXPOSURE_EV;
    float correction = (log2(EXPOSURE_REFERENCE_LUMA)-averageLogLuma)*EXPOSURE_ADAPT_STRENGTH;
    return EXPOSURE_EV+clamp(correction,log2(EXPOSURE_MIN),log2(EXPOSURE_MAX));
}

float adaptExposure(float previous, float averageLogLuma, float seconds) {
    float target = exposureStops(averageLogLuma);
    float blend = 1.0-exp(-max(seconds,0.0)*EXPOSURE_ADAPT_RATE);
    return exp2(mix(log2(max(previous,EPS)),target,blend));
}
#endif
