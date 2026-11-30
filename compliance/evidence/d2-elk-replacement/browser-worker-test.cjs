'use strict';
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const assert = require('node:assert/strict');
const {webcrypto, createHash} = require('node:crypto');
const [baselineRoot, candidateRoot, fixtureFile] = process.argv.slice(2);
assert.ok(baselineRoot && candidateRoot && fixtureFile,
  'usage: node --experimental-vm-modules browser-worker-test.cjs BASELINE_RESOURCES CANDIDATE_RESOURCES FIXTURES');
const digest = (bytes) => createHash('sha256').update(bytes).digest('hex');
function load({entry, browserSha256, wasm, sha256}) {
  const wasmBuffer = Uint8Array.from(fs.readFileSync(wasm)).buffer;
  assert.equal(digest(new Uint8Array(wasmBuffer)), sha256);
  const messages = [];
  const requests = [];
  const roots = [];
  const console = Object.fromEntries(['log', 'warn', 'error'].map(kind => [kind, (...args) => messages.push([kind, ...args.map(String)])]));
  const platform = {console, setTimeout, clearTimeout, TextEncoder, TextDecoder, performance, crypto: webcrypto, atob, btoa};
  const urls = new Map();
  class Worker {
    constructor(url, opts) {
      assert.equal(opts.type, 'module');
      const blob = urls.get(url);
      assert.ok(blob);
      this.ready = blob.text().then(async (code) => {
        const context = vm.createContext({
          ...platform,
          postMessage: (data) => queueMicrotask(() => this.onmessage({data: structuredClone(data)})),
        });
        context.self = context;
        const module = new vm.SourceTextModule(code, {context});
        await module.link(() => { throw new Error('Browser worker should be self-contained'); });
        await module.evaluate({timeout: 10000});
        roots.push(context);
        return context;
      });
    }
    postMessage(data) {
      this.ready.then(async (context) => {
        await context.onmessage({data: structuredClone(data)});
      }).catch(error => this.onerror(error));
    }
    onerror(error) { throw error; }
  }
  const sandbox = vm.createContext({
    ...platform, Worker, Blob,
    URL: {createObjectURL(blob) { const url = `blob:fixture-${urls.size}`; urls.set(url, blob); return url; }},
    fetch: async (url) => {
      requests.push(url);
      assert.equal(url, './d2.wasm');
      return {arrayBuffer: async () => wasmBuffer.slice(0)};
    },
  });
  sandbox.window = sandbox;
  const browser = fs.readFileSync(entry);
  assert.equal(digest(browser), browserSha256);
  vm.runInContext(browser.toString('utf8'), sandbox, {timeout: 10000});
  const d2 = vm.runInContext('new D2()', sandbox);
  return {d2, messages, requests, roots};
}
const browserResources = {
  baseline: {
    entry: path.join(baselineRoot, 'd2-browser.js'),
    browserSha256: '10d9bd5f664ee131783df6c39fc864452758ba8b7e39e05998fec81658426a1c',
    wasm: path.join(baselineRoot, 'd2.wasm'),
    sha256: '5a58ad1922984f77494ce4c746afe15c0db97ec2f236da1e290e173226d8436c',
  },
  candidate: {
    entry: path.join(candidateRoot, 'd2-browser.js'),
    browserSha256: 'd2dcda2735c3e30c340b54b069c9f7c0be13f24d9a61d455763c34e9e659f84b',
    wasm: path.join(candidateRoot, 'd2.wasm'),
    sha256: '7c6891572ba3b3d99e31bc5f46f567877fd0100a5a93bc8f16cfb702a7bdb29a',
  },
};
const fixtureBytes = fs.readFileSync(fixtureFile);
const diagramCases = JSON.parse(fixtureBytes);
console.log(JSON.stringify({fixtureSha256: digest(fixtureBytes), baseline: browserResources.baseline.browserSha256, candidate: browserResources.candidate.browserSha256}));
function run() {
  const targets = Object.fromEntries(Object.entries(browserResources).map(([label, entry]) => [label, load(entry)]));
  const [{d2: old}, {d2: candidate}] = Object.values(targets);
  return (async () => {
    await Promise.all([old.ready, candidate.ready]);
    for (const [name, fixture] of Object.entries(diagramCases)) {
      const [a, b] = await Promise.all([old.compile(fixture, {layout: 'elk'}), candidate.compile(fixture, {layout: 'elk'})]);
      const [first, second] = await Promise.all([old.render(a.diagram), candidate.render(b.diagram)]);
      assert.match(first, /<svg/);
      assert.deepEqual(a, b, `${name} compile result`);
      assert.equal(first, second, `${name} SVG`);
      console.log(JSON.stringify({name, bytes: Buffer.byteLength(first), svgSha256: digest(first)}));
    }
    const invalidSource = 'invalid: {\n  unterminated\n';
    const invalid = await Promise.allSettled([old.compile(invalidSource, {layout: 'elk'}), candidate.compile(invalidSource, {layout: 'elk'})]);
    for (const error of invalid) assert.equal(error.status, 'rejected');
    assert.equal(invalid[0].reason.message, invalid[1].reason.message);
    console.log(JSON.stringify({name: 'invalid source', failure: invalid[0].reason.message}));
    for (const [label, target] of Object.entries(targets)) {
      assert.equal(target.roots.length, 1);
      const worker = target.roots[0];
      assert.deepEqual(target.messages, []);
      assert.deepEqual(target.requests, ['./d2.wasm']);
      const result = vm.runInContext(`var malformed = {id: 'bad', children: [{id: 'a', width: 25, height: 25}], edges: [{id: 'bad', sources: ['a'], targets: ['missing']}]}; elkLayoutSync(malformed) === malformed;`, worker, {timeout: 5000});
      assert.equal(result, true, `${label} preserves same graph on invalid edge`);
      assert.equal(target.messages.length, 1);
      assert.deepEqual(target.messages[0].slice(0, 2), ['error', 'ELK layout error:']);
      console.log(JSON.stringify({name: 'unresolvable graph', label, diagnostic: target.messages[0]}));
    }
    for (let i = 0; i < 3; i += 1) {
      const fixture = diagramCases['compound-crossing'];
      const [a, b] = await Promise.all([old.compile(fixture, {layout: 'elk'}), candidate.compile(fixture, {layout: 'elk'})]);
      const [first, second] = await Promise.all([old.render(a.diagram), candidate.render(b.diagram)]);
      assert.equal(first, second);
      console.log(JSON.stringify({name: 'compound after failures', iteration: i + 1, svgSha256: digest(second)}));
    }
    for (const target of Object.values(targets)) assert.equal(target.messages.length, 1);
  })();
}
const timer = setTimeout(() => { console.error('worker test timed out'); process.exit(1); }, 30000);
run().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => clearTimeout(timer));
