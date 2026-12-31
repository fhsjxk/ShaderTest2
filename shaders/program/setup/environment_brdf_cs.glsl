#include "/lib/prelude.glsl"
#ifdef LIGHTING_INDIRECT_SPECULAR
#include "/lib/bsdf/environment_brdf.glsl"
layout(rg16f) uniform writeonly image2D img_env_brdf;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = {{IMG_ENV_BRDF_WORKGROUPS}};

void main()
{
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = imageSize(img_env_brdf);
    if (any(greaterThanEqual(pixel, size))) return;
    vec2 uv = (vec2(pixel) + 0.5) / vec2(size);
    vec2 ab = integrateEnvironmentBRDF(uv.x, uv.y);
    imageStore(img_env_brdf, pixel, vec4(ab, 0, 1));
}
#else
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

void main()
{
}
#endif
