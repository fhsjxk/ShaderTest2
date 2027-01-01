#include "/lib/lighting/sky_sh.glsl"
#include "/lib/atmosphere/lut_update.glsl"
#include "/lib/lighting/raw_environment.glsl"
#include "/lib/atmosphere/transmittance.glsl"
uniform mat4 gbufferProjection;
#if defined(TAA_ENABLED) || defined(USE_RSM_TEMPORAL)
#include "/lib/temporal/camera.glsl"
#endif
#if defined(TAA_ENABLED) && defined(CLOUD_PROTOTYPE) && defined(CLOUD_GAME_TIME)
#include "/lib/clouds/wind.glsl"
#endif
uniform vec3 sunPosition;
uniform sampler2D sampler_transmit_lut;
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

void reduceSky(int lane, vec3 sums[9])
{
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
}

void projectSky(int lane, vec3 sun, float altitude)
{
    float dPhi = 2.0*PI/float(MERIDIANS);
    float phi = (float(lane)+0.5)*dPhi;
    vec2 axis = solarAxis(sun);
    vec2 azimuth = axis*cos(phi) + vec2(-axis.y,axis.x)*sin(phi);
    float u = sin(0.5*phi); // SkyView folds both sides of the solar meridian.
    float horizon = acos(horizonCos(altitude));
    vec3 sums[9];
    for (int i=0; i<9; ++i) sums[i] = vec3(0);

    #ifdef SKY_CIRCUMSOLAR_SH
    vec3 circumsolar[9];
    for (int i = 0; i < 9; ++i) circumsolar[i] = vec3(0);
    #endif
    for (int j=0; j<ROWS; ++j)
    {
        float t = (float(j)+0.5)*(2.0/float(ROWS))-1.0;
        float span = t < 0.0 ? horizon : PI-horizon;
        float theta = horizon + t*span;
        // Integral of sin(theta) over this cell, including its azimuth width.
        float solidAngle = dPhi*2.0*sin(theta)*sin(span/float(ROWS));
        vec3 w = vec3(azimuth.x*sin(theta),cos(theta),azimuth.y*sin(theta));
        vec3 radiance = sampleSkyQuadrature(w, u, t);
        float b[9];
        skyBasis(w,b);
        #ifdef SKY_CIRCUMSOLAR_SH
        // Angular proxy for the solar aureole. Exclude the ground hemisphere.
        float mask = smoothstep(cos(radians(18.0)), cos(radians(4.0)), dot(w, sun));
        if (t < 0.0 && mask > 0.0)
        {
            vec3 weighted = radiance * (solidAngle * mask);
            for (int i = 0; i < 9; ++i) circumsolar[i] += weighted * b[i];
        }
        #endif
        for (int i=0; i<9; ++i) sums[i] += radiance*(solidAngle*b[i]);
    }

    reduceSky(lane, sums);
    if (lane < 9)
        frameBlock.skySH[lane] = vec4(partialSH[lane][0]*SKY_COSINE_WEIGHTS[lane],0);
    #ifdef SKY_CIRCUMSOLAR_SH
    // All lanes must finish reading the first reduction before reuse.
    barrier();
    reduceSky(lane, circumsolar);
    if (lane < 9)
    {
        frameBlock.circumsolarSH[lane] = vec4(partialSH[lane][0] * SKY_COSINE_WEIGHTS[lane], 0);
    }
    #endif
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
    #if defined(TAA_ENABLED) || defined(USE_RSM_TEMPORAL)
    prepareTemporalCamera(gbufferModelViewInverse, sun);
    #endif
    #if defined(TAA_ENABLED) && defined(CLOUD_PROTOTYPE) && defined(CLOUD_GAME_TIME)
    int tick = cloudTick();
    int delta = frameBlock.temporal.z > 0.5 ? cloudTickDelta(tick,frameBlock.cloudClock.x) : 0;
    frameBlock.cloudClock = ivec4(tick,delta,0,0);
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
