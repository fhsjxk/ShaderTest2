"""Offscreen tests of the actual sky kernels. Requires ModernGL and NumPy."""
import numpy as np
import moderngl
from check_pack import build, expand

root = build.SOURCE
ctx = moderngl.create_standalone_context(require=430)
print(ctx.info['GL_RENDERER'])
prefix = '#version 430\nconst float sunPathRotation=-30.;\n'


def kernel(name):
    source = (root/f'program/prepare/star_{name}_cs.glsl').read_text('utf8')
    source = source.replace('#include "/lib/prelude.glsl"', '')
    source = source.replace('#include "/lib/stars/bins.glsl"', (root/'lib/stars/bins.glsl').read_text('utf8'))
    return ctx.compute_shader(prefix+source)


clear = kernel('clear')
project = kernel('project')
resolve = ctx.compute_shader(prefix + 'uniform float viewWidth, viewHeight;\n' +
    expand(root,root/'lib/stars/resolve.glsl') + """
layout(local_size_x=8,local_size_y=8) in;
layout(std430,binding=3) buffer Test
{
    vec4 result[];
};
void main()
{
    ivec2 p=ivec2(gl_GlobalInvocationID.xy);
    result[int(viewWidth)*p.y+p.x]=vec4(resolveStars(p,vec2(viewWidth,viewHeight)),1);
}""")
bins = ctx.buffer(reserve=9437184)
bins.bind_to_storage_buffer(2)
size = 512
output = ctx.buffer(reserve=size*size*16)
output.bind_to_storage_buffer(3)
for shader in (project,resolve):
    shader['viewWidth'].value = shader['viewHeight'].value = size
project['gbufferModelView'].write(np.eye(4,dtype='f4'))
projection = np.eye(4,dtype='f4')
projection[3] = [0,0,-1,0]
project['gbufferProjection'].write(projection.T.copy())
project['sunDirection'].value = (.8660254,-.5,0)
project['starDirectionTex'].value = 0
project['starColorTex'].value = 1
textures = [ctx.texture((512,512),4,(root/f'textures/star_{name}.dat').read_bytes(),dtype=fmt)
            for name,fmt in [('direction','f2'),('color','f1')]]
for i,tex in enumerate(textures):
    tex.use(i)


def frame(draw=True):
    clear.run(64,64)
    ctx.memory_barrier()
    if draw:
        project.run(64,64)
        ctx.memory_barrier()
    resolve.run(size//8,size//8)
    ctx.memory_barrier()
    result=np.frombuffer(output.read(),'f4').reshape(size,size,4)[:,:,:3]
    assert np.isfinite(result).all() and ctx.error=='GL_NO_ERROR'
    return result


real=frame()
assert real.max()>0
print('Catalog nonzero pixels:',np.count_nonzero(real.max(axis=2)))
assert not frame(False).any()
# Coincident stars centered on four adjacent tiles. Test all four pixel owners.
directions=np.zeros((512,512,4),'f2')
directions[0,:2,2]=-1
textures[0].write(directions)
colors=np.zeros((512,512,4),'u1')
colors[0,0]=255
textures[1].write(colors)
one=frame()
assert np.count_nonzero(one[:,:,0])==4
colors[0,1]=255
textures[1].write(colors)
np.testing.assert_allclose(frame(),2*one)
assert not frame(False).any()
print('Cross-tile overlap and clear PASS')

hue = ctx.compute_shader(prefix+expand(root,root/'lib/atmosphere/sky_hue.glsl')+"""
layout(local_size_x=64) in;
layout(std430,binding=3) buffer Test
{
    vec4 colors[];
};
void main()
{
    uint i=gl_GlobalInvocationID.x;
    colors[i].rgb=correctSkyHue(colors[i].rgb);
}""")
tex=ctx.texture((256,1),1,(root/'textures/sunset_hue.dat').read_bytes(),dtype='f2')
tex.use(0)
hue['sunsetHueTex'].value=0
import colorsys
rgb=np.random.default_rng(7).uniform(0,5,(4096,4)).astype('f4')
rgb[:3,:3]=[[0,0,0],[1,1,1],[1,0,0]]
output.write(rgb)
hue.run(64)
ctx.memory_barrier()
actual=np.frombuffer(output.read(rgb.nbytes),'f4').reshape(-1,4)[:,:3]
h,s,v=np.array([colorsys.rgb_to_hsv(*c) for c in rgb[:,:3].astype(float)]).T
shift=np.interp(h*256-.5,np.arange(256),np.frombuffer(tex.read(),'<f2'),period=256)
expected=np.array([colorsys.hsv_to_rgb(*c) for c in zip((h+shift)%1,s,v)])
Y=np.array([.2126,.7152,.0722])
expected*=((rgb[:,:3]@Y)/np.maximum(expected@Y,1e-20))[:,None]
# Float32 shader vs double reference. Keep an absolute floor near black,
# and a relative budget of 10 ppm in HDR highlights.
np.testing.assert_allclose(actual,expected,atol=2e-5,rtol=1e-5)
np.testing.assert_allclose(actual@Y,rgb[:,:3]@Y,atol=2e-6)
print('Hue LUT PASS, max error:',abs(actual-expected).max())
