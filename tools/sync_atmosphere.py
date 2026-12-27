"""Sync the pack's atmosphere constants and phase LUT from the OPAC fitting project.

This is the only script that writes atmosphere data into the shader sources. It is
deliberately separate from build.py: build.py builds the shaderpack and must not
depend on an external project being present.

What it updates, and nothing else:

  1. shaders/textures/phase_lut.dat          -- the four phase tables, RGBA half floats
  2. shaders/lib/atmosphere/constants.glsl   -- only the region between the
                                                BEGIN/END GENERATED markers
  3. verifies shaders/shaders.properties     -- the declared LUT size must match

Source of truth is `realtime_params.json` (COMPA/HANDOVER.md itself says the JSON
is the only file that matters; its own summary tables have gone stale before).

Usage:

    python tools/sync_atmosphere.py            # write, then verify
    python tools/sync_atmosphere.py --check    # verify only, never write
    python tools/sync_atmosphere.py --dry-run  # show what would change

Exit code is 0 on success, 1 if a check fails.
"""

from __future__ import annotations

import argparse
import json
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = Path(r"E:\Users\qwert\Desktop\PYTest\COMPA\outputs\realtime_params.json")

LUT_DAT = ROOT / "shaders" / "textures" / "phase_lut.dat"
CONSTANTS = ROOT / "shaders" / "lib" / "atmosphere" / "constants.glsl"
PROPERTIES = ROOT / "shaders" / "shaders.properties"

BEGIN_MARKER = "// ── BEGIN GENERATED: tools/sync_atmosphere.py "
END_MARKER = "// ── END GENERATED "

BIN_COUNT = 4


# ── formatting ──────────────────────────────────────────────────────────────

def km(value_m: float) -> float:
    """m^-1 -> km^-1, the unit the whole shader library works in."""
    return value_m * 1000.0


def lit(value: float) -> str:
    """A GLSL float literal with ~12 significant digits -- far more than a
    float32 needs, but it also strips the 2.0000000000000004 noise that dividing
    metres by 1000 produces. Always carries a point or an exponent, because GLSL
    rejects a bare integer where a float is expected."""
    text = f"{float(value):.12g}"
    if "e" in text or "E" in text or "." in text:
        return text
    return text + ".0"


def vec3(values) -> str:
    return "vec3(" + ", ".join(lit(v) for v in values) + ")"


# ── data extraction ─────────────────────────────────────────────────────────

def load(path: Path) -> dict:
    if not path.exists():
        sys.exit(f"cannot find the fitting project output:\n  {path}")
    return json.loads(path.read_text(encoding="utf-8"))


def collect(data: dict) -> dict:
    """Pull every constant the shader needs out of the JSON.

    Anything missing or malformed aborts loudly: a silently defaulted coefficient
    would render a plausible-looking but wrong sky.
    """
    try:
        rgb = data["rgb"]["B"]
        rayleigh_h_m = data["rayleigh"]["single"]["H_m"]
        ozone = data["ozone"]["tent"]
        mie_terms = data["mie"]["smooth"]["terms"]
        aod_preset = data["aerosol"]["aod_550"]
        phase = data["phase"]
        bins = phase["bins"]
        lut_size = int(phase["meta"]["lut_size"])
        aod_bins = [float(b["aod_550"]) for b in bins]
        gains = [[float(c) for c in b["channel"]["k_b"]] for b in bins]
    except (KeyError, TypeError) as exc:
        sys.exit(f"realtime_params.json is missing a field this pack needs: {exc}")

    if len(bins) != BIN_COUNT:
        sys.exit(f"expected {BIN_COUNT} AOD bins, found {len(bins)}")
    for i, g in enumerate(gains):
        if len(g) != 3:
            sys.exit(f"bin {i}: k_b must have three channels, found {len(g)}")
    if len(mie_terms) != 2:
        sys.exit(f"expected a two-term Mie profile, found {len(mie_terms)} terms")

    # The two Mie terms are identified by scale height, not by position in the
    # list: the fitter is free to emit them in either order.
    mie_terms = sorted(mie_terms, key=lambda t: float(t["H_m"]))

    # Ozone blue can come out negative from the sRGB matrix fit. Ozone absorbs; it
    # cannot amplify blue. Clamping keeps the extinction monotone.
    ozone_rgb = [float(v) for v in rgb["ozone_absorption_at_peak"]["default"]]
    ozone_clamped = any(v < 0.0 for v in ozone_rgb)
    ozone_rgb = [max(0.0, v) for v in ozone_rgb]

    return {
        "lut_size": lut_size,
        "tables": [[float(v) for v in b["lut"]] for b in bins],
        "rayleigh": [km(v) for v in rgb["rayleigh_scattering"]["default"]],
        "mie_scatter": [km(v) for v in rgb["mie_scattering"]["default"]],
        "mie_absorb": [km(v) for v in rgb["mie_absorption"]["default"]],
        "ozone": [km(v) for v in ozone_rgb],
        "ozone_clamped": ozone_clamped,
        "rayleigh_h": float(rayleigh_h_m) / 1000.0,
        "ozone_peak": float(ozone["base_m"]) / 1000.0,
        "ozone_half": float(ozone["thickness_m"]) / 1000.0 * 0.5,
        "aod_preset": float(aod_preset),
        "aod_bins": aod_bins,
        "gains": gains,
        "mie_amp": [float(t["a"]) for t in mie_terms],
        "mie_h": [float(t["H_m"]) / 1000.0 for t in mie_terms],
    }


