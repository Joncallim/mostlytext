// Compare Dagre layouts from D2's script before and after the Lodash refresh.
// usage: node verify-layouts.cjs BEFORE_DAGRE_JS AFTER_DAGRE_JS
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const [beforePath, afterPath] = process.argv.slice(2);
assert.ok(beforePath && afterPath && process.argv.length === 4, 'usage: node verify-layouts.cjs BEFORE AFTER');
const load = path => {
  const context = vm.createContext({ exports: {}, module: { exports: {} } });
  vm.runInContext(fs.readFileSync(path, 'utf8'), context, { timeout: 2000 });
  return context.module.exports;
};
const before = load(beforePath);
const after = load(afterPath);
let checks = 0;
const layout = (dagre, index, rankdir, acyclicer, clusters) => {
  const graph = new dagre.graphlib.Graph({ compound: true, multigraph: true });
  graph.setGraph({ rankdir, acyclicer, ranker: ['network-simplex', 'tight-tree', 'longest-path'][index % 3] });
  graph.setDefaultEdgeLabel(() => ({}));
  for (let node = 0; node < 16; node++) {
    graph.setNode('n' + node, { width: 32 + node, height: 20 + (node % 4) * 3 });
  }
  if (clusters) {
    for (let group = 0; group < 3; group++) graph.setNode('g' + group, {});
    for (let node = 0; node < 12; node++) graph.setParent('n' + node, 'g' + (node % 3));
  }
  for (let node = 0; node < 16; node++) {
    graph.setEdge('n' + node, 'n' + ((node + 1) % 16), { weight: 1 + (node * index) % 7, minlen: 1, width: 10, height: 6, labelpos: 'c' });
    graph.setEdge('n' + node, 'n' + ((node + index % 13 + 2) % 16), { weight: 2 + (node * node) % 11, minlen: 1 + (node % 2) }, 'second');
  }
  dagre.layout(graph);
  const result = JSON.stringify(dagre.graphlib.json.write(graph));
  assert.ok(!result.includes('null'));
  return result;
};
for (let index = 1; index <= 60; index++) {
  for (const rankdir of ['TB', 'LR', 'BT', 'RL']) {
    for (const acyclicer of ['greedy', 'dfs']) {
      for (const clusters of [false, true]) {
        assert.equal(layout(before, index, rankdir, acyclicer, clusters), layout(after, index, rankdir, acyclicer, clusters),
          [index, rankdir, acyclicer, clusters].join('/'));
        checks++;
      }
    }
  }
}
console.log(JSON.stringify({ layouts_compared: checks, differences: 0 }));
