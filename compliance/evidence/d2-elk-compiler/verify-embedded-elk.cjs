'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const crypto = require('node:crypto');
const zlib = require('node:zlib');
const sha = body => crypto.createHash('sha256').update(body).digest('hex');

const [browserPath, nativePath, sourcePath] = process.argv.slice(2);
assert.ok(browserPath && nativePath && sourcePath, 'requires browser bundle, universal archive, and pinned elk.js');
const browser = fs.readFileSync(browserPath);
const archive = fs.readFileSync(nativePath);
const source = fs.readFileSync(sourcePath);
assert.equal(sha(source), 'a297b92da4a257b95c129cc1d8cfb379e2c89bcd4442af90ac06fdd2b1e220b4');
const expectedCompressed = '0a6bbabd368f4dd84630363a8e8b292744d38f35357aa64f108a964e2f435b5d';
const payloads = Array.from(browser.toString('utf8').matchAll(/['"]([A-Za-z0-9+/=]{1000,})['"]/g))
  .map(match => Buffer.from(match[1], 'base64'))
  .filter(bytes => sha(bytes) === expectedCompressed);
assert.equal(payloads.length, 1);
const decoded = zlib.brotliDecompressSync(payloads[0], {maxOutputLength: source.length});
assert.ok(decoded.equals(source));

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
  slices.push({architecture, slice_sha256: sha(slice), offset: start, bytes: length, elk_offset: match});
  previousEnd = start + length;
  architectures.delete(cpu);
}
assert.equal(architectures.size, 0);
console.log(JSON.stringify({
  browser_sha256: sha(browser),
  brotli_payload_sha256: expectedCompressed,
  pinned_elk_size: source.length,
  pinned_elk_sha256: sha(source),
  universal_archive_sha256: sha(archive),
  native_slices: slices,
}, null, 2));
