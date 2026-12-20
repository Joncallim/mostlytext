#!/bin/bash
# Run from a verified revision 11 archive. WORK must not exist.
set -euo pipefail
if [[ $# != 4 ]]; then
  echo 'usage: replay-macos.sh ARCHIVE MODULE_INPUTS OFFICIAL_GO_1_27_5_ROOT WORK' >&2
  exit 2
fi
build=$(cd "$(dirname "$0")" && pwd)
# This seeds a fresh offline module cache, applies the five SDK changes in a
# disposable copy, checks the projected language table and verifies d2.wasm.
sh "$build/replay-browser.sh" "$@"
work=$(realpath "$4")
offer="$work/offer"
output="$work/D2NativeQuickLook.xcframework"
bash "$offer/build/build-d2-native-quicklook-r11.sh" "$work/sdk" \
  "$offer/preferred-source/mostlytext-d2-browser-source.tar.gz" "$work/modcache" "$output"
python3 -I - "$offer/manifest.json" "$work/d2.wasm" "$output" <<'PY'
import hashlib, json, sys
from pathlib import Path

runtime = json.loads(Path(sys.argv[1]).read_bytes())['runtime']
native = Path(sys.argv[3]) / 'macos-arm64_x86_64'
for path, key in [(Path(sys.argv[2]), 'wasm_sha256'),
                  (native / 'libd2.a', 'universal_archive_sha256'),
                  (native / 'Headers/D2NativeQuickLook.h', 'header_sha256')]:
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    if digest != runtime[key]:
        raise SystemExit(f'{path.name} differs from manifest.json')
    print(digest, path.name)
PY
