#!/bin/bash
set -euo pipefail

preferred=false
if [[ ${1:-} == --preferred-source ]]; then
  preferred=true
  shift
fi
if [[ $# != 4 ]]; then
  echo "usage: $0 [--preferred-source] GO_ROOT D2_SOURCE_ARCHIVE_OR_CHECKOUT GO_MODULE_CACHE OUTPUT_XCFRAMEWORK" >&2
  exit 2
fi

go_root=$1
d2_source=$2
module_cache=$3
output=$4
script_dir=$(cd "$(dirname "$0")" && pwd)
if [[ -f "$script_dir/apply_d2_font_remedy.py" ]]; then
  review_root=$(cd "$script_dir/.." && pwd)
  preferred_receipt=$review_root/preferred-source/replay.json
  crc_receipt=$review_root/evidence/d2-script-correspondence/go-amd64-ieee-crc32.json
  bridge=$review_root/native-source/bridge
  elk_tool=$script_dir/apply_d2_elk_replacement.py
  elk_evidence=$review_root/evidence/d2-elk-replacement
  geometry_tool=$script_dir/apply_d2_geometry_and_subsets.py
  geometry_evidence=$review_root/evidence/d2-geometry-and-subsets
  font_tool=$script_dir/apply_d2_font_remedy.py
  font_evidence=$review_root/evidence/d2-font-name-remedy
  font_patch=$review_root/patches/chroma-liberation-mono.patch
else
  repo_root=$(cd "$script_dir/../.." && pwd)
  preferred_receipt=$repo_root/compliance/evidence/d2-script-correspondence/dagre-successor.json
  crc_receipt=$repo_root/compliance/evidence/d2-script-correspondence/go-amd64-ieee-crc32.json
  bridge=$repo_root/compliance/evidence/d2-native-quicklook/bridge
  elk_tool=$repo_root/compliance/tools/apply_d2_elk_replacement.py
  elk_evidence=$repo_root/compliance/evidence/d2-elk-replacement
  geometry_tool=$repo_root/compliance/tools/apply_d2_geometry_and_subsets.py
  geometry_evidence=$repo_root/compliance/evidence/d2-geometry-and-subsets
  font_tool=$repo_root/compliance/tools/apply_d2_font_remedy.py
  font_evidence=$repo_root/compliance/evidence/d2-font-name-remedy
  font_patch=$repo_root/compliance/evidence/d2-font-replacement/chroma-liberation-mono.patch
fi

[[ "$("$go_root/bin/go" version)" == 'go version go1.24.6 darwin/arm64' ]] || {
  echo 'Expected Go 1.24.6 darwin/arm64' >&2
  exit 1
}
if [[ "$preferred" == true ]]; then
  identities=$(python3 - "$preferred_receipt" "$go_root" "$crc_receipt" <<'PY'
import hashlib
import json
from pathlib import Path
import sys

preferred = json.loads(Path(sys.argv[1]).read_bytes())
sdk = Path(sys.argv[2])
receipt = json.loads(Path(sys.argv[3]).read_bytes())
for name, source in receipt['source_files'].items():
    path = sdk / name.removeprefix('go/')
    if hashlib.sha256(path.read_bytes()).hexdigest() != source['replacement_sha256']:
        raise SystemExit(f'Go SDK does not contain the reviewed fallback: {name}')
if 'preferred_source_archive' in preferred:
    print(preferred['preferred_source_archive']['sha256'], preferred['native_archive']['sha256'])
else:
    print(preferred['archive_sha256'], preferred['universal_archive_sha256'])
PY
)
  read -r expected expected_native <<< "$identities"
  [[ -f "$d2_source" && "$(shasum -a 256 "$d2_source" | awk '{print $1}')" == "$expected" ]] || {
    echo 'Preferred D2 source archive identity differs' >&2
    exit 1
  }
elif [[ -f "$d2_source" ]]; then
  [[ "$(shasum -a 256 "$d2_source" | awk '{print $1}')" == \
    '91e4234ad509b7e673a19541feda2b66f88311b3c6dd9f8257a0d2e350922391' ]] || {
    echo 'D2 source archive differs from the pinned input' >&2
    exit 1
  }
else
  [[ "$(git -C "$d2_source" rev-parse HEAD)" == '581c91096b62d644fb5168313142c836b7e68e74' ]] || {
    echo 'D2 source revision differs from the pinned input' >&2
    exit 1
  }
fi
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
if [[ -f "$d2_source" ]]; then
  tar -xzf "$d2_source" --strip-components 1 -C "$stage/d2-source"
else
  git -C "$d2_source" archive HEAD | tar -xf - -C "$stage/d2-source"
fi
if [[ "$preferred" == false ]]; then
  # This branch preserves the previous geometry-only build. Use the verified
  # current preferred archive for the new JavaScript correspondence build.
  python3 "$font_tool" "$stage/d2-source" --evidence "$font_evidence"
  python3 "$elk_tool" "$stage/d2-source" --evidence "$elk_evidence"
  python3 "$geometry_tool" "$stage/d2-source" --evidence "$geometry_evidence"
fi
unzip -q "$chroma_zip" -d "$stage"
mv "$stage/github.com/alecthomas/chroma/v2@v2.14.0" "$stage/chroma-v2.14.0"
patch -s -d "$stage/chroma-v2.14.0" -p1 < "$font_patch"
[[ "$(shasum -a 256 "$stage/chroma-v2.14.0/formatters/svg/font_liberation_mono.go" | awk '{print $1}')" == \
  '955ccc3be32e9d7a1b017ad9cb3cb895bad868bf38e9e9ecdacee864e7ab5056' ]] || {
  echo 'Patched Chroma font source differs from the reviewed result' >&2
  exit 1
}
cp "$bridge/main.go" "$bridge/go.mod" "$bridge/go.sum" "$stage/bridge/"
if [[ "$preferred" == true ]]; then
  cat >> "$stage/bridge/go.mod" <<'EOF'

replace github.com/lucasb-eyer/go-colorful => ../d2-source/module-overrides/go-colorful

replace github.com/mazznoer/csscolorparser => ../d2-source/module-overrides/csscolorparser

replace github.com/dop251/goja => ../d2-source/module-overrides/goja
EOF
fi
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
if [[ "$preferred" == true ]]; then
  [[ "$(shasum -a 256 "$stage/universal/libd2.a" | awk '{print $1}')" == "$expected_native" ]] || {
    echo 'Rebuilt current D2 native library digest differs' >&2
    exit 1
  }
fi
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
