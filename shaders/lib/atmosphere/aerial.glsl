#ifndef ATMOSPHERE_AERIAL
#define ATMOSPHERE_AERIAL
#include "/lib/atmosphere/geometry.glsl"

#define FROXEL_SLICES 16
#define FROXEL_PADDING 1
const int FROXEL_COLUMNS = 3;

// Parameterize the part of the ray that actually contains air. A positive
// exponent favours the camera, a negative one favours the far endpoint.
// Limb rays from space spend most of their optical depth near the middle.
struct FroxelGrid {
    float span;
    float exponent;
    float range;
};

FroxelGrid froxelGrid(float h, float mu, vec2 interval) {
    float span = interval.y - interval.x;
    float entry = clamp(h,0.0,ATMOSPHERE_THICKNESS_KM);
    // Determine the exit shell without another intersection or square root.
    float r = PLANET_RADIUS_KM+h;
    float floorRadius = PLANET_RADIUS_KM+SCENE_FLOOR_KM;
    bool hitsFloor = mu < 0.0 && r*r*mu*mu > (h-SCENE_FLOOR_KM)*(r+floorRadius);
    float exitHeight = hitsFloor ? SCENE_FLOOR_KM : ATMOSPHERE_THICKNESS_KM;
    // Near sea level, adjacent columns straddling the horizon can end
    // metres or a thousand kilometres away. Share a distance grid across
    // them and clip the values at the true exit, then release it aloft.
    float horizon = sqrt(ATMOSPHERE_THICKNESS_KM * (ATMOSPHERE_RADIUS_KM + PLANET_RADIUS_KM));
    span = max(span,horizon*(1.0-smoothstep(0.0,1.0,entry)));
    float nearBias = log(1.0 + span/0.032);
    float altitudeBias = clamp((exitHeight-entry)/16.0,-3.5,3.5);
    float k = mix(altitudeBias,nearBias,exp(-entry/AIR_HEIGHTS.x));
    if (abs(k) < 0.01) k = 0.0;
    return FroxelGrid(span,k,exp(k)-1.0);
}

// Boundary 0 is the implicit identity. Tile k holds boundary k+1.
float froxelBoundaryKm(FroxelGrid grid, int boundary) {
    if (boundary >= FROXEL_SLICES) return grid.span;
    float u = float(boundary)/float(FROXEL_SLICES);
    if (grid.exponent == 0.0) return grid.span*u;
    return grid.span*((exp(grid.exponent*u)-1.0)/grid.range);
}

int upperBoundary(FroxelGrid grid, float d) {
    float u = d/grid.span;
    if (grid.exponent != 0.0)
        u = log(1.0+grid.range*u)/grid.exponent;
    return clamp(int(ceil(u*float(FROXEL_SLICES))),1,FROXEL_SLICES);
}

ivec2 froxelTileSize(ivec2 atlas) {
    return atlas / ivec2(FROXEL_COLUMNS,FROXEL_SLICES);
}

// Cumulative, camera-referred radiance. A difference of two samples already
// contains the transmission to the start of the segment.
struct AerialTransport {
    vec3 single;
    vec3 multiple;
    vec3 transmission;
};

AerialTransport clearAirPath() {
    return AerialTransport(vec3(0), vec3(0), vec3(1));
}

AerialTransport froxelBoundary(sampler2D atlas, vec2 uv, int boundary) {
    if (boundary == 0) return clearAirPath();
    ivec2 size = textureSize(atlas,0);
    vec2 tile = vec2(froxelTileSize(size));
    vec2 inner = tile - 2.0 * float(FROXEL_PADDING);
    vec2 local = clamp(uv*inner,vec2(0.5),inner-0.5);
    vec2 first = (vec2(0,boundary-1)*tile + float(FROXEL_PADDING) + local) / vec2(size);
    vec2 column = vec2(tile.x / float(size.x),0);
    return AerialTransport(textureLod(atlas,first,0.0).rgb,
                           textureLod(atlas,first+column,0.0).rgb,
                           textureLod(atlas,first+2.0*column,0.0).rgb);
}

// Interpolate by physical length, including the partial last interval at a
// scene floor or atmosphere exit. A logarithmic fraction biases short paths.
AerialTransport sampleAerial(sampler2D atlas, vec2 uv, vec2 interval, float mu, float distanceKm) {
    float span = interval.y - interval.x;
    float d = clamp(distanceKm - interval.x,0.0,span);
    if (d <= 0.0 || any(lessThanEqual(froxelTileSize(textureSize(atlas,0)),
                                      ivec2(2*FROXEL_PADDING)))) return clearAirPath();

    FroxelGrid grid = froxelGrid(sceneAltitudeKm(),mu,interval);
    int upper = upperBoundary(grid,d);
    float lo = froxelBoundaryKm(grid,upper-1);
    float hi = min(froxelBoundaryKm(grid,upper),span);
    float f = saturate((d-lo) / max(hi-lo,EPS));
    AerialTransport a = froxelBoundary(atlas,uv,upper-1);
    AerialTransport b = froxelBoundary(atlas,uv,upper);
    return AerialTransport(mix(a.single,b.single,f),mix(a.multiple,b.multiple,f),
                           mix(a.transmission,b.transmission,f));
}

vec3 applyAerialPerspective(AerialTransport air, vec3 radiance) {
    // We have no along-ray skylight samples yet. The surface lightmap only
    // describes its endpoint and cannot occlude the entire column of air.
    return air.single + air.multiple + air.transmission * radiance;
}
#endif
