"""Build in isolation, expand Iris includes and check every entry with glslang."""
import concurrent.futures
import json
from pathlib import Path
import re
from struct import unpack
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build

STAGES = dict(vsh='vert', fsh='frag', csh='comp', gsh='geom')


def check_shader_structure(root, entries):
    """Only generated world0 wrappers may import program entry points."""
    programs = set()
    referenced = set()
    include = re.compile(r'^[ \t]*#[ \t]*include[ \t]+"?([^"\s]+)', re.M)
    graphics = {'shadow', 'final', 'dh_terrain', *(f'gbuffers_{v}' for v in build.GBUFFER_VARIANTS)}
    expected = {f'{name}.{ext}' for name in graphics for ext in ('vsh', 'fsh')}
    expected.update(f'{slot}.csh' for slot in build.COMPUTE)
    ghosts = 4 + 2 * build.BLOOM_LEVELS - 1
    expected.update(f'composite{i}.csh' for i in range(4, ghosts))
    expected.update(f'composite{ghosts}.{ext}' for ext in ('vsh', 'gsh', 'fsh'))
    actual = {p.name for p in entries}
    if actual != expected:
        raise ValueError(f'Missing entries: {sorted(expected-actual)}, unexpected: {sorted(actual-expected)}')

    slots = build.RENDER_TARGETS.keys() | {15}
    for path in entries:
        source = path.read_text('utf8')
        refs = include.findall(source)
        if len(refs) != 1:
            raise ValueError(f'{path.name}: expected exactly one program include')
        ref = refs[0]
        family = re.match(r'[a-z]+', path.stem)[0]
        if not ref.startswith(f'/program/{family}/') or ref.endswith('_cs.glsl') != (path.suffix == '.csh'):
            raise ValueError(f'{path.name}: unexpected stage or entry path {ref}')
        referenced.add(ref[1:])
        check_slots(path.name, source, slots)

    for path in root.rglob('*.glsl'):
        rel = path.relative_to(root)
        if rel.parts[0] not in ('program', 'lib') and len(rel.parts) != 1:
            continue
        if not re.fullmatch(r'[a-z][a-z0-9_]*(?:/[a-z][a-z0-9_]*)*\.glsl', rel.as_posix()):
            raise ValueError(f'{rel}: use lower_snake_case paths')
        # Ignore sample snippets, Iris directives and personal notes in comments.
        source = path.read_text('utf8')
        code = re.sub(r'//[^\n]*|/\*.*?\*/', ' ', source, flags=re.S)
        # Iris parses clear colors before GLSL and indexes four literal components.
        for name, args in re.findall(r'const\s+vec4\s+(\w+ClearColor)\s*=\s*vec4\s*\(([^;]*)\)\s*;', source):
            if len(args.split(',')) != 4:
                raise ValueError(f'{rel}: Iris requires four explicit components for {name}')
        check_slots(rel, code, slots)
        for targets in re.findall(r'/\*\s*RENDERTARGETS:\s*(.*?)\*/', source):
            outputs = [int(i) for i in targets.split(',')]
            if len(set(outputs)) != len(outputs) or not slots.issuperset(outputs):
                raise ValueError(f'{rel}: invalid RENDERTARGETS {targets}')
        main = re.search(r'\bvoid\s+main\s*\(\s*(?:void\s*)?\)\s*\{', code)
        if rel.parts[0] == 'program':
            if not main:
                raise ValueError(f'{rel}: missing main(), move library code to lib/')
            programs.add(rel.as_posix())
        elif main:
            raise ValueError(f'{rel}: main() belongs in program/')
        for ref in include.findall(code):
            target = root/ref[1:] if ref.startswith('/') else path.parent/ref
            if target.resolve().is_relative_to((root/'program').resolve()):
                raise ValueError(f'{rel}: cannot include {ref}, extract shared code to lib/')
    if programs != referenced:
        raise ValueError(f'Unmapped programs: {sorted(programs-referenced)}, '
                         f'missing sources: {sorted(referenced-programs)}')


def expand(root, path):
    def replace(match):
        ref = match[1]
        return expand(root, root/ref[1:] if ref.startswith('/') else path.parent/ref)
    return re.sub(r'^\s*#include\s+"?([^"\s]+)"?', replace, path.read_text('utf8'), flags=re.M)


def validate(job):
    stage, text, label = job
    p = subprocess.run(['glslangValidator','--stdin','-S',stage,'-l','-q'],input=text,
                       capture_output=True,encoding='utf8',errors='replace')
    if p.returncode:
        raise RuntimeError(label+'\n'+p.stdout+p.stderr)
    return p.stdout


