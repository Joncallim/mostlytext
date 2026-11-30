'use strict';
const fs = require('node:fs');
const assert = require('node:assert/strict');
const {createHash} = require('node:crypto');
const {brotliCompressSync, brotliDecompressSync, constants} = require('node:zlib');
const [originalPath, elkPath, setupPath, outputPath] = process.argv.slice(2);
assert.ok(originalPath && elkPath && setupPath && outputPath && process.argv.length === 6,
  'usage: repack-browser.cjs PREDECESSOR_BROWSER WRAPPED_ELK SETUP OUTPUT_BROWSER');
const old = fs.readFileSync(originalPath);
const digest = (bytes) => createHash('sha256').update(bytes).digest('hex');
assert.equal(digest(old), '10d9bd5f664ee131783df6c39fc864452758ba8b7e39e05998fec81658426a1c');
const elk = fs.readFileSync(elkPath);
const setup = fs.readFileSync(setupPath);
let browser = old.toString('utf8');
const elements = {};
for (const [name, bytes] of [['elkJsCompressed', elk], ['setupJsCompressed', setup]]) {
  const regex = new RegExp(`(?<=const ${name} = ")[A-Za-z0-9+/=]+(?=";)`, 'g');
  const matches = [...browser.matchAll(regex)];
  assert.equal(matches.length, 1, name);
  const oldCompressed = Buffer.from(matches[0][0], 'base64');
  const compressed = brotliCompressSync(bytes,{params: {[constants.BROTLI_PARAM_QUALITY]: 11}});
  assert.deepEqual(brotliDecompressSync(compressed), bytes);
  elements[name] = {oldSourceSha256: digest(brotliDecompressSync(oldCompressed)), replacementSourceSha256: digest(bytes), replacementBrotliSha256: digest(compressed), replacementBrotliBytes: compressed.length};
  browser = browser.replace(regex, compressed.toString('base64'));
}
const legacyGuard = 'typeof globalThis.ELK === "undefined"';
assert.equal(browser.split(legacyGuard).length, 2);
browser = browser.replace(legacyGuard, 'typeof globalThis.elkLayoutSync === "undefined"');
assert.equal(digest(browser), 'd2dcda2735c3e30c340b54b069c9f7c0be13f24d9a61d455763c34e9e659f84b');
fs.writeFileSync(outputPath, browser, {flag: 'wx'});
console.log(JSON.stringify({node: process.version, brotliQuality: 11, original: digest(old), candidate: digest(browser), candidateBytes: Buffer.byteLength(browser), elements}, null, 2));
