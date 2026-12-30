#ifdef SHADER_VERT
void main()
{
    gl_Position = gl_ProjectionMatrix * (gl_ModelViewMatrix * gl_Vertex);
}
#endif

#ifdef SHADER_GEOM
#include "/lib/post/lens.glsl"
layout(triangles) in;
layout(triangle_strip, max_vertices = 28) out;
uniform float viewWidth;
uniform float viewHeight;

out vec2 localUV;
flat out vec4 tintAndCore;

void emitGhost(vec2 centre, float aspect, float radius, float core, vec3 tint)
{
    for (int i=0; i<4; ++i)
    {
        vec2 corner = vec2(i&1,i>>1)*2.0-1.0;
        localUV = corner;
        tintAndCore = vec4(tint,core/radius);
        gl_Position = vec4(2.0*(centre+radius*corner)/vec2(aspect,1.0),0,1);
        EmitVertex();
    }
    EndPrimitive();
}

void main()
{
    // Emit once even when Iris submits two fullscreen triangles.
    if (gl_PrimitiveIDIn != 0) return;
    vec3 light = flareRadiance();
    if (!any(greaterThan(light,vec3(0)))) return;
    float aspect = viewWidth/viewHeight;
    vec2 axis = solarAxisOnScreen(aspect);
    // Keep the secondary reflections faint as they converge near screen centre.
    vec3 secondary = light*smoothstep(0.0,0.12,length(axis));
    emitGhost( 0.68*axis,aspect,0.014,0.009,secondary*vec3(0.065,0.034,0.018));
    emitGhost( 0.42*axis,aspect,0.053,0.018,secondary*vec3(0.009,0.022,0.035));
    emitGhost( 0.16*axis,aspect,0.009,0.006,secondary*vec3(0.028,0.072,0.058));
    emitGhost(-0.38*axis,aspect,0.036,0.012,light*vec3(0.11,0.16,0.14));
    emitGhost(-0.54*axis,aspect,0.018,0.013,secondary*vec3(0.042,0.025,0.060));
    emitGhost(-0.85*axis,aspect,0.085,0.050,light*vec3(0.06,0.04,0.03));
    emitGhost(-1.21*axis,aspect,0.117,0.083,secondary*vec3(0.008,0.017,0.024));
}
#endif

#ifdef SHADER_FRAG
const bool colortex24MipmapEnabled = true;
/* RENDERTARGETS: {{RT_GHOSTS_SLOT}} */
in vec2 localUV;
flat in vec4 tintAndCore;
layout(location = 0) out vec4 ghost;

void main()
{
    float mask = 1.0-smoothstep(tintAndCore.a,1.0,length(localUV));
    ghost = vec4(tintAndCore.rgb*mask,0.0);
}
#endif
