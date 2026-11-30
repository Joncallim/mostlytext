// Bundle a review-only copy of the browser sources and compare the two decoders.
// This reads JavaScript syntax and compiles it. It does not load the renderer.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { createHash } = require('node:crypto');
const { execFileSync } = require('node:child_process');
const { join, resolve } = require('node:path');
const { brotliDecompressSync } = require('node:zlib');
const parserRoot = '../d2-go-js-runtime-review/js-tokenizer/node_modules/';
const acorn = require(parserRoot + 'acorn');
const { analyze, version: scopeVersion } = require(parserRoot + 'eslint-scope');

const [browser, preSplit, source, bun, work] = process.argv.slice(2).map(arg => resolve(arg));
assert.equal(fs.readdirSync(work).length, 0, 'use an empty scratch directory');
const digest = bytes => createHash('sha256').update(bytes).digest('hex');
const pinned = {
  'd2js/js/src/index.js': '1f7bf8b3e7e445d521dad08abdf5c1550b6de88d3e3a3d4901fe488d8cabf2a4',
  'd2js/js/src/platform.browser.js': 'dbbde1769f84777ae96e5937b12fc2257feee120bee7b41814ff8dd59ac0f919',
  'd2js/js/src/worker.browser.js': '6ff9b2e4adb6bc9fd8b9e88a3e2c9c0ba143ae5d426960c34ce62fdb3f6aaf25',
  'd2js/js/vendor/decode.min.js': '67de1ff9e3bf170ca99d317a6466cb107f288a1f565f3971cd7dd8dc9922f677',
  'd2js/js/wasm/wasm_exec.js': '42c92bf26a564050862e648642f9dc529673fb257d8d96139122da317ac46274',
  'd2layouts/d2elklayout/elk.js': 'a297b92da4a257b95c129cc1d8cfb379e2c89bcd4442af90ac06fdd2b1e220b4',
  'd2layouts/d2elklayout/setup.js': 'f61eed4769932305445578c29a3e45d5f1232c1baca63b39a81101743d702aab',
};
function readSource(file) {
  const bytes = fs.readFileSync(join(source, file));
  assert.equal(digest(bytes), pinned[file], 'D2 source changed: ' + file);
  return bytes.toString('utf8');
}
const write = (file, value) => fs.writeFileSync(join(work, file), value, { flag: 'wx' });
const parseModule = input => acorn.parse(input, { ecmaVersion: 2024, sourceType: 'module' });

function emittedDecoder(bundle) {
  const declaration = parseModule(bundle).body[0].declarations[0];
  assert.equal(declaration.init.type, 'CallExpression', 'expected the emitted decoder first');
  return bundle.slice(declaration.init.start, declaration.init.end);
}

function normalizedDecoder(code) {
  const tree = acorn.parse(code, { ecmaVersion: 2024, ranges: true });
  const bindings = new Map();
  let nextBinding = 0;
  for (const scope of analyze(tree, { ecmaVersion: 2024 }).scopes) {
    for (const variable of scope.variables) {
      if (!variable.identifiers.length) continue;
      const name = 'local_' + nextBinding++;
      for (const identifier of variable.identifiers) bindings.set(identifier, name);
      for (const reference of variable.references) bindings.set(reference.identifier, name);
    }
  }

  function project(node) {
    if (Array.isArray(node)) return node.map(project);
    if (!node || typeof node !== 'object') return node;
    const result = {};
    for (const [key, value] of Object.entries(node)) {
      if (['start', 'end', 'range', 'raw'].includes(key)) continue;
      result[key] = key === 'name' && bindings.has(node) ? bindings.get(node) : project(value);
    }
    return result;
  }

  return JSON.stringify(project(tree));
}

const shipped = fs.readFileSync(browser, 'utf8');
const original = fs.readFileSync(preSplit, 'utf8');
const pinnedDecoder = readSource('d2js/js/vendor/decode.min.js');
const workerBodies = parseModule(shipped).body.flatMap(node => node.declarations ?? [])
  .filter(({ init }) => init?.type === 'TemplateLiteral' && init.expressions.length === 0)
  .map(({ init }) => init.quasis[0].value.cooked)
  .filter(text => text?.startsWith('export let BrotliDecode'));
