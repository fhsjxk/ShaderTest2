#include "/lib/lighting/ggx_sampling.glsl"
#include "/lib/lighting/sky_specular.glsl"

#ifdef CLOUD_PROTOTYPE
uniform sampler2D {{RT_CLOUD_ENV}};
#else
uniform sampler2D sampler_skyview;
uniform vec3 sunDirection;
#endif
layout(rgba16f) uniform writeonly image2D {{RT_SKY_SPECULAR_IMG}};
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = ivec3(9,60,1);

void main()
{
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    int altitudeLayer = pixel.y < SPEC_LAYERS*SPEC_SEA_SIDE ? 0 : 1;
    int side = altitudeLayer == 0 ? SPEC_SEA_SIDE : SPEC_SIZE.x;
    if (pixel.x >= side) return;
    int y = pixel.y-altitudeLayer*SPEC_LAYERS*SPEC_SEA_SIDE;
    float alpha2 = ggxAlpha2(skyLayerRoughness(y/side));
    vec3 R = environmentDirection(ivec2(pixel.x,y%side),side,altitudeLayer);
    vec3 T = normalize(vec3(-R.z,0,R.x));
    #ifndef CLOUD_PROTOTYPE
    vec3 axis = normalize(sunDirection);
    #endif
    mat3 basis = mat3(T,cross(R,T),R);
    float h = skyAltitudeKm(altitudeLayer);
    vec3 sum = vec3(0);
    float weight = 0.0;
    const int SAMPLES = 64;
    for (int i=0; i<SAMPLES; ++i)
    {
        vec2 xi = hammersley2D(i,SAMPLES);
        // With V=N=R, only NoH^2 > 1/2 can reflect above the tangent plane.
        xi.x /= 1.0 + alpha2;
        vec3 H = sampleGGXHalf(xi,alpha2);
        vec3 L = reflect(vec3(0,0,-1),H);
        #ifdef CLOUD_PROTOTYPE
        sum += cloudEnvironment({{RT_CLOUD_ENV}},basis*L,altitudeLayer).rgb*L.z;
        #else
        vec3 dir = basis*L;
        if (altitudeLayer == 1 || dir.y >= 0.0)
            sum += sampleSkyViewLUT(sampler_skyview,dir,axis,h,altitudeLayer)*L.z;
        #endif
        weight += L.z;
    }
    imageStore({{RT_SKY_SPECULAR_IMG}},pixel,vec4(sum/weight,1));
}
