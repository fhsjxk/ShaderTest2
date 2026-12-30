#include "/lib/lighting/sky_sh.glsl"
#include "/lib/atmosphere/lut_update.glsl"
#include "/lib/atmosphere/skyview.glsl"
#include "/lib/atmosphere/transmittance.glsl"
uniform mat4 gbufferProjection;
#ifdef TAA_ENABLED
#include "/lib/temporal/camera.glsl"
#include "/lib/clouds/wind.glsl"
#endif
uniform vec3 sunPosition;
uniform sampler2D sampler_transmit_lut;
#ifdef CLOUD_PROTOTYPE
#include "/lib/clouds/environment.glsl"
uniform sampler2D {{RT_CLOUD_ENV}};
#else
uniform sampler2D sampler_skyview;
#endif
uniform vec3 sunDirection;
uniform vec3 shadowLightPosition;
uniform mat4 gbufferModelViewInverse;
#include "/lib/celestial/moon.glsl"
layout(local_size_x = 128, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

// One meridian per lane. Split at the geometric horizon so no integration
// cell crosses the discontinuity between ground and sky.
const int MERIDIANS = int(gl_WorkGroupSize.x);
const int ROWS = 64;
shared vec3 partialSH[9][MERIDIANS];

void projectSky(int lane, vec3 sun, float altitude)
{
    float dPhi = 2.0*PI/float(MERIDIANS);
    float phi = (float(lane)+0.5)*dPhi;
    vec2 axis = solarAxis(sun);
    vec2 azimuth = axis*cos(phi) + vec2(-axis.y,axis.x)*sin(phi);
    #ifndef CLOUD_PROTOTYPE
    float u = sin(0.5*phi); // SkyView folds both sides of the solar meridian.
    #endif
    float horizon = acos(horizonCos(altitude));
    vec3 sums[9];
    for (int i=0; i<9; ++i) sums[i] = vec3(0);

    for (int j=0; j<ROWS; ++j)
    {
        float t = (float(j)+0.5)*(2.0/float(ROWS))-1.0;
        float span = t < 0.0 ? horizon : PI-horizon;
        float theta = horizon + t*span;
        // Integral of sin(theta) over this cell, including its azimuth width.
        float solidAngle = dPhi*2.0*sin(theta)*sin(span/float(ROWS));
        vec3 w = vec3(azimuth.x*sin(theta),cos(theta),azimuth.y*sin(theta));
        #ifdef CLOUD_PROTOTYPE
        vec3 radiance = cloudEnvironment({{RT_CLOUD_ENV}},w,1).rgb;
        #else
        float v = 0.5 + 0.5*sign(t)*sqrt(abs(t));
        vec3 radiance = sampleSkyViewUnit(sampler_skyview,vec2(u,v),1);
        #endif
        float b[9];
        skyBasis(w,b);
        for (int i=0; i<9; ++i) sums[i] += radiance*(solidAngle*b[i]);
    }

    for (int i=0; i<9; ++i) partialSH[i][lane] = sums[i];
    barrier();
    for (int stride=MERIDIANS/2; stride>0; stride/=2)
    {
        if (lane < stride)
        {
            for (int i=0; i<9; ++i) partialSH[i][lane] += partialSH[i][lane+stride];
        }
        barrier();
    }
    if (lane < 9)
        frameBlock.skySH[lane] = vec4(partialSH[lane][0]*SKY_COSINE_WEIGHTS[lane],0);
}

void main()
{
    int lane = int(gl_LocalInvocationIndex);
    vec3 sun = normalize(sunDirection);
    float altitude = cameraAltitudeKm();
    projectSky(lane,sun,altitude);
    if (lane != 0) return;
    advanceLutUpdate();

    // Iris selects the caster. Using a second local time threshold can put
    // the light and the shadow projection on opposite sides of the sky.
    #ifdef TAA_ENABLED
    prepareTemporalCamera(gbufferModelViewInverse,sun);
    #if defined(CLOUD_PROTOTYPE) && defined(CLOUD_GAME_TIME)
    int tick = cloudTick();
    int delta = frameBlock.temporal.z > 0.5 ? cloudTickDelta(tick,frameBlock.cloudClock.x) : 0;
    frameBlock.cloudClock = ivec4(tick,delta,0,0);
    #endif
    #endif
    vec3 light = normalize(mat3(gbufferModelViewInverse)*shadowLightPosition);
    bool lunar = dot(light,sun) < 0.0;
    float radius = lunar ? asin(MOON_SIN_RADIUS) : SUN_ANGULAR_RADIUS_RAD;
    vec3 moon = worldMoonDirection(gbufferModelViewInverse);
    float moonRatio = moonToSunRatio(moon,sun);
    float ratio = lunar ? moonRatio : 1.0;
    vec4 T = beam(sampler_transmit_lut,altitude,light.y);
    frameBlock.directIrradiance = vec4(SUN_IRRADIANCE*ratio*projectLight(T),ratio);
    frameBlock.directDirection = vec4(light,tan(radius*SHADOW_ANGLE_SCALE));
    frameBlock.sunDirection = vec4(sun,altitude);
    frameBlock.moonDirection = vec4(moon,moonRatio);
    vec4 clip = gbufferProjection*vec4(sunPosition,0.0);
    frameBlock.solarProjection = clip.w > EPS ? vec4(0.5*clip.xy/clip.w,1,0) : vec4(0);
}
