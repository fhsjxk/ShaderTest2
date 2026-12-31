// 临时原型。海平面和相机各一层低频云环境，另存一张地面云影。
#include "/lib/prelude.glsl"
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
#ifdef CLOUD_PROTOTYPE
#include "/lib/clouds/prototype.glsl"
#include "/lib/clouds/environment.glsl"
#include "/lib/atmosphere/medium.glsl"
uniform mat4 gbufferModelViewInverse;
uniform vec3 shadowLightPosition;
layout(rgba16f) uniform writeonly image2D {{RT_ENVIRONMENT_IMG}};
layout(r16f) uniform writeonly image2D {{RT_CLOUD_SHADOW_IMG}};
const ivec3 workGroups = ivec3(24,24,1);

void main()
{
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    vec2 shadowUV = (vec2(pixel)+0.5)/vec2({{RT_CLOUD_SHADOW_SIZE_X}},{{RT_CLOUD_SHADOW_SIZE_Y}});
    vec3 light = normalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    imageStore({{RT_CLOUD_SHADOW_IMG}},pixel,vec4(shadowColumn((shadowUV-0.5)*CLOUD_SHADOW_WIDTH_KM, light)));

    // Reuse the shadow dispatch, assigning whole 8x8 groups to square tiles.
    int group = int(gl_WorkGroupID.y*gl_NumWorkGroups.x+gl_WorkGroupID.x);
    const int seaGroups = (CLOUD_SEA_SIDE/8)*(CLOUD_SEA_SIDE/8);
    int layer = group < seaGroups ? 0 : 1;
    group -= layer*seaGroups;
    int side = layer == 0 ? CLOUD_SEA_SIDE : CLOUD_CAMERA_SIDE;
    int width = side/8;
    if (group >= width*width) return;
    pixel = ivec2(group%width,group/width)*8+ivec2(gl_LocalInvocationID.xy);
    vec3 dir = environmentDirection(pixel,side,layer);
    pixel.y += layer*CLOUD_SEA_SIDE;
    float h = layer == 0 ? 0.001 : max(0.001,(eyeAltitude-float(ATM_SEA_LEVEL))*0.001);
    float airHeight = skyAltitudeKm(layer);
    vec3 sky = sampleSkyViewLUT(sampler_skyview,dir,normalize(sunDirection),airHeight,layer);
    CloudLayer cloud = marchCloud(dir,h,CLOUD_RANGE,14,0.5,false);
    // A midpoint extinction estimate is sufficient for the low-frequency cache.
    float d = cloud.distanceKm*ATM_SCALE;
    AirSample air = sampleAir(max(0.0,airHeight+0.5*d*dir.y));
    vec3 airT = projectTransmission(exp(-air.extinction*d));
    vec3 result = sky + airT*(cloud.radiance-(1.0-cloud.transmittance)*sky);
    imageStore({{RT_ENVIRONMENT_IMG}},pixel,vec4(guardHalf(result),cloud.transmittance));
}
#else
const ivec3 workGroups = ivec3(1,1,1);
void main()
{
}
#endif
