// Loads two Prism bundles in empty VM contexts and compares tokenizeCode output.
// Run: node compare-tokens.js OLD_BUNDLE NEW_BUNDLE TEXTUAL/Scripts/bundle-prism.sh
const vm = require('vm'); const fs = require('fs');
const [oldPath, newPath, scriptPath] = process.argv.slice(2);
const langs = [...fs.readFileSync(scriptPath,'utf8').match(/LANGUAGES=\(([\s\S]*?)\n\)/)[1].matchAll(/^\s*"([a-z-]+)"/gm)].map(m=>m[1]);
function load(p){ const ctx = vm.createContext({}); try { vm.runInContext(fs.readFileSync(p,'utf8'), ctx, {timeout: 5000}); } catch (e) { console.log('load stopped: '+String(e).slice(0,80)); } return ctx; }
const a = load(oldPath), b = load(newPath);
const samples = [
 'let greeting = "Hello, world!" // comment\nfunc f(x: Int) -> Int { return x * 2 + 0x1F }',
 '<div class="a" id=\'b\'>text &amp; <b>bold</b></div>\n<!-- c -->',
 '# Heading\n- item `code` **bold** [link](http://x)\n```js\nvar a=1;\n```',
 'SELECT a, b FROM t WHERE c = \'x\' AND d > 3; -- note',
 'def f(a, b=2):\n    """doc"""\n    return {"k": [1, 2.5, None]}  # c',
 'key: value\nlist:\n  - 1\n  - "two"\n[section]\nname = "x"',
 '#include <stdio.h>\nint main(void){ printf("%d\\n", 42); /* c */ }',
 '$ echo "$HOME" | grep -E \'^/\' && export X=1 # c\n@@ -1,2 +1,2 @@\n-old\n+new',
];
let checks=0, diffs=[];
for (const l of [...new Set([...langs, ...Object.keys(a.Prism.languages).filter(k=>typeof a.Prism.languages[k]==='object')])]) {
  for (const s of samples) {
    const x = JSON.stringify(vm.runInContext('tokenizeCode', a)(s, l));
    const y = JSON.stringify(vm.runInContext('tokenizeCode', b)(s, l));
    checks++; if (x !== y) diffs.push(l);
  }
}
const ka = Object.keys(a.Prism.languages).sort().join(','), kb = Object.keys(b.Prism.languages).sort().join(',');
console.log(JSON.stringify({listed_languages: langs.length, grammar_keys_equal: ka===kb, grammar_keys: ka.split(',').length, checks, differences: diffs.length, differing: [...new Set(diffs)]}));
