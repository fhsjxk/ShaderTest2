#ifndef WATER_WAVES_PROTOTYPE
#define WATER_WAVES_PROTOTYPE
#include "/lib/utility/sampling.glsl"
#include "/lib/water/animation.glsl"

// Temporary Gerstner normals only. Integer cycles per 64 m keep the
// pattern anchored across camera rebases. Long swells travel mostly +X.
vec3 prototypeWaveNormal(vec3 position, vec3 normal)
{
    const vec2 cycles[16] = vec2[16](
        vec2(8,3),    vec2(11,-2),  vec2(10,10),  vec2(17,5),
        vec2(19,-11), vec2(14,23),  vec2(33,8),   vec2(38,-20),
        vec2(35,41),  vec2(67,9),   vec2(76,-37), vec2(-18,104),
        vec2(117,64), vec2(160,-49),vec2(92,188), vec2(259,44)
    );
    vec2 p = vec2(cameraPositionInt.xz & ivec2(63)) + cameraPositionFract.xz + position.xz * 2.0;
    vec2 dx = dFdx(position.xz), dz = dFdy(position.xz);
    float mask = smoothstep(0.75,0.98,abs(normal.y));
    if (mask == 0.0) return normal;
    vec2 slope = vec2(0);
    mat2 horizontal = mat2(1);
    for (int i = 0; i < 12; ++i)
    {
        vec2 k = cycles[i] * (2.0*PI/64.0);
        float frequency = length(k);
        vec2 direction = k/frequency;
        // Fade before a pixel spans half a cycle along either screen axis.
        float footprint = max(abs(dot(k,dx)),abs(dot(k,dz)));
        float weight = 1.0-smoothstep(0.3*PI,PI,footprint);
        float omega = sqrt(9.81*frequency);
        float turns = round(omega*3600.0/(2.0*PI));
        float phase = dot(k,p) - turns*(2.0*PI/3600.0)*frameTimeCounter + float(i)*GOLDEN_ANGLE;
        float steepness = weight*mix(0.046,0.014,float(i)/15.0) * 0.5;
        slope += steepness*cos(phase)*direction;
        horizontal -= steepness*sin(phase)*outerProduct(direction,direction);
    }
    // The horizontal Jacobian compresses the crests. Total steepness < 1.
    slope = inverse(horizontal)*slope;
    return normalize(normal - sign(normal.y)*mask*vec3(slope.x,0,slope.y));
}
#endif
