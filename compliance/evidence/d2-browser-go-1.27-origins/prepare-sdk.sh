#!/bin/sh
# Make the disposable Go SDK copy used for the browser d2.wasm: the official
# Go 1.27.5 SDK with compress/flate/token.go replaced as go-flate-log2.patch says.
set -eu
go_root="$1"; output="$2"; here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
test ! -e "$output"
cp -R "$go_root" "$output"
token="$output/src/compress/flate/token.go"
echo "19c2dabd2e911839dc74c9f63131eb092cdc053c4bddf6654310d6b5da70e3be  $token" | sha256sum -c -
chmod u+w "$token" "$(dirname "$token")"
patch -p2 -s -d "$output" < "$here/go-flate-log2.patch"
chmod 0644 "$token"
echo "43a18957738468a3cd8663afa61a399ba3f08a0b751136a7f0b3a12ddf0b0979  $token" | sha256sum -c -
