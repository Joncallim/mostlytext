'use strict';
const assert = require('node:assert/strict');
const {createHash} = require('node:crypto');
const fs = require('node:fs');
const {performance} = require('node:perf_hooks');
const [baselinePath, candidatePath] = process.argv.slice(2);
assert.ok(baselinePath && candidatePath);
const sha = body => createHash('sha256').update(body).digest('hex');
const digest = name => sha(fs.readFileSync(name));
const baselineHash = digest(baselinePath);
const candidateHash = digest(candidatePath);
assert.equal(baselineHash, 'c857641af952c8f82ac7243917f8563959046e5cfc44d7e84eff9a2b470f5eab');
assert.notEqual(baselineHash, candidateHash);

function fixture(count) {
  const nodes = Array.from({length: count}, (_, i) =>
    `n${i} [pos="${i % 10 * 0.8},${Math.floor(i / 10) * 0.6}!",xlabel="External_label_${i}"];`);
  return 'digraph { graph [forcelabels=true, overlap=true]; node [shape=box,width=0.5,height=0.3,label=""];\n' +
    nodes.join('\n') + '\n}';
}

function summarize(result, count) {
  assert.equal(result.status, 'success');
  const {objects} = JSON.parse(result.output);
  assert.equal(objects.length, count);
  const text = objects.map((row, i) => {
    assert.equal(row.name, 'n' + i);
    assert.equal(row.xlabel, 'External_label_' + i);
    const drawing = row._ldraw_.find(op => op.op === 'T' && op.text === row.xlabel);
    const font = row._ldraw_.find(op => op.op === 'F');
    const [x, y] = row.xlp.split(',').map(Number);
    assert.ok([x, y, drawing.width, font.size].every(Number.isFinite));
    return {x, y, width: drawing.width, height: font.size};
  });
  let overlaps = 0;
  for (let i = 0; i < text.length; ++i) {
    for (const other of text.slice(0, i)) {
      const a = text[i];
      if (Math.abs(a.x - other.x) < (a.width + other.width) / 2 &&
          Math.abs(a.y - other.y) < (a.height + other.height) / 2) {
        ++overlaps;
      }
    }
  }
  return overlaps;
}

(async () => {
  const {instance: old} = require(baselinePath);
  const {instance: next} = require(candidatePath);
  const baseline = await old();
  const candidate = await next();
  const controls = [
    {dot: 'digraph { a -> b -> c }', engine: 'dot'},
    {dot: 'graph { a -- b; a -- c; d }', engine: 'neato'},
    {dot: 'digraph { subgraph cluster_a { a -> b }; b -> c [style=tapered,penwidth=4] }', engine: 'dot'},
  ];
  for (const {dot, engine} of controls) {
    assert.equal(candidate.render(dot, {engine, format: 'svg'}).output,
      baseline.render(dot, {engine, format: 'svg'}).output);
  }
  const cases = [];
  for (const count of [63, 64, 65, 66, 128]) {
    const dot = fixture(count);
    const options = {engine: 'neato', format: 'json'};
    const old = baseline.render(dot, options);
    const start = performance.now();
    const current = candidate.render(dot, options);
    const elapsed = performance.now() - start;
    const oldOverlaps = summarize(old, count);
    const currentOverlaps = summarize(current, count);
    const svg = {engine: 'neato', format: 'svg'};
    assert.equal(candidate.render(dot, options).output, current.output);
    assert.match(candidate.render(dot, svg).output, /<svg\b/);
    if (count <= 64) {
      assert.equal(current.output, old.output);
    } else {
      assert.ok(currentOverlaps < oldOverlaps, `label overlap did not improve at ${count}`);
    }
    cases.push({count, dotSha256: sha(dot), oldOverlaps, currentOverlaps, elapsed,
      oldSvgSha256: sha(baseline.render(dot, svg).output), currentSvgSha256: sha(candidate.render(dot, svg).output)});
  }
  assert.equal(candidate.render('digraph {', {engine: 'dot'}).status, 'failure');
  assert.equal(candidate.render(controls[0].dot, {engine: 'dot', format: 'svg'}).status, 'success');
  console.log(JSON.stringify({baselineHash, candidateHash, controls: controls.length, cases}, null, 2));
})().catch(error => { console.error(error); process.exitCode = 1; });
