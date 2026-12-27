// SHADER_FRAG
#ifdef SHADER_FRAG
#include "/lib/prelude.glsl"
#include "/lib/lighting/brdf.glsl"
#include "/lib/atmosphere/skyview.glsl"

uniform sampler2D sampler_skyview;

in vec3 cameraToSurface;
in vec3 worldNormal;

/* RENDERTARGETS: {{RT_HDR_SLOT}} */
layout(location = 0) out vec4 outColor;

// Water reflectance at normal incidence.
const float WATER_F0 = 0.02;

/// 水实现完全是临时的，只是为了快速看到效果，需要完全重写
/// 水有两个渲染思路，前向渲染和延迟渲染，延迟渲染可以添加多个深度缓冲区已记录水的深度（可能会有多层水）
/// 使用波叠加还是法线扰动还是FFT？可以使用镶嵌着色器制作几何波浪？

void main()
{
    vec3 N = normalize(worldNormal);
    vec3 incident = normalize(cameraToSurface);
    vec3 reflected = reflect(incident, N);
    float fresnel = fresnelSchlick(abs(dot(N, incident)), WATER_F0);

    // Fixed-function blending keeps the HDR attachment out of the sampler inputs.
    outColor = vec4(sampleSkyViewLUT(sampler_skyview, reflected), fresnel);
}
#endif

// SHADER_VERT
#ifdef SHADER_VERT
#include "/lib/prelude.glsl"

uniform mat4 gbufferModelViewInverse;

out vec3 cameraToSurface;
out vec3 worldNormal;

void main()
{
    gl_Position = ftransform();

    cameraToSurface    = mat3(gbufferModelViewInverse) * (gl_ModelViewMatrix * gl_Vertex).xyz;
    worldNormal = mat3(gbufferModelViewInverse) * (gl_NormalMatrix * gl_Normal);
}
#endif
