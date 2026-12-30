#ifndef LIGHTING_SHADOW_PROJECTION
#define LIGHTING_SHADOW_PROJECTION

// The orthographic shadow map puts four times the linear sampling density at
// the centre. Radius one stays at the border. Leave depth linear for PCSS.
const float SHADOW_CENTER_SCALE = 0.25;

float shadowDivisor(vec2 p)
{
    return mix(SHADOW_CENTER_SCALE,1.0,length(p));
}

vec4 warpShadowClip(vec4 clip)
{
    clip.xy /= shadowDivisor(clip.xy/clip.w);
    return clip;
}

// Local derivative of p / (k + (1-k)*|p|). Both the texel footprint and
// receiver-plane slope must account for the radial and tangential scales.
mat2 shadowWarpJacobian(vec2 p)
{
    float d = shadowDivisor(p);
    vec2 radial = p/max(length(p),1e-6);
    return (mat2(1.0) - (1.0-SHADOW_CENTER_SCALE/d)*outerProduct(radial,radial))/d;
}
#endif