def check_lighting(reflection, props):
    # Compare both linked interfaces to the allocator, including array stride.
    size = int(re.search(r'^bufferObject\.1\s*=\s*(\d+)',props,re.M)[1])
    assert size == (3+9+4+2+2+1+2+9)*16
    for label in ('setup1.csh','prepare1.csh','prepare2.csh','prepare5.csh','prepare5.csh no TAA'):
        for field, offset in [('lutMedium',336), ('lutUpdate',352)]:
            assert f'FrameBlock.{field}: offset {offset},' in reflection[label], label
    for label, info in reflection.items():
        if label.startswith(('prepare5.csh','deferred2.csh')):
            assert re.search(rf'^FrameBlock: .*size {size}, .*binding 1,',info,re.M), label
            assert re.search(r'^FrameBlock\.skySH: offset 48, .*size 9, .*arrayStride 16,',info,re.M), label
    options = (build.SOURCE / 'options.glsl').read_text('utf8')
    for label in ('prepare5.csh', 'deferred2.csh'):
        if not re.search(r'^#define SKY_CIRCUMSOLAR_SH\b', options, re.M):
            assert 'FrameBlock.circumsolarSH:' not in reflection[label], label
            continue
        assert re.search(r'^FrameBlock\.circumsolarSH: offset 368, .*size 9, .*arrayStride 16,', reflection[label], re.M), label
    for slot, producer, consumer in (
        (16,'prepare4_a','prepare5'),
        (17,'prepare4_a','deferred2'), (5,'composite4','composite5'),
        (5,'composite_a','composite1'), (18,'composite_a','composite1'),
        (19,'deferred1','deferred2'), (21,'prepare4','deferred2'),
    ):
        assert f'colorimg{slot}:' in reflection[producer+'.csh']
        assert f'colortex{slot}:' in reflection[consumer+'.csh']
    # Check that the outputs are live and the matching sampler is bound downstream.
    assert 'img_skyview:' in reflection['prepare3.csh']
    for consumer in ('prepare4_a', 'composite_a', 'deferred2'):
        assert 'sampler_skyview:' in reflection[consumer + '.csh']
    assert re.search(r'^image\.img_env_brdf\s*=\s*sampler_env_brdf ', props, re.M)
    for suffix in ('', ' indirect'):
        setup = reflection['setup2.csh' + suffix]
        prefilter = reflection['prepare8.csh' + suffix]
        assert ('img_env_brdf:' in setup) == bool(suffix)
        for binding in ('colorimg16:', 'colortex16:'):
            assert (binding in prefilter) == bool(suffix)
        for direct in ('', ' direct'):
            label = 'deferred2.csh' + direct + suffix
            for binding in ('sampler_env_brdf:', 'colortex16:'):
                assert (binding in reflection[label]) == bool(suffix), label


def check_clouds(reflection,props):
    for name in ('prepare4_a.csh','prepare5.csh','prepare8.csh','composite_a.csh',
                 'deferred2.csh','gbuffers_water.fsh'):
        clear = reflection[name+' clear']
        assert not re.search(r'color(?:tex|img)17:', clear), name
        assert ('colorimg16:' in clear) == (name == 'prepare8.csh'), name
        if name != 'deferred2.csh':
            assert 'colortex16:' not in clear, name
        assert 'cloudCoverageTex:' not in clear, name
        if name in ('prepare5.csh','prepare8.csh','gbuffers_water.fsh'):
            cloudy = reflection['prepare8.csh indirect' if name == 'prepare8.csh' else name]
            assert 'sampler_skyview:' in clear and 'colortex16:' in cloudy
    assert 'image.img_skyview = sampler_skyview rgba rgba16f half_float false false 512 512' in props
    assert 'size.buffer.colortex19 = 0.25 0.25' in props
    assert 'size.buffer.colortex16 = 144 480' in props
    assert not re.search(r'^size.buffer.colortex(?:4|22) =', props, re.M)
    assert 'bufferObject.3 = 1024' in props
    for stage in ('composite2.csh', 'composite3.csh'):
        assert re.search(r'^MeteringBlock: .*size 1024, .*binding 3,', reflection[stage], re.M)
    for mask in range(16):
        assert ('colorimg15:' in reflection[f'deferred2.csh vertex{mask}']) == bool(mask & 7)
        assert ('outVertexLight:' in reflection[f'gbuffers_terrain.fsh vertex{mask}']) == bool(mask & 7)
    # The shadow dispatch also covers two square environment tiles.
    sizes = [re.search(rf'^size\.buffer\.colortex{k} = (.+)$',props,re.M)[1].split()
             for k in (16,17)]
    width, height = map(int, sizes[0])
    sea, camera = 104, 136
    assert width >= max(camera, 2 * 72) and height >= sea + camera + 2 * (48 + 72)
    w,h = map(int,sizes[1])
    assert 0 < sea <= camera and sea % 8 == camera % 8 == 0
    assert sea*sea + camera*camera <= w*h


