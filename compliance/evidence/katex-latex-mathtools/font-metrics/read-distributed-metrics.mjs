import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { createContext, runInContext } from 'node:vm';
import assert from 'node:assert/strict';

const [asset, regenerated, publisher] = process.argv.slice(2);
const digest = body => createHash('sha256').update(body).digest('hex');
const expectedSource = readFileSync(regenerated);
const expected = (await import('data:text/javascript;base64,' + expectedSource.toString('base64'))).default;
const originalModule = readFileSync(publisher).toString();
const marker = 'var fontMetricsData = ';
const start = originalModule.indexOf(marker) + marker.length;
const end = originalModule.indexOf('\n};', start) + 2;
assert.equal(originalModule.split(marker).length, 2);
const publisherObject = runInContext('(' + originalModule.slice(start,end) + ')', createContext({}));
assert.equal(JSON.stringify(expected), JSON.stringify(publisherObject));

const bytes = readFileSync(asset);
const shipped = bytes.toString();
const declaration = /([A-Za-z_$][\w$]*)=\{"AMS-Regular":\{32:\[0,0,0,0,\.25\]/g;
const matches = [...shipped.matchAll(declaration)];
assert.equal(matches.length, 1);
const wrapperEnd = 'return RGe(yNt);})();';
assert.equal(shipped.split(wrapperEnd).length, 2);
const probe = shipped.replace(wrapperEnd, `oJ();globalThis.reviewedFontMetrics=${matches[0][1]};` + wrapperEnd);
const sandbox = createContext({ console, setTimeout, clearTimeout });
runInContext(probe, sandbox, { filename: 'mermaid-metrics-probe.js', timeout: 6000 });
assert.equal(JSON.stringify(expected), JSON.stringify(sandbox.reviewedFontMetrics));

const families = Object.fromEntries(Object.entries(expected).map(([name,glyphs])=>[name,Object.keys(glyphs).length]));
console.log(JSON.stringify({
    resource_sha256: digest(bytes), publisher_module_sha256: digest(originalModule),
    metrics_source_sha256: digest(expectedSource), metrics_canonical_json_sha256: digest(JSON.stringify(expected)),
    exact_mermaid_namespace: matches[0][1], families,
    total_glyph_rows: Object.values(families).reduce((sum,count) => sum + count,0),
    verified_all_fields_per_glyph: 5
},null,2));
