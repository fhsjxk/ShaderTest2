#include "/lib/prelude.glsl"
#define WRITE_WATER_DEPTH
#include "/lib/water/depth.glsl"

// The opaque shadow depth copy includes cutouts. Keep its alpha test in
// sync with the G-buffer; vertex alpha there represents ambient occlusion.
#ifdef SHADER_FRAG
#include "/lib/materials/cutout.glsl"
uniform sampler2D gtexture;
in vec2 textureUV;
flat in int water;
in vec3 waterPoint;
#ifdef RSM_GI
#include "/lib/materials/vanilla_material.glsl"
#include "/lib/lighting/environment_map.glsl"
in vec3 surfaceTint;
flat in vec3 casterNormal;
flat in int casterId;
layout(location = 0) out vec4 rsmAlbedo;
layout(location = 1) out vec2 rsmNormal;
#endif

void main()
{
    if (water != 0)
    {
        recordWaterSurface(waterPoint);
        discard; // Never replace terrain depth with this orthographic projection.
    }
    vec4 texel = texture(gtexture, textureUV);
    if (failsAlphaTest(texel.a)) discard;
    #ifdef RSM_GI
    if (casterId == MAT_GLASS) discard;
    vec3 normal = normalize(casterNormal);
    int id = terrainMaterial(casterId, normal);
    Material material = vanillaMaterial(texel.rgb * surfaceTint, id, 0.0);
    rsmAlbedo = vec4(material.albedo, 1.0);
    rsmNormal = environmentUV(normal, 1);
    #endif
}
#endif

#ifdef SHADER_VERT
#include "/lib/lighting/shadow_projection.glsl"
#include "/lib/materials/vanilla.glsl"
uniform mat4 shadowModelViewInverse;
uniform mat4 gbufferModelViewInverse;
in vec2 mc_Entity;
flat out int water;
out vec3 waterPoint;
out vec2 textureUV;
#ifdef RSM_GI
#include "/lib/gi/visibility.glsl"
in vec4 at_midBlock;
out vec3 surfaceTint;
flat out vec3 casterNormal;
flat out int casterId;
#endif

void main()
{
    #ifdef RSM_GI
    casterId = int(mc_Entity.x);
    surfaceTint = gl_Color.rgb;
    casterNormal = mat3(shadowModelViewInverse) * (gl_NormalMatrix * gl_Normal);
    // Terrain attributes locate the source block even for shared face corners.
    if (casterId != MAT_WATER && casterId != MAT_GLASS && casterId != MAT_FOLIAGE &&
        casterId != MAT_GRASS_BLADE && any(notEqual(at_midBlock.xyz, vec3(0))))
    {
        vec4 center = gl_Vertex + vec4(at_midBlock.xyz / 64.0, 0.0);
        vec4 feet = shadowModelViewInverse * (gl_ModelViewMatrix * center);
        recordGIBlock(feet.xyz - gbufferModelViewInverse[3].xyz);
    }
    #endif
    water = int(mc_Entity.x) == MAT_WATER ? 1 : 0;
    waterPoint = vec3(0);
    if (water != 0)
    {
        vec4 feet = shadowModelViewInverse * (gl_ModelViewMatrix * gl_Vertex);
        waterPoint = feet.xyz - gbufferModelViewInverse[3].xyz;
        // Rasterize one fragment per water texel at the nominal shadow resolution.
        vec2 scale = vec2(imageSize(img_water_depth))/float(shadowMapResolution);
        gl_Position = vec4(waterMapPosition(waterPoint)*scale,0.0,1.0);
    }
    else
    {
        gl_Position = warpShadowClip(gl_ProjectionMatrix * (gl_ModelViewMatrix * gl_Vertex));
    }
    textureUV = (gl_TextureMatrix[0]*gl_MultiTexCoord0).xy;
}
#endif
