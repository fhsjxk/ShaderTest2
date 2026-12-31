#include "/lib/prelude.glsl"

#ifdef SHADER_VERT
#include "/lib/lighting/lightmap.glsl"
#include "/lib/materials/distant.glsl"
uniform mat4 gbufferModelViewInverse;
out vec3 viewPosition;
out vec3 tint;
out vec2 lightmap;
flat out vec3 worldNormal;
flat out int materialId;

void main()
{
    vec4 view = gl_ModelViewMatrix * gl_Vertex;
    gl_Position = gl_ProjectionMatrix * view;
    viewPosition = view.xyz;
    worldNormal = normalize(mat3(gbufferModelViewInverse)*(gl_NormalMatrix*gl_Normal));
    tint = gl_Color.rgb;
    // Iris gives DH light levels as normalized texel centres on a 16x16 map.
    lightmap = distantLightmap(gl_MultiTexCoord2.xy);
    #ifdef DISTANT_HORIZONS
    materialId = distantMaterial(dhMaterialId,worldNormal);
    if (dhMaterialId == DH_BLOCK_LAVA || dhMaterialId == DH_BLOCK_ILLUMINATED)
        lightmap.x = 1.0;
    #else
    materialId = MAT_TERRAIN;
    #endif
}
#endif

#ifdef SHADER_FRAG
#include "/lib/materials/gbuffer.glsl"
in vec3 viewPosition;
in vec3 tint;
in vec2 lightmap;
flat in vec3 worldNormal;
flat in int materialId;

/* RENDERTARGETS: {{RT_ALBEDO_SLOT}},{{RT_NORMAL_SLOT}},{{RT_LIGHTMAP_SLOT}} */
layout(location = 0) out vec4 outBaseColor;
layout(location = 1) out vec4 outNormal;
layout(location = 2) out vec4 outLightmap;

void main()
{
    vec3 albedo = tint;
    #ifdef DISTANT_HORIZONS_TEXTURES
    if (dh_hasTexture())
    {
        vec4 tile = dh_sampleTexture();
        albedo = mix(tint,clamp(tint*tile.rgb*2.0,0.0,1.0),tile.a);
    }
    #endif
    outBaseColor = vec4(albedo,1);
    outNormal = encodeSurfaceNormal(worldNormal,materialId);
    // C2.a is nonnegative for vanilla materials. Interpolate position first
    // so that large LOD triangles do not interpolate vertex distances.
    outLightmap = vec4(lightmap,1.0,-length(viewPosition)*0.001);
}
#endif
