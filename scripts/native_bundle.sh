#!/usr/bin/env bash
# Packs the committed files plus vendor/ into one zip for an offline machine.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d vendor/bin ]] || { echo "run scripts/native_fetch.sh first" >&2; exit 1; }
mkdir -p dist
python3 - <<'PY'
import pathlib, subprocess, zipfile
top = pathlib.Path("otel-k8s-observability")
files = subprocess.check_output(["git", "ls-files", "-z"], text=True).split("\0")[:-1]
files += [str(p) for p in pathlib.Path("vendor").rglob("*") if p.is_file() and not p.is_symlink()]
out = pathlib.Path("dist/otel-native-bundle.zip")
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
    for f in files:
        z.write(f, top / f)
print(f"{out}: {out.stat().st_size / 1e6:.0f} MB, {len(files)} files")
PY
