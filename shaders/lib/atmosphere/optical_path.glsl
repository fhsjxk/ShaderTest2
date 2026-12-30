#ifndef ATMOSPHERE_OPTICAL_PATH
#define ATMOSPHERE_OPTICAL_PATH
#include "/lib/atmosphere/geometry.glsl"
#include "/lib/atmosphere/medium.glsl"

// At shallow angles the column can span hundreds of kilometres. Steep
// paths instead need small vertical steps near the dense boundary layer.
// Smooth spacing concentrates samples at both ends, including a ground hit.
int airSegmentSteps(float h, vec3 dir, float start, float end)
{
    float lengthKm = end-start;
    float riseKm = abs(airHeightAt(h,dir*end)-airHeightAt(h,dir*start));
    float verticalStepKm = 0.25*AEROSOL_HEIGHT_STRETCH;
    float vertical = 2.0*sqrt(riseKm/verticalStepKm);
    return clamp(int(ceil(max(vertical,lengthKm/24.0))),2,48);
}

float airStepBoundary(float start, float end, int i, int steps)
{
    float u = smoothstep(0.0,1.0,float(i)/float(steps));
    return mix(start,end,u);
}

#if defined(ATM_PER_PIXEL_VIEW) || defined(VERTEX_VIEW_TRANSMISSION)
// Integrate finite optical depth directly. Ratios of half-float beam values
// lose precision where both directions are nearly opaque at the horizon.
vec4 segmentOpticalDepth(float h, vec3 dir, float start, float end)
{
    float span = end-start;
    if (span <= 0.0) return vec4(0);
    if (span <= 0.125 * AEROSOL_HEIGHT_STRETCH)
        return sampleAir(airHeightAt(h,dir*(0.5*(start+end)))).extinction * span;

    int steps = airSegmentSteps(h,dir,start,end);
    float previous = start;
    vec4 tau = vec4(0);
    for (int i=1; i<=steps; ++i)
    {
        float next = airStepBoundary(start,end,i,steps);
        float height = airHeightAt(h,dir*(0.5*(previous+next)));
        tau += sampleAir(height).extinction * (next-previous);
        previous = next;
    }
    return tau;
}

vec3 viewTransmission(float h, vec3 dir, vec2 interval, float distanceKm)
{
    float end = min(interval.y,distanceKm);
    if (end <= interval.x) return vec3(1);
    // A limb ray may enter and leave at the same height. Split at its
    // closest point so each side gets its own vertical sampling budget.
    float tangent = clamp(-(PLANET_RADIUS_KM+h)*dir.y,interval.x,end);
    vec4 tau = segmentOpticalDepth(h,dir,interval.x,tangent)
             + segmentOpticalDepth(h,dir,tangent,end);
    return projectTransmission(exp(-tau));
}
#endif
#endif
