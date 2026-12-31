#include "/lib/prelude.glsl"
#ifdef LIGHTING_INDIRECT_SPECULAR
#include "/lib/universal/buffers.glsl"
#include "/lib/bsdf/ggx.glsl"
#include "/lib/utility/sampling.glsl"
#include "/lib/lighting/sky_specular.glsl"

#include "/lib/lighting/raw_environment.glsl"
layout(rgba16f) uniform writeonly image2D {{RT_ENVIRONMENT_IMG}};
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = ivec3(9,60,1);

void main()
{
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    int altitudeLayer = pixel.y < SPEC_LAYERS*SPEC_SEA_SIDE ? 0 : 1;
    int side = altitudeLayer == 0 ? SPEC_SEA_SIDE : SPEC_CAMERA_SIDE;
    if (pixel.x >= side) return;
    int y = pixel.y-altitudeLayer*SPEC_LAYERS*SPEC_SEA_SIDE;
    float alpha2 = ggxAlpha2(skyLayerRoughness(y/side));
    vec3 R = environmentDirection(ivec2(pixel.x,y%side),side,altitudeLayer);
    vec3 T = normalize(vec3(-R.z,0,R.x));
    vec3 sun = frameBlock.sunDirection.xyz;
    mat3 basis = mat3(T,cross(R,T),R);
    float h = skyAltitudeKm(altitudeLayer, frameBlock.sunDirection.w);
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
        sum += sampleRawEnvironment(basis * L, altitudeLayer, sun, h).rgb * L.z;
        weight += L.z;
    }
    int layer = altitudeLayer * SPEC_LAYERS + y / side;
    ivec2 atlasPixel = ivec2(pixel.x, y % side) + specAtlasOrigin(layer);
    imageStore({{RT_ENVIRONMENT_IMG}},atlasPixel,vec4(sum/weight,1));
}
#else
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

void main()
{
}
#endif
