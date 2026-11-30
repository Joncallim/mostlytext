from pathlib import Path

source = Path('work/melk')
target = Path('work/src')
sources = sorted(source.rglob('*.java'))
assert len(sources) == 23, len(sources)
for generated in sources:
    result = target / generated.relative_to(source)
    assert not result.exists(), result
    result.parent.mkdir(parents=True, exist_ok=True)
    result.write_bytes(generated.read_bytes())
