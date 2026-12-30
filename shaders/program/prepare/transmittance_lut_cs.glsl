#include "/lib/atmosphere/medium.glsl"
#include "/lib/atmosphere/transmittance.glsl"
layout(rgba16f) uniform writeonly image2D img_transmit_lut;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = {{IMG_TRANSMIT_LUT_WORKGROUPS}};

void main()
{
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    vec2 uv = vec2(pixel) / vec2(TRANS_SIZE-1);
    float h = ATMOSPHERE_THICKNESS_KM*uv.y*uv.y;
    float mu = mix(horizonCos(h),1.0,uv.x*uv.x);
    vec3 dir = zenithDirection(mu);
    vec3 p = vec3(0,PLANET_RADIUS_KM+h,0);
    float b = p.y*mu;
    float dist = sqrt(max(0.0,b*b+(ATMOSPHERE_THICKNESS_KM-h)*(ATMOSPHERE_RADIUS_KM+p.y)))-b;
    float ds = dist/64.0;
    vec4 tau = vec4(0);
    for (int i=0;i<64;++i)
    {
        float altitude = length(p+dir*((float(i)+0.5)*ds))-PLANET_RADIUS_KM;
        tau += sampleAir(altitude).extinction*ds;
    }
    imageStore(img_transmit_lut,pixel,exp(-tau));
}
