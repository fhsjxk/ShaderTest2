#include "/lib/prelude.glsl"
#ifdef USE_RSM_FAR
#include "/lib/gi/probes.glsl"
layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;
const ivec3 workGroups = ivec3(8, 4, 8);

#include "/lib/gi/far_rsm.glsl"
uniform ivec3 previousCameraPositionInt;
uniform int frameCounter;

void main()
{
    ivec3 local = ivec3(gl_GlobalInvocationID);
    ivec3 world = (cameraPositionInt >> 2) + local - PROBE_SIZE / 2;
    int index = probeIndex(world);
    ivec3 previous = world - (previousCameraPositionInt >> 2) + PROBE_SIZE / 2;
    vec3 position = vec3(local - PROBE_SIZE / 2) * PROBE_STEP_M + PROBE_CENTER_M - cameraInProbeCell();
    ivec3 cell = ivec3(floor(position + cameraPositionFract));
    if (!insideGIOccupancy(cell) || giOccupied(cell))
    {
        giProbes.cells[index] = uvec4(0);
        return;
    }

    uvec4 old = giProbes.cells[index];
    uint light = dot(frameBlock.directDirection.xyz, frameBlock.moonDirection.xyz) > 0.0 ? 256u : 0u;
    bool entered = any(lessThan(previous, ivec3(0))) || any(greaterThanEqual(previous, PROBE_SIZE));
    if (entered || (old.w & 256u) != light) old = uvec4(0);
    int phase = (world.x & 1) | ((world.y & 1) << 1) | ((world.z & 1) << 2);
    if (phase != (frameCounter & 7))
    {
        if (old.w == 0u) giProbes.cells[index] = uvec4(0);
        return;
    }

    int sequence = 0;
    uint age = 1u;
    #ifdef USE_RSM_TEMPORAL
    sequence = frameCounter >> 3;
    age = min((old.w & 255u) + 1u, 8u);
    #endif
    vec2 jitter = sampleSTBN(stbnTex, ivec2(index & 127, index >> 7), sequence);
    vec3 positive, negative;
    integrateProbe(position, jitter, positive, negative);
    uvec4 result;
    for (int i = 0; i < 3; ++i)
    {
        vec2 current = vec2(positive[i], negative[i]);
        result[i] = packHalf2x16(mix(unpackHalf2x16(old[i]), current, 1.0 / float(age)));
    }
    result.w = light | age;
    giProbes.cells[index] = result;
}
#else
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);
void main()
{
}
#endif