def check_temporal(root, reflection, props):
    sampling = (root/'lib/utility/sampling.glsl').read_text('utf8')
    digits = sampling.split('digits[8] =',1)[1].split(';',1)[0]
    points = re.findall(r'vec2\((\d+),(\d+)\)',digits)
    assert list(zip(*points)) == [tuple('8 4 12 2 10 6 14 1'.split()),tuple('36147258')]
    assert 'img_velocity:' in reflection['composite.csh']
    assert 'img_velocity:' not in reflection['composite.csh no TAA']
    assert 'colorimg5:' in reflection['deferred.csh']
    assert 'colortex5:' in reflection['deferred1_a.csh']
    for name in ('deferred.csh','deferred1_a.csh','deferred2.csh'):
        assert 'gtao_' not in reflection[name+' no TAA']
        assert 'colorimg5:' not in reflection[name+' no TAA']
    for slot in ('even','odd'):
        assert f'img_gtao_{slot}:' in reflection['deferred1_a.csh']
        assert f'gtao_{slot}:' in reflection['deferred2.csh']
        assert f'image.img_taa_{slot} = sampler_taa_{slot} rgba rgba16f half_float false true 1.0 1.0' in props
        assert f'img_taa_{slot}:' in reflection['composite.csh']
        resolve = reflection['composite1.csh']
        assert f'sampler_taa_{slot}:' in resolve
        assert f'img_volume_{slot}:' in resolve and f'img_guide_{slot}:' in resolve
    for label in ('composite2.csh','composite4.csh','final.fsh'):
        assert 'colortex3:' in reflection[label]
        assert 'colortex3:' in reflection[label+' no TAA']

    for field,offset in [('previousViewFromView',192),('historyState',256),('temporal',272)]:
        for label in ('prepare5.csh','composite.csh'):
            assert f'FrameBlock.{field}: offset {offset},' in reflection[label], label
    for field,offset in [('moonDirection',288),('solarProjection',304)]:
        assert f'FrameBlock.{field}: offset {offset},' in reflection['prepare5.csh']
    assert 'FrameBlock.historyState:' in reflection['setup1.csh']
    assert 'FrameBlock.temporal:' in reflection['gbuffers_terrain.vsh']
    assert 'FrameBlock.temporal:' in reflection['deferred2.csh']
    assert 'colortex3:' in reflection['composite.csh']
    assert 'colortex3:' not in reflection['composite.csh no TAA']
    assert 'separateEntityDraws = true' in props
    for program in ('water', 'entities_translucent', 'block_translucent', 'hand_water'):
        assert f'blend.gbuffers_{program} = SRC_ALPHA ONE_MINUS_SRC_ALPHA ZERO ZERO' in props
    for label,info in reflection.items():
        if ' no TAA' in label:
            assert 'img_taa_' not in info and 'sampler_taa_' not in info, label
            if label.startswith(('setup1.csh', 'prepare5.csh')):
                assert 'FrameBlock.historyState:' in info, label
                continue
            for marker in ('FrameBlock.temporal:',
                           'FrameBlock.historyState:', 'FrameBlock.previousViewFromView:'):
                assert marker not in info, (label,marker)


def vertex_variants(source):
    flags = ['VERTEX_LIGHT_TRANSMISSION','VERTEX_VIEW_TRANSMISSION',
             'VERTEX_SKY_DIFFUSE','VERTEX_ENV_HEIGHT']
    for mask in range(16):
        text = source
        for i,flag in enumerate(flags):
            prefix = '' if mask & (1 << i) else '//'
            text = re.sub(r'^(?://)?#define '+flag+r'\b',prefix+'#define '+flag,text,flags=re.M)
        yield f'vertex{mask}',text
    yield 'vertex clear',text.replace('#define CLOUD_PROTOTYPE','')
    yield 'vertex spectral',text.replace('//#define ATM_SPECTRAL','#define ATM_SPECTRAL')


def terrain_variants(source):
    yield 'no TAA', source.replace('#define TAA_ENABLED', '')
    yield 'dry', source.replace('#define RAIN_WETNESS', '')
    yield 'still', source.replace('#define RAIN_RIPPLES', '')


def check_materials(root, reflection, props):
    # Keep the hand-authored mapping out of the builder. Detect mismatched
    # IDs, duplicate selectors and a grass rule which also matches snow.
    source = (root/'lib/materials/vanilla.glsl').read_text('utf8')
    ids = {name: int(n) for name,n in re.findall(r'const int MAT_(\w+) = (\d+);',source)}
    assert ids.pop('TERRAIN') == 0 and ids.pop('OTHER') == 255
    assert len(set(ids.values())) == len(ids) and all(0 < i < 255 for i in ids.values())
    blocks = (root/'block.properties').read_text('utf8')
    groups = re.findall(r'^block\.(\d+)\s*=\s*(.+)$',blocks,re.M)
    assert sorted(int(i) for i,_ in groups) == sorted(ids.values())
    names = [b.removeprefix('minecraft:') for _,row in groups for b in row.split()]
    assert len(names) == len(set(names))
    assert dict(groups)[str(ids['GRASS'])].split() == ['minecraft:grass_block:snowy=false']

    assert 'customTexture.rainRipplesTex = textures/rain_ripples_n.png' in props
    rain = (root/'lib/materials/rain.glsl').read_text('utf8')
    grid = int(re.search(r'const int RIPPLE_GRID = (\d+);',rain)[1])
    atlas = root/'textures/rain_ripples_n.png'
    with atlas.open('rb') as f:
        header = f.read(26)
    assert header[:8] == b'\x89PNG\r\n\x1a\n' and grid == 8
    assert unpack('>IIBB',header[16:]) == (128 * grid,128 * grid,8,2)
    meta = json.loads(atlas.with_suffix('.png.mcmeta').read_text('utf8'))['texture']
    assert meta['blur'] and meta['clamp']

    assert 'mc_Entity:' in reflection['gbuffers_terrain.vsh']
    for label,info in reflection.items():
        rain = label.startswith('gbuffers_terrain.fsh') and ' dry' not in label
        if label.startswith('gbuffers_') or label.startswith('deferred2.'):
            assert ('rainRipplesTex:' in info) == (rain and ' still' not in label), label
            assert ('wetness:' in info) == rain, label
        if rain:
            assert 'biome_precipitation:' in info and 'noisetex:' in info, label
            assert 'cameraPositionInt:' in info and 'cameraPositionFract:' in info, label


