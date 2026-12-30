// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/atmosphere/phase.glsl"
#include "/lib/utility/projection.glsl"
#include "/lib/atmosphere/scattering.glsl"
#include "/lib/atmosphere/aerial.glsl"
#include "/lib/atmosphere/optical_path.glsl"

uniform sampler2D sampler_transmit_lut;
uniform vec3 sunDirection;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;

// Not `writeonly`: imageSize() has to be callable on it, and a write-only image
// is only allowed as an argument to imageStore/imageAtomic*. The slices are stacked
// vertically (slice k owns rows [k*H/N, (k+1)*H/N)) and the three stored quantities
// are laid out side by side, one third of the width each.
layout(rgba16f) uniform image2D {{RT_FROXEL_IMG}};
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
// Must cover 0.154/3 horizontally and 0.83/16 vertically before padding.
const vec2 workGroupsRender = vec2(0.054, 0.054);

// Copy `value` into one data texel of a tile and, when this invocation sits on the
// data border, into the padding texels that mirror it. Padding copies the nearest
// data texel, which is what a clamp-to-edge lookup would return, and every padding
// texel has exactly one writer, so the copies need neither a barrier nor a second
// pass.
void storeTile(ivec2 groupOrigin, ivec2 innerSize, ivec2 local, vec4 value)
{
    ivec2 c = ivec2(FROXEL_PADDING) + local;
    imageStore({{RT_FROXEL_IMG}}, groupOrigin + c, value);

    bool atLeft   = local.x == 0;
    bool atRight  = local.x == innerSize.x - 1;
    bool atBottom = local.y == 0;
    bool atTop    = local.y == innerSize.y - 1;

    if (!atLeft && !atRight && !atBottom && !atTop)
    {
        return;
    }

    int xL = FROXEL_PADDING - 1;
    int xR = FROXEL_PADDING + innerSize.x;
    int yB = FROXEL_PADDING - 1;
    int yT = FROXEL_PADDING + innerSize.y;

    if (atLeft)
    {
        imageStore({{RT_FROXEL_IMG}}, groupOrigin + ivec2(xL, c.y), value);
    }
    if (atRight)
    {
        imageStore({{RT_FROXEL_IMG}}, groupOrigin + ivec2(xR, c.y), value);
    }
    if (atBottom)
    {
        imageStore({{RT_FROXEL_IMG}}, groupOrigin + ivec2(c.x, yB), value);
    }
    if (atTop)
    {
        imageStore({{RT_FROXEL_IMG}}, groupOrigin + ivec2(c.x, yT), value);
    }

    if (atLeft && atBottom)
    {
        imageStore({{RT_FROXEL_IMG}}, groupOrigin + ivec2(xL, yB), value);
    }
    if (atRight && atBottom)
    {
        imageStore({{RT_FROXEL_IMG}}, groupOrigin + ivec2(xR, yB), value);
    }
    if (atLeft && atTop)
    {
        imageStore({{RT_FROXEL_IMG}}, groupOrigin + ivec2(xL, yT), value);
    }
    if (atRight && atTop)
    {
        imageStore({{RT_FROXEL_IMG}}, groupOrigin + ivec2(xR, yT), value);
    }
}

// Each column advances once. Prefix integrals are stored at the slice depths.
void main()
{
    ivec2 atlasSize = imageSize({{RT_FROXEL_IMG}});
    ivec2 tileSize  = froxelTileSize(atlasSize);
    ivec2 innerSize = tileSize - 2 * FROXEL_PADDING;
    ivec2 cell = ivec2(gl_GlobalInvocationID.xy);
    if (innerSize.x <= 0 || innerSize.y <= 0
        || any(greaterThanEqual(cell, innerSize)))
    {
        return;
    }

    vec2 uv = (vec2(cell) + 0.5) / vec2(innerSize);

    // View ray through the column centre, reconstructed the same way as sky_cs.
    vec3 rayDir = worldRayDirection(gbufferProjectionInverse,gbufferModelViewInverse,uv);

    float altitude = sceneAltitudeKm();
    vec3 p = vec3(0,PLANET_RADIUS_KM+altitude,0);
    vec3 sun = normalize(sunDirection);
    vec2 phase = phasePair(phaseLutTex,rayDir,sun);
    vec2 limits = sceneAirInterval(altitude,rayDir.y);
    FroxelGrid grid = froxelGrid(altitude,rayDir.y,limits);
    float start = limits.x;
    vec4 direct = vec4(0), diffuse = vec4(0), T = vec4(1);
    for (int k=0;k<FROXEL_SLICES;++k)
    {
        float end = min(limits.x+froxelBoundaryKm(grid,k+1),limits.y);
        if (end>start)
        {
            int steps = airSegmentSteps(altitude,rayDir,start,end);
            float previous = start;
            for (int i=1;i<=steps;++i)
            {
                float next = airStepBoundary(start,end,i,steps);
                vec3 q = p+rayDir*(0.5*(previous+next));
                integrateAir(sampler_transmit_lut,sun,phase,q,next-previous,T,direct,diffuse);
                previous = next;
            }
            start = end;
        }
        int row = k*tileSize.y;
        storeTile(ivec2(0,row),innerSize,cell,vec4(SUN_IRRADIANCE*projectLight(direct),1));
        storeTile(ivec2(tileSize.x,row),innerSize,cell,vec4(SUN_IRRADIANCE*projectLight(diffuse),1));
        storeTile(ivec2(2*tileSize.x,row),innerSize,cell,vec4(projectTransmission(T),1));
    }
}
#endif
