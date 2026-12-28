#ifndef TEMP_CLOUD_MODEL
#define TEMP_CLOUD_MODEL
#include "/lib/clouds/wind.glsl"
// TEMPORARY. A single weather-driven cumulus shell. All cloud geometry and
// extinction are in world kilometres, independent of aerial perspective scale.
#include "/lib/atmosphere/skyview.glsl"
#include "/lib/atmosphere/transmittance.glsl"

uniform sampler2D cloudCoverageTex;
uniform sampler2D noisetex;
uniform sampler2D sampler_skyview;
uniform sampler2D sampler_transmit_lut;
uniform ivec3 cameraPositionInt;
uniform vec3 cameraPositionFract;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform vec3 sunDirection;

const float CLOUD_RADIUS = PLANET_RADIUS_KM/ATM_SCALE;
const float CLOUD_BASE = CLOUD_BASE_M*0.001;
const float CLOUD_THICKNESS = 1.6;
const float CLOUD_TOP = CLOUD_BASE+CLOUD_THICKNESS;
const float CLOUD_RANGE = 512.0 + 256.0;
const float CLOUD_EXTINCTION = 17.0*CLOUD_DENSITY; // inverse world km at unit density

vec2 cloudAnchor() {
    // Wrap before converting to float. The wind travels one noise period in
    // the 3600 s Iris clock cycle, keeping the field continuous on rollover.
    vec2 xz = vec2(cameraPositionInt.xz & ivec2(65535))+cameraPositionFract.xz;
    return 0.001*xz - vec2(0.001*CLOUD_WIND_MPS*frameTimeCounter,0);
}

float cloudHeight(vec3 p) {
    // Local tangent coordinates, p.y measured from sea level.
    float r = CLOUD_RADIUS+p.y;
    return p.y + dot(p.xz,p.xz)/(length(vec3(p.xz,r))+r);
}

// Solve in height differences to preserve precision close to the surface.
vec2 shellRoots(float h, float mu, float boundary) {
    float b = (CLOUD_RADIUS+h)*mu;
    float c = (h-boundary)*(2.0*CLOUD_RADIUS+h+boundary);
    float d = b*b-c;
    if (d <= 0.0) return vec2(1,-1);
    float q = -b - (b < 0.0 ? -1.0 : 1.0)*sqrt(d);
    vec2 roots = vec2(q,c/q);
    return vec2(min(roots.x,roots.y),max(roots.x,roots.y));
}

vec2 cloudSegment(float h, float mu, float sceneEnd) {
    vec2 outer = shellRoots(h,mu,CLOUD_TOP);
    float start = max(outer.x,0.0);
    float end = min(outer.y,min(sceneEnd,CLOUD_RANGE));
    if (end <= start) return vec2(0);
    vec2 inner = shellRoots(h,mu,CLOUD_BASE);
    if (h < CLOUD_BASE) {
        vec2 ground = shellRoots(h,mu,0.0);
        if (ground.x <= ground.y && ground.x >= 0.0) return vec2(0);
        start = max(start,inner.y);
    } else if (inner.x <= inner.y && inner.x >= start) {
        end = min(end,inner.x);
    }
    return vec2(start,max(start,end));
}

// Smooth 3D value noise with staggered slices of the pack's 256x256 noise.
float cloudNoise(vec3 p) {
    vec3 cell = floor(p);
    vec3 f = fract(p);
    f = f*f*(3.0-2.0*f);
    const vec2 shift = vec2(37,17);
    vec2 uv = cell.xz + f.xz + shift*cell.y + 0.5;
    return mix(textureLod(noisetex,uv/256.0,0.0).r,
               textureLod(noisetex,(uv+shift)/256.0,0.0).r,f.y);
}

float cloudDensity(vec3 p, vec2 anchor, bool detail) {
    float t = (cloudHeight(p)-CLOUD_BASE)/CLOUD_THICKNESS;
    if (t <= 0.0 || t >= 1.0 || CLOUD_COVERAGE <= 0.0) return 0.0;
    vec2 xz = p.xz + anchor + vec2(0.18,-0.08)*t*t;
    float weather = textureLod(cloudCoverageTex,xz/100.0,0.0).r;
    weather = pow(weather, 3.0);
    // The supplied coverage texture is concentrated near 0.75. Stronger
    // weather cells grow taller; the flat base and tapered cap share a field.
    float cover = saturate(weather + (CLOUD_COVERAGE-0.5)*0.85 + rainStrength*0.18);
    float profile = smoothstep(0.0,0.09,t)*(1.0-smoothstep(0.28,1.0,t));
    float field = cover - 0.66 - 0.48*(1.0-profile);
    // The combined positive noise excursion is bounded by half the amplitudes.
    if (field < (detail ? -0.29 : -0.18)) return 0.0;
    vec3 q = vec3(xz.x,p.y,xz.y)/0.256;
    field += 0.36*(cloudNoise(q)-0.5);
    if (detail) {
        field += 0.15*(cloudNoise(2.0*q+11.0)-0.5);
        field += 0.07*(cloudNoise(4.0*q+29.0)-0.5);
    }
    return smoothstep(0.0,0.32,field)*profile;
}