def shadow_variants(source):
    # Compile all three independent switches and the unsupported hardware case.
    for mode in ('software','hardware','fallback'):
        for pcss in (False,True):
            for contact in (False,True):
                text = source
                if mode == 'hardware':
                    text = text.replace('#version 460 compatibility',
                                        '#version 460 compatibility\n#define IRIS_FEATURE_SEPARATE_HARDWARE_SAMPLERS')
                for option, enabled in (('SHADOW_HARDWARE_PCF',mode != 'software'),
                                        ('SHADOW_PCSS',pcss),('SHADOW_CONTACT',contact)):
                    # Set both states independently of the pack's current defaults.
                    directive = ('#define ' if enabled else '//#define ') + option
                    text = re.sub(rf'^(?://)?#define {option}\b', directive, text, flags=re.M)
                yield ('comp',text,f'deferred2.csh {mode} pcss={int(pcss)} contact={int(contact)}')


def check_rsm(reflection, props):
    assert 'customTexture.stbnTex = textures/stbn.dat TEXTURE_2D RG8 1024 1024 RG UNSIGNED_BYTE' in props
    assert 'stbnTex:' in reflection['staticRSM deferred1_c.csh']
    assert 'colorimg2:' in reflection['deferred1_c.csh']
    assert 'colorimg2:' not in reflection['deferred1_c.csh dry']
    assert 'bufferObject.4 = 917504' in props
    assert 'bufferObject.5 = 262144' in props
    for stage in ('setup3.csh', 'deferred_a.csh', 'deferred1_c.csh'):
        assert re.search(r'^GIProbeBlock: .*size 262144, .*binding 5,', reflection[stage], re.M), stage
        for variant in ('noRSM ', 'nearOnly '):
            assert 'GIProbeBlock:' not in reflection[variant + stage]
    for stage in ('begin.csh', 'shadow.vsh', 'deferred1_b.csh', 'deferred1_c.csh'):
        assert re.search(r'^GIVisibilityBlock: .*size 917504, .*binding 4,', reflection[stage], re.M), stage
        assert 'GIVisibilityBlock:' not in reflection['noRSM ' + stage]
    assert 'at_midBlock:' in reflection['shadow.vsh']
    assert 'colorimg25:' in reflection['prepare3.csh']
    assert 'colortex25:' in reflection['prepare5.csh']
    assert 'colortex25:' not in reflection['noRSM prepare5.csh']
    assert 'colorimg25:' not in reflection['noRSM prepare3.csh']
    for name in ('shadowcolor0', 'shadowcolor1', 'shadowtex1', 'colorimg5', 'stbnTex'):
        assert name + ':' in reflection['deferred1_c.csh'], name
        assert name + ':' not in reflection['noRSM deferred1_c.csh'], name
    for label, resources in (
        ('deferred1_c.csh', ('colortex26', 'colorimg27')),
        ('deferred1_d.csh', ('colortex5', 'colortex27', 'colorimg26')),
        ('deferred2.csh', ('colortex26',)),
    ):
        for resource in resources:
            assert resource + ':' in reflection[label], label
            assert resource + ':' not in reflection['noRSM ' + label], label
    for prefix in ('', 'independentRSM ', 'spatialRSM ', 'staticRSM ', 'noRSM '):
        temporal = prefix in ('', 'independentRSM ')
        for stage, bindings in (('deferred1_c.csh', ('colortex28:', 'colorimg27:', 'gbufferPreviousProjection:')),
                                ('deferred1_d.csh', ('colortex27:', 'colorimg28:'))):
            for binding in bindings:
                assert (binding in reflection[prefix + stage]) == temporal, (prefix, stage, binding)
    assert 'FrameBlock.previousViewFromView:' in reflection['independentRSM prepare5.csh']
    assert 'FrameBlock.previousViewFromView:' not in reflection['staticRSM prepare5.csh']
    for slot in (5, 26, 27, 28):
        assert f'size.buffer.colortex{slot} = 0.5 0.5' in props


def check_shadows(reflection):
    for field in ('moonPosition','shadowLightPosition'):
        assert field+':' in reflection['prepare5.csh'], field
    for label, info in reflection.items():
        if not label.startswith('deferred2.csh'):
            continue
        if ' clear' in label:
            assert 'colortex17:' not in info, label
        assert len(re.findall(r'type (?:8b5e|8b62),',info)) <= 16, label
        assert 'shadowcolor0:' not in info and 'shadowtex0:' not in info
        assert 'FrameBlock.directDirection:' in info and 'FrameBlock.directIrradiance:' in info
        hardware = ' hardware ' in label
        assert ('shadowtex1HW:' in info) == hardware, label
        assert ('shadowtex1:' in info) == (not hardware or 'pcss=1' in label), label
        assert ('gbufferProjection:' in info) == ('contact=1' in label), label


