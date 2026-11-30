'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const crypto = require('node:crypto');
const acorn = require(process.env.MOSTLYTEXT_ELK_ACORN || 'acorn');
const digest = input => crypto.createHash('sha256').update(input).digest('hex');

function scan(node, parent, fn) {
  if (!node || typeof node !== 'object') return;
  if (Array.isArray(node)) {
    for (const kid of node) scan(kid, parent, fn);
    return;
  }
  if (typeof node.type !== 'string') return;
  fn(node, parent);
  for (const kid of Object.values(node)) scan(kid, node, fn);
}

function identify(path) {
  const bytes = fs.readFileSync(path);
  const program = acorn.parse(bytes.toString('utf8'), {ecmaVersion: 'latest'});
  const functionBlocks = [];
  scan(program, null, (n, parent) => {
    if (n.type === 'FunctionDeclaration' && n.id?.name === 'mdb') functionBlocks.push(parent);
  });
  assert.equal(functionBlocks.length, 1);
  const block = functionBlocks[0];
  assert.ok(block.type === 'Program' || block.type === 'BlockStatement');
  const declarations = new Map();
  for (const statement of block.body) {
    if (statement.type !== 'VariableDeclaration') continue;
    for (const dec of statement.declarations) {
      if (dec.id?.type !== 'Identifier' || dec.init?.type !== 'Literal' || typeof dec.init.value !== 'string') continue;
      assert.ok(!declarations.has(dec.id.name));
      declarations.set(dec.id.name, dec.init.value);
    }
  }
  function resolve(node) {
    if (node?.type === 'Literal' && typeof node.value === 'string') return node.value;
    if (node?.type === 'Identifier') return declarations.get(node.name);
    return undefined;
  }
  const labels = new Set();
  scan(block, null, n => {
    if (n.type !== 'CallExpression' || n.callee?.name !== 'mdb' || n.arguments?.length !== 3) return;
    const namespace = resolve(n.arguments[0]);
    const name = resolve(n.arguments[1]);
    if (namespace && name) labels.add(namespace + '.' + name);
  });
  return {sha256: digest(bytes), labels: [...labels].sort()};
}

const paths = process.argv.slice(2);
assert.equal(paths.length, 3, 'publisher, D2 vendoring introduction, D2 final source');
const [publisher, introduced, final] = paths.map(identify);
assert.deepEqual(publisher.labels, introduced.labels);
assert.deepEqual(publisher.labels, final.labels);
const grouped = Object.fromEntries(['org.eclipse.elk.', 'com.google.common.', 'org.eclipse.emf.', 'org.eclipse.xtext.',
  'com.google.gwt.', 'java.', 'javaemul.'].map(prefix => [prefix, publisher.labels.filter(label => label.startsWith(prefix)).length]));
const apache11Labels = publisher.labels.filter(label => /^org\.eclipse\.emf\.ecore\.xml\.type\.internal\.(DataValue|RegEx)(\/|$)/.test(label));
assert.ok(apache11Labels.some(label => label.includes('RegEx')));
console.log(JSON.stringify({
  scope: 'mdb class literal identities resolved through direct string bindings in stock worker and pinned D2 sources',
  source_sha256: {publisher: publisher.sha256, d2_introduction: introduced.sha256, d2_final: final.sha256},
  class_labels: {count: publisher.labels.length, sha256: digest(publisher.labels.join('\n') + '\n'), grouped, apache11Labels},
}, null, 2));
