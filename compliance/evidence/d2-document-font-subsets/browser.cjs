'use strict';
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const assert = require('node:assert/strict');
const {webcrypto, createHash} = require('node:crypto');
const [candidateRoot, fixtureFile, destination] = process.argv.slice(2);
assert.ok(candidateRoot && fixtureFile && destination,
  'usage: node --experimental-vm-modules verify-browser.cjs RESOURCES FIXTURES OUTPUT_DIRECTORY');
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

const result = load({
  entry: path.join(candidateRoot, 'd2-browser.js'),
  browserSha256: 'd2dcda2735c3e30c340b54b069c9f7c0be13f24d9a61d455763c34e9e659f84b',
  wasm: path.join(candidateRoot, 'd2.wasm'),
  sha256: 'eac36920eaffb458e59973ced8fe51a3035f3d331f4a89899b54646bd7b7b3d1',
});
(async () => {
  await result.d2.ready;
  await result.d2.version();
  for (const [name, source] of Object.entries(JSON.parse(fs.readFileSync(fixtureFile)))) {
    const compiled = await result.d2.compile(source);
    const svg = await result.d2.render(compiled.diagram, compiled.renderOptions);
    fs.writeFileSync(path.join(destination, name + '.browser.svg'), svg);
  }
  assert.deepEqual(result.requests, ['./d2.wasm']);
})().catch(error => {console.error(error); process.exitCode = 1;});
