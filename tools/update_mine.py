"""Recompute COMPA mine and publish its SkyLab and Iris data."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import NamedTemporaryFile, TemporaryDirectory

import sync_atmosphere

PROJECT = sync_atmosphere.ROOT.parent


def run(root, script, *args):
    print(f"Running {script}", flush=True)
    env = dict(os.environ, OPENBLAS_NUM_THREADS="2", OMP_NUM_THREADS="2")
    subprocess.run([sys.executable, "-B", script, *args], cwd=root, env=env, check=True)


def prepare(source, stage, arpc, reuse):
    for name in ("mine.json", "presets.json", "optics.py", "solve.py", "spectral_phase.py",
                 "aerosol.py", "validate_aerosols.py", "SkyLab/profiles.py", "SkyLab/bands.py",
                 "SkyLab/ground.py", "SkyLab/sunset_hue.r16f"):
        (stage/name).parent.mkdir(exist_ok=True)
        shutil.copyfile(source/name, stage/name)
    presets = (stage/"presets.json").read_bytes()
    cfg = json.loads(presets)
    if "mine" not in cfg["active"]:
        raise ValueError("Enable mine in presets.json first")
    recipe, _ = json.JSONDecoder().raw_decode((stage/"mine.json").read_text("utf-8-sig").lstrip())
    if recipe["relative_humidity_percent"] != 50 or not any(
            k != "air" and v > 0 for k,v in recipe["weights"].items()):
        raise ValueError("Use 50% RH and at least one positive particle weight")
    shutil.copytree(source/"data", stage/"data")
    for name in cfg["active"]:
        if name != "mine" or reuse:
            shutil.copytree(source/"aerosol_luts"/name, stage/"aerosol_luts"/name)
    if not reuse:
        # Limit the expensive Mie solve to species needed by mine.
        (stage/"presets.json").write_text(json.dumps(dict(cfg, active=["mine"])), "utf8")
        for script in ("solve.py", "spectral_phase.py", "aerosol.py"):
            run(stage, script)
        (stage/"presets.json").write_bytes(presets)
    run(stage, "validate_aerosols.py", "--report")
    run(stage/"SkyLab", "profiles.py")
    run(stage/"SkyLab", "bands.py", arpc)
    outputs = sync_atmosphere.generate(stage, arpc)
    files = [Path("aerosol_luts/REPORT.md"), Path("SkyLab/mine.rgba16f"), Path("SkyLab/bands.npz")]
    if not reuse:
        files.extend(p.relative_to(stage) for p in (stage/"aerosol_luts/mine").iterdir() if p.is_file())
    return {source/p: (stage/p).read_bytes() for p in files} | {
        sync_atmosphere.ROOT/p: data for p,data in outputs.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compa", type=Path, default=PROJECT.parents[1]/"PYTest/COMPA")
    parser.add_argument("--arpc", type=Path)
    parser.add_argument("--reuse", action="store_true", help="Use existing COMPA results without rebaking")
    parser.add_argument("--dry-run", action="store_true", help="Compute and validate without publishing")
    parser.add_argument("--build", action="store_true", help="Check programs and deploy the shaderpack")
    args = parser.parse_args()
    if not __debug__ or os.getenv("PYTHONOPTIMIZE"):
        parser.error("Validation requires Python assertions")
    source = args.compa.resolve()
    arpc = (args.arpc or source.parent/"ARPC").resolve()
    with TemporaryDirectory() as folder:
        stage = Path(folder)
        outputs = prepare(source, stage, arpc, args.reuse)
        for name in ("mine.json", "presets.json"):
            if (stage/name).read_bytes() != (source/name).read_bytes():
                raise RuntimeError(f"{name} changed during computation, please retry")
        for path,data in outputs.items():
            if path.exists() and path.read_bytes() == data:
                continue
            print("Would update" if args.dry_run else "Updating", path)
            if not args.dry_run:
                path.parent.mkdir(parents=True, exist_ok=True)
                with NamedTemporaryFile(dir=path.parent, delete=False) as temp:
                    temp.write(data)
                try:
                    Path(temp.name).replace(path)
                finally:
                    Path(temp.name).unlink(missing_ok=True)
    if args.dry_run:
        return
    run(PROJECT, "tools/sync_atmosphere.py", "--compa", source, "--arpc", arpc, "--check")
    if args.build:
        run(PROJECT, "tools/check_pack.py", "--programs")
        run(PROJECT, "build.py")


if __name__ == "__main__":
    main()
