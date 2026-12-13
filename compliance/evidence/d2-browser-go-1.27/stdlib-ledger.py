"""Emit the Go standard-library source files the compiler selects for GOOS=js GOARCH=wasm ./d2js.
Usage: stdlib_ledger.py GO_ROOT MODULE_CACHE SOURCE_DIR > ledger.tsv  (rows: path bytes sha256)"""
import hashlib, json, os, subprocess, sys
goroot, cache, src = sys.argv[1:4]
env = dict(PATH='/usr/bin:/bin', HOME='/tmp', GOROOT=goroot, GOMODCACHE=cache, GOPROXY='off', GOSUMDB='off',
           GOTOOLCHAIN='local', GOENV='off', GOWORK='off', CGO_ENABLED='0', GOOS='js', GOARCH='wasm',
           GOFLAGS='-mod=readonly', GOCACHE='/tmp/stdlib-ledger-cache')
out = subprocess.run([goroot + '/bin/go', 'list', '-deps', '-json', './d2js'], cwd=src, env=env,
                     check=True, capture_output=True).stdout
dec = json.JSONDecoder(); text = out.decode(); i = 0; files = set()
while i < len(text):
    while i < len(text) and text[i].isspace(): i += 1
    if i >= len(text): break
    pkg, i = dec.raw_decode(text, i)
    if not pkg.get('Standard'): continue
    for key in ('GoFiles', 'CgoFiles', 'SFiles', 'HFiles', 'CFiles', 'EmbedFiles', 'SysoFiles'):
        for name in pkg.get(key) or ():
            files.add(os.path.join(pkg['Dir'], name))
for path in sorted(files):
    rel = 'go/' + os.path.relpath(path, goroot)
    data = open(path, 'rb').read()
    print(f'{rel}\t{len(data)}\t{hashlib.sha256(data).hexdigest()}')