def check_dispatch(root, props):
    # Iris reads literal group counts. Verify the interleaved and paired layouts.
    images = dict(re.findall(r'^image\.(\w+)\s*=\s*(.+)$',props,re.M))
    kernels = [p.read_text('utf8') for p in (root/'program').rglob('*_cs.glsl')]
    for name, declaration in images.items():
        _, _, internal, _, _, relative, x, y = declaration.split()
        if name == 'img_water_depth':
            assert 'recordWaterSurface(' in (root/'program/shadow/shadow.glsl').read_text('utf8')
            continue
        if relative == 'true':
            continue
        writers = [s for s in kernels if re.search(r'image2D\s+'+name+r'\s*;',s)]
        assert len(writers) == 1, name
        source = writers[0]
        assert f'layout({internal})' in source, name
        groups = re.search(r'workGroups\s*=\s*ivec3\((\d+),\s*(\d+),\s*1\)',source)
        if name in ('img_transmit_lut', 'img_multiscat'):
            assert declaration.split()[4:6] == ['false','false'], name
            gx,gy = int(groups[1]),int(groups[2])
            if name == 'img_transmit_lut':
                assert 'local_size_x = 8, local_size_y = 8' in source
                assert (gx*16,gy*16) == (int(x),int(y))
            else:
                assert 'local_size_x = 32, local_size_y = 1' in source
                assert (gx,gy*2) == (int(x),int(y))
            continue
        assert groups and (int(groups[1])*8,int(groups[2])*8) == (int(x),int(y)), name

    shadow = next(k for k in kernels if 'imageStore(colorimg17,' in k)
    assert 'ivec3(24,24,1)' in shadow and 'size.buffer.colortex17 = 192 192' in props

    # The Froxel dispatch covers a single unpadded tile; it writes all slices.
    atlas = (root/'lib/atmosphere/aerial.glsl').read_text('utf8')
    writer = (root/'program/prepare/froxel_cs.glsl').read_text('utf8')
    cols = int(re.search(r'FROXEL_COLUMNS\s*=\s*(\d+)',atlas)[1])
    rows = int(re.search(r'#define FROXEL_SLICES\s+(\d+)',atlas)[1])
    w,h = map(float,re.search(r'^size\.buffer\.colortex21 = (.+)$',props,re.M)[1].split())
    x,y = re.search(r'workGroupsRender\s*=\s*vec2\(([\d.]+),\s*([\d.]+)\)',writer).groups()
    assert float(x) >= w/cols and float(y) >= h/rows


def dh_variants(path, text):
    # Stand in for the declarations injected by Iris, never shipped with the pack.
    if path.stem not in ('dh_terrain','deferred2','composite2_a'):
        return
    header, body = text.split('\n',1)
    prefix = header+'\n#define DISTANT_HORIZONS\n'
    if path.name == 'dh_terrain.vsh':
        ids = 'UNKNOWN LEAVES STONE WOOD METAL DIRT LAVA DEEPSLATE SNOW SAND TERRACOTTA NETHER_STONE WATER GRASS AIR ILLUMINATED'
        prefix += ''.join(f'#define DH_BLOCK_{name} {i}\n' for i,name in enumerate(ids.split()))
        prefix += 'in int dhMaterialId;\n'
    yield 'DH', prefix+body
    if path.stem == 'dh_terrain':
        prefix += '#define DISTANT_HORIZONS_TEXTURES\n'
        if path.suffix == '.fsh':
            prefix += 'bool dh_hasTexture(){return true;}\nvec4 dh_sampleTexture(){return vec4(1);}\n'
        yield 'DH textured', prefix+body
    elif path.stem == 'deferred2':
        yield 'DH vertex', prefix+list(vertex_variants(body))[15][1]
        yield 'DH clear', prefix+body.replace('#define CLOUD_PROTOTYPE','').replace('#define TAA_ENABLED','')


def transparency_variants(path, source):
    if path.stem in ('gbuffers_water', 'deferred2'):
        yield 'noCaustics', source.replace('#define WATER_CAUSTICS', '')
        yield 'noScatter', source.replace('#define WATER_SCATTERING 0.045', '#define WATER_SCATTERING 0.0')
    if path.stem == 'gbuffers_water':
        yield 'noSSR', source.replace('#define WATER_SSR', '')
    if path.stem in ('gbuffers_water', 'gbuffers_hand_water', 'gbuffers_entities_translucent',
                     'gbuffers_block_translucent', 'deferred2', 'final'):
        for mode in (1, 2):
            text = source.replace('#define TRANSPARENCY_VIEW 0', f'#define TRANSPARENCY_VIEW {mode}')
            yield f'probe{mode}', text
            if path.stem == 'final':
                yield f'probe{mode}_noTAA', text.replace('#define TAA_ENABLED', '')


def link_graphics(root, entries):
    # Individual stage compilation does not catch mismatched varyings.
    groups = {}
    for path in entries:
        if path.suffix == '.csh':
            continue
        source = expand(root,path)
        variants = [('',source)]
        variants.extend(transparency_variants(path, source))
        variants.extend(dh_variants(path,source))
        if path.stem == 'gbuffers_terrain':
            variants.extend(terrain_variants(source))
            variants.extend(vertex_variants(source))
        if path.stem == 'gbuffers_water':
            variants.extend(list(vertex_variants(source))[-3:])
        for suffix,text in variants:
            name = path.stem + suffix
            out = root.parent / (name + '.' + STAGES[path.suffix[1:]])
            out.write_text(text,encoding='utf8')
            groups.setdefault(name,[]).append(str(out))
    for name, paths in groups.items():
        p = subprocess.run(['glslangValidator','-l',*paths],capture_output=True,
                           encoding='utf8',errors='replace')
        if p.returncode:
            raise RuntimeError(name+'\n'+p.stdout+p.stderr)
    return len(groups)


