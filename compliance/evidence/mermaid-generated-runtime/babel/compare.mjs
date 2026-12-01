import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {parse} from '../acorn.mjs';
const require=createRequire(import.meta.url);
const helpers=require('@babel/helpers');
const generate=require('@babel/generator').default;
const sha=body=>createHash('sha256').update(body).digest('hex');
const [mapPath, legacyPath] = process.argv.slice(2);
const {sources,sourcesContent}=JSON.parse(readFileSync(mapPath));
const legacy=readFileSync(legacyPath,'utf8');
const oldNames=['typeof','classCallCheck','createClass','slicedToArray','toConsumableArray'];
const newNames=['arrayLikeToArray','arrayWithHoles','arrayWithoutHoles','classCallCheck','createClass',
 'createForOfIteratorHelper','defineProperty','iterableToArray','iterableToArrayLimit','nonIterableRest',
 'nonIterableSpread','slicedToArray','toConsumableArray','toPrimitive','toPropertyKey','typeof','unsupportedIterableToArray'];
function clean(node) {
 if (!node || typeof node!=='object') return node;
 if (Array.isArray(node)) return node.map(item=>clean(item));
 if (node.type==='UnaryExpression' && node.operator==='!' && node.argument.type==='Literal' &&
    [0,1].includes(node.argument.value)) return {type:'Literal',value:node.argument.value===0};
 if(node.type==='ForStatement' && node.body.type==='BlockStatement' &&
    node.body.body.length===1 && node.body.body[0].type==='ExpressionStatement')
   return clean({...node,body:node.body.body[0]});
 const out={};
 for (const [key,value] of Object.entries(node))
  if (!['start','end','raw','loc'].includes(key)) out[key]=key==='name'&&value==='_defineProperty$1'?'_defineProperty':clean(value);
 return out;
}
function traverse(node,callback,parent=null) {
 if (!node || typeof node!=='object') return;
 if (Array.isArray(node)) { for(const child of node) traverse(child,callback,parent);return; }
 if (node.type) callback(node,parent);
 for(const item of Object.values(node)) traverse(item,callback,node);
}
const output=[];
for (const [index, file] of sources.entries()) {
 if (!/\/(layout-base|cose-base|cytoscape-cose-bilkent|cytoscape-fcose)@/.test(file)) continue;
 const source=sourcesContent[index], ast=parse(source,{ecmaVersion:'latest'});
 let count=0;
 traverse(ast,node=>{
  let actual=null,id;
  if (node.type==='FunctionDeclaration' && (id=node.id.name).startsWith('_')) {
   actual={...node,type:'FunctionExpression',id:null};
  } else if(node.type==='VariableDeclarator' && (id=node.id.name)?.startsWith('_')) {
   actual=node.init;
  }
  const name=id?.slice(1);
  if(!actual||!oldNames.includes(name))return;
  const template=legacy.match(new RegExp('helpers\\.'+name+' = \\(0, _babelTemplate2\\.default\\)\\(("(?:[^"\\\\]|\\\\.)*")\\);'));
  assert(template,name);
  const expected=parse(JSON.parse(template[1]),{ecmaVersion:'latest'}).body[0].expression;
  assert.deepEqual(clean(actual),clean(expected),file+' '+name);
  count++;
  output.push({kind:'babel6',name,file,range:[node.start,node.end],sha256:sha(source.slice(node.start,node.end))});
 });
 assert(count>0 || /cose-base@1.0.3|cose-bilkent@/.test(file),file);
}
const idx=sources.findIndex(file=>file.endsWith('cytoscape.esm.mjs'));
const source=sourcesContent[idx];
const program=parse(source,{ecmaVersion:'latest',sourceType:'module'});
const modernNodes = newNames.flatMap(name=> {
 const block=helpers.get(name, dependency=>({type:'Identifier',name:'_'+dependency}), '_'+name, []);
 return block.nodes.flatMap(node=>parse(generate(node).code,{ecmaVersion:'latest'}).body);
});
function symbolIsCallOnly(name,arity,fixedArgument=null) {
 let calls=0, declaration=0;
 traverse(program,(node,parent)=>{
  if(node.type!=='Identifier' || node.name!==name)return;
  if(parent.type==='FunctionDeclaration' && parent.id===node) {declaration++;return}
  assert(parent.type==='CallExpression' && parent.callee===node,name+' escaped direct calls');
  assert.equal(parent.arguments.length,arity,name+' argument arity differs');
  if(fixedArgument!==null) assert.equal(parent.arguments.at(-1).value,fixedArgument);
  calls++;
 });
 assert.equal(declaration,1);
 return calls;
}
const absent={
 '_createClass':symbolIsCallOnly('_createClass',2),
 '_createForOfIteratorHelper':symbolIsCallOnly('_createForOfIteratorHelper',1),
 '_toPrimitiveStringMode':symbolIsCallOnly('_toPrimitive',2,'string'),
};
for (const reference of modernNodes) {
 const name=reference.id.name;
 const expected=clean(reference);
 if(name==='_createClass'){
  const expressions=expected.body.body[0].argument.expressions;
  assert.equal(expressions[1].left.name,'t');
  assert.equal(expressions[1].right.callee.name,'_defineProperties');
  expressions.splice(1,1);
 }
 if(name==='_createForOfIteratorHelper'){
  const nestedIf=expected.body.body[1].consequent.body[0];
  assert.equal(nestedIf.test.right.operator,'&&');
  assert.equal(nestedIf.test.right.left.left.name,'e');
  nestedIf.test.right={type:'Identifier',name:'e'};
 }
 if(name==='_toPrimitive'){
  const mode=expected.body.body[2].consequent.body[0].declarations[0].init.arguments[1];
  assert.equal(mode.right.value,'default');
  expected.body.body[2].consequent.body[0].declarations[0].init.arguments[1]=mode.left;
  const conversion=expected.body.body[3].argument.callee;
  assert.equal(conversion.test.left.value,'string');
  assert.equal(conversion.consequent.name,'String');
  expected.body.body[3].argument.callee=conversion.consequent;
 }
 const actual=program.body.find(node=>node.type==='FunctionDeclaration'&&['_defineProperty$1',name].includes(node.id?.name) &&
   (node.id.name===name || name==='_defineProperty'));
 assert(actual,name);
 assert.deepEqual(clean(actual),expected,name);
 output.push({kind:'babel7',name,file:sources[idx],range:[actual.start,actual.end],sha256:sha(source.slice(actual.start,actual.end))});
}
console.log(JSON.stringify({omittedArgumentDirectUses:absent,helpers:output},null,2));
