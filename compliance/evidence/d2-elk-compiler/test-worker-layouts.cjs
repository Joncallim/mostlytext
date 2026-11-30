'use strict';

const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const path = require('node:path');
const inputs = process.cwd();
const Api = require(path.join(inputs, 'elkjs-0.8.2/lib/elk-api.js'));
const oldWorker = require(path.join(inputs, 'elkjs-0.8.2/lib/elk-worker.min.js')).Worker;
const newWorker = require(path.join(inputs, 'work/distMinified/elk/elk-worker.js')).Worker;

function canonical(value) {
  if (Array.isArray(value)) return value.map(canonical);
  if (!value || typeof value !== 'object') return value;
  return Object.fromEntries(Object.entries(value).sort(([a], [b]) => a.localeCompare(b))
    .map(([key, child]) => [key, canonical(child)]));
}

const node = (id, width = 50, height = 25) => ({ id, width, height });
const edge = (id, source, target) => ({ id, sources: [source], targets: [target] });
const fixtures = [
  ['layered chain', {
    id: 'root', layoutOptions: { 'elk.algorithm': 'layered', 'elk.direction': 'RIGHT' },
    children: [node('a'), node('b', 70), node('c')], edges: [edge('ab', 'a', 'b'), edge('bc', 'b', 'c')],
  }],
  ['mrtree branches', {
    id: 'root', layoutOptions: { 'elk.algorithm': 'mrtree' },
    children: [node('a'), node('b'), node('c'), node('d')],
    edges: [edge('ab', 'a', 'b'), edge('ac', 'a', 'c'), edge('ad', 'a', 'd')],
  }],
  ['compound layered', {
    id: 'root', layoutOptions: { 'elk.algorithm': 'layered', 'elk.hierarchyHandling': 'INCLUDE_CHILDREN' },
    children: [{ id: 'group', children: [node('a'), node('b')], edges: [edge('ab', 'a', 'b')] }, node('c')],
    edges: [edge('bc', 'b', 'c')],
  }],
  ['rectpacking', {
    id: 'root', layoutOptions: { 'elk.algorithm': 'rectpacking', 'elk.randomSeed': '7' },
    children: [node('a', 80), node('b', 10, 80), node('c', 55, 55), node('d', 40, 60)],
  }],
];

(async function run() {
  const old = new Api({ workerFactory: () => new oldWorker() });
  const current = new Api({ workerFactory: () => new newWorker() });
  for (const [fixture, input] of fixtures) {
    const lhs = canonical(await old.layout(structuredClone(input)));
    const rhs = canonical(await current.layout(structuredClone(input)));
    assert.deepEqual(lhs, rhs, fixture);
    assert.ok(Number.isFinite(rhs.width) && Number.isFinite(rhs.height));
    const digest = createHash('sha256').update(JSON.stringify(rhs)).digest('hex');
    console.log(JSON.stringify({ fixture, width: rhs.width, height: rhs.height, digest }));
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
