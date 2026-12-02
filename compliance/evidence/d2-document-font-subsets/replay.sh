#!/bin/bash
set -euo pipefail

if [[ $# != 2 ]]; then
    echo "Usage: bash replay.sh FINAL_D2_FONT_TTF_DIRECTORY NEW_OUTPUT_DIRECTORY" >&2
    exit 2
fi

evidence=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$evidence/../../.." && pwd)
resources="$repo/MacDown2/Packages/MacDownKit/Sources/D2Rendering/Resources"
binary="$repo/MacDown2/Packages/MacDownKit/Binaries/D2NativeQuickLook.xcframework/macos-arm64_x86_64"
mkdir "$2"
output=$(cd "$2" && pwd)
shasum -a 256 --check <<SUMS
9472265fd9f1d6ea0764421813593d75afe8e8a1f47d666e711c8a8908ec9d72  $binary/libd2.a
SUMS

python3 - "$evidence/fixtures.json" "$output" <<'PY'
import json
import sys
from pathlib import Path

for name, source in json.loads(Path(sys.argv[1]).read_text()).items():
    (Path(sys.argv[2]) / (name + ".d2")).write_text(source, encoding="utf-8")
PY

for slice in arm64 x86_64; do
    clang -arch "$slice" -I "$binary/Headers" "$evidence/native.c" "$binary/libd2.a" \
        -framework CoreFoundation -framework Security -lresolv -o "$output/render-$slice"
    for fixture in "$output"/*.d2; do
        arch "-$slice" "$output/render-$slice" < "$fixture" > "${fixture%.d2}.$slice.svg"
    done
done
node --experimental-vm-modules "$evidence/browser.cjs" "$resources" "$evidence/fixtures.json" "$output"
python3 "$evidence/verify.py" "$1" "$output" > "$output/receipt.json"
diff -u "$evidence/receipt.json" "$output/receipt.json"
