'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const crypto = require('node:crypto');
const zlib = require('node:zlib');
const sha = body => crypto.createHash('sha256').update(body).digest('hex');

const [browserPath, wasmPath, nativePath, sourcePath, receiptPath] = process.argv.slice(2);
assert.ok(browserPath && wasmPath && nativePath && sourcePath, 'requires browser bundle, wasm, universal archive, and assembled elk.js');
const browser = fs.readFileSync(browserPath);
const wasm = fs.readFileSync(wasmPath);
const archive = fs.readFileSync(nativePath);
const source = fs.readFileSync(sourcePath);
assert.equal(sha(source), 'a0365d9d1e37bbbaa42226a012d91eea38ecc64bdcbeda1b67275e4ba948c394');
const expectedCompressed = 'f4ed7397da2f672b1125e7c6f27b37e81eb063dd8898d71257cc23b4ead85337';
const payloads = Array.from(browser.toString('utf8').matchAll(/['"]([A-Za-z0-9+/=]{1000,})['"]/g))
  .map(match => Buffer.from(match[1], 'base64'))
  .filter(bytes => sha(bytes) === expectedCompressed);
assert.equal(payloads.length, 1);
const decoded = zlib.brotliDecompressSync(payloads[0], {maxOutputLength: source.length});
assert.ok(decoded.equals(source));
const setup = Buffer.from('// The controlled ELK adapter registers its layout algorithms synchronously.\n');
const setupMatch = browser.toString('utf8').match(/const setupJsCompressed = "([A-Za-z0-9+/=]+)";/);
assert.ok(setupMatch);
assert.deepEqual(zlib.brotliDecompressSync(Buffer.from(setupMatch[1], 'base64'), {maxOutputLength: setup.length}), setup);
const wasmSetupOffset = wasm.indexOf(setup);
assert.ok(wasmSetupOffset >= 0);
assert.equal(wasm.indexOf(setup, wasmSetupOffset + 1), -1);
assert.equal(wasm.indexOf(source), -1);
assert.equal(sha(browser), 'd2dcda2735c3e30c340b54b069c9f7c0be13f24d9a61d455763c34e9e659f84b');
if (receiptPath) {
  const expected = JSON.parse(fs.readFileSync(receiptPath, 'utf8'));
  assert.equal(sha(wasm), expected.wasm_sha256);
  assert.equal(sha(archive), expected.universal_archive_sha256);
} else {
  assert.equal(sha(wasm), '7c6891572ba3b3d99e31bc5f46f567877fd0100a5a93bc8f16cfb702a7bdb29a');
  assert.equal(sha(archive), 'e393336bf80eeb52e50b3f91f8f82b356d57ef1cd13de6a083453dda3053c56d');
}

assert.equal(archive.readUInt32BE(0), 0xcafebabe);
assert.equal(archive.readUInt32BE(4), 2);
const architectures = new Map([[0x01000007, 'x86_64'], [0x0100000c, 'arm64']]);
const slices = [];
let previousEnd = 48;
for (let offset = 8; offset < 48; offset += 20) {
  const cpu = archive.readUInt32BE(offset);
  const start = archive.readUInt32BE(offset + 8);
  const length = archive.readUInt32BE(offset + 12);
  const architecture = architectures.get(cpu);
  assert.ok(architecture && start >= previousEnd && start + length <= archive.length);
  const slice = archive.subarray(start, start + length);
  assert.ok(slice.subarray(0, 8).equals(Buffer.from('!<arch>\n')));
  const match = slice.indexOf(source);
  assert.ok(match !== -1);
  assert.equal(slice.indexOf(source, match + 1), -1);
  const setupOffset = slice.indexOf(setup);
  assert.ok(setupOffset >= 0);
  assert.equal(slice.indexOf(setup, setupOffset + 1), -1);
  slices.push({architecture, slice_sha256: sha(slice), offset: start, bytes: length, elk_offset: match, setup_offset: setupOffset});
  previousEnd = start + length;
  architectures.delete(cpu);
}
assert.equal(architectures.size, 0);
console.log(JSON.stringify({
  browser_sha256: sha(browser),
  wasm_sha256: sha(wasm),
  wasm_setup_offset: wasmSetupOffset,
  setup_source_sha256: sha(setup),
  brotli_payload_sha256: expectedCompressed,
  pinned_elk_size: source.length,
  pinned_elk_sha256: sha(source),
  universal_archive_sha256: sha(archive),
  native_slices: slices,
}, null, 2));
