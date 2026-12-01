import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { parse } from '../acorn.mjs';

function body(source) {
  const ast = parse(source, { ecmaVersion: 'latest', sourceType: 'script' });
  const wrapper = ast.body.find(x => x.type==='ExpressionStatement' && x.expression.type==='AssignmentExpression');
  return wrapper.expression.right.callee.body.body.slice(0,9);
}
function canonical(node, aliases = new Map(), parent = null, field = null) {
  if (Array.isArray(node)) return node.map(value => canonical(value, aliases));
  if (node === null || typeof node !== 'object') return node;
  const fieldIsPublic = parent && !parent.computed &&
    ((parent.type === 'MemberExpression' && field === 'property') || (parent.type === 'Property' && field === 'key'));
  if (node.type === 'Identifier' && !fieldIsPublic && node.name !== 'Object') {
    if (!aliases.has(node.name)) aliases.set(node.name, aliases.size);
    return {type:node.type, name:'@'+aliases.get(node.name)};
  }
  const clean={};
  for (const [key, value] of Object.entries(node)) {
    if (!['start','end','raw'].includes(key)) clean[key]=canonical(value, aliases, node, key);
  }
  return clean;
}
const sha=bytes=>createHash('sha256').update(bytes).digest('hex');
const [shippedPath, originalPath, referencePath] = process.argv.slice(2);
const original = readFileSync(originalPath,'utf8');
const shipped = readFileSync(shippedPath,'utf8');
const reference = readFileSync(referencePath,'utf8');
const upstream = body(original), fixture=body(reference); const start=upstream[0].start, end=upstream.at(-1).end;
const generated=original.slice(start,end);
assert.equal(shipped.slice(start,end), generated);
assert(end <= 823);
const actualAliases=new Map(), referenceAliases=new Map();
const actual=canonical(upstream,actualAliases), expected=canonical(fixture,referenceAliases);
assert.deepEqual(actual,expected);
for (const changed of [
  reference.replace('Object.create','Object.assign'),
  reference.replace('"__esModule"','"__commonJS"'),
  reference.replace('r.exports','r.default')
]) {
 assert.notDeepEqual(canonical(body(changed)),actual);
}
const declarations=upstream.flatMap(node => node.declarations.map(({id}) => id.name));
console.log(JSON.stringify({start,end,rawSha256:sha(generated),referenceRawSha256:sha(reference.slice(fixture[0].start,fixture.at(-1).end)),normalizedAstSha256:sha(JSON.stringify(actual)),declarations,changedControls:3},null,2));