# ── renderers ───────────────────────────────────────────────────────────────

def render_constants(d: dict) -> str:
    lines = []
    add = lines.append

    add("// Everything between these markers is rewritten wholesale from the OPAC fitting")
    add("// project's realtime_params.json. Do not edit by hand -- run the script. Values")
    add("// are m^-1 * 1000 = km^-1, matching the rest of the library.")
    add(f"const vec3 RAYLEIGH_SCATTERING_BASE = {vec3(d['rayleigh'])};")
    add("")
    if d["ozone_clamped"]:
        add("// Ozone blue was negative in the fit (an sRGB matrix artefact) and is clamped to 0.")
    add(f"const vec3 OZONE_ABSORPTION_BASE = {vec3(d['ozone'])};")
    add("")
    add(f"const vec3 AEROSOL_SCATTERING_BASE = {vec3(d['mie_scatter'])};")
    add(f"const vec3 AEROSOL_ABSORPTION_BASE = {vec3(d['mie_absorb'])};")
    add("")
    add(f"const float MOLECULAR_HEIGHT_SCALE_KM = {lit(d['rayleigh_h'])};")
    add(f"const float OZONE_PEAK_ALTITUDE_KM  = {lit(d['ozone_peak'])};")
    add(f"const float OZONE_HALF_THICKNESS_KM = {lit(d['ozone_half'])};")
    add("")
    add("// AOD(550 nm) = AEROSOL_DENSITY_MULT * AEROSOL_HEIGHT_STRETCH * this.")
    add(f"const float AEROSOL_AOD_PRESET = {lit(d['aod_preset'])};")
    add("")
    add("// AOD bin edges of the phase table. Interpolate linearly between neighbours;")
    add("// picking the nearest bin makes the sky jump as the sliders move.")
    for i, v in enumerate(d["aod_bins"]):
        add(f"const float AEROSOL_AOD_BIN_{i} = {lit(v)};")
    add("")
    add("// k = total scattered / single scattered, per AOD bin. Covers aerosol-vs-aerosol")
    add("// multiple scattering only, applied once to the single-scattering integral.")
    for i, g in enumerate(d["gains"]):
        add(f"const vec3 AEROSOL_GAIN_BIN_{i} = {vec3(g)};")
    add("")
    add("// Two-term Mie profile. The amplitudes are divided out at use so rho(0) = 1,")
    add("// which is what keeps the column AOD equal to the fitted value.")
    add(f"const float AEROSOL_MIE_AMP_FAST   = {lit(d['mie_amp'][0])};")
    add(f"const float AEROSOL_MIE_SCALE_FAST = {lit(d['mie_h'][0])};")
    add(f"const float AEROSOL_MIE_AMP_SLOW   = {lit(d['mie_amp'][1])};")
    add(f"const float AEROSOL_MIE_SCALE_SLOW = {lit(d['mie_h'][1])};")

    return "\n".join(lines)


def render_dat(d: dict) -> bytes:
    payload = bytearray()
    n = d["lut_size"]
    for i in range(n):
        for channel in range(BIN_COUNT):
            payload += struct.pack("<e", d["tables"][channel][i])
    return bytes(payload)


# ── file surgery ────────────────────────────────────────────────────────────

def replace_region(text: str, body: str, path: Path) -> str:
    pattern = re.compile(
        re.escape(BEGIN_MARKER) + r"[^\n]*\n.*?" + re.escape(END_MARKER) + r"[^\n]*",
        re.DOTALL,
    )
    if not pattern.search(text):
        sys.exit(f"{path}: could not find the GENERATED markers.\n"
                 f"  expected a line starting with {BEGIN_MARKER!r}")
    end_line = next(l for l in text.splitlines() if l.startswith(END_MARKER))
    return pattern.sub(
        BEGIN_MARKER + "───\n" + body + "\n" + end_line,
        text,
    )


def existing_values(text: str) -> dict:
    """Every `const <type> <NAME> = <value>;` in the generated region, for the diff."""
    m = re.search(
        re.escape(BEGIN_MARKER) + r"[^\n]*\n(.*?)" + re.escape(END_MARKER),
        text,
        re.DOTALL,
    )
    if not m:
        return {}
    out = {}
    for line in m.group(1).splitlines():
        mm = re.match(r"\s*const\s+\w+\s+(\w+)\s*=\s*(.+?);", line)
        if mm:
            out[mm.group(1)] = mm.group(2).strip()
    return out


def new_values(body: str) -> dict:
    out = {}
    for line in body.splitlines():
        mm = re.match(r"\s*const\s+\w+\s+(\w+)\s*=\s*(.+?);", line)
        if mm:
            out[mm.group(1)] = mm.group(2).strip()
    return out


