#!/bin/bash
set -euo pipefail

if [[ $# != 4 ]]; then
  echo "usage: $0 GO_ROOT D2_GIT_CHECKOUT GO_MODULE_CACHE OUTPUT_XCFRAMEWORK" >&2
  exit 2
fi

go_root=$1
d2_checkout=$2
module_cache=$3
output=$4
repo_root=$(cd "$(dirname "$0")/../.." && pwd)
bridge=$repo_root/compliance/evidence/d2-native-quicklook/bridge

[[ "$("$go_root/bin/go" version)" == 'go version go1.24.6 darwin/arm64' ]] || {
  echo 'Expected Go 1.24.6 darwin/arm64' >&2
  exit 1
}
[[ "$(git -C "$d2_checkout" rev-parse HEAD)" == '581c91096b62d644fb5168313142c836b7e68e74' ]] || {
  echo 'D2 source revision differs from the pinned input' >&2
  exit 1
}
chroma_zip=$module_cache/cache/download/github.com/alecthomas/chroma/v2/@v/v2.14.0.zip
font_patch=$repo_root/compliance/evidence/d2-font-replacement/chroma-liberation-mono.patch
[[ "$(shasum -a 256 "$chroma_zip" | awk '{print $1}')" == \
  '1fc346b3317079b8c8ab6927cd3f3da494561116f0e9613a08a714bd9cfbd76a' && \
  "$(shasum -a 256 "$font_patch" | awk '{print $1}')" == \
  '5c37b1b89796e190aa07ebe96642bf1b0d0743291d96e41ad7328b1c70285f7e' ]] || {
  echo 'Chroma input or font patch differs from the reviewed input' >&2
  exit 1
}
[[ -d "$module_cache" && -f "$bridge/go.sum" ]] || exit 1

stage=$(mktemp -d "${TMPDIR:-/tmp/}mostlytext-d2-native.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/d2-source" "$stage/bridge" "$stage/headers"
git -C "$d2_checkout" archive HEAD | tar -xf - -C "$stage/d2-source"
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
