#include "/lib/lighting/ggx_sampling.glsl"
layout(rg16f) uniform writeonly image2D img_env_brdf;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = {{IMG_ENV_BRDF_WORKGROUPS}};

// Integrate the directional albedo of a white GGX reflector into two terms
// so the deferred pass can evaluate F0*A + B for any dielectric material.
void main()
{
    const vec2 size = vec2({{IMG_ENV_BRDF_SIZE_X}}, {{IMG_ENV_BRDF_SIZE_Y}});
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    vec2 uv = (vec2(pixel)+0.5)/size;
    float NoV = uv.x;
    float alpha2 = ggxAlpha2(uv.y);
    vec3 V = vec3(sqrt(1.0-NoV*NoV),0.0,NoV);
    const int SAMPLES = 512;
    vec2 ab = vec2(0);
    for (int i=0; i<SAMPLES; ++i)
    {
        vec3 H = sampleGGXHalf(hammersley2D(i,SAMPLES),alpha2);
        float VoH = dot(V,H);
        float NoL = 2.0*VoH*H.z - NoV;
        if (NoL <= 0.0) continue;
        // Divide by p(L) = D*NoH/(4*VoH). D cancels exactly.
        float weight = visibilityGGX(NoV,NoL,alpha2)*4.0*NoL*VoH/H.z;
        float f = schlickWeight(VoH);
        ab += vec2(1.0-f,f)*weight;
    }
    imageStore(img_env_brdf,pixel,vec4(ab/float(SAMPLES),0,1));
}
