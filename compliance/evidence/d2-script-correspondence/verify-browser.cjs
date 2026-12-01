'use strict';
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const assert = require('node:assert/strict');
const {webcrypto, createHash} = require('node:crypto');
const [baselineRoot, candidateRoot, fixtureFile] = process.argv.slice(2);
assert.ok(baselineRoot && candidateRoot && fixtureFile,
  'usage: node --experimental-vm-modules verify-browser.cjs BASELINE_RESOURCES CANDIDATE_RESOURCES FIXTURES OUTPUT_DIRECTORY');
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
    browserSha256: 'd2dcda2735c3e30c340b54b069c9f7c0be13f24d9a61d455763c34e9e659f84b',
    wasm: path.join(baselineRoot, 'd2.wasm'),
    sha256: '321d27cfc111f63f597fe6de8dee8b2e84db18dcc9c1e9cf74cbc8ffdc08d0d4',
  },
  candidate: {
    entry: path.join(candidateRoot, 'd2-browser.js'),
    browserSha256: 'd2dcda2735c3e30c340b54b069c9f7c0be13f24d9a61d455763c34e9e659f84b',
    wasm: path.join(candidateRoot, 'd2.wasm'),
    sha256: 'eac36920eaffb458e59973ced8fe51a3035f3d331f4a89899b54646bd7b7b3d1',
  },
};

const dest = process.argv[5];
const fixtures = JSON.parse(fs.readFileSync(fixtureFile,'utf8'));
assert.equal(Object.keys(fixtures).length, 31);
assert.ok(dest && fs.statSync(dest).isDirectory());
const old = load(browserResources.baseline), next = load(browserResources.candidate);
(async () => {
  await Promise.all([old.d2.ready, next.d2.ready]);
  for (const [name, task] of Object.entries(fixtures)) {
    const config = {layout: process.env.TEST_LAYOUT || 'elk', sketch: process.env.TEST_SKETCH === 'true'};
    const result = await Promise.all([old, next].map(async ({d2}, i) => {
      try {
        const compiled = await d2.compile(task, config);
        const markup = await d2.render(compiled.diagram, config);
        fs.writeFileSync(path.join(dest, name + '.browser.' + i + '.svg'), markup);
        return {compiled, markup};
      } catch (error) {
        return String(error);
      }
    }));
    const record = {
       compiler: JSON.stringify(result[0].compiled) === JSON.stringify(result[1].compiled),
       svg: result[0].markup === result[1].markup,
       errors: result.filter(r => typeof r === 'string')
    };
    console.log(name, JSON.stringify(record));
    assert.ok(record.compiler && record.svg && record.errors.length === 0, name);
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
