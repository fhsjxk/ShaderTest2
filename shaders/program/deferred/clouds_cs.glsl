// 临时原型。当前帧独立积分，使用不透明深度截断视线。
#include "/lib/prelude.glsl"
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
#ifdef TEMP_VOLUMETRIC_CLOUDS
#include "/lib/clouds/prototype.glsl"
#include "/lib/atmosphere/aerial.glsl"
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform sampler2D depthtex0;
uniform sampler2D sampler_froxel;
layout(rgba16f) uniform image2D img_cloud_view;
const vec2 workGroupsRender = vec2({{IMG_CLOUD_VIEW_SIZE_X}},{{IMG_CLOUD_VIEW_SIZE_Y}});

void main() {
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = imageSize(img_cloud_view);
    if (any(greaterThanEqual(pixel,size))) return;
    ivec2 full = textureSize(depthtex0,0);
    ivec2 centre = ivec2((vec2(pixel)+0.5)*vec2(full)/vec2(size));
    vec2 uv = (vec2(centre)+0.5)/vec2(full);
    float depth = texelFetch(depthtex0,centre,0).r;
    vec4 p = gbufferProjectionInverse*vec4(vec3(uv,depth)*2.0-1.0,1.0);
    float limit = depth == 1.0 ? CLOUD_RANGE : 0.001*length(p.xyz/p.w);
    vec3 dir = normalize(mat3(gbufferModelViewInverse)*p.xyz);
    float h = max(0.001,(eyeAltitude-float(ATM_SEA_LEVEL))*0.001);
    float noise = texelFetch(noisetex,pixel % textureSize(noisetex,0),0).r;
    CloudLayer cloud = marchCloud(dir,h,limit,CLOUD_STEPS,mix(0.25,0.75,noise),true);
    float opacity = 1.0-cloud.transmittance;
    vec3 L = vec3(0);
    if (opacity > EPS) {
        // Background already contains its full air path. Add foreground air
        // only for the fraction replaced by the cloud.
        vec2 interval = airInterval(cameraAltitudeKm(),dir.y);
        AerialTransport air = sampleAerial(sampler_froxel,uv,interval,dir.y,cloud.distanceKm*ATM_SCALE);
        L = opacity*applyAerialPerspective(air,cloud.radiance/opacity);
    }
    imageStore(img_cloud_view,pixel,vec4(guardHalf(L),cloud.transmittance));
}
#else
const ivec3 workGroups = ivec3(1,1,1);
void main() {}
#endif
