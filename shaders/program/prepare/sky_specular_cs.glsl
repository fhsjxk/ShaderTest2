#include "/lib/lighting/ggx_sampling.glsl"
#include "/lib/lighting/sky_specular.glsl"

#ifdef TEMP_VOLUMETRIC_CLOUDS
uniform sampler2D sampler_cloud_env;
#else
uniform sampler2D sampler_skyview;
#endif
layout(rgba16f) uniform writeonly image2D img_sky_specular;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = {{IMG_SKY_SPECULAR_WORKGROUPS}};

void main() {
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    int row = pixel.y/SPEC_SIZE.y;
    int altitudeLayer = row/SPEC_LAYERS;
    int layer = row%SPEC_LAYERS;
    float alpha2 = ggxAlpha2(skyLayerRoughness(layer));
    vec2 angles = PI*vec2(pixel % SPEC_SIZE)/vec2(SPEC_SIZE-1);
    #ifdef TEMP_VOLUMETRIC_CLOUDS
    angles.x *= 2.0;
    #else
    const vec3 axis = vec3(1,0,0);
    #endif
    vec3 radial = vec3(cos(angles.x),0,sin(angles.x));
    vec3 R = radial*sin(angles.y) + vec3(0,cos(angles.y),0);
    vec3 T = vec3(-radial.z,0,radial.x);
    mat3 basis = mat3(T,cross(R,T),R);
    float h = skyAltitudeKm(altitudeLayer);
    vec3 sum = vec3(0);
    float weight = 0.0;
    const int SAMPLES = 64;
    for (int i=0; i<SAMPLES; ++i) {
        vec2 xi = ggxSequence(i,SAMPLES);
        // With V=N=R, only NoH^2 > 1/2 can reflect above the tangent plane.
        xi.x /= 1.0 + alpha2;
        vec3 H = sampleGGXHalf(xi,alpha2);
        vec3 L = reflect(vec3(0,0,-1),H);
        #ifdef TEMP_VOLUMETRIC_CLOUDS
        sum += cloudEnvironment(sampler_cloud_env,basis*L,altitudeLayer).rgb*L.z;
        #else
        sum += sampleSkyViewLUT(sampler_skyview,basis*L,axis,h,altitudeLayer)*L.z;
        #endif
        weight += L.z;
    }
    imageStore(img_sky_specular,pixel,vec4(sum/weight,1));
}
