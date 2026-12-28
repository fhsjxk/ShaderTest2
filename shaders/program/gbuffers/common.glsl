// SHADER_FRAG
#ifdef SHADER_FRAG
#include "/lib/prelude.glsl"

#include "/lib/materials/gbuffer.glsl"
#include "/lib/materials/vanilla.glsl"

#ifdef GBUFFER_TERRAIN
flat in int materialId;
#ifdef RAIN_WETNESS
#include "/lib/materials/rain.glsl"
in vec3 relativePosition;
#endif
#endif

uniform sampler2D gtexture;

#ifdef GBUFFER_ENTITIES
uniform vec4 entityColor;
#endif

in vec2 textureUV;
in vec3 vertexTint;
in vec3 worldNormal;
in vec3 lightmapAO;

#if defined(GBUFFER_TERRAIN) && defined(VERTEX_ENV_HEIGHT)
in float heightScore;
#endif
#if defined(GBUFFER_TERRAIN) && defined(USE_VERTEX_LIGHT_BUFFER)
#include "/lib/lighting/vertex.glsl"
/* RENDERTARGETS: {{RT_ALBEDO_SLOT}},{{RT_NORMAL_SLOT}},{{RT_LIGHTMAP_SLOT}},15 */
layout(location = 3) out uvec4 outVertexLight;
#else
/* RENDERTARGETS: {{RT_ALBEDO_SLOT}},{{RT_NORMAL_SLOT}},{{RT_LIGHTMAP_SLOT}} */
#endif

layout(location = 0) out vec4 outBaseColor;
layout(location = 1) out vec4 outNormal;
layout(location = 2) out vec4 outLightmap;

/// 非常多临时代码，所以在多次重构，这里部分是规范的部分是临时的

// 已完成：统一原版材质的顶点和片元接口命名。
/// 顶线到像素的变量的这名字也是随便起的

void main()
{
    #if defined GBUFFER_WEATHER || defined GBUFFER_ENTITIES_TRANSLUCENT || defined GBUFFER_SKYBASIC || defined GBUFFER_SKYTEXTURED
    discard;
    #endif

    #if defined(GBUFFER_TERRAIN) && defined(RAIN_WETNESS)
    // Derivatives must be evaluated before the cutout discard.
    vec2 footprint = fwidth(relativePosition.xz);
    #endif
    vec4 baseColor = texture(gtexture, textureUV);

    if (baseColor.a < ALPHA_TEST_THRESHOLD)
    {
        discard;
    }

    baseColor = baseColor * vec4(vertexTint, 1.0);

    #ifdef GBUFFER_ENTITIES
        baseColor.rgb = mix(baseColor.rgb, entityColor.rgb, entityColor.a);
    #endif

    // Keep dark sRGB tones in RGBA8. The deferred material decoder linearizes once.
    outBaseColor = baseColor;
    vec3 normal = worldNormal;
    int id = MAT_OTHER;
    float water = 0.0;
    #ifdef GBUFFER_TERRAIN
    id = materialId;
    #ifdef USE_VERTEX_LIGHT_BUFFER
    outVertexLight = packVertexLighting();
    #endif
    #ifdef RAIN_WETNESS
    water = terrainWater(id, relativePosition, lightmapAO.g, max(footprint.x, footprint.y), normal);
    #endif
    #endif
    #if defined(GBUFFER_TERRAIN) && defined(VERTEX_ENV_HEIGHT)
    if (heightScore > 0.0) id |= 128;
    #endif
    outNormal = encodeSurfaceNormal(normal, id);
    outLightmap = vec4(lightmapAO, id == MAT_OTHER ? 1.0 : water);
}
#endif

// SHADER_VERT
#ifdef SHADER_VERT
#include "/lib/prelude.glsl"

#ifdef GBUFFER_TERRAIN
#include "/lib/materials/vanilla.glsl"
#ifdef ENABLE_TAA
#include "/lib/universal/buffers.glsl"
#endif
#ifdef USE_VERTEX_LIGHT_BUFFER
#include "/lib/lighting/vertex.glsl"
#endif
#ifdef VERTEX_ENV_HEIGHT
#include "/lib/atmosphere/skyview.glsl"
out float heightScore;
#endif
in vec2 mc_Entity;
flat out int materialId;
#ifdef RAIN_WETNESS
out vec3 relativePosition;
#endif
#endif

uniform mat4 gbufferModelViewInverse;

out vec2 textureUV;
out vec3 vertexTint;
out vec3 worldNormal;
out vec3 lightmapAO;

void main()
{
    #if defined GBUFFER_WEATHER || defined GBUFFER_ENTITIES_TRANSLUCENT || defined GBUFFER_SKYBASIC || defined GBUFFER_SKYTEXTURED
    return;
    #endif

    gl_Position = ftransform();

    textureUV = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vertexTint = gl_Color.rgb;
    worldNormal = mat3(gbufferModelViewInverse) * (gl_NormalMatrix * gl_Normal);

    #ifdef GBUFFER_TERRAIN
    materialId = terrainMaterial(int(mc_Entity.x), worldNormal);
    vec3 offsetM = mat3(gbufferModelViewInverse) * (gl_ModelViewMatrix * gl_Vertex).xyz;
    #ifdef USE_VERTEX_LIGHT_BUFFER
    evaluateVertexLighting(offsetM,worldNormal);
    #endif
    #ifdef VERTEX_ENV_HEIGHT
    heightScore = environmentHeightScore(offsetM.y);
    #endif
    #ifdef ENABLE_TAA
    if (usesTerrainHistory(materialId))
        gl_Position.xy -= 2.0 * frameBlock.temporal.xy * gl_Position.w;
    #endif
    #ifdef RAIN_WETNESS
    relativePosition = (gbufferModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz;
    #endif
    #endif

    // Legacy lightmap response, ordered block light, sky access, vertex AO.
    lightmapAO.rg = pow(clamp(gl_MultiTexCoord1.xy / 240.0, 0.0, 1.0), vec2(2.2));
    lightmapAO.b = pow(gl_Color.a, 2.2);
}
#endif