def check_slots(path, source, slots):
    for number in re.findall(r'\bcolor(?:tex|img)(\d+)\b', source):
        if int(number) not in slots:
            raise ValueError(f'{path}: unmapped color buffer {number}')


def check_pack_layout(root):
    entries = sorted((root/'world0').iterdir())
    check_shader_structure(root, entries)
    targets = build.RENDER_TARGETS
    if 15 in targets or not set(targets) <= set(range(32)):
        raise ValueError('Only C0–C31 are available, with C15 reserved for vertex lighting')
    props = (root/'shaders.properties').read_text('utf8')
    formats = (root/'lib/rt_formats.glsl').read_text('utf8')
    actual = re.findall(r'const int colortex(\d+)Format\s*=\s*(\w+);', formats)
    expected = [(str(i), rt.fmt) for i, rt in targets.items()] + [('15', 'RGBA32UI')]
    if sorted(actual) != sorted(expected):
        raise ValueError(f'Unexpected color buffer formats: {actual}')
    sizes = re.findall(r'^size\.buffer\.colortex(\d+)\s*=\s*(.+)$', props, re.M)
    if sorted(sizes) != sorted((str(i), rt.size) for i, rt in targets.items()):
        raise ValueError(f'Unexpected color buffer sizes: {sizes}')

    # All current optional image groups can be enabled together.
    images = re.findall(r'^image\.(\w+)\s*=\s*(\w+)', props, re.M)
    if len(images) > 16:
        raise ValueError(f'Iris allows 16 custom images, found {len(images)}')
    names = [rt.name for rt in targets.values()]
    names.extend(re.findall(r'^customTexture\.(\w+)', props, re.M))
    names.extend(name for pair in images for name in pair)
    if len(names) != len(set(names)):
        raise ValueError(f'Duplicate resources: {sorted({n for n in names if names.count(n) > 1})}')
    return entries, len(images)


def compile_programs():
    """Compile only the default generated Iris stages in a temporary pack."""
    with TemporaryDirectory() as temp:
        root = Path(temp)/'shaders'
        build.build(root)
        entries, count = check_pack_layout(root)
        jobs = [(STAGES[p.suffix[1:]], expand(root, p), p.name) for p in entries]
        with concurrent.futures.ThreadPoolExecutor(6) as pool:
            for _ in pool.map(validate, jobs):
                pass
        print(f'{len(entries)} default program stages compiled, {count}/16 custom images')


