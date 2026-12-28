#ifndef TEMP_CLOUD_SHADOW
#define TEMP_CLOUD_SHADOW
#include "/lib/atmosphere/constants.glsl"
#include "/lib/clouds/environment.glsl"
uniform sampler2D sampler_cloud_shadow;

// TEMPORARY. Project receivers back to the local sea-level plane. The
// column estimate fades out above the cloud base and near the map border.
float cloudShadow(vec3 cameraToSurface, vec3 light) {
    if (light.y <= 0.0) return 1.0;
    float height = eyeAltitude-float(ATM_SEA_LEVEL)+cameraToSurface.y;
    vec2 plane = cameraToSurface.xz - light.xz*(height/max(light.y,0.001));
    vec2 uv = 0.5 + 0.001*plane/CLOUD_SHADOW_WIDTH_KM;
    float edge = max(abs(uv.x-0.5),abs(uv.y-0.5));
    float fade = smoothstep(0.4,0.5,edge);
    fade = max(fade,smoothstep(0.85*CLOUD_BASE_M,CLOUD_BASE_M,height));
    if (fade >= 1.0) return 1.0;
    return mix(textureLod(sampler_cloud_shadow,uv,0.0).r,1.0,fade);
}
#endif
