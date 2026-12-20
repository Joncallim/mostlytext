'use strict';

// Exercise the same lazy KaTeX module that Mermaid calls. Expose its local
// bindings in a test-only copy, without changing any of the functions tested.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const resource = 'MacDown2/Packages/MacDownKit/Sources/DiagramRendering/Resources/mermaid.min.js';

function load(file) {
  const code = fs.readFileSync(file, 'utf8');
  const marker = 'var SGe=Object.create;';
  assert.equal(code.split(marker).length, 2);
  const context = {};
  const expose = 'globalThis.readKaTeX=()=>{oJ();return {Settings:jx,applySetting:Yze,Namespace:A7,katex:sJ.default}};';
  vm.runInNewContext(code.replace(marker, expose + marker), context, {timeout: 5000});
  const api = context.readKaTeX();
  assert.equal(api.katex.version, '0.16.47');
  return api;
}

const {Settings, applySetting, Namespace, katex} = load(path.resolve(__dirname, '../../..', resource));
const inherited = Object.create({trust: true, maxExpand: 12});
assert.equal(new Settings(inherited).trust, false);
assert.equal(new Settings(inherited).maxExpand, new Settings({}).maxExpand);
assert.equal(new Settings({trust: true}).trust, true);
const metadata = Object.assign(Object.create({default: true, processor: () => true}), {type: 'boolean'});
const target = {};
applySetting(target, 'flag', {}, metadata);
assert.equal(target.flag, false);
applySetting(target, 'flag', {flag: false}, metadata);
assert.equal(target.flag, false);
applySetting(target, 'flag', {flag: false}, {processor: value => !value});
assert.equal(target.flag, true);

const current = Object.create({sample: 'inherited'});
const builtins = Object.assign(Object.create({absent: 'inherited'}), {sample: 'builtin'});
const macros = new Namespace(builtins, current);
assert.equal(macros.get('absent'), undefined);
assert.equal(macros.get('sample'), 'builtin');
macros.beginGroup();
macros.set('sample', 'local');
macros.beginGroup();
macros.set('sample', 'nested');
macros.endGroup();
assert.equal(macros.get('sample'), 'local');
macros.endGroup();
assert.equal(Object.hasOwn(current, 'sample'), false);
assert.equal(macros.get('sample'), 'builtin');
macros.beginGroup();
macros.set('sample', 'global', true);
macros.endGroup();
assert.equal(macros.get('sample'), 'global');

// Compare clean output to the supplied baseline during a release replay.
const previous = process.argv[2] ? load(process.argv[2]).katex : null;
for (const output of ['mathml', 'htmlAndMathml']) {
  for (const formula of ['x^2', String.raw`\frac{a}{b}`, String.raw`\sum_{i=1}^n i`,
    String.raw`{\def\x{y}\x^2}+x`, String.raw`\sqrt{1+z}`, String.raw`a\longrightarrow b`]) {
    const settings = {displayMode: true, throwOnError: true, output};
    const result = katex.renderToString(formula, settings);
    assert.match(result, /<math /);
    if (previous) assert.equal(result, previous.renderToString(formula, settings));
  }
}
console.log('KaTeX settings, macro scope and 12 render controls passed' + (previous ? ', all byte-identical' : ''));
