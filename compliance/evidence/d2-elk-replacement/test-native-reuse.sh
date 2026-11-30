#!/bin/sh
set -eu
if [ "$#" -ne 4 ]; then
  echo 'usage: test-native-reuse.sh REFERENCE_FRAMEWORK CANDIDATE_FRAMEWORK FIXTURE OUTPUT_DIR' >&2
  exit 2
fi
baseline="$(cd "$1" && pwd)/macos-arm64_x86_64"
candidate="$(cd "$2" && pwd)/macos-arm64_x86_64"
fixture=$3
output=$4
here="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
mkdir "$output"
output="$(cd "$output" && pwd -P)"
mkdir "$output/tmp" "$output/home"
sdk=$(xcrun --sdk macosx --show-sdk-path)
clang=$(xcrun --find clang)
python3 - "$output" <<'PY'
import json
from pathlib import Path
import sys
root=Path(sys.argv[1]);profile=root/'isolate.sb'
profile.write_text('(version 1)\n(allow default)\n(deny network*)\n(deny file-write*)\n'
                   f'(allow file-write* (subpath {json.dumps(str(root))}) (subpath "/dev/null"))\n')
PY
isolated() {
  /usr/bin/sandbox-exec -f "$output/isolate.sb" /usr/bin/env -i PATH=/usr/bin:/bin HOME="$output/home" TMPDIR="$output/tmp" "$@"
}
for architecture in arm64 x86_64; do
  for version in baseline candidate; do
    if [ "$version" = baseline ]; then archive=$baseline; else archive=$candidate; fi
    binary="$output/$architecture-$version"
    isolated "$clang" -arch "$architecture" -isysroot "$sdk" -I "$archive/Headers" "$here/repeated-quicklook.c" "$archive/libd2.a" -framework CoreFoundation -framework Security -lresolv -o "$binary"
    isolated "$binary" < "$fixture" > "$binary.svg" 2> "$binary.stderr"
    test ! -s "$binary.stderr"
  done
  cmp "$output/$architecture-baseline.svg" "$output/$architecture-candidate.svg"
  shasum -a 256 "$output/$architecture-candidate.svg"
  printf '%s: 4 byte-identical renders and 3 identical failure recoveries within each process\n' "$architecture"
done
