"""Build the Iris pack. Only shared resource values need template expansion."""
import re
import shutil
from pathlib import Path
from tempfile import TemporaryDirectory
from typing import NamedTuple

SOURCE = Path(__file__).resolve().parent / "shaders"
SHADERPACK = Path(
    "E:/Minecraft/.minecraft/versions/26.3-Fabric"
    "/shaderpacks/ShaderTest2/shaders/"
)


class RT(NamedTuple):
    name: str
    fmt: str  = "RGBA16F"
    size: str = "1.0 1.0"


# Ordered colortex bindings. Keep RENDERTARGETS, layout and size literals in sync.
# RT_SPECULAR and RT_VERTEX_LIGHT get slots when their producers land.
BLOOM_LEVELS = 10
RT_LIST = [
    RT("RT_ALBEDO", "RGBA8"),
    RT("RT_NORMAL", "RGBA8"),
    RT("RT_LIGHTMAP"),
    RT("RT_HDR"),
    RT("RT_LUM", "RG16F", "0.03125 0.03125"),
]
for level in range(1, BLOOM_LEVELS + 1):
    scale = f"{0.5 ** level:.24f}".rstrip("0")
    RT_LIST.append(RT(f"RT_BLOOM{level}", size=f"{scale} {scale}"))


GBUFFER_VARIANTS = [
    "basic", "line", "textured", "textured_lit", "skybasic", "skytextured",
    "clouds", "terrain", "damagedblock", "block", "beaconbeam",
    "entities", "armor_glint", "spidereyes", "hand",
    "weather", "water", "hand_water",
]

COMPUTE = {
    "setup1": "setup/exposure_init",
    "setup2": "setup/environment_brdf",
    "prepare1": "prepare/transmittance_lut",
    "prepare2": "prepare/multiscat",
    "prepare3": "prepare/skyview",
    "prepare4": "prepare/froxel",
    "prepare4_a": "prepare/cloud_environment",
    "prepare5": "prepare/frame_constants",
    "prepare6": "prepare/star_clear",
    "prepare7": "prepare/star_project",
    "prepare8": "prepare/sky_specular",
    "deferred1": "deferred/sky",
    "deferred1_a": "deferred/clouds",
    "deferred2": "deferred/lighting",
    "composite": "post/taa",
    "composite1": "post/exposure/measure",
    "composite2": "post/exposure/adapt",
}


def resource_values(properties):
    if len(RT_LIST) > 32:
        raise ValueError("Too many color buffers")
    values = {}
    formats, sizes = [], []
    for i, rt in enumerate(RT_LIST):
        key = rt.name
        values[key] = f"colortex{i}"
        values[key + "_IMG"] = f"colorimg{i}"
        values[key + "_SLOT"] = str(i)
        values[key + "_FORMAT"] = rt.fmt.lower()
        values[key + "_SIZE_X"], values[key + "_SIZE_Y"] = rt.size.split()
        formats.append(f"const int colortex{i}Format = {rt.fmt};")
        sizes.append(f"size.buffer.colortex{i} = {rt.size}")

    # Iris reads format directives inside comments. GLSL must not see them.
    values["GENERATED_RT_FORMATS"] = "\n".join(["/*", *formats, "*/"])
    values["GENERATED_RT_SIZES"] = "\n".join(sizes)

    # Absolute LUTs use 8x8 groups. Iris needs literal dispatch dimensions.
    for line in properties.splitlines():
        name, _, declaration = line.partition("=")
        if name.strip().startswith("image.img_"):
            key = name.strip().removeprefix("image.").upper()
            x, y = declaration.split()[-2:]
            values[key + "_SIZE_X"], values[key + "_SIZE_Y"] = x, y
            if x.isdigit() and y.isdigit():
                values[key + "_WORKGROUPS"] = f"ivec3({(int(x)+7)//8}, {(int(y)+7)//8}, 1)"
    return values


def copy_sources(out, values):
    def expand(text, path):
        result = re.sub(r"\{\{(\w+)\}\}", lambda m: values.get(m[1], m[0]), text)
        if match := re.search(r"\{\{.*", result):
            raise ValueError(f"{path}: unresolved template in {match[0]}")
        return result

    for src in SOURCE.rglob("*"):
        rel = src.relative_to(SOURCE)
        if rel.parts[0] == "world0" or rel.parts[:2] == ("textures", "projects"):
            continue
        if not src.is_file():
            continue
        dst = out / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        if src.suffix == ".glsl" or rel == Path("shaders.properties"):
            dst.write_text(expand(src.read_text("utf8"), rel), "utf8")
        else:
            shutil.copy2(src, dst)


def generate_entries(out, values):
    world = out / "world0"
    world.mkdir()
    extensions = {"frag": "fsh", "vert": "vsh", "geom": "gsh", "comp": "csh"}

    def emit(slot, source, stages, *defines):
        if not (out / "program" / source).is_file():
            raise FileNotFoundError(source)
        for stage in stages:
            lines = ["#version 460 compatibility", "", f"#define SHADER_{stage.upper()}"]
            lines.extend(f"#define {d}" for d in defines)
            lines.extend(["", f"#include /program/{source}"])
            (world / f"{slot}.{extensions[stage]}").write_text("\n".join(lines), "utf8")

    graphics = ("frag", "vert")
    for variant in GBUFFER_VARIANTS:
        source = f"gbuffers/{variant}.glsl"
        if not (out / "program" / source).is_file():
            source = "gbuffers/common.glsl"
        stages = (*graphics, "geom") if variant == "skybasic" else graphics
        emit(f"gbuffers_{variant}", source, stages, "GBUFFER_" + variant.upper())
    emit("shadow", "shadow/shadow.glsl", graphics)
    for slot, source in COMPUTE.items():
        emit(slot, source + "_cs.glsl", ("comp",))

    # Level zero is HDR. Downsample to the last level, then accumulate back to 1.
    chain = ["RT_HDR"] + [f"RT_BLOOM{i}" for i in range(1, BLOOM_LEVELS + 1)]
    slot = 3
    for direction, levels in (("down", range(BLOOM_LEVELS)),
                              ("up", range(BLOOM_LEVELS - 1, 0, -1))):
        for level in levels:
            src, dst = (level, level + 1) if direction == "down" else (level + 1, level)
            emit(f"composite{slot}", f"post/bloom/{direction}sample_cs.glsl", ("comp",),
                 f"BLOOM_SRC {values[chain[src]]}",
                 f"BLOOM_DST_IMG {values[chain[dst] + '_IMG']}",
                 f"BLOOM_SCALE {values[chain[dst] + '_SIZE_X']}",
                 f"BLOOM_LEVEL {level}")
            slot += 1
    emit("final", "post/final.glsl", graphics)


def build(target=SHADERPACK):
    # Generate beside the target so a failed build leaves the installed pack intact.
    target.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=target.parent) as tmp:
        out = Path(tmp) / "shaders"
        out.mkdir()
        values = resource_values((SOURCE / "shaders.properties").read_text("utf8"))
        copy_sources(out, values)
        generate_entries(out, values)
        old = Path(tmp + ".previous")
        if old.exists():
            raise FileExistsError(old)
        if target.exists():
            target.rename(old)
        try:
            out.rename(target)
        except OSError:
            if old.exists():
                old.rename(target)
            raise
        if old.exists():
            shutil.rmtree(old)


if __name__ == "__main__":
    build()
