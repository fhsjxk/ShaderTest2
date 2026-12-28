#include "/lib/prelude.glsl"

// The opaque shadow depth copy includes cutouts. Keep its alpha test in
// sync with the G-buffer; vertex alpha there represents ambient occlusion.
#ifdef SHADER_FRAG
uniform sampler2D gtexture;
in vec2 textureUV;

void main() {
    if (texture(gtexture,textureUV).a < ALPHA_TEST_THRESHOLD) discard;
}
#endif

#ifdef SHADER_VERT
#include "/lib/lighting/shadow_projection.glsl"
out vec2 textureUV;

void main() {
    gl_Position = warpShadowClip(ftransform());
    textureUV = (gl_TextureMatrix[0]*gl_MultiTexCoord0).xy;
}
#endif
