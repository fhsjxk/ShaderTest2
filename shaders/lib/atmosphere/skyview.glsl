#ifndef ATMOSPHERE_SKYVIEW
#define ATMOSPHERE_SKYVIEW
#include "/lib/atmosphere/geometry.glsl"

// Two vertically stacked skies. Longitude is relative to the solar meridian,
// so a single half-plane covers both hemispheres. Concentrate rows at the limb.
const ivec2 SKY_SIZE = ivec2({{IMG_SKYVIEW_SIZE_X}}, {{IMG_SKYVIEW_SIZE_Y}}/2);
float skyAltitudeKm(int layer, float cameraKm)
{
    return layer == 0 ? MIN_ALTITUDE_KM : cameraKm;
}

float skyAltitudeKm(int layer)
{
    return skyAltitudeKm(layer, cameraAltitudeKm());
}

// The sign of the difference of squared distances to the two capture
// heights is affine in surface Y. Interpolate this score, never a layer ID.
float environmentHeightScore(float cameraRelativeY)
{
    float camera = eyeAltitude - float(ATM_SEA_LEVEL);
    return camera * (cameraRelativeY + 0.5 * camera);
}

int nearestEnvironment(float cameraRelativeY)
{
    return environmentHeightScore(cameraRelativeY) > 0.0 ? 1 : 0;
}

vec2 solarAxis(vec3 sun)
{
    return dot(sun.xz,sun.xz)>1e-12 ? normalize(sun.xz) : vec2(1,0);
}

vec3 skyViewDirection(vec2 uv, vec3 sun, float altitude)
{
    float a = acos(horizonCos(altitude));
    float t = 2.0*uv.y-1.0;
    float theta = a + t*abs(t)*(t<0.0 ? a : PI-a);
    float x = 1.0-2.0*uv.x*uv.x;
    vec2 axis = solarAxis(sun);
    vec2 dir = axis*x + vec2(-axis.y,axis.x)*sqrt(max(0.0,1.0-x*x));
    return vec3(dir.x*sin(theta),cos(theta),dir.y*sin(theta));
}

vec3 sampleSkyViewUnit(sampler2D lut, vec2 unit, int layer)
{
    vec2 uv = (unit*vec2(SKY_SIZE-1)+0.5)/vec2(SKY_SIZE);
    float halfRow = 0.5/float(SKY_SIZE.y);
    uv.y = unit.y<0.5 ? min(uv.y,0.5-halfRow) : max(uv.y,0.5+halfRow);
    return textureLod(lut,vec2(uv.x,(uv.y+float(layer))*0.5),0.0).rgb;
}

vec3 sampleSkyViewLUT(sampler2D lut, vec3 v, vec3 sun, float altitude, int layer)
{
    float a = acos(horizonCos(altitude));
    float delta = acos(clamp(v.y,-1.0,1.0))-a;
    float y = sign(delta)*sqrt(abs(delta)/(delta<0.0 ? a : PI-a));
    float x = dot(v.xz,solarAxis(sun))/max(length(v.xz),1e-8);
    vec2 unit = vec2(sqrt(clamp(0.5-0.5*x,0.0,1.0)),0.5+0.5*y);
    return sampleSkyViewUnit(lut,unit,layer);
}
#endif
