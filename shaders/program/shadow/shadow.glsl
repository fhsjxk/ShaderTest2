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

void main()
{
    if (water != 0)
    {
        recordWaterSurface(waterPoint);
        discard; // Never replace terrain depth with this orthographic projection.
    }
    if (failsAlphaTest(texture(gtexture,textureUV).a)) discard;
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

void main()
{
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
