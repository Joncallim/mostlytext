// Differential check: the js-yaml loader inside a Mermaid bundle vs a reference js-yaml package.
// Usage: node yaml-diff.cjs <mermaid.min.js> <reference js-yaml package dir>
const fs = require('fs');
const path = require('path');
const { JSDOM } = require(process.env.JSDOM_PATH || 'jsdom');
const [bundlePath, refDir] = process.argv.slice(2);
let src = fs.readFileSync(bundlePath, 'utf8');
const hook = 'ys.load=e.load,';
if (src.split(hook).length !== 2) throw new Error('hook not unique');
src = src.replace(hook, 'globalThis.__mtYaml=ys,' + hook); // test-only copy, never shipped
const dom = new JSDOM('<!doctype html><body></body>', { runScripts: 'dangerously', pretendToBeVisual: true });
const script = dom.window.document.createElement('script');
script.textContent = src;
dom.window.document.body.appendChild(script);
const mermaid = dom.window.mermaid;
(async () => {
  try { await mermaid.parse('---\ntitle: x\n---\nflowchart TD\nA-->B'); } catch (e) { console.error('parse', e.message); }
  const bundled = dom.window.__mtYaml;
  if (!bundled) throw new Error('bundled js-yaml not initialised');
  const ref = require(path.resolve(refDir));
  const big = n => Array.from({ length: n }, () => '{}').join(', ');
  const cases = {
    omapOk: '!!omap\n- a: 1\n- b: 2\n',
    omapDup: '!!omap\n- a: 1\n- a: 2\n',
    omapProto: '!!omap\n- __proto__: 1\n- toString: 2\n- hasOwnProperty: 3\n',
    mergeBasic: 'base: &b {x: 1, y: 2}\nchild:\n  <<: *b\n  y: 3\n',
    mergeList: 'a: &a {x: 1}\nb: &b {y: 2}\nc:\n  <<: [*a, *b]\n',
    mergeEmptyBudget: 'e: &e {}\nl: &l [' + Array.from({ length: 100 }, () => '*e').join(', ') + ']\n' +
      Array.from({ length: 30 }, (_, i) => 'k' + i + ':\n  <<: *l\n').join(''),
    mergeTooLong: 'x:\n  <<: [' + big(101) + ']\n',
    seqKey: '? [a, b, {c: d}]\n: v\n',
    nestedSeqKey: '? [[a]]\n: v\n',
    longSeqKey: '? [' + Array.from({ length: 40 }, (_, i) => 'item' + i).join(', ') + ']\n: v\n',
    longStrSeqKey: '? [' + 'z'.repeat(400) + ']\n: v\n',
    nullItemKey: '? [~, 1]\n: v\n',
    binaryKey: '? !!binary aGVsbG8=\n: v\n',
    mapKey: '? {a: 1}\n: v\n',
    dupKey: 'a: 1\na: 2\n',
    plain: 'title: Hello\nconfig:\n  theme: dark\n  list: [1, 2, 3]\n',
  };
  const run = (lib, doc, opts) => { try { return JSON.stringify(lib.load(doc, opts)); } catch (e) { return 'ERR ' + e.reason; } };
  let failures = 0;
  for (const [name, doc] of Object.entries(cases)) {
    for (const [label, opts] of [['default', {}], ['json', { schema: ref.JSON_SCHEMA }], ['budget', { maxTotalMergeKeys: 1000 }]]) {
      const bOpts = label === 'json' ? { schema: bundled.JSON_SCHEMA } : opts;
      const a = run(bundled, doc, bOpts), b = run(ref, doc, opts);
      const ok = a === b;
      if (!ok) failures++;
      console.log((ok ? 'same ' : 'DIFF ') + name + '/' + label + (ok ? '' : '\n  bundle: ' + a.slice(0, 160) + '\n  ref:    ' + b.slice(0, 160)));
    }
  }
  console.log(failures ? failures + ' differences' : 'all cases identical');
  process.exit(failures ? 1 : 0);
})();
