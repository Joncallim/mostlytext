import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

patterns = re.compile(rb'/emsdk/upstream/[^\\\s]+')
paths = set()
for argument in sys.argv[2:]:
    path = Path(argument)
    inputs = path.rglob('*.Plo') if path.is_dir() else [path]
    for deps in inputs:
        if deps.stat().st_size > 20:
            paths.update(match.decode().rstrip(':') for match in patterns.findall(deps.read_bytes()))
records = {}
for name in sorted(paths):
    path = Path(name)
    resolved = path.resolve(strict=True)
    if not resolved.is_relative_to('/emsdk/upstream') or not resolved.is_file():
        raise ValueError(f'Unexpected compiler dependency: {name}')
    data = resolved.read_bytes()
    records[name] = {'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(), 'resolved': str(resolved)}
report = {'headers': records, 'clang': subprocess.check_output(['/emsdk/upstream/bin/clang', '--version'], text=True)}
Path(sys.argv[1]).write_text(json.dumps(report, indent=2, sort_keys=True) + '\n')
