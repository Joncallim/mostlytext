'use strict';
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');

const [wrapper, instrumented] = process.argv.slice(2);
const digest = body => crypto.createHash('sha256').update(body).digest('hex');
const counters = ['html_yytranslate', 'helper_yy_ec', 'scanner_yy_ec', 'dot_yytranslate'];
const rendererHash = 'f1aebb319d7a37df41fb8c5f2307b46395b1729fa431d29486cf314e57f613ae';
const wasmHash = '0cd231ed9ab2405eed10ba7417fc79d1c5140b7abbf7cffaf21268d51dca496d';
assert.equal(digest(fs.readFileSync(wrapper)), rendererHash);
const { instance } = require(wrapper);
const tests = [
  { name: 'dot-edge', source: 'digraph { a -> b }', status: 'success', html: false },
  { name: 'dot-quoted-string', source: 'digraph { a [label="quoted label"] ; a -> "identifier with spaces" }', status: 'success', html: false },
  { name: 'dot-html-label', source: 'digraph { a [label=<<TABLE><TR><TD>alpha &amp; beta</TD></TR></TABLE>>] }', status: 'success', html: true },
  { name: 'dot-scan-buffer', source: 'digraph { /*' + 'x'.repeat(40000) + '*/ a -> b }', status: 'success', html: false, scannerRefill: true },
  { name: 'dot-incomplete', source: 'digraph { a ->', status: 'failure', html: false },
  { name: 'dot-invalid-html-label', source: 'digraph { a [label=<<TABLE><TR><TD>alpha</TR></TABLE>>] }', status: 'success', html: true },
  { name: 'dot-recovery', source: 'digraph { a [label=<<B>after error</B>>] }', status: 'success', html: true },
];

(async () => {
  const baseline = await instance();
  const original = WebAssembly.instantiate;
  let exports;
  let substitutions = 0;
  WebAssembly.instantiate = async function (bytes, imports) {
    assert.equal(digest(bytes), wasmHash);
    const result = await original(fs.readFileSync(instrumented), imports);
    exports = result.instance.exports;
    substitutions += 1;
    return result;
  };
  let traced;
  try {
    traced = await instance();
  } finally {
    WebAssembly.instantiate = original;
  }
  assert.equal(substitutions, 1);
  const read = () => Object.fromEntries(counters.map(name =>
    [name, exports['mostlytext_probe_' + name].value]));
  const results = [];
  for (const test of tests) {
    const before = read();
    const reference = baseline.render(test.source, { engine: 'dot', format: 'svg' });
    const actual = traced.render(test.source, { engine: 'dot', format: 'svg' });
    assert.deepEqual(actual, reference);
    assert.equal(actual.status, test.status);
    const after = read();
    const calls = Object.fromEntries(counters.map(name => [name, after[name] - before[name]]));
    assert.ok(calls.dot_yytranslate > 0);
    assert.ok(calls.scanner_yy_ec > 0);
    assert.equal(calls.html_yytranslate > 0, test.html);
    assert.equal(calls.helper_yy_ec > 0, Boolean(test.scannerRefill));
    assert.equal(actual.errors.length > 0,
      test.name === 'dot-incomplete' || test.name === 'dot-invalid-html-label');
    results.push({ name: test.name, source_sha256: digest(test.source), status: actual.status,
      result_sha256: digest(JSON.stringify(actual)), calls });
  }
  console.log(JSON.stringify({ renderer_sha256: rendererHash, wasm_sha256: wasmHash, results }, null, 2));
})().catch(error => { console.error(error); process.exitCode = 1; });
