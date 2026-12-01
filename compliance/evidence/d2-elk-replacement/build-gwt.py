"""Compile the exact pinned GWT worker from a verified prepared ELK tree."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

here = Path(__file__).resolve().parent
expected = '9cfdc0f2318b646b7e37f7bb96c961ceacf57e882b85ee9489bdaf52b6417469'
expected_diagnostic = 'bb44136951bb4b105966eb3063f721c6fa273aa067756e4e50cbc2df11f53de6'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('jdk_home', type=Path)
parser.add_argument('prepared_tree', type=Path)
parser.add_argument('jar_root', type=Path)
parser.add_argument('output_worker', type=Path)
parser.add_argument('--report-directory', type=Path)
parser.add_argument('--attribution-map', action='store_true',
                    help='produce the diagnostic worker and source map for statement matching')
args = parser.parse_args()
jdk = args.jdk_home.resolve(strict=True)
prepared = args.prepared_tree.resolve(strict=True)
output = args.output_worker.resolve()
report = args.report_directory.resolve() if args.report_directory else None
if args.attribution_map and not report:
    parser.error('--attribution-map requires --report-directory')
if output.exists() or (report and report.exists()):
    parser.error('output paths must be new')
receipt = json.loads((here / 'gradle-receipt.json').read_text())
required = {row['name'] for phase in ('compile', 'runtime')
            for row in receipt['classpaths'][f'gradle_{phase}']}
verified = {}
for path in sorted(args.jar_root.resolve(strict=True).rglob('*.jar')):
    if path.name in required:
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        verified[(path.name, digest)] = path

def classpath(phase):
    rows = receipt['classpaths'][f'gradle_{phase}']
    for row in rows:
        if (row['name'], row['sha256']) not in verified:
            raise SystemExit(f"Missing pinned {phase} JAR {row['name']} {row['sha256']}")
    return os.pathsep.join(str(verified[(row['name'], row['sha256'])]) for row in rows)

layout = ('src', 'elk', 'wrap', 'melk', 'xtend-gen')
expected_inputs = json.loads((here / 'prepared-inputs.json').read_text())
found_inputs = {
    path.relative_to(prepared).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
    for directory in layout for path in (prepared / directory).rglob('*')
    if path.is_file() and path.suffix != '._trace'
}
if expected_inputs != found_inputs:
    differences = sorted(name for name in expected_inputs.keys() | found_inputs.keys()
                         if expected_inputs.get(name) != found_inputs.get(name))
    raise SystemExit('Prepared source tree differs: ' + ', '.join(differences[:12]))
with tempfile.TemporaryDirectory(prefix='mostlytext-elk-gwt-') as stage_path:
    stage = Path(stage_path).resolve()
    for directory in layout:
        shutil.copytree(prepared / directory, stage / directory)
    for directory in ('home', 'tmp', 'classes'):
        (stage / directory).mkdir()
    trees = ('src', 'xtend-gen')
    java_files = sorted(path.relative_to(stage).as_posix()
                        for tree in trees for path in (stage / tree).rglob('*.java'))
    (stage / 'java-files.txt').write_text('\n'.join(java_files) + '\n')
    profile = stage / 'compile.sb'
    profile.write_text('(version 1)\n(allow default)\n(deny network*)\n(deny file-write*)\n'
                       f'(allow file-write* (subpath {json.dumps(str(stage))}) (subpath "/dev/null"))\n')
    env = {'HOME': str(stage/'home'), 'PATH': '/usr/bin:/bin', 'LC_ALL': 'en_US.UTF-8',
           'TMPDIR': str(stage/'tmp'), 'JAVA_HOME': str(jdk)}

    def run(binary, *options):
        subprocess.run(['/usr/bin/sandbox-exec', '-f', str(profile), str(jdk/'bin'/binary), *options],
                       cwd=stage, env=env, check=True)

    vm = (f'-Duser.home={stage/"home"}', f'-Djava.io.tmpdir={stage/"tmp"}')
    run('javac', *(f'-J{x}' for x in vm), '-sourcepath', 'src:xtend-gen', '-encoding', 'UTF-8',
        '-source', '8', '-target', '8', '-proc:none', '-cp', classpath('compile'), '-d', 'classes', '@java-files.txt')
    report_flags = ['-compileReport', '-extra', 'extras'] if report else []
    if args.attribution_map:
        report_flags.extend(['-XenableJsonSoyc', '-gen', 'gen'])
    run('java', '-Xmx2G', *vm, '-Djava.awt.headless=true', '-cp', f'elk:wrap:melk:xtend-gen:classes:{classpath("runtime")}',
        'com.google.gwt.dev.Compiler', 'org.eclipse.elk.js.ElkJs', '-war', 'dist', *report_flags)
    worker = (stage/'dist'/'elk'/'elk-worker.js').read_bytes()
    expected_digest = expected_diagnostic if args.attribution_map else expected
    if hashlib.sha256(worker).hexdigest() != expected_digest:
        raise SystemExit('Controlled worker digest differs from the reviewed output')
    with output.open('xb') as handler:
        handler.write(worker)
    if report:
        shutil.copytree(stage/'extras'/'elk', report)
        if args.attribution_map:
            shutil.copytree(stage/'gen', report/'gen')
    print(expected_digest, output)
