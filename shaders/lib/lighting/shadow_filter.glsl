#ifndef LIGHTING_SHADOW_FILTER
#define LIGHTING_SHADOW_FILTER
#include "/lib/prelude.glsl"
#include "/lib/lighting/shadow_projection.glsl"

// shadowtex1 excludes translucent geometry. PCSS needs unfiltered blocker
// depths even if the final comparisons use the separate hardware sampler.
#if !defined(USE_SHADOW_COMPARISON) || defined(SHADOW_PCSS)
uniform sampler2D shadowtex1;
#endif
#ifdef USE_SHADOW_COMPARISON
uniform sampler2DShadow shadowtex1HW;
#endif
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

struct ShadowReceiver
{
    vec3 uvz;
    mat2 uvPerMeter;
    vec2 depthGradient;
    float depthPerMeter;
    float texel;
    float bias;
};

ShadowReceiver shadowReceiver(vec4 clip, vec3 normal)
{
    ShadowReceiver r;
    vec4 warped = warpShadowClip(clip);
    r.uvz = warped.xyz/warped.w*0.5 + 0.5;
    r.uvPerMeter = 0.5*shadowWarpJacobian(clip.xy/clip.w)*mat2(shadowProjection);
    r.depthPerMeter = 0.5*abs(shadowProjection[2][2]);
#ifdef USE_SHADOW_COMPARISON
    r.texel = 1.0/float(textureSize(shadowtex1HW,0).x);
#else
    r.texel = 1.0/float(textureSize(shadowtex1,0).x);
#endif
    // For an ortho view the light is on +Z. Cap slope at grazing angles
    // where a quantized normal no longer defines a reliable depth plane.
    vec3 n = mat3(shadowModelView)*normal;
    vec2 depthPerXY = r.depthPerMeter*n.xy/max(n.z,0.2);
    r.depthGradient = depthPerXY*inverse(r.uvPerMeter);

    // Base bias follows the local geometric-mean texel width. The slope term
    // covers residual rasterization error after per-tap plane correction.
    float footprint = r.texel*inversesqrt(abs(determinant(r.uvPerMeter)));
    float slope = dot(abs(r.depthGradient),vec2(r.texel));
    // Shift comparison depth toward the light without moving the PCF disc.
    float offsetM = min(1.5 * footprint, 0.08);
    r.bias = SHADOW_BIAS_SCALE * ((0.06 * footprint + offsetM) * r.depthPerMeter + 0.10 * slope);
    return r;
}

bool validShadowUV(vec2 uv, float texel)
{
    return all(lessThanEqual(abs(uv-0.5),vec2(0.5-0.5*texel)));
}

float receiverDepth(ShadowReceiver r, vec2 uv)
{
    return r.uvz.z + dot(r.depthGradient,uv-r.uvz.xy) - r.bias;
}

#if !defined(USE_SHADOW_COMPARISON) || defined(SHADOW_PCSS)
// Positive when the opaque depth is in front of the tangent plane.
// Use the actual texel centre, not the continuous requested sample location.
float blockerDelta(ShadowReceiver r, vec2 uv)
{
    ivec2 location = ivec2(uv/r.texel);
    vec2 centre = (vec2(location)+0.5)*r.texel;
    float depth = texelFetch(shadowtex1,location,0).r;
    return depth >= 1.0 ? 0.0 : receiverDepth(r,centre)-depth;
}
#endif

float compareShadow(ShadowReceiver r, vec2 uv)
{
    if (!validShadowUV(uv,r.texel)) return 1.0;
#ifdef USE_SHADOW_COMPARISON
    // A single reference depth is shared by the bilinear comparison footprint.
    float halfSlope = 0.5*r.texel*dot(abs(r.depthGradient),vec2(1));
    float reference = clamp(receiverDepth(r,uv)-halfSlope,0.0,1.0);
    return textureLod(shadowtex1HW,vec3(uv,reference),0.0);
#else
    return blockerDelta(r,uv) > 0.0 ? 0.0 : 1.0;
#endif
}

// Golden-angle spiral. Use each point and its opposite for a centred PCF disc.
const mat2 SHADOW_ROTATION = mat2(-0.73736888,0.67549029,-0.67549029,-0.73736888);

#ifdef SHADOW_PCSS
float blockerDistance(ShadowReceiver r, vec2 direction, float tanRadius)
{
    const int SEARCH_TAPS = 9;
    float reach = min(shadowDistance,r.uvz.z/r.depthPerMeter);
    float radius = reach*tanRadius;
    float total = 0.0;
    int count = 0;
    for (int i=0; i<SEARCH_TAPS; ++i)
    {
        float t = sqrt(float(i)/float(SEARCH_TAPS-1));
        vec2 uv = r.uvz.xy + r.uvPerMeter*direction*(t*radius);
        direction = SHADOW_ROTATION*direction;
        if (!validShadowUV(uv,r.texel)) continue;
        float delta = blockerDelta(r,uv);
        if (delta > 0.0)
        {
            total += delta;
            ++count;
        }
    }
    return count > 0 ? total/(float(count)*r.depthPerMeter) : 0.0;
}
#endif

float filteredShadow(ShadowReceiver r, float angle, float tanRadius)
{
    vec2 direction = vec2(cos(angle),sin(angle));
#ifdef SHADOW_PCSS
    float separation = blockerDistance(r,direction,tanRadius);
#else
    float separation = SHADOW_PCF_DISTANCE;
#endif
    float radius = separation*tanRadius;
    float sum = 0.0;
    const int PAIRS = SHADOW_PCF_SAMPLES/2;
    for (int i=0; i<PAIRS; ++i)
    {
        vec2 axis = r.uvPerMeter*direction;
        // Keep a minimum anti-aliasing footprint even at contact.
        float extent = max(radius,1.25*r.texel/length(axis));
        vec2 offset = axis * extent * sqrt((float(i)+0.5)/float(PAIRS));
        sum += compareShadow(r,r.uvz.xy+offset);
        sum += compareShadow(r,r.uvz.xy-offset);
        direction = SHADOW_ROTATION*direction;
    }
    return sum/float(SHADOW_PCF_SAMPLES);
}
#endif
