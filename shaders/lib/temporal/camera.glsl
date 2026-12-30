#ifndef TEMPORAL_CAMERA
#define TEMPORAL_CAMERA
#include "/lib/universal/buffers.glsl"

uniform int frameCounter;
uniform float viewWidth;
uniform float viewHeight;
uniform bool firstPersonCamera;
uniform int isEyeInWater;
uniform float rainStrength;
uniform ivec3 cameraPositionInt;
uniform vec3 cameraPositionFract;
uniform ivec3 previousCameraPositionInt;
uniform vec3 previousCameraPositionFract;
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;

#include "/lib/utility/sampling.glsl"
// Called once by prepare5, before replacing the previous light direction.
void prepareTemporalCamera(mat4 inverseView, vec3 sun)
{
    ivec2 size = ivec2(viewWidth,viewHeight);
    int mode = 2 * isEyeInWater + int(firstPersonCamera);
    // Subtract integer origins first. A camera near the world border still
    // retains its sub-block motion across an integer position boundary.
    vec3 delta = vec3(cameraPositionInt - previousCameraPositionInt)
               + (cameraPositionFract - previousCameraPositionFract);
    mat4 toPreviousOrigin = inverseView;
    toPreviousOrigin[3].xyz += delta;
    mat4 previousView = gbufferPreviousModelView * toPreviousOrigin;
    vec2 scale = vec2(gbufferProjection[0][0],gbufferProjection[1][1]);
    vec2 oldScale = vec2(gbufferPreviousProjection[0][0],gbufferPreviousProjection[1][1]);

    bool valid = frameCounter > 0
              && all(equal(frameBlock.historyState,ivec4(frameCounter-1,size,mode)))
              && dot(delta,delta) < 8.0*8.0
              && previousView[2][2] > 0.7
              && all(lessThan(abs(oldScale-scale),0.01*abs(scale)))
              && dot(sun,frameBlock.sunDirection.xyz) > 0.998
              && abs(rainStrength-frameBlock.temporal.w) < 0.15;

    frameBlock.previousViewFromView = previousView;
    frameBlock.historyState = ivec4(-1,size,mode);
    frameBlock.temporal = vec4(haltonJitterUV(frameCounter,vec2(size)),float(valid),rainStrength);
}
#endif
