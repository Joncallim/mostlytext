'use strict';

const assert = require('node:assert/strict');
const {createHash} = require('node:crypto');
const {readFileSync} = require('node:fs');
const acorn = require('acorn');

const [workerPath, symbolPath, guavaPath, upstreamPath] = process.argv.slice(2);
assert.ok(upstreamPath, 'worker.js SYMBOL_MAP GUAVA_HASHING.java MURMURHASH3.cpp');
const sha = bytes => createHash('sha256').update(bytes).digest('hex');
const worker = readFileSync(workerPath);
const symbols = readFileSync(symbolPath);
const guava = readFileSync(guavaPath);
const upstream = readFileSync(upstreamPath);
assert.equal(acorn.version, '8.14.0');
assert.equal(sha(worker), '9cfdc0f2318b646b7e37f7bb96c961ceacf57e882b85ee9489bdaf52b6417469');

const constants = ['0xcc9e2d51', '0x1b873593'];
for (const value of constants) {
  assert.ok(guava.includes(value));
  assert.ok(upstream.includes(value));
}
assert.ok(guava.includes('C2 * Integer.rotateLeft((int) (hashCode * C1), 15)'));
const declaration = 'MurmurHash3 was written by Austin Appleby, and is placed in the public domain. The author hereby disclaims copyright to this source code.';
for (const source of [guava, upstream]) {
  const normalized = source.toString().replace(/^\s*(?:\*|\/\/) ?/gm, '').replace(/\s+/g, ' ');
  assert.ok(normalized.includes(declaration));
}
assert.match(upstream.toString(), /k1 \*= c1; k1 = ROTL32\(k1,15\); k1 \*= c2;/);

const activeSymbols = new Map(symbols.toString().split('\n')
  .filter(line => line && !line.startsWith('#'))
  .map(line => line.split(',')).filter(columns => columns[6] === '0')
  .map(columns => [columns[0], columns[1]]));
const text = worker.toString();
const program = acorn.parse(text, {ecmaVersion: 'latest'});
const bindings = new Set(['Eie', 'Fie']);
const consumers = new Set();
let mixCalls = 0;

function walk(node, owner, parent) {
  if (Array.isArray(node)) {
    for (const child of node) walk(child, owner, parent);
    return;
  }
  if (!node || typeof node.type !== 'string') return;
  if (node.type === 'FunctionDeclaration' || node.type === 'FunctionExpression') {
    owner = activeSymbols.get(node.id?.name) || owner;
  }
  if (node.type === 'VariableDeclarator' && bindings.delete(node.id.name)) {
    const expected = node.id.name === 'Eie' ? 'Eie=461845907' : 'Fie=-862048943';
    assert.equal(text.slice(node.start, node.end), expected);
  }
  if (node.type === 'Identifier' && node.name === 'Eie' && parent.type === 'CallExpression'
      && parent.arguments[0] === node && owner?.startsWith('com.google.common.collect.')) {
    const emitted = text.slice(parent.start, parent.end);
    assert.match(emitted, /^Ibb\(Eie,keb\(Tbb\(Ibb\(.+,Fie\)\),15\)\)$/);
    consumers.add(owner);
    ++mixCalls;
  }
  for (const child of Object.values(node)) walk(child, owner, node);
}
walk(program, null, null);
assert.equal(bindings.size, 0);
assert.ok([...consumers].some(owner => owner.startsWith('com.google.common.collect.HashBiMap::')));
assert.ok(mixCalls > 0);
console.log(JSON.stringify({
  worker_sha256: sha(worker),
  symbol_map_sha256: sha(symbols),
  guava_hashing_source_sha256: sha(guava),
  murmurhash3_source_sha256: sha(upstream),
  mix_calls: mixCalls,
  guava_consumers: [...consumers].sort(),
}, null, 2));
