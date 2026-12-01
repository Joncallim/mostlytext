import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { parse } from '../acorn.mjs';

const [bundlePath, pluginPath] = process.argv.slice(2);
const bundle=readFileSync(bundlePath,'utf8');
const plugin=readFileSync(pluginPath,'utf8');
const sha=body=>createHash('sha256').update(body).digest('hex');
const template=plugin.match(/const HELPERS = `([^\x60]+)`;/)[1];
const scopes=[];
for(const name of ['commonjsGlobal','getDefaultExportFromCjs']){
 const expression=name==='commonjsGlobal'?'var':'function';
 const target=expression+' '+name;
 const start=bundle.indexOf(target), end=bundle.indexOf(name==='commonjsGlobal'?';':'\n}',start)+(name==='commonjsGlobal'?1:2);
 assert(start>=0 && end>start);
 const body=bundle.slice(start,end);
 assert(template.includes('export '+body),name);
 scopes.push({id:name,range:[start,end],sha256:sha(body)});
}
assert(plugin.includes('if (${isRequiredName}) return ${exported};'));
assert(plugin.includes('${isRequiredName} = 1;'));
assert(plugin.includes('return ${exported};'));
assert(plugin.includes('`var ${exportsName};\n`') || plugin.includes('`var ${exportsName};\\n`'));
const top=parse(bundle,{ecmaVersion:'latest',sourceType:'module'}).body;
function same(a,b){
 function canonical(node) {
   return JSON.stringify(node,(key,value)=>['start','end','raw','range'].includes(key)?undefined:value);
 }
 return canonical(a)===canonical(b);
}
for(const [index,node] of top.entries()){
 if(node.type!=='FunctionDeclaration' || !node.id.name.startsWith('require'))continue;
 assert.deepEqual(node.params,[]);
 const rows=node.body.body;
 const guard=rows[0];
 const name=guard.test.name;
 const cache=guard.consequent.argument;
 assert.equal(guard.type,'IfStatement');
 assert.equal(guard.consequent.type,'ReturnStatement');
 assert.match(name,/^hasRequired/);
 assert.equal(rows[1].type,'ExpressionStatement');
 assert.equal(rows[1].expression.operator,'=');
 assert.equal(rows[1].expression.left.name,name);
 assert.equal(rows[1].expression.right.value,1);
 assert.equal(rows.at(-1).type,'ReturnStatement');
 assert(same(rows.at(-1).argument,cache));
 const binding=top[index-1];
 assert.equal(binding.type,'VariableDeclaration');
 assert.equal(binding.kind,'var');
 assert.equal(binding.declarations.length,1);
 assert.equal(binding.declarations[0].id.name,name);
 assert.equal(binding.declarations[0].init,null);
 const prior=top[index-2];
 let start=binding.start;
 if (cache.type==='Identifier') {
  assert.equal(prior.declarations[0].id.name,cache.name);
  assert.equal(prior.declarations[0].init,null);
  start=prior.start;
 } else {
  assert.equal(cache.type,'MemberExpression');
  assert.equal(cache.property.name,'exports');
 }
 for(const [from,to] of [[start,rows[1].end],[rows.at(-1).start,node.end]]){
  scopes.push({id:node.id.name,range:[from,to],sha256:sha(bundle.slice(from,to))});
 }
}
assert.equal(scopes.length,136);
assert(plugin.includes('var ${exportsName} = ${moduleSideEffects'));
assert(plugin.includes('getDefaultExportFromCjs(${exportsName})'));
assert(plugin.includes('var ${name} = {exports: {}};'));
assert(plugin.includes('var ${exportsName} = ${moduleName}.exports'));
assert(plugin.includes('(function (${args.join'));
assert(plugin.includes('} (${passedArgs.join'));
function record(id,start,end) {
 scopes.push({id,range:[start,end],sha256:sha(bundle.slice(start,end))});
}
for(const [local,importName] of [['debounce','debounce'],['Heap','heap'],['get','get'],['set','set'],['toPath','toPath']]){
 const cacheName=importName+'Exports';
 const getRequire='require'+importName[0].toUpperCase()+importName.slice(1);
 const index=top.findIndex(node=>node.declarations?.[0].id.name===cacheName);
 const [init,unwrap]=top.slice(index,index+2);
 assert.equal(init.kind,'var');
 assert.equal(init.declarations[0].init.callee.name,getRequire);
 assert.deepEqual(init.declarations[0].init.arguments,[]);
 assert.equal(unwrap.kind,'var');
 assert.equal(unwrap.declarations[0].id.name,local);
 assert.equal(unwrap.declarations[0].init.callee.name,'getDefaultExportFromCjs');
 assert.equal(unwrap.declarations[0].init.arguments[0].name,cacheName);
 record('proxy:'+local,init.start,unwrap.end);
}
const heapModule=top.find(node=>node.declarations?.[0].id.name==='heap$2');
const heapExports=top.find(node=>node.declarations?.[0].id.name==='heap$1');
const heapWrapper=top.find(node=>node.type==='FunctionDeclaration' && node.id.name==='requireHeap$1').body.body[2];
assert(same(heapModule,parse('var heap$2 = {exports:{}};',{ecmaVersion:'latest'}).body[0]));
assert(same(heapExports,parse('var heap$1 = heap$2.exports;',{ecmaVersion:'latest'}).body[0]));
assert.equal(heapWrapper.expression.callee.type,'FunctionExpression');
assert.deepEqual(heapWrapper.expression.callee.params.map(arg=>arg.name),['module','exports$1']);
assert.deepEqual(heapWrapper.expression.arguments.map(arg=>arg.name),['heap$2']);
record('heapModule',heapModule.start,heapModule.end);
record('heapExports',heapExports.start,heapExports.end);
record('heapWrapper',heapWrapper.start,heapWrapper.expression.callee.body.start+1);
record('heapWrapper',heapWrapper.expression.callee.body.end-1,heapWrapper.end);
const wrapperCount=67;
console.log(JSON.stringify({artifactSha256:sha(bundle),pluginInputSha256:sha(plugin),wrapperCount,scopes},null,2));
