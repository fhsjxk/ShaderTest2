#include "/lib/prelude.glsl"

#ifdef SHADER_VERT
void main() {
    gl_Position = ftransform();
}
#endif

#ifdef SHADER_FRAG
/* RENDERTARGETS: {{RT_HDR_SLOT}} */
layout(location = 0) out vec4 outColor;
#if TRANSPARENCY_VIEW > 0
#include "/lib/debug/transparency.glsl"
#endif
void main() {
    #if TRANSPARENCY_VIEW > 0
    outColor = interfaceColor(MAT_OTHER,gl_FrontFacing,true);
    #else
    discard;
    #endif
}
#endif