// Approximate optical depth towards the light with finer steps near the sample.
float cloudLightDepth(vec3 p, vec3 light, vec2 anchor) {
    float reach = min(3.0,max(0.0,CLOUD_TOP-cloudHeight(p))/max(light.y,0.1));
    float tau = 0.0;
    float start = 0.0;
    for (int i=1; i<=5; ++i) {
        float u = float(i)/5.0;
        float end = u*u*reach;
        tau += cloudDensity(p+light*(0.5*(start+end)),anchor,false)*(end-start);
        start = end;
    }
    return tau*CLOUD_EXTINCTION;
}

float cloudHG(float mu, float g) {
    float d = max(1.0+g*g-2.0*g*mu,1e-4);
    return INV_4PI*(1.0-g*g)/(d*sqrt(d));
}

struct CloudLayer {
    vec3 radiance;      // premultiplied in-scattering
    float transmittance;
    float distanceKm;   // opacity-weighted position for aerial perspective
};

CloudLayer marchCloud(vec3 dir, float h, float limit, int steps, float jitter, bool detail) {
    CloudLayer layer = CloudLayer(vec3(0),1.0,0.0);
    vec2 interval = cloudSegment(h,dir.y,limit);
    if (interval.y <= interval.x || CLOUD_EXTINCTION <= 0.0) return layer;

    vec3 sun = normalize(sunDirection);
    vec2 anchor = cloudAnchor();
    float mu = clamp(dot(dir,sun),-1.0,1.0);
    float phase = mix(cloudHG(mu,0.78),cloudHG(mu,-0.25),0.14);
    // Broad lobes approximate higher orders. This is not the planned
    // diffusion solve for optically thick clouds.
    vec3 lobes = vec3(phase,0.55*cloudHG(mu,0.38),0.30*INV_4PI);
    vec3 ambient = sampleSkyViewLUT(sampler_skyview,vec3(0,1,0),sun,
                                    cameraAltitudeKm(),1);
    float ds = (interval.y-interval.x)/float(steps);
    for (int i=0; i<steps; ++i) {
        float t = interval.x + (float(i)+jitter)*ds;
        vec3 p = vec3(0,h,0)+t*dir;
        float density = cloudDensity(p,anchor,detail)*(1.0-smoothstep(48.0,CLOUD_RANGE,t));
        if (density <= 0.0) continue;

        float height = cloudHeight(p);
        vec3 up = normalize(p+vec3(0,CLOUD_RADIUS,0));
        vec4 T = beam(sampler_transmit_lut,height*ATM_SCALE,dot(up,sun));
        vec3 direct = SUN_IRRADIANCE*projectLight(T);
        float tau = cloudLightDepth(p,sun,anchor);
        float scatter = dot(lobes,exp(-tau*vec3(1.0,0.45,0.18)));
        float altitude = saturate((height-CLOUD_BASE)/CLOUD_THICKNESS);
        vec3 source = direct*scatter + ambient*mix(0.14,0.55,altitude);
        float stepT = exp(-CLOUD_EXTINCTION*density*ds);
        float weight = layer.transmittance*(1.0-stepT);
        layer.radiance += weight*source;
        layer.distanceKm += weight*t;
        layer.transmittance *= stepT;
        if (layer.transmittance < 0.005) break;
    }
    layer.distanceKm /= max(1.0-layer.transmittance,EPS);
    return layer;
}

float shadowColumn(vec2 xz, vec3 light) {
    if (light.y <= 0.0) return 1.0;
    vec2 interval = cloudSegment(0.001,light.y,CLOUD_RANGE);
    float ds = (interval.y-interval.x)/12.0;
    float tau = 0.0;
    vec2 anchor = cloudAnchor();
    for (int i=0; i<12; ++i) {
        float t = interval.x+(float(i)+0.5)*ds;
        vec3 p = vec3(xz.x,0.001,xz.y)+light*t;
        tau += cloudDensity(p,anchor,false)*ds;
    }
    return exp(-tau*CLOUD_EXTINCTION);
}

#endif
