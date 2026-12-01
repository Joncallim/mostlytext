const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const { readFileSync, readdirSync, writeFileSync } = require('node:fs');
const { resolve } = require('node:path');
const jison = require('jison');
const sha = x => createHash('sha256').update(x).digest('hex');
const root = resolve(__dirname, '../grammars');
const results = [];
for (const input of readdirSync(root).filter(name => name.endsWith('.jison'))) {
  const grammar = readFileSync(resolve(root, input), 'utf8');
  const expected = readFileSync(resolve(root, input.replace('.jison','.expected')), 'utf8');
  const parser = new jison.Generator(grammar, {moduleType:'js', 'token-stack':true});
  const source = parser.generate({moduleMain:'() => {}'});
  const generated = source + ' \n\tparser.parser = parser;\n\texport { parser };\n\texport default parser;\n\t';
  results.push({input, expected:sha(expected), generated:sha(generated), equal: expected===generated});
  if (expected !== generated) writeFileSync(resolve(root, input.replace('.jison','.actual')),generated);
}
writeFileSync(resolve(__dirname,'jison-results.json'),JSON.stringify(results,null,2)+'\n');
console.log(JSON.stringify({total:results.length,matching:results.filter(x=>x.equal).length,failures:results.filter(x=>!x.equal).map(x=>x.input)}));
assert(results.every(x=>x.equal));
