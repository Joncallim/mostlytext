'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');

const [parserPath, backendFile, emscriptenPath, nodePath, noticePath] = process.argv.slice(2);
assert.ok(parserPath && backendFile && emscriptenPath && nodePath && noticePath,
  'Expected arguments: ACORN BACKEND EMSCRIPTEN_LIBPATH HISTORICAL_NODE_PATH NOTICE');
const acorn = require(parserPath);
assert.equal(acorn.version, '8.14.0');

function digest(data) {
  return crypto.createHash('sha256').update(data).digest('hex');
}
function pinned(path, expected) {
  const raw = fs.readFileSync(path);
  assert.equal(digest(raw), expected, path);
  return raw.toString('utf8');
}

const backend = pinned(backendFile, 'd2d18f488ffbf12fd3ae68d3899d6911051b9bfc3b4240eebe9883ca17d58903');
const emscripten = pinned(emscriptenPath, '6c6244b89ce194d50b25f277e5688e8729937aff77a57b8d6aca49174bf87140');
const node = pinned(nodePath, '17cb1ec7353545c43aee9521d8c1e0069532776718528057ce380381df6834fc');
const notice = fs.readFileSync(noticePath, 'utf8');
assert.ok(notice.startsWith('// Copyright Joyent, Inc. and other Node contributors.\n'));
assert.equal(notice, node.slice(0, node.indexOf('\n\n') + 1));

const options = {ecmaVersion: 'latest', sourceType: 'module'};
const parsed = acorn.parse(backend, options);
assert.equal(parsed.body.length, 2);
assert.equal(parsed.body[0].id.name, 'Module');
assert.equal(parsed.body[1].type, 'ExportDefaultDeclaration');
assert.equal(parsed.body[1].declaration.name, 'Module');
const backendBody = parsed.body[0].body.body;
assert.equal(backendBody.length, 160);
const variable = function(index, name) {
  const item = backendBody[index];
  assert.equal(item.type, 'VariableDeclaration');
  assert.equal(item.declarations.length, 1);
  assert.equal(item.declarations[0].id.name, name);
  return item.declarations[0].init;
};
const shippedPath = variable(57, 'PATH');
const shippedPathFS = variable(60, 'PATH_FS');

// The preprocessor lines in libpath concern its dependency list. Preserve the
// line positions while allowing the exact payload method source to parse.
const lib = emscripten.replace(/^#.*$/gm, line => ' '.repeat(line.length));
const library = acorn.parse(lib, options).body[0].expression.arguments[0];
const get = (object, name) => object.properties.find(p => p.key.name === name).value;
const pathTemplate = get(library, '$PATH');
const pathFSTemplate = get(library, '$PATH_FS');
const nodeBody = acorn.parse(node, options).body;
const posix = nodeBody.find(statement => statement.type === 'IfStatement' &&
  statement.test.name === 'isWindows' && statement.alternate?.type === 'BlockStatement');
assert.ok(posix);
function assignment(children, name) {
  return children.find(statement => statement.type === 'ExpressionStatement' &&
    statement.expression.type === 'AssignmentExpression' &&
    statement.expression.left.object?.name === 'exports' &&
    statement.expression.left.property.name === name).expression.right;
}

function tokens(source, expression) {
  const text = source.slice(expression.start, expression.end);
  const result = [];
  for (const token of acorn.tokenizer(text, options)) {
    const label = token.type.label;
    if (label === ';') continue;  // Minifier inserts equivalent statement boundaries.
    let spelling = text.slice(token.start, token.end);
    if (label === 'string') spelling = JSON.stringify(token.value);
    result.push({spelling, offset: expression.start + token.start});
  }
  return result;
}

function longest(a, b) {
  let old = new Array(b.length + 1).fill(0);
  let best = {count: 0, first_token_a: 0, first_token_b: 0};
  for (const [i, token] of a.entries()) {
    const row = new Array(b.length + 1).fill(0);
    for (const [j, other] of b.entries()) {
      if (token.spelling === other.spelling) {
        row[j + 1] = old[j] + 1;
        if (row[j + 1] > best.count) best = {count: row[j + 1], first_token_a: i - row[j + 1] + 1, first_token_b: j - row[j + 1] + 1};
      }
    }
    old = row;
  }
  return best;
}

const line = (content, charOffset) => content.slice(0, charOffset).split('\n').length;
function reference(method, ast, threshold, index) {
  const [source, template, shipped] = ast;
  const original = tokens(node, source);
  const compiledTemplate = tokens(lib, template);
  const actual = tokens(backend, shipped);
  const old = longest(original, compiledTemplate);
  const emitted = longest(compiledTemplate, actual);
  const direct = longest(original, actual);
  assert.ok(old.count >= threshold, method + ' Node: ' + old.count);
  assert.ok(emitted.count >= threshold, method + ' emitted: ' + emitted.count);
  return {
    method,
    node_source_line: line(node, source.start),
    emscripten_source_line: line(lib, template.start),
    backend_ast_child: index,
    matched_consecutive_node_to_emscripten_tokens: old.count,
    matched_consecutive_emscripten_to_shipped_tokens: emitted.count,
    matched_consecutive_node_to_shipped_tokens: direct.count,
    backend_byte_start: Buffer.byteLength(backend.slice(0, shipped.start)),
    backend_source_sha256: digest(backend.slice(shipped.start, shipped.end)),
  };
}

const route = (name, origin, threshold, fs = false) => reference(name,
  [origin, get(fs ? pathFSTemplate : pathTemplate, name), get(fs ? shippedPathFS : shippedPath, name)],
  threshold, fs ? 60 : 57);
const splitPath = posix.alternate.body
  .find(statement => statement.type === 'VariableDeclaration' &&
    statement.declarations[0].id.name === 'splitPath').declarations[0].init;
const splitPathRe = posix.alternate.body
  .find(statement => statement.type === 'VariableDeclaration' &&
    statement.declarations[0].id.name === 'splitPathRe').declarations[0].init;
const currentRe = get(pathTemplate, 'splitPath').body.body[0].declarations[0].init;
const shippedRe = get(shippedPath, 'splitPath').body.body[0].declarations[0].init;
assert.equal(currentRe.regex.pattern, splitPathRe.regex.pattern);
assert.equal(shippedRe.regex.pattern, splitPathRe.regex.pattern);
assert.equal(notice, node.split('\n\n')[0] + '\n');

const rows = [
  route('splitPath', splitPath, 8),
  route('normalizeArray', nodeBody.find(statement =>
    statement.type === 'FunctionDeclaration' && statement.id.name === 'normalizeArray'), 62),
  route('normalize', assignment(posix.alternate.body, 'normalize'), 40),
  route('dirname', assignment(nodeBody, 'dirname'), 25),
  route('resolve', assignment(posix.alternate.body, 'resolve'), 20, true),
  route('relative', assignment(posix.alternate.body, 'relative'), 150, true),
];
console.log(JSON.stringify({
  scope: 'Retained Emscripten POSIX PATH/PATH_FS expressions and a pinned historical Node source reference, not a uniquely identified historical import event',
  backend_sha256: digest(backend),
  emscripten_libpath_sha256: digest(emscripten),
  node_0_10_0_path_source_sha256: digest(node),
  original_node_mit_notice_sha256: digest(notice),
  identical_split_path_regular_expression: splitPathRe.regex.pattern,
  routes: rows,
}, null, 2));
