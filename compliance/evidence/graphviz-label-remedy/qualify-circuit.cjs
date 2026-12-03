'use strict';
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const { readFileSync } = require('node:fs');
const [baseline, candidate] = process.argv.slice(2);
const sha = data => createHash('sha256').update(data).digest('hex');
const baselineHash = '2c2f9220af57f2e9b5dacb17905f9ff5f9107cb9a9264e3032275b58cd8d7a92';
assert.equal(sha(readFileSync(baseline)), baselineHash);
const graphs = {
  weightedCycle: 'A -- B [len=1]; B -- C [len=7]; C -- D [len=1]; D -- A [len=4]; A -- C [len=2]; D -- E [len=3]',
  disconnected: 'A -- B -- C; D -- E; F',
  oneNode: 'A',
  triangle: 'A -- B -- C -- A',
  weightSkew: 'A -- B [len=0.01]; B -- C [len=50]; C -- A [len=1]; C -- D [len=3]; A -- D [len=0.3]',
};

async function renderLayouts(resource, layoutMode) {
  const graphviz = await require(resource).instance();
  const results = [];
  for (const [name, edges] of Object.entries(graphs)) {
    if (layoutMode === 'KK' && ['disconnected', 'oneNode'].includes(name)) continue;
    const cases = {};
    for (const model of ['circuit', 'shortpath']) {
      const text = 'graph G { graph [start=42, model=' + model
        + (layoutMode ? ', mode=' + layoutMode : '') + ']; ' + edges + ' }';
      const result = graphviz.render(text, { engine: 'neato', format: 'json' });
      assert.equal(result.status, 'success', name + ' / ' + model + ' / ' + JSON.stringify(result.errors));
      if (layoutMode === 'KK' && model === 'circuit') {
        assert.doesNotMatch(JSON.stringify(result.errors), /circuit model|disconnected/i, name);
      }
      const graph = JSON.parse(result.output);
      const positions = graph.objects.map(node => [node.name, node.pos.split(',').map(Number)]);
      assert.ok(positions.every(([, numbers]) => numbers.every(Number.isFinite)), name);
      cases[model] = { source_sha256: sha(text), positions, diagnostic_messages: result.errors };
    }
    results.push({ fixture: name, modes: cases, differing_geometry:
      JSON.stringify(cases.circuit.positions) !== JSON.stringify(cases.shortpath.positions) });
  }
  assert.ok(results.some(row => row.differing_geometry), 'circuit option produced no observable difference');
  return results;
}
async function main() {
  const candidateHash = sha(readFileSync(candidate));
  assert.notEqual(candidateHash, baselineHash);
  const expected = await renderLayouts(baseline);
  const actual = await renderLayouts(candidate);
  assert.deepEqual(actual, expected);
  const kamadaKawai = await renderLayouts(candidate, 'KK');
  console.log(JSON.stringify({ baselineHash, candidateHash, cases: actual, kamadaKawai }, null, 2));
}

main().catch(error => { console.error(error); process.exitCode = 1; });
