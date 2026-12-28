// 临时原型。海平面和相机各一层低频云环境，另存一张地面云影。
#include "/lib/prelude.glsl"
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
#ifdef TEMP_VOLUMETRIC_CLOUDS
#include "/lib/clouds/prototype.glsl"
#include "/lib/clouds/environment.glsl"
#include "/lib/atmosphere/medium.glsl"
uniform mat4 gbufferModelViewInverse;
uniform vec3 shadowLightPosition;
layout(rgba16f) uniform writeonly image2D img_cloud_env;
layout(r16f) uniform writeonly image2D img_cloud_shadow;
const ivec3 workGroups = {{IMG_CLOUD_ENV_WORKGROUPS}};

float shadowColumn(vec2 xz) {
    vec3 light = normalize(mat3(gbufferModelViewInverse)*shadowLightPosition);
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

void main() {
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    int layer = pixel.y/CLOUD_ENV_SIZE.y;
    float h = layer == 0 ? 0.001 : max(0.001,(eyeAltitude-float(ATM_SEA_LEVEL))*0.001);
    float airHeight = skyAltitudeKm(layer);
    vec2 uv = vec2(pixel % CLOUD_ENV_SIZE)/vec2(CLOUD_ENV_SIZE-1);
    float phi = 2.0*PI*uv.x;
    float theta = PI*uv.y;
    vec3 dir = vec3(cos(phi)*sin(theta),cos(theta),sin(phi)*sin(theta));
    vec3 sky = sampleSkyViewLUT(sampler_skyview,dir,normalize(sunDirection),airHeight,layer);
    CloudLayer cloud = marchCloud(dir,h,CLOUD_RANGE,14,0.5,false);
    // A midpoint extinction estimate is sufficient for the low-frequency cache.
    float d = cloud.distanceKm*ATM_SCALE;
    AirSample air = sampleAir(max(0.0,airHeight+0.5*d*dir.y));
    vec3 airT = projectTransmission(exp(-air.extinction*d));
    vec3 result = sky + airT*(cloud.radiance-(1.0-cloud.transmittance)*sky);
    imageStore(img_cloud_env,pixel,vec4(guardHalf(result),cloud.transmittance));

    vec2 shadowUV = (vec2(pixel)+0.5)/vec2({{IMG_CLOUD_SHADOW_SIZE_X}},{{IMG_CLOUD_SHADOW_SIZE_Y}});
    imageStore(img_cloud_shadow,pixel,vec4(shadowColumn((shadowUV-0.5)*CLOUD_SHADOW_WIDTH_KM)));
}
#else
const ivec3 workGroups = ivec3(1,1,1);
void main() {}
#endif
