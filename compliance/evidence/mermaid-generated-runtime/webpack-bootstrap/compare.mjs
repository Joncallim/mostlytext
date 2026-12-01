import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { parse } from '../acorn.mjs';

const [mapPath, referenceDir] = process.argv.slice(2);
const { sources, sourcesContent } = JSON.parse(readFileSync(mapPath,'utf8'));
const reviewed = [
  ['layout-base-1.0.2','/layout-base@1.0.2/',2],
  ['layout-base-2.0.1','/layout-base@2.0.1/',2],
  ['cose-base-1.0.3','/cose-base@1.0.3/',2],
  ['cytoscape-cose-bilkent-4.1.0','/cytoscape-cose-bilkent@4.1.0_',2],
  ['cose-base-2.2.0','/cose-base@2.2.0/',5],
  ['cytoscape-fcose-2.2.0','/cytoscape-fcose@2.2.0_',5],
];
const sha = body => createHash('sha256').update(body).digest('hex');

function children(node, predicate, result=[]) {
  if (!node || typeof node !== 'object') return result;
  if (predicate(node)) result.push(node);
  for (const child of Object.values(node)) children(child,predicate,result);
  return result;
}
function plain(node, extern) {
  return JSON.parse(JSON.stringify(node, (key,value) => {
    if (['start','end','raw'].includes(key)) return undefined;
    if (key==='name' && value===extern) return '__EXTERNAL_BINDING__';
    return value;
  }));
}
function isRequire(node) {
  return node?.type==='CallExpression' && node.callee.type==='Identifier' &&
    node.callee.name==='__webpack_require__' && node.arguments.length===1;
}
function executableShell(source, major) {
  const ast = parse(source,{ecmaVersion:'latest'});
  assert.equal(ast.body.length,1);
  const outer = ast.body[0].expression;
  assert.equal(outer.type,'CallExpression');
  assert.equal(outer.arguments.length,2);
  assert.equal(outer.callee.type,'FunctionExpression');
  assert.equal(outer.callee.id.name,'webpackUniversalModuleDefinition');
  const factory=outer.arguments[1];
  assert.equal(factory.type,'FunctionExpression');
  assert(factory.params.length<=1);
  const external = factory.params[0]?.name;
  if (external) assert.match(external,/^__WEBPACK_EXTERNAL_MODULE_+\d+__$/);
  const bootstrap = factory.body.body[0].argument;
  assert.equal(factory.body.body.length,1);
  assert.equal(bootstrap.callee.type,major===2?'FunctionExpression':'ArrowFunctionExpression');
  const operations = bootstrap.callee.body.body;
  const moduleDefinition = operations.find(node => node.declarations?.[0].id.name==='__webpack_modules__');
  const table = major===2 ? bootstrap.arguments[0] : moduleDefinition.declarations[0].init;
  assert.equal(table.type,major===2?'ArrayExpression':'ObjectExpression');
  const tableRows = major===2
    ? table.elements.map((value,key)=>[key,value]).filter(([,value])=>value)
    : table.properties.map(property => {
      assert.equal(property.computed,false);
      return [property.key.value, property.value];
    });
  assert(tableRows.every(([key])=>Number.isSafeInteger(key)));
  const startup = major===2 ? operations.at(-1).argument : operations.at(-2).declarations[0].init;
  assert(isRequire(startup));
  const entryKey = major===2 ? startup.arguments[0].right : startup.arguments[0];
  assert(entryKey.type==='Literal' && tableRows.some(([key])=>key===entryKey.value));
  // Numeric module IDs belong to the graph. The generated startup operation
  // itself and its correctness relative to the table are retained.
  entryKey.value = '<entry-module-in-table>';
  const wrappers=[];
  const wrapperRanges=[];
  const authoredBodyRanges=[];
  const externalBridges=[];
  const externalRanges=[];
  for (const [, closure] of tableRows) {
    assert.equal(closure.type, major===2?'FunctionExpression':'ArrowFunctionExpression');
    assert.equal(closure.async,false);
    assert.equal(closure.generator,false);
    assert.equal(closure.body.type,'BlockStatement');
    assert(closure.params.every(param=>param.type==='Identifier'));
    const parameters=closure.params.map(param=>param.name);
    const permitted = major===2
      ? [['module','exports'],['module','exports','__webpack_require__']]
      : [['module'],['module','__unused_webpack_exports','__webpack_require__']];
    assert(permitted.some(row=>JSON.stringify(row)===JSON.stringify(parameters)));
    wrappers.push([closure.type,parameters]);
    wrapperRanges.push([closure.start,closure.body.start+1], [closure.body.end-1,closure.end]);
    const used = external ? children(closure,node=>node.type==='Identifier' && node.name===external) : [];
    if (used.length) {
      assert.equal(used.length,1);
      assert.equal(closure.body.body.length,1);
      const assignment=closure.body.body[0].expression;
      assert.equal(assignment.type,'AssignmentExpression');
      assert.equal(assignment.operator,'=');
      assert.equal(assignment.left.type,'MemberExpression');
      assert.equal(assignment.left.object.name,'module');
      assert.equal(assignment.left.property.name,'exports');
      assert.equal(assignment.right,used[0]);
      externalBridges.push(closure);
      externalRanges.push([closure.start,closure.end]);
    } else {
      authoredBodyRanges.push([closure.body.start+1, closure.body.end-1]);
    }
  }
  assert.equal(externalBridges.length,external?1:0);
  const tableRange=[table.start,table.end];
  // Keep the container and template-generated wrappers, and independently
  // compare the full external bridge. Module bodies belong to their packages.
  if (major===2) table.elements=[];
  else table.properties=[];
  const wrapperShapes=[...new Set(wrappers.map(x=>JSON.stringify(x)))].sort();
  return {
    ast:plain(ast,external), wrappers:wrapperShapes,
    bridges:plain(externalBridges,external), tableRange, externalRanges, wrapperRanges, authoredBodyRanges,
    moduleEntries:tableRows.length,
  };
}

