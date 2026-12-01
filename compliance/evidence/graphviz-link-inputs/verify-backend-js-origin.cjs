'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const [parserPath, backendFile, originalIndex, routedSources, sourceDirectory, imageMatches] = process.argv.slice(2);
assert.ok(parserPath && backendFile && originalIndex && routedSources && sourceDirectory && imageMatches,
  'Expected arguments: ACORN BACKEND AST_INDEX ROUTE_DATA EXTRACTED_SOURCE_DIR IMAGE_MATCHES');
const acorn = require(parserPath);
assert.equal(acorn.version, '8.14.0');
const sha = value => crypto.createHash('sha256').update(value).digest('hex');
const json = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const backend = fs.readFileSync(backendFile, 'utf8');
assert.equal(sha(backend), 'd2d18f488ffbf12fd3ae68d3899d6911051b9bfc3b4240eebe9883ca17d58903');
const ast = acorn.parse(backend, {ecmaVersion: 'latest', sourceType: 'module'});
assert.equal(ast.body.length, 2);
const [factory, exported] = ast.body;
assert.equal(factory.type, 'FunctionDeclaration');
assert.equal(factory.id.name, 'Module');
assert.ok(factory.async);
assert.equal(exported.type, 'ExportDefaultDeclaration');
assert.equal(exported.declaration.name, 'Module');
const children = factory.body.body;
const reported = json(originalIndex);
assert.equal(children.length, 160);
assert.equal(children.length, reported.length);
const material = json(routedSources);
const image = new Map(json(imageMatches).map(item => [item.source, item]));
const files = new Map();
const rows = new Map();
const groups = [];
function source(name) {
  const raw = fs.readFileSync(path.join(sourceDirectory, name), 'utf8');
  const digest = sha(raw);
  if (name.startsWith('viz/')) {
    files.set(name, {sha256: digest, legal_source: 'Viz.js MIT publisher source'});
  } else {
    const bound = image.get(name);
    assert.ok(bound, name);
    assert.equal(bound.sha256, digest, name);
    const header = raw.startsWith('/**\n * @license') ? raw.slice(0, raw.indexOf('*/') + 2) : null;
    if (header) assert.match(header, /SPDX-License-Identifier: MIT/, name);
    files.set(name, {sha256: digest, compiler_image_layer: bound.compiler_image_layer,
      legal_source: header ? 'file-level SPDX MIT and Emscripten root' : 'Emscripten root',
      header});
  }
  return raw;
}
function indices(range) {
  return range.split(',').flatMap(value => {
    const [start, end = start] = value.split('-').map(x => Number(x));
    assert.ok(start <= end);
    return Array.from({length: end - start + 1}, (_, i) => start + i);
  });
}
function identifiers(child) {
  if (child.type === 'VariableDeclaration') return child.declarations.map(decl => decl.id.name);
  return child.id ? [child.id.name] : [];
}
for (const [group, row] of material.entries()) {
  const anchors = [];
  if (row.source !== null) {
    const body = source(row.source);
    for (const anchor of row.anchors) {
      const start = body.indexOf(anchor);
      assert.ok(start >= 0, row.source + ': ' + anchor);
      anchors.push({anchor, line: body.slice(0, start).split('\n').length});
    }
  }
  for (const extra of row.supplemental_sources || []) source(extra);
  const entry = {...row, anchors};
  groups.push(entry);
  for (const index of indices(row.nodes)) {
    assert.ok(!rows.has(index), 'duplicate route ' + index);
    const node = children[index];
    const receipt = reported[index];
    const text = backend.slice(node.start, node.end);
    const ids = identifiers(node);
    assert.deepEqual(ids, receipt.ids, index);
    assert.equal(node.type, receipt.kind, index);
    assert.ok(text.startsWith(receipt.prefix), index);
    assert.equal(text.length, receipt.length, index);
    if (row.kind === 'syntax-only') assert.match(text, /^(?:\{\}|;)$/);
    rows.set(index, {group, type: node.type, ids, byte_start: Buffer.byteLength(backend.slice(0, node.start)),
      byte_end_exclusive: Buffer.byteLength(backend.slice(0, node.end)), sha256: sha(text)});
  }
}
assert.equal(rows.size, 160);
assert.deepEqual([...rows.keys()].sort((a, b) => a - b), Array.from({length: 160}, (_, i) => i));
const launcher = fs.readFileSync(path.join(sourceDirectory, 'src/modularize.js'), 'utf8');
assert.match(launcher, /async function \{\{\{ EXPORT_NAME \}\}\}\(moduleArg = \{\}\)/);
assert.match(launcher, /export default \{\{\{ EXPORT_NAME \}\}\};/);
console.log(JSON.stringify({
  scope: 'All immediate Module-body AST nodes identified to a scoped source route, generated form, input or empty syntax. Whole source references are validated by source/image identity. This ledger does not claim deeper per-expression equivalence or native/source-offer clearance.',
  backend_sha256: sha(backend),
  parser: acorn.version,
  scope_columns: 'Byte intervals are nonoverlapping direct AST declarations; the enclosing factory and module export are separately declared below.',
  envelope_source: 'src/modularize.js',
  source_identities: Object.fromEntries([...files].sort(([a], [b]) => a.localeCompare(b, 'en'))),
  groups,
  children: [...rows.keys()].sort((a, b) => a - b).map(index => ({index, ...rows.get(index)})),
}, null, 2));
