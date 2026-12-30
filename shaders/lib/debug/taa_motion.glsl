#ifndef DEBUG_TAA_MOTION
#define DEBUG_TAA_MOTION
uniform sampler2D sampler_velocity;

// Previous minus current in pixels. Mid-grey is stationary, black is invalid.
vec3 taaMotionView(ivec2 pixel)
{
    vec2 motion = texelFetch(sampler_velocity,pixel,0).rg;
    if (motion.x > 64000.0) return vec3(0);
    return vec3(clamp(0.5+motion/32.0,0.0,1.0),0.5);
}
#endif
