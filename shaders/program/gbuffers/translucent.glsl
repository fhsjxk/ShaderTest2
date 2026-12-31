#include "/lib/prelude.glsl"

#ifdef SHADER_VERT
#include "/lib/lighting/lightmap.glsl"
uniform mat4 gbufferModelViewInverse;
out vec2 textureUV;
out vec4 vertexTint;
out vec2 lightmap;
out vec3 worldNormal;
out vec3 viewPosition;

void main()
{
    vec4 view = gl_ModelViewMatrix * gl_Vertex;
    gl_Position = gl_ProjectionMatrix * view;
    viewPosition = view.xyz;
    textureUV = (gl_TextureMatrix[0]*gl_MultiTexCoord0).xy;
    vertexTint = gl_Color;
    lightmap = vanillaLightmap(gl_MultiTexCoord1.xy);
    worldNormal = mat3(gbufferModelViewInverse)*(gl_NormalMatrix*gl_Normal);
}
#endif

#ifdef SHADER_FRAG
/* RENDERTARGETS: {{RT_HDR_SLOT}} */
layout(location = 0) out vec4 outColor;
in vec2 textureUV;
in vec4 vertexTint;
in vec2 lightmap;
in vec3 worldNormal;
in vec3 viewPosition;
uniform sampler2D gtexture;

#if TRANSPARENCY_VIEW > 0
#include "/lib/debug/transparency.glsl"
#else
#include "/lib/lighting/forward_diffuse.glsl"
#ifdef GBUFFER_ENTITIES_TRANSLUCENT
uniform vec4 entityColor;
#endif
#endif

void main()
{
    vec4 base = texture(gtexture,textureUV)*vertexTint;
    if (base.a <= 0.0) discard;
    #if TRANSPARENCY_VIEW > 0
    #ifdef GBUFFER_HAND_WATER
    outColor = interfaceColor(MAT_OTHER,gl_FrontFacing,true);
    #else
    outColor = interfaceColor(MAT_OTHER,gl_FrontFacing,false);
    #endif
    #else
    #ifdef GBUFFER_ENTITIES_TRANSLUCENT
    base.rgb = mix(base.rgb,entityColor.rgb,entityColor.a);
    #endif
    vec3 n = dot(worldNormal,worldNormal)>EPS ? normalize(worldNormal) : vec3(0,1,0);
    vec3 hdr = forwardDiffuse(base.rgb,n,lightmap,viewPosition,ivec2(gl_FragCoord.xy));
    outColor = vec4(guardHalf(hdr),base.a);
    #endif
}
#endif