# ── checks ──────────────────────────────────────────────────────────────────

def check_properties(lut_size: int) -> list[str]:
    text = PROPERTIES.read_text(encoding="utf-8")
    expected = f"RGBA16F {lut_size} 1 RGBA HALF_FLOAT"
    if expected not in text:
        return [f"shaders.properties: the phaseLutTex line must contain `{expected}`"]
    return []


def check_dat(d: dict) -> list[str]:
    if not LUT_DAT.exists():
        return ["phase_lut.dat does not exist"]
    raw = LUT_DAT.read_bytes()
    want = d["lut_size"] * BIN_COUNT * 2
    if len(raw) != want:
        return [f"phase_lut.dat is {len(raw)} bytes, expected {want}"]
    return []


def check_phase_size(d: dict) -> list[str]:
    text = (ROOT / "shaders" / "lib" / "atmosphere" / "phase.glsl").read_text(encoding="utf-8")
    expected = f"AEROSOL_PHASE_LUT_SIZE = {d['lut_size']}"
    if expected not in text:
        return [f"lib/atmosphere/phase.glsl: must contain `{expected}`"]
    return []


def report_mean(d: dict) -> None:
    """A phase table must average to 1 over the sphere; the fit guarantees it and
    this is the cheapest way to notice a corrupt export."""
    print("phase table mean over the sphere (expect 1.0):")
    n = d["lut_size"]
    for c, table in enumerate(d["tables"]):
        total = 0.0
        for j in range(n - 1):
            u0, u1 = j / (n - 1), (j + 1) / (n - 1)
            total += 0.5 * (table[j] * u0 + table[j + 1] * u1) * (u1 - u0)
        print(f"  bin {c}: {2.0 * total:.4f}")


def report_aod(d: dict) -> None:
    print(f"AOD(550) at the default sliders (f = s = 1): {d['aod_preset']:.4f}")
    lo, hi = d["aod_bins"][0], d["aod_bins"][-1]
    print(f"calibrated range: {lo:.4f} .. {hi:.4f}")
    if not (lo <= d["aod_preset"] <= hi):
        print("  WARNING: the default AOD is outside the calibrated range; the gain")
        print("  and phase will be clamped, so the sky will not keep getting hazier.")
    print("k at the default AOD (linear interpolation, as the shader does):")
    bins = d["aod_bins"]
    a = d["aod_preset"]
    i = 0
    while i < len(bins) - 2 and a > bins[i + 1]:
        i += 1
    w = min(max((a - bins[i]) / (bins[i + 1] - bins[i]), 0.0), 1.0)
    k = [d["gains"][i][c] * (1 - w) + d["gains"][i + 1][c] * w for c in range(3)]
    print(f"  between bin {i} and {i + 1}, w = {w:.3f} -> "
          f"k = ({k[0]:.4f}, {k[1]:.4f}, {k[2]:.4f})")


# ── main ────────────────────────────────────────────────────────────────────

def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true", help="verify only, never write")
    ap.add_argument("--dry-run", action="store_true", help="show the diff, write nothing")
    args = ap.parse_args()

    data = load(SOURCE)
    d = collect(data)
    print(f"source: {SOURCE}")
    print(f"  preset {data['meta'].get('preset')} / RH {data['meta'].get('rh')} / "
          f"bins {d['lut_size']} entries x {BIN_COUNT}")

    constants_text = CONSTANTS.read_text(encoding="utf-8")
    old = existing_values(constants_text)
    body = render_constants(d)
    new = new_values(body)

    changed = [k for k in new if k in old and old[k] != new[k]]
    added = [k for k in new if k not in old]
    removed = [k for k in old if k not in new]

    print()
    if changed:
        print(f"constants that change ({len(changed)}):")
        for k in changed:
            print(f"  {k}\n    {old[k]}\n -> {new[k]}")
    else:
        print("constants: no change")
    for k in added:
        print(f"constants: new -> {k} = {new[k]}")
    for k in removed:
        print(f"constants: dropped -> {k} (was {old[k]})")

    print()
    report_aod(d)
    print()
    if not args.check:
        report_mean(d)

    if args.dry_run:
        print("\ndry run: nothing written")
        return

    problems: list[str] = []

    if not args.check:
        LUT_DAT.parent.mkdir(parents=True, exist_ok=True)
        payload = render_dat(d)
        LUT_DAT.write_bytes(payload)
        print(f"\nwrote {LUT_DAT.relative_to(ROOT)} ({len(payload)} bytes)")

        CONSTANTS.write_text(replace_region(constants_text, body, CONSTANTS),
                             encoding="utf-8")
        print(f"wrote {CONSTANTS.relative_to(ROOT)} (generated region only)")

    problems += check_properties(d["lut_size"])
    problems += check_dat(d)
    problems += check_phase_size(d)

    if problems:
        print("\nCHECKS FAILED:")
        for p in problems:
            print("  " + p)
        sys.exit(1)

    print("\nchecks passed: properties / phase_lut.dat / AEROSOL_PHASE_LUT_SIZE "
          f"all agree on N = {d['lut_size']}")


if __name__ == "__main__":
    main()