def main():
    meta = json.loads((build.SOURCE/'textures/projects/stars/star_metadata.json').read_text())
    assert meta['num_stars']==meta['texture_size']**2==512**2
    with TemporaryDirectory() as temp:
        root=Path(temp)/'shaders'
        build.build(root)
        entries, _ = check_pack_layout(root)
        for name,stride in [('direction',8),('color',4)]:
            assert (root/f'textures/star_{name}.dat').stat().st_size==stride*512**2
        assert (root/'textures/phase_lut.dat').stat().st_size == 1024*4*2
        assert (root/'textures/sunset_hue.dat').stat().st_size == 256*2
        assert (root/'textures/stbn.dat').stat().st_size == 1024*1024*2
        jobs=[]
        for path in entries:
            text=expand(root,path)
            stage=STAGES[path.suffix[1:]]
            for variant, shader in (*transparency_variants(path, text), *dh_variants(path, text)):
                jobs.append((stage, shader, variant+' '+path.name))
            assert '{{' not in text
            jobs.append((stage,text,path.name))
            if path.name in ('setup3.csh', 'deferred_a.csh', 'deferred1_c.csh'):
                jobs.append((stage, text.replace('#define RSM_FAR', ''), 'nearOnly ' + path.name))
            if path.name in ('setup3.csh', 'deferred_a.csh', 'begin.csh', 'shadow.vsh', 'shadow.fsh', 'prepare3.csh', 'prepare5.csh',
                             'deferred1_b.csh', 'deferred1_c.csh', 'deferred1_d.csh', 'deferred2.csh'):
                jobs.append((stage, text.replace('#define RSM_GI', ''), 'noRSM ' + path.name))
            if path.name in ('setup1.csh', 'prepare5.csh', 'deferred1_c.csh', 'deferred1_d.csh', 'deferred2.csh'):
                spatial = text.replace('#define RSM_TEMPORAL', '')
                jobs.append((stage, spatial, 'spatialRSM ' + path.name))
                jobs.append((stage, spatial.replace('#define TAA_ENABLED', '').replace('#define CLOUD_PROTOTYPE', ''),
                             'staticRSM ' + path.name))
                jobs.append((stage, text.replace('#define TAA_ENABLED', ''), 'independentRSM ' + path.name))
            if path.name in ('gbuffers_water.fsh', 'gbuffers_entities_translucent.fsh', 'deferred2.csh'):
                per_pixel = text.replace('//#define ATM_PER_PIXEL_VIEW', '#define ATM_PER_PIXEL_VIEW')
                per_pixel = per_pixel.replace('//#define ATM_PER_PIXEL_LIGHT', '#define ATM_PER_PIXEL_LIGHT')
                jobs.append((stage, per_pixel, 'perPixel ' + path.name))
            if path.name in ('setup2.csh', 'prepare8.csh', 'deferred2.csh'):
                indirect = text.replace('//#define LIGHTING_INDIRECT_SPECULAR', '#define LIGHTING_INDIRECT_SPECULAR')
                jobs.append((stage, indirect, path.name + ' indirect'))
                if path.name == 'deferred2.csh':
                    for source, suffix in ((text, ''), (indirect, ' indirect')):
                        direct = source.replace('//#define LIGHTING_DIRECT_SPECULAR', '#define LIGHTING_DIRECT_SPECULAR')
                        assert direct != source
                        jobs.append((stage, direct, path.name + ' direct' + suffix))
                # Keep the existing cloud, shadow and vertex variants at full binding pressure.
                text = indirect
            if path.name in ('prepare1.csh','prepare2.csh','prepare5.csh'):
                dynamic = re.sub(r'^#define AEROSOL_DENSITY_MULT .*$', 'uniform float AEROSOL_DENSITY_MULT;', text, flags=re.M)
                jobs.append((stage,dynamic,path.name+' dynamic aerosol'))
            if path.name == 'prepare2.csh':
                jobs.append((stage,text.replace('#define ATM_MULTISCATTERING',''),path.name+' single scattering'))
            if path.name in ('prepare4_a.csh','prepare5.csh','composite_a.csh','composite1.csh'):
                game = text.replace('//#define CLOUD_GAME_TIME','#define CLOUD_GAME_TIME')
                jobs.append((stage,game,path.name+' game clock'))
                jobs.append((stage,game.replace('#define TAA_ENABLED',''),path.name+' game clock no TAA'))
            if path.name == 'composite_a.csh':
                fog = re.sub(r'^#define VOLUME_FOG_STEPS \d+', '#define VOLUME_FOG_STEPS 6', text, flags=re.M)
                fog = fog.replace('//#define VOLUME_HEIGHT_FOG', '#define VOLUME_HEIGHT_FOG')
                jobs.append((stage,fog,'volume with fog'))
                jobs.append((stage,fog.replace('#define VOLUME_FOG_STEPS 6','#define VOLUME_FOG_STEPS 0'),'volume without shafts'))
                jobs.append((stage,fog.replace('#define VOLUME_HEIGHT_FOG\n',''),'volume without fog'))
            if '#ifdef CLOUD_PROTOTYPE' in text:
                clear = text.replace('#define CLOUD_PROTOTYPE','')
                jobs.append((stage,clear,path.name+' clear'))
                spectral = clear.replace('//#define ATM_SPECTRAL','#define ATM_SPECTRAL')
                jobs.append((stage,spectral,path.name+' clear spectral'))
            if path.stem in ('gbuffers_terrain','gbuffers_water','deferred2'):
                for variant,shader in vertex_variants(text):
                    jobs.append((stage,shader,path.name+' '+variant))
            if path.stem == 'gbuffers_terrain':
                for suffix,source in terrain_variants(text):
                    jobs.append((stage,source,path.name+' '+suffix))
            elif path.name in ('prepare5.csh','setup1.csh','deferred.csh','deferred1_a.csh','deferred2.csh','composite.csh','composite_a.csh','composite1.csh',
                               'composite2.csh','composite4.csh','final.fsh'):
                off = text.replace('#define TAA_ENABLED','')
                jobs.append((stage,off,path.name+' no TAA'))
                if path.name == 'deferred2.csh':
                    contact = off.replace('//#define SHADOW_CONTACT','#define SHADOW_CONTACT')
                    jobs.append((stage,contact,path.name+' no TAA contact=1'))
            if path.name in ('setup1.csh', 'composite2.csh', 'composite3.csh'):
                manual = text.replace('#define EXPOSURE_ADAPT_STRENGTH 0.5',
                                      '#define EXPOSURE_ADAPT_STRENGTH 0.0')
                jobs.append((stage, manual.replace('#define EXPOSURE_EV 0.0',
                                                   '#define EXPOSURE_EV -2.0'), path.name+' manual'))
            if path.name == 'final.fsh':
                jobs.append((stage,text.replace('//#define DEBUG_VIEW','#define DEBUG_VIEW'),path.name+' debug'))
            if path.name in ('deferred1_c.csh', 'deferred2.csh'):
                jobs.append((stage,text.replace('#define RAIN_WETNESS',''),path.name+' dry'))
            if path.name == 'deferred2.csh':
                # Direct beam and finite view extinction are independent.
                for light in (False,True):
                    for view in (False,True):
                        source = text
                        if not light:
                            source = source.replace('#define ATM_PER_PIXEL_LIGHT','')
                        if view:
                            source = source.replace('//#define ATM_PER_PIXEL_VIEW','#define ATM_PER_PIXEL_VIEW')
                        label = f'{path.name} light={int(light)} view={int(view)}'
                        jobs.append((stage,source,label))
                        spectral = source.replace('//#define ATM_SPECTRAL','#define ATM_SPECTRAL')
                        jobs.append((stage,spectral,label+' spectral'))
                jobs.extend(shadow_variants(text))
                no_clouds = text.replace('#define CLOUD_PROTOTYPE','')
                for stage_name, source, label in shadow_variants(no_clouds):
                    jobs.append((stage_name,source,label+' clear'))
                jobs.append((stage,text.replace('#define RSM_GI', '').replace('//#define FAKE_GI_ENABLED','#define FAKE_GI_ENABLED'),path.name+' fake GI'))
                combined = text.replace('//#define ATM_SPECTRAL','#define ATM_SPECTRAL')
                jobs.append((stage,combined.replace('#define ATM_SKYVIEW',''),path.name+' spectral stars screen sky'))
            if '#define ATM_SPECTRAL' in text:
                rgb = text.replace('#define ATM_SPECTRAL','')
                jobs.append((stage,rgb,path.name+' RGB'))
            if 'correctSkyHue(' in text:
                jobs.append((stage,text.replace('#define ATM_SPECTRAL','').replace('#define ATM_HUE_1D',''),path.name+' no hue'))
            if '#if defined(ATM_SKYVIEW)' in text or '#ifdef ATM_SKYVIEW' in text:
                jobs.append((stage,text.replace('#define ATM_SKYVIEW',''),path.name+' screen sky'))
            for mode in ('1','2'):
                if 'ATM_TEST_MODEL ==' in text:
                    jobs.append((stage,text.replace('#define ATM_TEST_MODEL 0','#define ATM_TEST_MODEL '+mode),path.name+' reference '+mode))
        with concurrent.futures.ThreadPoolExecutor(6) as pool:
            reflection = dict(zip((job[2] for job in jobs),pool.map(validate,jobs)))
        props=(root/'shaders.properties').read_text()
        for label in ('deferred2.csh', 'gbuffers_water.fsh'):
            for resource in ('FrameBlock.moonDirection:', 'colortex24:'):
                assert resource in reflection[label], (label, resource)
            assert 'moonNormalTex:' not in reflection[label] and 'moonAlbedoTex:' not in reflection[label]
        for resource in ('moonNormalTex:', 'moonAlbedoTex:', 'colorimg24:'):
            assert resource in reflection['prepare9.csh'], resource
        assert 'colorimg24:' in reflection['composite2_a.csh']
        assert 'size.buffer.colortex24 = 1024 512' in props
        assert 'colortex24:' in reflection['composite23.gsh']
        for image in ('colorimg0:', 'colorimg2:'):
            assert image in reflection['deferred2.csh']
        for label in ('shadow.fsh','deferred2.csh','gbuffers_water.fsh','composite_a.csh'):
            assert 'img_water_depth:' in reflection[label], label
        # Water reads the immutable scene, never the blend destination.
        assert 'image.img_opaque = sampler_opaque rgba rgba16f half_float false true 1.0 1.0' in props
        assert 'img_opaque:' in reflection['deferred2.csh']
        assert 'size.buffer.colortex20 = 1.0 1.0' in props
        assert 'colorimg20:' in reflection['deferred2.csh']
        for stage in ('deferred2.csh', 'gbuffers_water.fsh'):
            assert 'causticShallowTex:' in reflection[stage]
            assert 'causticDeepTex:' in reflection[stage]
            assert 'causticShallowTex:' not in reflection['noCaustics '+stage]
            assert 'causticDeepTex:' not in reflection['noCaustics '+stage]
        assert 'colortex20:' in reflection['gbuffers_water.fsh']
        assert 'shadowtex1' not in reflection['gbuffers_water.fsh']
        assert 'mc_Entity:' in reflection['gbuffers_water.vsh']
        for label in ('gbuffers_water.fsh','noSSR gbuffers_water.fsh'):
            info = reflection[label]
            for resource in ('sampler_opaque:', 'colortex21:', 'isEyeInWater:', 'gtexture:'):
                assert resource in info, (label, resource)
            assert 'colortex3:' not in info
            assert ('gbufferProjection:' in info) == (not label.startswith('noSSR'))
        for mode in ('probe1','probe2'):
            assert 'sampler_opaque:' not in reflection[mode+' gbuffers_water.fsh']
        check_lighting(reflection,props)
        check_clouds(reflection,props)
        for label in ('prepare4_a.csh','composite_a.csh'):
            game = reflection[label+' game clock']
            assert 'worldTime:' in game and 'worldDay:' in game and 'frameTimeCounter:' not in game
        for label in ('prepare5.csh','composite1.csh'):
            assert 'FrameBlock.cloudClock: offset 320,' in reflection[label+' game clock']
        assert 'morningFogStrength:' in reflection['volume with fog']
        for label in ('volume without shafts', 'volume without fog', 'prepare4.csh', 'deferred2.csh', 'gbuffers_terrain.vsh'):
            assert 'morningFogStrength:' not in reflection[label], label
        check_temporal(root,reflection,props)
        check_materials(root,reflection,props)
        check_shadows(reflection)
        check_rsm(reflection, props)
        check_dispatch(root,props)
        linked = link_graphics(root,entries)
        print(len(entries),'entries,',len(jobs),'compilations passed,',linked,'graphics links,',
              'lighting interfaces OK,',len(build.RENDER_TARGETS),'mapped RTs (+ optional C15)')
        print(*re.findall(r'^(?:bufferObject|image)\..*',props,re.M),sep='\n')


if __name__ == '__main__':
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--programs', action='store_true', help='compile default program stages only')
    if parser.parse_args().programs:
        compile_programs()
    else:
        main()
