const fs = require('node:fs');
const crypto = require('node:crypto');
const acorn = require('acorn');
const [shippedName, diagnosticName, sourceMapPath] = process.argv.slice(2);
if (!shippedName || !diagnosticName || !sourceMapPath) {
  throw new Error('Usage: node verify-generated-statements.cjs shipped.js diagnostic.js compiler-map.json');
}
const sourceMap = JSON.parse(fs.readFileSync(sourceMapPath, 'utf8'));
const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
const offsets = [];
let priorSource = 0, priorSourceLine = 0, priorSourceColumn = 0, priorName = 0;
function decode(segment) {
  let value = 0, shift = 0;
  const result = [];
  for (const ch of segment) {
    const digit = alphabet.indexOf(ch);
    if (digit < 0) throw new Error('Bad map segment');
    value |= (digit & 31) << shift;
    if (digit & 32) shift += 5;
    else {
      result.push(value & 1 ? -(value >> 1) : value >> 1);
      value = shift = 0;
    }
  }
  if (shift) throw new Error('Incomplete map segment');
  return result;
}
const hash=value=>crypto.createHash('sha256').update(value).digest('hex');
function parts(full) {
  const start = full.indexOf('// --------------    GENERATED CODE    -------------- \n') + '// --------------    GENERATED CODE    -------------- \n'.length;
  const end = full.lastIndexOf('\n// --------------    RUN GWT INITIALIZATION CODE    -------------- \n');
  if (start < 30 || end <= start) throw new Error('Unexpected linker wrapper');
  return [full.slice(0,start),full.slice(start,end),full.slice(end)];
}
const [pre1, shipped, post1] = parts(fs.readFileSync(shippedName,'utf8'));
const [pre2, diagnostic, post2] = parts(fs.readFileSync(diagnosticName,'utf8'));
if (pre1 !== pre2 || post1 !== post2) throw new Error('Unexpected linker wrapper mismatch');
const breakOffsets = [0];
for (let i=0;i<diagnostic.length;i++) if (diagnostic[i]==='\n') breakOffsets.push(i+1);
const lines=sourceMap.mappings.split(';');
if (lines.length !== breakOffsets.length+1 || lines[lines.length-1] !== '') throw new Error('Source map line structure differed '+lines.length+' '+breakOffsets.length);
let mapped=0, unmapped=0;
for (const [ln,line] of lines.entries()) {
  if (!line) continue;
  let col=0;
  for (const segment of line.split(',')) {
    const parts=decode(segment);
    col+=parts[0];
    const offset=breakOffsets[ln]+col;
    if (offset>diagnostic.length || offset>=(breakOffsets[ln+1]??Infinity)) throw new Error('Map position outside source');
    if (parts.length===1) {unmapped++; continue;}
    if (parts.length!==4 && parts.length!==5) throw new Error('Unexpected source map field count');
    priorSource+=parts[1];
    priorSourceLine+=parts[2];
    priorSourceColumn+=parts[3];
    if (parts.length===5) priorName+=parts[4];
    const file=sourceMap.sources[priorSource];
    if (!file || priorSourceLine<0 || priorSourceColumn<0 || priorName<0) throw new Error('Unexpected map coordinates');
    offsets.push([offset,file,priorSourceLine+1,priorSourceColumn]);
    mapped++;
  }
}
function statements(text) {
  return acorn.parse(text,{ecmaVersion:'latest'}).body.map(node=>{
    const body=text.slice(node.start,node.end);
    return {start:node.start,end:node.end,type:node.type,sha:hash(body),body};
  });
}
const byHash=new Map(); let pos=0, mapOutside=0;
const reportStatements=statements(diagnostic);
for (const stmt of reportStatements) {
  const files=new Set();
  while (offsets[pos] && offsets[pos][0]<stmt.start) {
    mapOutside++; pos++;
  }
  while (offsets[pos] && offsets[pos][0]<stmt.end) { files.add(offsets[pos][1]); pos++; }
  const hasMappings = files.size > 0;
  const h = byHash.get(stmt.sha) ?? {count: 0, files: new Set(), hasMappings};
  if (h.hasMappings !== hasMappings) {
    throw new Error('Identical statements disagree on whether they have source mappings');
  }
  h.count++;
  for (const f of files) h.files.add(f);
  byHash.set(stmt.sha,h);
}
mapOutside+=offsets.length-pos;
const shippedStatements=statements(shipped);
let noStatements=0,noBytes=0,duplicates=0, mappedBytes=0;
const absent=[];
const localeData = new Map();
const localeSource = 'com/google/gwt/i18n/shared/DefaultDateTimeFormatInfo.java';
for (const [offset, file, line] of offsets) {
  if (file === localeSource && !localeData.has(line)) {
    localeData.set(line, diagnostic.slice(offset, offset + 100).split('\n', 1)[0]);
  }
}
const mappedSources=new Set();
for(const stmt of shippedStatements) {
  const o=byHash.get(stmt.sha);
  if (!o || o.count===0) throw new Error('Statement not found in report emission');
  o.count--;
  if(o.count) duplicates++;
  if(o.files.size===0) {
    noStatements++; noBytes+=Buffer.byteLength(stmt.body); absent.push({kind: stmt.type, sha256: stmt.sha, body:stmt.body});
  } else {
    for (const file of o.files) mappedSources.add(file);
    mappedBytes+=Buffer.byteLength(stmt.body);
  }
}
if ([...byHash.values()].some(row=>row.count!==0)) throw new Error('Extra report statements');
console.log(JSON.stringify({diagnosticHash:hash(diagnostic),shippedHash:hash(shipped),
  prefixHash:hash(pre1),suffixHash:hash(post1),statements:shippedStatements.length,duplicates,
  bytesWithoutStatements:Buffer.byteLength(shipped)-noBytes-mappedBytes,
  noStatements,noBytes,mappedBytes,allSourcePaths:sourceMap.sources.length,mappedSourcePaths:mappedSources.size,
  mapped,unmapped,mapOutside,absent, localeData:[...localeData].sort((a,b)=>a[0]-b[0])},null,2));
