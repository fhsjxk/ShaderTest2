#ifndef GI_PROBES
#define GI_PROBES
#include "/lib/gi/visibility.glsl"

uniform ivec3 cameraPositionInt;

const ivec3 PROBE_SIZE = ivec3(32, 16, 32);
const float PROBE_STEP_M = 4.0;
const float PROBE_CENTER_M = 2.5;

// xyz pack the +/- axis irradiances per unit beam. w holds age and light ID.
layout(std430, binding = 5) buffer GIProbeBlock
{
    uvec4 cells[16384];
} giProbes;

int probeIndex(ivec3 world)
{
    ivec3 p = world & (PROBE_SIZE - 1);
    return p.x + PROBE_SIZE.x * (p.y + PROBE_SIZE.y * p.z);
}

vec3 cameraInProbeCell()
{
    return vec3(cameraPositionInt & ivec3(3)) + cameraPositionFract;
}

float sampleFarGI(vec3 position, vec3 normal, vec3 geometricNormal)
{
    vec3 start = position + geometricNormal * 0.05;
    vec3 grid = (start + cameraInProbeCell() - PROBE_CENTER_M) / PROBE_STEP_M;
    vec3 edge = vec3(PROBE_SIZE / 2) - abs(grid + 0.5);
    float fade = saturate(min(edge.x, min(edge.y, edge.z)) - 0.5);
    if (fade <= 0.0) return 0.0;

    ivec3 base = (cameraPositionInt >> 2) + ivec3(floor(grid));
    vec3 f = fract(grid);
    float total = 0.0;
    float sum = 0.0;
    for (int i = 0; i < 8; ++i)
    {
        ivec3 corner = (ivec3(i) >> ivec3(0, 1, 2)) & ivec3(1);
        vec3 delta = (vec3(corner) - f) * PROBE_STEP_M;
        if (dot(delta, geometricNormal) < -0.05) continue;
        uvec4 data = giProbes.cells[probeIndex(base + corner)];
        if (data.w == 0u) continue;
        if (giOccupied(ivec3(floor(start + cameraPositionFract + 0.5 * delta)))) continue;
        vec3 w = 1.0 - abs(vec3(corner) - f);
        float weight = w.x * w.y * w.z;
        vec3 axes = vec3(unpackHalf2x16(data.x)[int(normal.x < 0.0)],
                         unpackHalf2x16(data.y)[int(normal.y < 0.0)],
                         unpackHalf2x16(data.z)[int(normal.z < 0.0)]);
        sum += weight * dot(normal * normal, axes);
        total += weight;
    }
    return fade * sum / max(total, 0.02);
}
#endif
