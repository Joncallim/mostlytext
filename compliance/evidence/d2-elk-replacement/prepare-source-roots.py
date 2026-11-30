from pathlib import Path
import re

outside = {'ElkGraphJson.java', 'JsonAdapter.xtend', 'JsonExporter.xtend', 'AlgorithmFactory.java',
           'ElkGraphResource.java', 'ElkGraphXMIHelper.java', 'ElkGraphXMISave.java',
           'ElkGraphResourceFactory.java', 'SVGImage.java'}
source = Path('elk-0.8.1/plugins')
targets = ('core', 'graph', 'graph.json', 'alg.common', 'alg.disco', 'alg.force', 'alg.layered', 'alg.mrtree',
           'alg.rectpacking', 'alg.radial', 'alg.spore')
trees = {}
wrapper = set()
for module in targets:
    root = source / f'org.eclipse.elk.{module}' / 'src'
    for path in sorted(root.rglob('*')):
        if path.suffix in {'.java', '.melk', '.xtend'} and path.name not in outside:
            key = path.relative_to(root)
            data = re.sub(rb'// elkjs-exclude-start(.+?)elkjs-exclude-end', b'', path.read_bytes(), flags=re.I|re.S)
            assert key not in trees
            trees[key] = data
for module in ('java-additional', 'java'):
    root = Path('elkjs-0.8.2/src') / module
    for path in sorted(root.rglob('*')):
        if path.is_file():
            key = path.relative_to(root)
            assert key not in trees
            trees[key] = path.read_bytes()
            if module == 'java':
                wrapper.add(key)
assert len(trees) == 609, len(trees)
for key, data in trees.items():
    target = Path('work/src') / key
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(data)
    source_root = 'wrap' if key in wrapper else 'elk'
    split = Path('work') / source_root / key
    split.parent.mkdir(parents=True, exist_ok=True)
    split.write_bytes(data)
