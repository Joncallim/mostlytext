#!/bin/sh
# Linux analogue of evidence/d2-elk-replacement/build-wasm.sh: same offline env and flags, no macOS sandbox-exec.
set -eu
go_root="$1"; modules="$2"; source="$3"; output="$4"
stage=$(mktemp -d); trap 'rm -rf "$stage"' EXIT
mkdir "$stage/home" "$stage/tmp" "$stage/cache"
( cd "$source" && /usr/bin/env -i PATH=/usr/bin:/bin HOME="$stage/home" TMPDIR="$stage/tmp" GOROOT="$go_root" GOMODCACHE="$modules" GOCACHE="$stage/cache" GOPROXY=off GOSUMDB=off GOTOOLCHAIN=local GOENV=off GOWORK=off CGO_ENABLED=0 GOOS=js GOARCH=wasm "$go_root/bin/go" build -trimpath -mod=readonly -buildvcs=false -ldflags="-s -w -X oss.terrastruct.com/d2/d2js/d2wasm.jsVersion=0.1.33 -X oss.terrastruct.com/d2/lib/version.Version=${D2_VERSION:-v0.6.10-0.20250817190149-581c91096b62+dirty}" -o "$stage/candidate.wasm" ./d2js )
cp "$stage/candidate.wasm" "$output"; sha256sum "$output"
