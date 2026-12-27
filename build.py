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


# Number of bloom cascade levels. Each level halves the resolution, so level 1 is
# half res and level BLOOM_LEVELS is 1/2^BLOOM_LEVELS. Everything else (buffers,
# passes, docs) is derived from this number.
BLOOM_LEVELS = 10


RT_LIST = [
    RT("RT_ALBEDO",        "RGBA8"),
    RT("RT_NORMAL",        "RGBA8"),
    RT("RT_SPECULAR",      "RGBA8"),
    RT("RT_LIGHTMAP",      "RGBA16F"),
    RT("RT_VERTEX_LIGHT",  "RGBA8"),
    # Scene radiance in colour units. 16F suffices because the solar disc is
    # written at SUN_DISC_RENDER_SCALE of its physical radiance (3.1e4 units).
    RT("RT_HDR",           "RGBA16F"),
    # Luminance buffer for auto exposure (log-average + centre weighting).
    RT("RT_LUM",           "RG16F",   size="0.03125 0.03125"),
]

# Bloom pyramid: one buffer per level, 1/2 down to 1/2^BLOOM_LEVELS. Values are
# display-referred (already multiplied by the exposure) and capped at
# BLOOM_SOURCE_CEILING, so a half float holds them.
for _level in range(1, BLOOM_LEVELS + 1):
    _scale = 0.5 ** _level
    RT_LIST.append(RT(f"RT_BLOOM{_level}", "RGBA16F",
                      size=f"{_scale:g} {_scale:g}"))


# Iris documents 16 colortex (0..15) and 32 from 1.10.5 onwards. Measured on Iris
# 1.10.3 with a probe pack, twice (with and without format declarations): buffers
# 0..19 really get created, and from index 20 the binding silently falls back to a
# previously bound texture -- no GL error, nothing in the log. Custom images are a
# separate, hard limit of 16 that Iris does log.
RT_SLOT = {rt.name: i for i, rt in enumerate(RT_LIST)}

GBUFFER_VARIANTS = [
    "basic", "line", "textured", "textured_lit", "skybasic", "skytextured",
    "clouds", "terrain", "damagedblock", "block", "beaconbeam",
    "entities", "armor_glint", "spidereyes", "hand",
    "weather", "water", "hand_water",
]

COMPUTE = {
    "setup1": "setup/exposure_init",
    "prepare1": "prepare/transmittance_lut",
    "prepare2": "prepare/multiscat",
    "prepare3": "prepare/skyview",
    "prepare4": "prepare/froxel",
    "prepare5": "prepare/frame_constants",
    "deferred1": "deferred/sky",
    "deferred2": "deferred/lighting",
    "composite1": "post/exposure/measure",
    "composite2": "post/exposure/adapt",
}


def resource_values(properties):
    if len(RT_LIST) > 32:
        raise ValueError("Too many color buffers")
    if len(RT_LIST) > 20:
        print("Warning: beyond 20 buffers Iris 1.10.3 may silently bind stale textures.")
    elif len(RT_LIST) > 16:
        print(f"Note: {len(RT_LIST)} color buffers exceed the documented 16 "
              "(tested locally up to 20).")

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

    # Use the dimensions of the pack's 2D images for dispatch and LUT indexing.
    for line in properties.splitlines():
        name, _, declaration = line.partition("=")
        if name.strip().startswith("image.img_"):
            key = name.strip().removeprefix("image.").upper()
            x, y = declaration.split()[-2:]
            values[key + "_SIZE_X"], values[key + "_SIZE_Y"] = x, y
    w, h = (int(values["IMG_MULTISCAT_SIZE_" + axis]) for axis in "XY")
    values["IMG_MULTISCAT_WORKGROUPS"] = f"ivec3({(w+7)//8}, {(h+7)//8}, 1)"
    return values


def copy_sources(out):
    properties = (SOURCE / "shaders.properties").read_text("utf8")
    values = resource_values(properties)

    def expand(text, path):
        result = re.sub(r"\{\{(\w+)\}\}", lambda m: values.get(m[1], m[0]), text)
        if match := re.search(r"\{\{.*", result):
            raise ValueError(f"{path}: unresolved template in {match[0]}")
        return result

    def blend(match):
        return "\n".join(f"{match[1]}.colortex{i} = off" for i in range(len(RT_LIST)))

    properties = re.sub(r"(blend\.\w+)\.gbuffers = off", blend, properties)
    (out / "shaders.properties").write_text(expand(properties, "shaders.properties"), "utf8")
    for src in SOURCE.rglob("*"):
        rel = src.relative_to(SOURCE)
        if rel.parts[0] == "world0" or rel.parts[:2] == ("textures", "projects"):
            continue
        if not src.is_file() or rel == Path("shaders.properties"):
            continue
        dst = out / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        if src.suffix == ".glsl":
            dst.write_text(expand(src.read_text("utf8"), rel), "utf8")
        else:
            shutil.copy2(src, dst)


def generate_entries(out):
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
                 f"BLOOM_SRC colortex{RT_SLOT[chain[src]]}",
                 f"BLOOM_DST_IMG colorimg{RT_SLOT[chain[dst]]}",
                 f"BLOOM_SCALE {0.5 ** dst:.24f}".rstrip("0"),
                 f"BLOOM_LEVEL {level}")
            slot += 1
    emit("final", "post/final.glsl", graphics)


def build(target=SHADERPACK):
    # Generate beside the target so a failed build leaves the installed pack intact.
    target.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=target.parent) as tmp:
        out = Path(tmp) / "shaders"
        out.mkdir()
        copy_sources(out)
        generate_entries(out)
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
