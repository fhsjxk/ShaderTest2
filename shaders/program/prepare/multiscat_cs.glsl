#include "/lib/atmosphere/medium.glsl"
#include "/lib/atmosphere/transmittance.glsl"
uniform sampler2D sampler_transmit_lut;
layout(rgba16f) uniform writeonly image2D img_multiscat;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = {{IMG_MULTISCAT_WORKGROUPS}};

// SkyLab / Hillaire transfer per unit solar irradiance. Two stacked 32x32
// tiles: complete medium, and aerosol-only scattering with identical extinction.
void main()
{
    const ivec2 size = ivec2({{IMG_MULTISCAT_SIZE_X}}, {{IMG_MULTISCAT_SIZE_Y}}/2);
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(pixel,size))) return;
    vec2 uv = vec2(pixel)/vec2(size-1);
    float altitude = max(0.01,uv.y*uv.y*ATMOSPHERE_THICKNESS_KM);
    vec3 p = vec3(0,PLANET_RADIUS_KM+altitude,0);
    vec3 sun = zenithDirection(2.0*uv.x-1.0);
    vec4 L = vec4(0), F = vec4(0), La = vec4(0), Fa = vec4(0);
    for (int i=0;i<64;++i)
    {
        float phi = 2.0*PI*(float(i/8)+0.5)/8.0;
        vec3 v = zenithDirection(1.0-2.0*(float(i%8)+0.5)/8.0);
        v.xz = v.x*vec2(cos(phi),sin(phi));
        float end = raySphereIntersect(p,v,PLANET_RADIUS_KM);
        bool ground = end > 0.0;
        if (!ground) end = distanceToTopAtmosphereBoundary(p.y,v.y);
        float ds = end/20.0;
        vec4 T = vec4(1);
        for (int j=0;j<20;++j)
        {
            vec3 q = p+v*((float(j)+0.5)*ds);
            float h = max(0.0,length(q)-PLANET_RADIUS_KM);
            AirSample m = sampleAir(h);
            vec4 direct = beam(sampler_transmit_lut,h,dot(normalize(q),sun))*INV_4PI;
            vec4 w = T*segmentWeight(m.extinction,ds);
            vec4 allScatter = w*(m.ray+m.aerosol);
            vec4 aerosolOnly = w*m.aerosol;
            L += allScatter*direct;
            F += allScatter;
            La += aerosolOnly*direct;
            Fa += aerosolOnly;
            T *= exp(-m.extinction*ds);
        }
        if (ground)
        {
            float mu = max(0.0,dot(normalize(p+v*end),sun));
            L += T*beam(sampler_transmit_lut,0.0,mu)*GROUND*(mu/PI);
        }
    }
    imageStore(img_multiscat,pixel,L/max(vec4(0.001),64.0-F));
    imageStore(img_multiscat,pixel+ivec2(0,size.y),La/max(vec4(0.001),64.0-Fa));
}
