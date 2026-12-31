"""Run the built atmosphere compute passes offscreen. Requires ModernGL and NumPy."""
from pathlib import Path
import re
from tempfile import TemporaryDirectory
import moderngl as gl
import numpy as np
from check_pack import build, expand


def run(root, ctx, spectral, density):
    def compile_pass(name):
        text = expand(root,root/'world0'/f'{name}.csh').replace('460 compatibility','460 core')
        text = text.replace('#define CLOUD_PROTOTYPE','').replace('#define TAA_ENABLED','')
        text = re.sub(r'(?m)^#define AEROSOL_DENSITY_MULT [0-9.]+',
                      f'#define AEROSOL_DENSITY_MULT {density}',text)
        if spectral:
            text = text.replace('//#define ATM_SPECTRAL','#define ATM_SPECTRAL')
        else:
            text = text.replace('#define ATM_SPECTRAL','')
        return ctx.compute_shader(text)

    sizes = {'transmit_lut': (256,64), 'multiscat': (32,64), 'skyview': (512,512),
             'froxel': (54,160), 'sky': (64,32)}
    slots = {'froxel':21, 'sky':19}
    textures = {k:ctx.texture(size,4,dtype='f2') for k,size in sizes.items()}
    phase = ctx.texture((1024,1),4,(root/'textures/phase_lut.dat').read_bytes(),dtype='f2')
    frame = ctx.buffer(bytes(512))
    frame.bind_to_storage_buffer(1)
    sun = np.radians(40.0)
    programs = {}

    def dispatch(slot, output=None, altitude=89., sun_angle=sun):
        if slot not in programs:
            programs[slot] = compile_pass(slot)
        cs = programs[slot]
        for i,(key,tex) in enumerate(textures.items()):
            tex.repeat_x = tex.repeat_y = False
            name = f'colortex{slots[key]}' if key in slots else 'sampler_'+key
            if name in cs:
                tex.use(i)
                cs[name].value = i
        if 'phaseLutTex' in cs:
            phase.use(6)
            cs['phaseLutTex'].value = 6
        if 'sunDirection' in cs:
            cs['sunDirection'].value = (np.cos(sun_angle),np.sin(sun_angle),0.)
        if 'shadowLightPosition' in cs:
            primary = np.array([np.cos(sun_angle),np.sin(sun_angle),0.])
            cs['shadowLightPosition'].value = tuple(100*(primary if primary[1]>=0 else -primary))
            cs['moonPosition'].value = tuple(-100*primary)
        if 'eyeAltitude' in cs:
            cs['eyeAltitude'].value = altitude
        for key in ('gbufferModelViewInverse','gbufferProjectionInverse'):
            if key in cs:
                cs[key].write(np.eye(4,dtype='f4'))
        if output:
            tex = textures[output]
            tex.bind_to_image(0)
            name = f'colorimg{slots[output]}' if output in slots else 'img_'+output
            cs[name].value = 0
            w,h = sizes[output]
            if slot == 'prepare1':
                cs.run(w//16,h//16)
            elif slot == 'prepare2':
                cs.run(w,h//2)
            else:
                cs.run((w+7)//8,(h+7)//8)
        else:
            cs.run()
        ctx.memory_barrier()
        assert ctx.error == 'GL_NO_ERROR'
        if not output:
            return np.frombuffer(frame.read(),'f4')
        a = np.frombuffer(tex.read(),'f2').reshape(h,w,4).astype(float)
        assert np.isfinite(a).all() and a.min()>=0, (slot,a.min(),a.max())
        return a

    T = dispatch('prepare1','transmit_lut')
    assert T.max() <= 1 and np.all(T[0,-1,:3]>T[0,0,:3])
    M = dispatch('prepare2','multiscat')
    assert M[:32].max()>0 and (M[32:].max()>0)==(density>0)
    sky = dispatch('prepare3','skyview')
    assert sky[:256].max()>1 and sky[256:].max()>1
    fog = dispatch('prepare4','froxel')
    assert fog[:,36:,:3].max() <= 1.001
    assert fog[:,:18,:3].max()>0 and fog[:,18:36,:3].max()>0
    direct = dispatch('prepare5')
    assert np.all(direct[:3]>0) and np.allclose(direct[4:7],direct[8:11])
    assert np.isfinite(direct).all() and np.all(direct[12:15]>0)
    twilight = dispatch('prepare3','skyview',sun_angle=np.radians(-2))
    assert twilight[256:,:,:3].max()>0
    night = dispatch('prepare5',sun_angle=np.radians(-2))
    assert np.allclose(night[4:7],-night[8:11]) and np.all(night[:3] < direct[:3])
    space = dispatch('deferred1','sky',altitude=100064.)
    assert space[:,:,:3].max()>0
    print('mine','4-band' if spectral else 'RGB',density, 'beam', direct[:3].round(4),
          'max sky', round(sky[:,:,:3].max(),3))
    for obj in [*programs.values(),*textures.values(),phase,frame]:
        obj.release()


if __name__ == '__main__':
    ctx = gl.create_standalone_context(require=460)
    print(ctx.info['GL_RENDERER'])
    with TemporaryDirectory() as tmp:
        root = Path(tmp)/'shaders'
        build.build(root)
        for spectral in (False,True):
            for density in (.5,1.,2.,4.):
                run(root,ctx,spectral,density)
        run(root,ctx,False,0.)