function comparable({ast,wrappers,bridges}) { return {ast,wrappers,bridges}; }
const results = [];
for (const [id, pathSegment, version] of reviewed) {
  const indexes=sources.map((path,i)=>path.includes(pathSegment)?i:-1).filter(i=>i>=0);
  assert.equal(indexes.length,1);
  const sourcePath=sources[indexes[0]];
  const shipped=sourcesContent[indexes[0]];
  const candidate=readFileSync(join(referenceDir,id,'bundle.js'),'utf8');
  const recorded=executableShell(shipped,version);
  const reproduced=executableShell(candidate,version);
  assert.deepEqual(comparable(recorded),comparable(reproduced),id);
  const changed=candidate.replace('return module.exports;', 'return module.mutated;');
  assert.notEqual(changed,candidate);
  assert.notDeepEqual(comparable(recorded),comparable(executableShell(changed,version)),id);
  const startupID=version===2 ? /= (\d+)\);\n\/\*{6}\// : /var __webpack_exports__ = __webpack_require__\((\d+)\);/;
  const invalidStartup = candidate.replace(startupID,(match,n)=>match.replace(n,'999999999'));
  assert.notEqual(invalidStartup,candidate);
  assert.throws(()=>executableShell(invalidStartup,version),id);
  results.push({
    id, sourcePath, version:version===2?'2.7.0':'5.37.0',
    sourceSha256:sha(shipped), referenceSha256:sha(candidate),
    comparableAstSha256:sha(JSON.stringify(comparable(recorded))),
    moduleEntries:recorded.moduleEntries, wrapperShapes:recorded.wrappers.map(JSON.parse),
    tableRange:recorded.tableRange, externalRanges:recorded.externalRanges, wrapperRanges:recorded.wrapperRanges, authoredBodyRanges:recorded.authoredBodyRanges,
  });
}
console.log(JSON.stringify({total:results.length,controls:results.length*2,results},null,2));
