// Read the shipped template literals as syntax. Never evaluate the bundle.
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const acorn = require('./js-tokenizer/node_modules/acorn');

const browser = fs.readFileSync(process.argv[2]);
const report = JSON.parse(fs.readFileSync(process.argv[3], 'utf8'));
const bundle = acorn.parse(browser.toString('utf8'), {
  ecmaVersion: 2024,
  sourceType: 'module',
});

const runtimes = bundle.body.flatMap(node => node.declarations ?? []).flatMap(({ id, init }) => {
  if (init?.type !== 'TemplateLiteral' || init.expressions.length !== 0) return [];
  const text = init.quasis[0].value.cooked;
  if (!text?.startsWith('// Copyright 2018 The Go Authors.')) return [];
  return [{ binding: id.name, text }];
});
if (runtimes.length !== 1) throw new Error('expected one embedded Go runtime');

const { binding, text } = runtimes[0];
const digest = bytes => createHash('sha256').update(bytes).digest('hex');
if (Buffer.byteLength(text) !== report.d2.bytes || digest(text) !== report.d2.sha256) {
  throw new Error('embedded Go runtime does not match the pinned D2 source');
}

function returnsEncodedRuntime(statement, pathParameter) {
  if (statement.type !== 'IfStatement' || statement.consequent.type !== 'ReturnStatement') return false;
  const { test, consequent } = statement;
  if (test.type !== 'BinaryExpression' || test.operator !== '===' ||
      test.left.name !== pathParameter || test.right.value !== './wasm_exec.js') return false;
  const accessor = consequent.argument;
  if (accessor?.type !== 'MemberExpression' || accessor.computed ||
      accessor.property.name !== 'buffer') return false;
  const call = accessor.object;
  if (call.type !== 'CallExpression' || call.arguments.length !== 1 ||
      call.arguments[0].name !== binding) return false;
  const method = call.callee;
  return method.type === 'MemberExpression' && !method.computed &&
    method.property.name === 'encode' && method.object.type === 'NewExpression' &&
    method.object.callee.name === 'TextEncoder' && method.object.arguments.length === 0;
}
const loaders = bundle.body.filter(node =>
  node.type === 'FunctionDeclaration' && node.async &&
  node.params.length === 1 && node.params[0].type === 'Identifier' &&
  node.body.body.some(statement => returnsEncodedRuntime(statement, node.params[0].name))
);
if (loaders.length !== 1) throw new Error('browser loader does not return the verified Go runtime');

const exportedRenderers = bundle.body.flatMap(node => {
  const assignment = node.expression;
  if (assignment?.type !== 'AssignmentExpression' || assignment.operator !== '=' ||
      assignment.left.type !== 'MemberExpression' || assignment.left.computed ||
      assignment.left.object.name !== 'window' || assignment.left.property.name !== 'D2' ||
      assignment.right.type !== 'Identifier') return [];
  return [assignment.right.name];
});
if (exportedRenderers.length !== 1) throw new Error('expected one exported browser renderer class');

const requestsRuntime = bundle.body.some(node => node.type === 'ClassDeclaration' && node.id.name === exportedRenderers[0] &&
  node.body.body.some(method => method.key.name === 'init' && method.value.async &&
    method.value.body.body.some(statement => statement.type === 'VariableDeclaration' &&
      statement.declarations.some(declaration => {
        const request = declaration.init?.argument;
        return declaration.init?.type === 'AwaitExpression' && request?.type === 'CallExpression' &&
          request.callee.name === loaders[0].id.name && request.arguments.length === 1 &&
          request.arguments[0].value === './wasm_exec.js';
      })
    )
  )
);
if (!requestsRuntime) throw new Error('browser worker initialization does not request the verified Go runtime');

console.log(JSON.stringify({
  schema: 1,
  parser: acorn.version,
  browser_sha256: digest(browser),
  go_runtime: { binding, bytes: Buffer.byteLength(text), sha256: digest(text) },
}, null, 2));
