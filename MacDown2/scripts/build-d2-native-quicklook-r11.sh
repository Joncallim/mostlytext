#!/bin/bash
# Offline, deterministic macOS build from the combined revision 11 sources.
# Seed the cache and install the reviewed SDK files before running this script.
set -euo pipefail
if [[ $# != 4 ]]; then
  echo "usage: $0 GO_ROOT D2_SOURCE_ARCHIVE GO_MODULE_CACHE OUTPUT_XCFRAMEWORK" >&2
  exit 2
fi
go_root=$(cd "$1" && pwd)
d2_source=$2
module_cache=$(cd "$3" && pwd)
output=$4
script_dir=$(cd "$(dirname "$0")" && pwd)
if [[ -f "$script_dir/../evidence/d2-native-go-1.27/native-replay.json" ]]; then
  evidence="$script_dir/../evidence/d2-native-go-1.27"
  font_patch="$script_dir/../patches/chroma-liberation-mono.patch"
else
  evidence="$script_dir/../../compliance/evidence/d2-native-go-1.27"
  font_patch="$script_dir/../../compliance/evidence/d2-font-replacement/chroma-liberation-mono.patch"
fi
bridge="$evidence/bridge"
export GOENV=off GOWORK=off GOTOOLCHAIN=local GOPROXY=off GOSUMDB=off GOROOT="$go_root"
export GOFLAGS= GOEXPERIMENT= GOAMD64=v1 GOARM64=v8.0
python3 -I - "$evidence" "$go_root" "$d2_source" "$module_cache" <<'PYTHON'
import hashlib, json, subprocess, sys
from pathlib import Path
evidence, sdk, source, cache = map(Path, sys.argv[1:])
receipt = json.loads((evidence / "native-replay.json").read_bytes())
def check(path, expected):
    if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
        raise SystemExit(f"Review input differs: {path}")
if subprocess.check_output([sdk / "bin/go", "version"], text=True).strip() != "go version " + receipt["toolchain"]:
    raise SystemExit("Expected the reviewed macOS Go toolchain")
for item in receipt["go_sdk_files"]:
    check(sdk / item["path"].removeprefix("go/"), item["replacement_sha256"])
for name, expected in receipt["native_bridge"].items():
    check(evidence / "bridge" / name, expected)
check(source, receipt["source_archive_sha256"])
check(cache / "golang.org/x/text@v0.45.0/internal/language/tables.go", receipt["projected_country_table_sha256"])
PYTHON
chroma_zip=$module_cache/cache/download/github.com/alecthomas/chroma/v2/@v/v2.14.0.zip
[[ "$(shasum -a 256 "$chroma_zip" | awk '{print $1}')" == \
  '1fc346b3317079b8c8ab6927cd3f3da494561116f0e9613a08a714bd9cfbd76a' && \
  "$(shasum -a 256 "$font_patch" | awk '{print $1}')" == \
  '5c37b1b89796e190aa07ebe96642bf1b0d0743291d96e41ad7328b1c70285f7e' ]] || {
  echo 'Chroma input or font patch differs from the reviewed input' >&2
  exit 1
}
[[ -d "$module_cache" && -f "$bridge/go.sum" ]] || exit 1

stage=$(mktemp -d "${TMPDIR:-/tmp}/mostlytext-d2-native.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/d2-source" "$stage/bridge" "$stage/headers"
tar -xzf "$d2_source" --strip-components 1 -C "$stage/d2-source"
unzip -q "$chroma_zip" -d "$stage"
mv "$stage/github.com/alecthomas/chroma/v2@v2.14.0" "$stage/chroma-v2.14.0"
patch -s -d "$stage/chroma-v2.14.0" -p1 < "$font_patch"
[[ "$(shasum -a 256 "$stage/chroma-v2.14.0/formatters/svg/font_liberation_mono.go" | awk '{print $1}')" == \
  '955ccc3be32e9d7a1b017ad9cb3cb895bad868bf38e9e9ecdacee864e7ab5056' ]] || {
  echo 'Patched Chroma font source differs from the reviewed result' >&2
  exit 1
}
cp "$bridge/main.go" "$bridge/go.mod" "$bridge/go.sum" "$stage/bridge/"
cat >> "$stage/bridge/go.mod" <<'EOF'

replace github.com/lucasb-eyer/go-colorful => ../d2-source/module-overrides/go-colorful

replace github.com/mazznoer/csscolorparser => ../d2-source/module-overrides/csscolorparser

replace github.com/dop251/goja => ../d2-source/module-overrides/goja
EOF
cat >> "$stage/bridge/go.mod" <<'EOF'

replace oss.terrastruct.com/d2 => ../d2-source
replace github.com/alecthomas/chroma/v2 => ../chroma-v2.14.0
EOF
for target in arm64 amd64; do
  mkdir -p "$stage/$target/objects"
  (
    cd "$stage/bridge"
    export GOWORK=off GOTOOLCHAIN=local GOENV=off GOPROXY=off GOSUMDB=off
    export GOMODCACHE="$module_cache" GOCACHE="$stage/gocache"
    export CGO_ENABLED=1 GOOS=darwin GOARCH="$target" MACOSX_DEPLOYMENT_TARGET=26.0
    if [[ "$target" == arm64 ]]; then
      export CC='clang -arch arm64'
    else
      export CC='clang -arch x86_64'
    fi
    "$go_root/bin/go" build -buildvcs=false -mod=readonly -trimpath \
      -ldflags='-s -w -buildid=' -buildmode=c-archive -o "$stage/$target/unpacked.a" .
  )
  (
    cd "$stage/$target/objects"
    ar -x "$stage/$target/unpacked.a"
    libtool -static -D -no_warning_for_no_symbols -o "$stage/$target/libd2.a" ./*.o
  )
  if [[ "$target" == arm64 ]]; then
    cp "$stage/$target/unpacked.h" "$stage/headers/D2NativeQuickLook.h"
  else
    cmp "$stage/headers/D2NativeQuickLook.h" "$stage/$target/unpacked.h"
  fi
done
mkdir "$stage/universal"
lipo -create "$stage/arm64/libd2.a" "$stage/amd64/libd2.a" \
  -output "$stage/universal/libd2.a"
python3 -I - "$evidence/native-replay.json" "$stage" <<'PYTHON'
import hashlib, json, sys
from pathlib import Path
receipt = json.loads(Path(sys.argv[1]).read_bytes())
stage = Path(sys.argv[2])
for file, digest in (
    ("headers/D2NativeQuickLook.h", receipt["header_sha256"]),
    ("universal/libd2.a", receipt["universal_archive_sha256"]),
    ("arm64/libd2.a", receipt["architectures"]["arm64"]),
    ("amd64/libd2.a", receipt["architectures"]["x86_64"]),
):
    if hashlib.sha256((stage / file).read_bytes()).hexdigest() != digest:
        raise SystemExit("Rebuilt D2 differs: " + file)
PYTHON
cat > "$stage/headers/module.modulemap" <<'EOF'
module D2NativeQuickLook {
  header "D2NativeQuickLook.h"
  export *
}
EOF
[[ ! -e "$output" ]] || { echo "Output already exists: $output" >&2; exit 1; }
xcodebuild -create-xcframework -library "$stage/universal/libd2.a" \
  -headers "$stage/headers" -output "$output" >/dev/null
shasum -a 256 "$output/macos-arm64_x86_64/libd2.a" \
  "$output/macos-arm64_x86_64/Headers/D2NativeQuickLook.h"
