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
    fmt: str = "RGBA16F"
    size: str = "1.0 1.0"


# Fixed Iris slots. C4 and C22 are retired. C15 is conditional in rt_formats.glsl.
BLOOM_LEVELS = 10
BLOOM_CHAIN = (3, *range(5, 5 + BLOOM_LEVELS))
RENDER_TARGETS = {
    0: RT("RT_ALBEDO", "RGBA8"),
    1: RT("RT_NORMAL", "RGBA8"),
    2: RT("RT_LIGHTMAP"),
    3: RT("RT_HDR"),
    16: RT("RT_ENVIRONMENT", size="144 480"),
    17: RT("RT_CLOUD_SHADOW", "R16F", "192 192"),
    18: RT("RT_VOLUME_GUIDE", "RG16F", "0.5 0.5"),
    19: RT("RT_SKY", size="0.25 0.25"),
    20: RT("RT_DIRECT_SHARE", "R8"),
    21: RT("RT_FROXEL", size="0.154 0.83"),
    23: RT("RT_GHOSTS", size="0.5 0.5"),
    24: RT("RT_CELESTIAL", size="1024 512"),
    25: RT("RT_PLANET", size="512 128"),
    26: RT("RT_GI_HISTORY", size="0.5 0.5"),
    27: RT("RT_GI_REPROJECTED", size="0.5 0.5"),
    28: RT("RT_GI_METADATA", "RGBA8", "0.5 0.5"),
}
for level, slot in enumerate(BLOOM_CHAIN[1:], 1):
    scale = f"{0.5 ** level:.24f}".rstrip("0")
    name = "RT_HALF" if level == 1 else f"RT_BLOOM{level}"
    RENDER_TARGETS[slot] = RT(name, size=f"{scale} {scale}")


GBUFFER_VARIANTS = {
    **dict.fromkeys((
        "basic", "line", "textured", "textured_lit", "skytextured",
        "clouds", "terrain", "damagedblock", "block", "beaconbeam",
        "entities", "armor_glint", "spidereyes", "hand", "weather",
    ), "common"),
    "water": "water",
    "hand_water": "translucent",
    "entities_translucent": "translucent",
    "block_translucent": "translucent",
}

COMPUTE = {
    "setup1": "setup/exposure_init",
    "setup2": "setup/environment_brdf",
    "setup3": "setup/gi_probes",
    "begin": "begin/gi_clear",
    "prepare1": "prepare/transmittance_lut",
    "prepare2": "prepare/multiscat",
    "prepare3": "prepare/skyview",
    "prepare4": "prepare/froxel",
    "prepare4_a": "prepare/cloud_environment",
    "prepare5": "prepare/frame_constants",
    "prepare6": "prepare/star_clear",
    "prepare7": "prepare/star_project",
    "prepare8": "prepare/sky_specular",
    "prepare9": "prepare/moon",
    "deferred": "deferred/gtao",
    "deferred_a": "deferred/gi_probes",
    "deferred1": "deferred/sky",
    "deferred1_a": "deferred/gtao_resolve",
    "deferred1_b": "deferred/gi_visibility",
    "deferred1_c": "deferred/gi_rsm",
    "deferred1_d": "deferred/gi_denoise",
    "deferred2": "deferred/lighting",
    "composite": "composite/taa",
    "composite_a": "composite/volume_integrate",
    "composite1": "composite/volume_resolve",
    "composite2": "composite/exposure_measure",
    "composite2_a": "composite/solar_mask",
    "composite3": "composite/exposure_adapt",
}


def resource_values(properties):
    values = {}
    formats, sizes = [], []
    for i, rt in sorted(RENDER_TARGETS.items()):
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

    def copy(src, dst):
        src, dst = Path(src), Path(dst)
        rel = src.relative_to(SOURCE)
        if src.suffix == ".glsl" or rel == Path("shaders.properties"):
            dst.write_text(expand(src.read_text("utf8"), rel), "utf8")
        else:
            shutil.copy2(src, dst)

    # Prune offline texture projects before traversing their directory trees.
    excluded = {SOURCE: {"world0"}, SOURCE / "textures": {"projects"}}
    shutil.copytree(SOURCE, out, copy_function=copy,
                    ignore=lambda folder, names: excluded.get(Path(folder), set()))


def generate_entries(out, values):
    world = out / "world0"
    world.mkdir()
    extensions = {"frag": "fsh", "vert": "vsh", "comp": "csh", "geom": "gsh"}

    def emit(slot, source, stages, *defines):
        if not (out / "program" / source).is_file():
            raise FileNotFoundError(source)
        for stage in stages:
            lines = ["#version 460 compatibility", "", f"#define SHADER_{stage.upper()}"]
            lines.extend(f"#define {d}" for d in defines)
            lines.extend(["", f"#include /program/{source}"])
            (world / f"{slot}.{extensions[stage]}").write_text("\n".join(lines), "utf8")

    graphics = ("frag", "vert")
    for variant, source in GBUFFER_VARIANTS.items():
        emit(f"gbuffers_{variant}", f"gbuffers/{source}.glsl", graphics, "GBUFFER_" + variant.upper())
    emit("dh_terrain", "dh/terrain.glsl", graphics)
    emit("shadow", "shadow/shadow.glsl", graphics)
    for slot, source in COMPUTE.items():
        emit(slot, source + "_cs.glsl", ("comp",))

    # Level zero is HDR. Downsample to the last level, then accumulate back to 1.
    chain = [RENDER_TARGETS[i].name for i in BLOOM_CHAIN]
    slot = 4
    for direction, levels in (("down", range(BLOOM_LEVELS)),
                              ("up", range(BLOOM_LEVELS - 1, 0, -1))):
        for level in levels:
            src, dst = (level, level + 1) if direction == "down" else (level + 1, level)
            emit(f"composite{slot}", f"composite/bloom_{direction}sample_cs.glsl", ("comp",),
                 f"BLOOM_SRC {values[chain[src]]}",
                 f"BLOOM_DST_IMG {values[chain[dst] + '_IMG']}",
                 f"BLOOM_SCALE {values[chain[dst] + '_SIZE_X']}",
                 f"BLOOM_LEVEL {level}")
            slot += 1
    emit(f"composite{slot}", "composite/ghosts.glsl", ("vert", "geom", "frag"))
    emit("final", "final/final.glsl", graphics)


def build(target=SHADERPACK):
    # Generate beside the target so a failed build leaves the installed pack intact.
    target.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=target.parent) as tmp:
        out = Path(tmp) / "shaders"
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
