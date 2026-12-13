#!/bin/sh
# Replay the revision 10 browser build from the archive alone, offline after the inputs.
# usage: replay-linux.sh ARCHIVE MODULE_INPUTS GO_1_27_5_ROOT WORK
#   MODULE_INPUTS holds regexp2.zip, freetype.zip and pprof.zip from proxy.golang.org (revision 9 notes).
#   GO_1_27_5_ROOT is an official Go 1.27.5 distribution. WORK must not exist.
set -eu
archive=$(realpath "$1"); inputs=$(realpath "$2"); go_official=$(realpath "$3"); work="$4"
mkdir "$work"; work=$(realpath "$work")
mkdir "$work/offer" "$work/d2-source" "$work/chroma" "$work/home"
tar xzf "$archive" -C "$work/offer"
offer="$work/offer"
goenv() { /usr/bin/env -i PATH=/usr/bin:/bin HOME="$work/home" GOMODCACHE="$work/modcache" GOCACHE="$work/gocache" \
  GOSUMDB=off GOTOOLCHAIN=local GOWORK=off GOENV=off "$@"; }

# Revision 9 module cache.
python3 -I "$offer/build/seed_d2_module_proxy.py" --archive "$archive" --include-native \
  --upstream-module-dir "$inputs" --output "$work/proxy" > "$work/modules.json"
python3 -I -c 'import json,sys; print("\n".join(m["module"]+"@"+m["version"] for m in json.load(open(sys.argv[1]))["modules"]))' \
  "$work/modules.json" > "$work/modules.txt"
( cd "$work/home" && goenv GOPROXY="file://$work/proxy" xargs "$go_official/bin/go" mod download < "$work/modules.txt" )

# The five changed modules.
cp -R "$offer/preferred-source/go-module-proxy-r10/." "$work/modcache/cache/download/"
( cd "$work/home" && goenv GOPROXY=off "$go_official/bin/go" mod download golang.org/x/text@v0.45.0 )

# Country-code table: the projection must equal the published x/text v0.45.0 file.
python3 -I "$offer/build/project_d2_cctld.py" "$offer/original-review/modules/14/source.zip" \
  "$offer/evidence/d2-script-correspondence/cctld-wikidata-snapshot.json" --output "$work/tables.go"
cmp "$work/tables.go" "$work/modcache/golang.org/x/text@v0.45.0/internal/language/tables.go"

# D2 browser source and the patched Chroma sibling.
tar xzf "$offer/preferred-source/mostlytext-d2-browser-source.tar.gz" --strip-components=1 -C "$work/d2-source"
( cd "$work/chroma" && unzip -q "$work/proxy/github.com/alecthomas/chroma/v2/@v/v2.14.0.zip" )
mv "$work/chroma/github.com/alecthomas/chroma/v2@v2.14.0" "$work/chroma-v2.14.0"
chmod -R u+w "$work/chroma-v2.14.0"
patch -p1 -s -d "$work/chroma-v2.14.0" < "$offer/patches/chroma-liberation-mono.patch"

# SDK copy with the preferred-source files, then the build.
python3 -I "$offer/build/install_d2_go_sdk_files.py" "$go_official" \
  "$offer/preferred-source/go1.27.5-mostlytext.tar.gz" "$offer/preferred-source/browser-replay.json" "$work/sdk"
sh "$offer/build/build-wasm-linux.sh" "$work/sdk" "$work/modcache" "$work/d2-source" "$work/d2.wasm"
expected=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["browser_wasm_sha256"])' \
  "$offer/preferred-source/browser-replay.json")
echo "$expected  $work/d2.wasm" | sha256sum -c
