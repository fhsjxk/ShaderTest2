#ifndef GI_RSM
#define GI_RSM
#include "/lib/gi/rsm_sampling.glsl"
#ifdef USE_RSM_FAR
#include "/lib/gi/probes.glsl"
#endif
#include "/lib/gi/visibility_filter.glsl"
#ifdef CLOUD_PROTOTYPE
#include "/lib/clouds/shadow.glsl"
#endif

const int RSM_SAMPLES = 16;
const float RSM_RADIUS_M = 12.0;
const float RSM_CORE_M = 0.45;

// Incident irradiance from one diffuse reflection. The material at the
// receiver still needs its own albedo / pi. All distances are world metres.
vec3 rsmIrradiance(vec3 cameraRelativePoint, vec3 worldNormal, vec3 geometricNormal,
                   ivec2 pixel, int sampleFrame)
{
    vec3 feet = cameraRelativePoint + gbufferModelViewInverse[3].xyz;
    vec3 receiver = (shadowProjection * (shadowModelView * vec4(feet, 1.0))).xyz;
    float extent = max(length(cameraRelativePoint) / shadowDistance, length(receiver.xy));
    if (extent >= 1.0 || abs(receiver.z) >= 1.0) return vec3(0);

    // The local disc shares the camera's beam and the receiver's cloud shadow.
    vec3 beam = frameBlock.directIrradiance.rgb;
    #ifdef CLOUD_PROTOTYPE
    beam *= cloudShadow(cameraRelativePoint, frameBlock.directDirection.xyz);
    #endif
    if (!any(greaterThan(beam, vec3(0)))) return vec3(0);

    GIVisibility visibility = loadGIVisibility(cameraRelativePoint, geometricNormal);
    vec2 size = vec2(textureSize(shadowtex1, 0));
    vec2 jitter = sampleSTBN(stbnTex, pixel, sampleFrame);
    RSMDisk disk = makeRSMDisk(jitter, RSM_RADIUS_M, RSM_CORE_M, RSM_SAMPLES);
    const float radius2 = RSM_RADIUS_M * RSM_RADIUS_M;
    vec3 sum = vec3(0);
    for (int i = 0; i < RSM_SAMPLES; ++i)
    {
        vec3 point = nextRSMSample(disk);
        float weight = point.z;
        ivec2 texel;
        vec3 delta;
        if (!fetchRSM(receiver, point.xy, size, texel, delta)) continue;
        float d2 = dot(delta, delta);
        if (d2 >= radius2 || d2 < 0.01) continue;
        float distanceM = sqrt(d2);
        vec3 L = delta / distanceM;
        float receive = dot(worldNormal, L);
        if (receive <= 0.0) continue;
        vec3 normal = decodeOctahedron(texelFetch(shadowcolor1, texel, 0).rg * 2.0 - 1.0);
        float emit = -dot(normal, L);
        if (emit <= 0.0 || dot(normal, frameBlock.directDirection.xyz) <= 0.0) continue;
        vec4 albedo = texelFetch(shadowcolor0, texel, 0);
        if (albedo.a < 0.5) continue;
        float visible = giVisibility(visibility, L, distanceM);
        // Cap near-field point-source spikes and fade the finite support.
        float fade = 1.0 - rsmFarWeight(distanceM);
        sum += albedo.rgb * (weight * receive * emit * visible * fade / max(d2, 0.04));
    }
    #ifdef USE_RSM_FAR
    sum += vec3(sampleFarGI(cameraRelativePoint, worldNormal, geometricNormal));
    #endif
    // A white Lambertian hemisphere under this beam bounds the first bounce.
    return beam * saturate(sum) * (1.0 - smoothstep(0.9, 1.0, extent));
}
#endif
