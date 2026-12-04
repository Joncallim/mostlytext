const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const [beforePath, afterPath] = process.argv.slice(2);
assert.ok(beforePath && afterPath && process.argv.length === 4,
  "usage: node verify-dagre-layouts.cjs ORIGINAL_DAGRE_JS PROJECTED_DAGRE_JS");
const load = path => {
  const context = vm.createContext({ exports: {}, module: { exports: {} } });
  vm.runInContext(fs.readFileSync(path, 'utf8'), context, { timeout: 2000 });
  return context.module.exports;
};
const before = load(beforePath);
const after = load(afterPath);
assert.equal(typeof before.graphlib.alg.prim, 'function');
assert.equal(typeof before.graphlib.alg.dijkstra, 'function');
assert.deepEqual(Object.keys(after.graphlib.alg).sort(), ['postorder', 'preorder']);
for (let index = 1; index <= 60; index++) {
  for (const rankdir of ['TB', 'LR']) {
    for (const acyclicer of ['greedy', 'dfs']) {
      const layout = dagre => {
        const graph = new dagre.graphlib.Graph({ compound: true, multigraph: true });
        graph.setGraph({ rankdir, acyclicer });
        graph.setDefaultEdgeLabel(() => ({}));
        for (let node = 0; node < 16; node++) {
          graph.setNode('n' + node, { width: 32 + node, height: 20 });
        }
        for (let node = 0; node < 16; node++) {
          graph.setEdge('n' + node, 'n' + ((node + 1) % 16), { weight: 1 + (node * index) % 7, minlen: 1 });
          graph.setEdge('n' + node, 'n' + ((node + index % 13 + 2) % 16), { weight: 2 + (node * node) % 11, minlen: 1 }, 'second');
        }
        dagre.layout(graph);
        const result = JSON.stringify(dagre.graphlib.json.write(graph));
        assert.ok(!result.includes('null'));
        return result;
      };
      assert.equal(layout(before), layout(after), [index, rankdir, acyclicer].join('/'));
    }
  }
}
console.log('240 byte-identical cyclic and weighted layouts, including the greedy queue path');
