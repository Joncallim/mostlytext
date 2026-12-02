'use strict';
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');

const resource = process.argv[2];
const hash = bytes => createHash('sha256').update(bytes).digest('hex');
const identity = hash(fs.readFileSync(resource));
assert.equal(identity, 'e5a392d6ccfb21472e7319f8826575790e49a3a0a4f589b749ca799721b4482c');
const fixtures = {
  diamond: 'digraph { graph [splines=ortho]; node [shape=box]; Alpha -> Beta; Alpha -> Gamma; Beta -> Delta; Gamma -> Delta; }',
  route: 'digraph { graph [splines=ortho, rankdir=LR]; node [shape=box]; A -> B -> C -> D; D -> B; A -> D; }',
  cluster: 'digraph { graph [splines=ortho]; node [shape=box]; subgraph cluster_0 { Local -> Child; } External -> Local; Child -> External; }',
};

async function main() {
  const renderer = await require(resource).instance();
  const results = [];
  for (const [fixture, source] of Object.entries(fixtures)) {
    const result = renderer.render(source, { engine: 'dot', format: 'json' });
    assert.equal(result.status, 'success');
    const graph = JSON.parse(result.output);
    let corners = 0;
    for (const edge of graph.edges) {
      const route = edge._draw_.find(op => op.op === 'b');
      assert.ok(route && route.points.length > 1, fixture);
      let direction;
      for (let index = 1; index < route.points.length; index += 1) {
        const [x, y] = route.points[index - 1];
        const [nextX, nextY] = route.points[index];
        assert.ok([x, y, nextX, nextY].every(Number.isFinite));
        const horizontal = Math.abs(nextY - y) <= 0.02;
        const vertical = Math.abs(nextX - x) <= 0.02;
        assert.ok(horizontal || vertical, fixture);
        if (horizontal === vertical) continue;
        const next = horizontal ? 'horizontal' : 'vertical';
        if (direction && next !== direction) corners += 1;
        direction = next;
      }
    }
    const control = renderer.render(source.replace('splines=ortho', 'splines=polyline'), {
      engine: 'dot', format: 'json',
    });
    assert.equal(control.status, 'success');
    const segments = JSON.parse(control.output).edges.map(edge => edge._draw_.find(op => op.op === 'b').points);
    const orthogonal = graph.edges.map(edge => edge._draw_.find(op => op.op === 'b').points);
    assert.notDeepEqual(segments, orthogonal, fixture);
    results.push({ fixture, source_sha256: hash(source), output_sha256: hash(result.output),
      nodes: graph.objects.length, edges: graph.edges.length, corners });
  }
  assert.ok(results.some(result => result.corners > 0));
  console.log(JSON.stringify({ renderer_sha256: identity, results }, null, 2));
}
main().catch(error => { console.error(error); process.exitCode = 1; });