assert.equal(workerBodies.length, 1, 'expected one worker decoder');
const [worker] = workerBodies;
const delimiter = '\nconst elkJsCompressed =';
const workerDecoder = worker.split(delimiter);
assert.equal(workerDecoder.length, 2, 'expected one ELK payload');
assert.equal(workerDecoder[0], pinnedDecoder, 'worker decoder differs from D2 source');

const inputs = [];
for (const stem of ['elk', 'setup']) {
  const pattern = new RegExp('const ' + stem + 'JsCompressed = "([A-Za-z0-9+/=]+)";', 'g');
  const matches = [...worker.matchAll(pattern)];
  assert.equal(matches.length, 1, 'expected one compressed worker input');
  const [statement, data] = matches[0];
  const expected = readSource('d2layouts/d2elklayout/' + stem + '.js');
  const decoded = brotliDecompressSync(Buffer.from(data, 'base64'), {
    maxOutputLength: Buffer.byteLength(expected),
  });
  assert.equal(decoded.toString('utf8'), expected, 'worker data differs from D2 source');
  inputs.push(statement);
}

const wasm = [...original.matchAll(/fw="([A-Za-z0-9+/=]+)";function Bf\(\)/g)];
assert.equal(wasm.length, 1, 'expected one original compressed WASM payload');
write('platform.js', 'export * from "./platform.browser.js";');
for (const file of ['index.js', 'platform.browser.js']) write(file, readSource('d2js/js/src/' + file));
write('worker.js', [
  pinnedDecoder,
  ...inputs,
  'const elkJs = new TextDecoder().decode(BrotliDecode(Uint8Array.from(atob(elkJsCompressed), c => c.charCodeAt(0))));',
  'const setupJs = new TextDecoder().decode(BrotliDecode(Uint8Array.from(atob(setupJsCompressed), c => c.charCodeAt(0))));',
  readSource('d2js/js/src/worker.browser.js'),
].join('\n'));
write('wasm-loader.browser.js', [
  pinnedDecoder,
  '',
  'export const wasmBinaryCompressed = "' + wasm[0][1] + '";',
  'export function getWasmBinary() {',
  '  const compressedBytes = Uint8Array.from(atob(wasmBinaryCompressed), c => c.charCodeAt(0));',
  '  return BrotliDecode(compressedBytes);',
  '}',
  'export const wasmExecJs = ' + JSON.stringify(readSource('d2js/js/wasm/wasm_exec.js')) + ';',
].join('\n'));

assert.equal(digest(fs.readFileSync(bun)),
  'ced62d46acb0ca76435103e679e417731bdd0e2da6cd89137f6464dd718c97c4',
  'use the pinned Darwin arm64 Bun executable');
const bunVersion = execFileSync(bun, ['--version'], { encoding: 'utf8' }).trim();
assert.equal(bunVersion, '1.2.20', 'use the recorded Bun reference');
const output = join(work, 'rebuilt.js');
execFileSync(bun, ['build', join(work, 'index.js'), '--target', 'browser',
  '--format', 'esm', '--minify', '--outfile', output], { cwd: work });
const shippedMain = emittedDecoder(shipped);
const rebuiltMain = emittedDecoder(fs.readFileSync(output, 'utf8'));
const shippedNormalized = normalizedDecoder(shippedMain);
assert.equal(shippedNormalized, normalizedDecoder(rebuiltMain),
  'emitted browser decoder differs beyond local binding names and parser decorations');

console.log(JSON.stringify({
  schema: 1,
  bun_reference: bunVersion,
  parser: acorn.version,
  scope_analyzer: scopeVersion,
  browser_sha256: digest(shipped),
  pre_split_browser_sha256: digest(original),
  worker_decoder_sha256: digest(workerDecoder[0]),
  shipped_main_decoder_sha256: digest(shippedMain),
  rebuilt_main_decoder_sha256: digest(rebuiltMain),
  main_decoder_scope_normalized_sha256: digest(shippedNormalized),
}, null, 2));
