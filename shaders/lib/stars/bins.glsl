#ifndef STARS_BINS
#define STARS_BINS
// Empirical catalog calibration retained from the original star sprites.
/// 也是临时为了出效果的
const float STAR_RADIUS_RAD = 0.0015;
const float STAR_BRIGHTNESS = 0.05;

// One head per tile, one projected record and four independent links per star.
// The disc diameter never exceeds a tile. No shared append counter or truncation.
const uint STAR_END = 0xffffffffu;
const int STAR_GRID = 512;
const int STAR_CAPACITY = STAR_GRID * STAR_GRID;
layout(std430, binding = 2) buffer StarBins {
    uint heads[STAR_CAPACITY];
    uvec4 records[STAR_CAPACITY]; // pixel center, half radius + flux scale, packed color
    uint links[4 * STAR_CAPACITY];
} bins;

int starTileSize(vec2 screen) {
    return max(16, int(ceil(max(screen.x, screen.y) / float(STAR_GRID))));
}

int starTileIndex(ivec2 tile) {
    return tile.y * STAR_GRID + tile.x;
}
#endif
