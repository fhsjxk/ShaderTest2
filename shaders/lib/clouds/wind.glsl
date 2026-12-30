#ifndef CLOUDS_WIND
#define CLOUDS_WIND
#include "/lib/prelude.glsl"
// World +X. One noise period per Iris clock cycle.
const float CLOUD_WIND_MPS = 65536.0 / 3600.0;

#ifdef CLOUD_GAME_TIME
uniform int worldDay;
uniform int worldTime;
const int CLOUD_PERIOD_TICKS = 72000;

// Three Minecraft days at 20 ticks/s cover exactly one noise period.
int cloudTick()
{
    return (worldDay % 3)*24000 + worldTime;
}

int cloudTickDelta(int tick, int previous)
{
    int delta = tick - previous;
    return delta - int(round(float(delta)/float(CLOUD_PERIOD_TICKS)))*CLOUD_PERIOD_TICKS;
}
#endif
#endif
