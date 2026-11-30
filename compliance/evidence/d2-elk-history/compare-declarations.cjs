'use strict';

// Read the two pinned distributions and the final D2 source without executing them.
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const acorn = require(process.env.MOSTLYTEXT_ELK_ACORN || 'acorn');

const digest = value => crypto.createHash('sha256').update(value).digest('hex');
const [originalPath, referencePath, currentPath] = process.argv.slice(2);
assert.equal(acorn.version, '8.14.0');

function canonical(node) {
  if (typeof node === 'bigint') return String(node);
  if (node === null || typeof node !== 'object') return node;
  if (Array.isArray(node)) return node.map(canonical);

  // The D2 wrapper removes GWT's $wnd qualification. This rule records a
  // lineage relationship and does not assert that the wrappers behave the same.
  if (node.type === 'MemberExpression' && !node.computed && !node.optional &&
      node.object.type === 'Identifier' && node.object.name === '$wnd' &&
      node.property.type === 'Identifier') {
    return { type: 'Identifier', name: node.property.name };
  }

  const result = {};
  for (const [key, value] of Object.entries(node)) {
    if (['start', 'end', 'raw'].includes(key)) continue;
    if (node.type === 'Property' && key === 'key' && !node.computed &&
        (value.type === 'Identifier' || (value.type === 'Literal' && typeof value.value === 'string'))) {
      result[key] = { type: 'Literal', value: value.name ?? value.value };
    } else if (key === 'body' && Array.isArray(value)) {
      result[key] = value.filter(statement => statement.type !== 'EmptyStatement').map(canonical);
    } else {
      result[key] = canonical(value);
    }
  }
  return result;
}

function declarations(path) {
  const source = fs.readFileSync(path);
  const tree = acorn.parse(source.toString('utf8'), { ecmaVersion: 2022 });
  const all = new Map();
  const stackLimit = [];
  function visit(node) {
    if (!node || typeof node !== 'object') return;
    if (node.type === 'FunctionDeclaration') {
      const normalized = canonical(node);
      const hash = digest(JSON.stringify(normalized));
      const nodes = all.get(hash) || [];
      nodes.push(normalized);
      all.set(hash, nodes);
      if (node.id?.name === 'Xz') stackLimit.push({ hash, normalized });
    }
    Object.values(node).forEach(visit);
  }
  visit(tree);
  return { all, stackLimit, hash: digest(source) };
}

function difference(first, second) {
  return [...first.entries()].flatMap(([hash, items]) =>
    items.slice(second.get(hash)?.length || 0).map(node => ({ hash, node })));
}

const original = declarations(originalPath);
const reference = declarations(referencePath);
const current = declarations(currentPath);
const d2Only = difference(original.all, reference.all);
const referenceOnly = difference(reference.all, original.all);
assert.equal(d2Only.length, 1);
assert.equal(referenceOnly.length, 1);
const d2StackTrace = d2Only[0];
const npmStackTrace = referenceOnly[0];
assert.equal(d2StackTrace.node.id.name, 'Xz');
assert.equal(npmStackTrace.node.id.name, 'Xz');

const referenceRoutine = structuredClone(npmStackTrace.node);
const [limitAssignment] = referenceRoutine.body.body[0].consequent.body.splice(0, 1);
const isStackLimit = node => node.type === 'MemberExpression' && !node.computed &&
  node.object.name === 'Error' && node.property.name === 'stackTraceLimit';
assert.equal(limitAssignment.type, 'ExpressionStatement');
const assignment = limitAssignment.expression;
assert.equal(assignment.operator, '=');
assert(isStackLimit(assignment.left));
assert.equal(assignment.right.operator, '=');
assert(isStackLimit(assignment.right.left));
assert.equal(assignment.right.right.value, 64);
assert.deepEqual(referenceRoutine, d2StackTrace.node);
assert.deepEqual(current.stackLimit.map(item => item.hash), [d2StackTrace.hash]);

const count = table => [...table.values()].reduce((total, items) => total + items.length, 0);
console.log(JSON.stringify({
  schema: 1,
  acorn: acorn.version,
  introductionSha256: original.hash,
  elkjsSha256: reference.hash,
  finalD2Sha256: current.hash,
  introductionDeclarations: count(original.all),
  elkjsDeclarations: count(reference.all),
  matchingDeclarations: count(original.all) - d2Only.length,
  changedDeclaration: 'Xz',
  introductionBodySha256: d2StackTrace.hash,
  referenceBodySha256: npmStackTrace.hash,
  finalD2BodySha256: current.stackLimit[0].hash,
  change: 'D2 omits the GWT assignment that sets the host and local Error.stackTraceLimit to 64.'
}, null, 2));
