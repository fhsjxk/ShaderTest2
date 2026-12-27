// ═══ Sky path ════════════════════════════════════════════════

// One sky pixel: the gradient comes from the 1/8-resolution LUT, the solar disc
// is drawn analytically at full resolution so its limb keeps the screen's
// resolution, and the star field is the previous frame's buffer attenuated by
// this frame's transmittance.
vec3 shadeSky(ivec2 pixelCoordinate, vec2 uv, vec3 viewDir, float eyeRadius)
{
    vec34 trans = transmittanceFromLUT(sampler_transmit_lut, eyeRadius,
                                       clamp(viewDir.y, -1.0, 1.0));
    #ifdef ENABLE_SPECTRAL
    trans.rgb = rgbFromSpectral(trans) * 0.2;
    #endif

    vec3 stars = texelFetch({{RT_HDR}}, pixelCoordinate, 0).rgb * trans.rgb;

    vec3 dither = (getNoise(noisetex, uv, vec2(viewWidth, viewHeight)).rgb - 0.5) * 0.03;
    vec3 sky = texture(sampler_sky, uv).rgb;
    sky = sky * (1.0 + dither) + dither * 0.01;
    sky += stars;

    // Solar disc, attenuated by the same transmittance as the direct beam and
    // shaded with the limb-darkening profile. One output pixel in rho units comes
    // from the projection, so the limb's antialiasing follows the resolution: the
    // disc is only ~8 px wide at 1080p.
    float sunCosAngle = dot(viewDir, frameBlock.sunDirection.xyz);
    sky += sunDiscMask(sunCosAngle) * SUN_DISC_RENDER_RADIANCE * trans.rgb;

    // `stars` reads this buffer back, so a non-finite pixel would be carried
    // forward forever. Guarded per GUARD_LEVEL: the half-float ceiling is
    // clamped, NaN is left visible at the default level because it is the bug.
    return guardHalf(sky);
}
