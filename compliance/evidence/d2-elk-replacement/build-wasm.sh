#!/bin/sh
set -eu
if [ "$#" -lt 4 ] || [ "$#" -gt 5 ]; then
  echo 'usage: build-wasm.sh GO_ROOT VERIFIED_GO_MODULE_CACHE PATCHED_D2_SOURCE OUTPUT_WASM [RUNTIME_RECEIPT]' >&2
  exit 2
fi
go_root="$(cd "$1" && pwd -P)"
modules="$(cd "$2" && pwd -P)"
source="$(cd "$3" && pwd -P)"
output="$(cd "$(dirname "$4")" && pwd -P)/$(basename "$4")"
[ ! -e "$output" ]
[ "$("$go_root/bin/go" version)" = 'go version go1.24.6 darwin/arm64' ]
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT HUP INT TERM
stage=$(cd "$stage" && pwd -P)
mkdir "$stage/home" "$stage/tmp" "$stage/cache"
python3 - "$stage" <<'PY'
from pathlib import Path
import json,sys
root=Path(sys.argv[1]);path=root/'isolate.sb'
path.write_text('(version 1)\n(allow default)\n(deny network*)\n(deny file-write*)\n'
                f'(allow file-write* (subpath {json.dumps(str(root))}) (subpath "/dev/null"))\n')
PY
(
  cd "$source"
  /usr/bin/sandbox-exec -f "$stage/isolate.sb" /usr/bin/env -i PATH=/usr/bin:/bin HOME="$stage/home" TMPDIR="$stage/tmp" GOROOT="$go_root" GOMODCACHE="$modules" GOCACHE="$stage/cache" GOPROXY=off GOSUMDB=off GOTOOLCHAIN=local GOENV=off GOWORK=off CGO_ENABLED=0 GOOS=js GOARCH=wasm "$go_root/bin/go" build -trimpath -mod=readonly -buildvcs=false -ldflags='-s -w -X oss.terrastruct.com/d2/d2js/d2wasm.jsVersion=0.1.33 -X oss.terrastruct.com/d2/lib/version.Version=v0.6.10-0.20250817190149-581c91096b62+dirty' -o "$stage/candidate.wasm" ./d2js
)
expected=7c6891572ba3b3d99e31bc5f46f567877fd0100a5a93bc8f16cfb702a7bdb29a
if [ "$#" -eq 5 ]; then
  expected=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["wasm_sha256"])' "$5")
fi
[ "$(shasum -a 256 "$stage/candidate.wasm" | awk '{print $1}')" = "$expected" ]
cp "$stage/candidate.wasm" "$output"
shasum -a 256 "$output"
