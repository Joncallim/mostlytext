'use strict';

const assert = require('node:assert/strict');
const {createHash} = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const [baselinePath, candidatePath] = process.argv.slice(2).map(value => path.resolve(value));
const engines = ['dot', 'neato', 'fdp', 'sfdp', 'twopi', 'circo', 'osage', 'patchwork'];
const options = engine => ({engine, format: 'svg'});
const digest = file => createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function comparableSvg(svg) {
  const coordinates = [];
  const outline = svg.replace(/(<path\b[^>]*?\bd=")([^"]*)(")/gu,
    (match, start, body, end) => start + body.replace(/-?\d+(?:\.\d+)?/g, value => {
      coordinates.push(Number(value));
      return '#';
    }) + end);
  return {outline, coordinates};
}

async function verify() {
  const baseline = await require(baselinePath).instance();
  const candidate = await require(candidatePath).instance();
  const controls = [
    'digraph { a [shape=box,label=<Table &amp; Text>]; b [shape=ellipse]; a -> b }',
    'digraph { a [fillcolor="/accent3/1",style=filled]; b; a -> b [style=tapered,penwidth=4] }',
  ];
  let maximum = 0;
  let compared = 0;
  for (const engine of engines) {
    for (const source of controls) {
      const before = baseline.render(source, options(engine));
      assert.equal(before.status, 'success');
      assert.deepEqual(candidate.render(source, options(engine)), before, engine);
    }
    // Patchwork lays out rectangles, regardless of the authored shape.
    if (engine === 'patchwork') continue;
    for (const [width, height] of [[0.4, 1.3], [1.6, 0.55], [2.8, 2.5]]) {
      for (const filled of [false, true]) {
        const style = filled ? 'style=filled,fillcolor=lightblue' : 'style=solid';
        const source = `digraph { rankdir=LR; db [shape=cylinder,width=${width},height=${height},${style},label="Database"]; db -> reader }`;
        const before = baseline.render(source, options(engine));
        const after = candidate.render(source, options(engine));
        assert.equal(before.status, 'success');
        assert.equal(after.status, 'success');
        const oldSvg = comparableSvg(before.output);
        const newSvg = comparableSvg(after.output);
        assert.ok(oldSvg.coordinates.length >= 50, 'The old renderer must draw the cylinder and rim');
        assert.equal(oldSvg.outline, newSvg.outline, engine);
        assert.equal(oldSvg.coordinates.length, newSvg.coordinates.length, engine);
        for (let index = 0; index < oldSvg.coordinates.length; ++index) {
          const difference = Math.abs(oldSvg.coordinates[index] - newSvg.coordinates[index]);
          assert.ok(difference <= 0.085, `${engine} cylinder coordinate drift ${difference}`);
          maximum = Math.max(maximum, difference);
        }
        ++compared;
      }
    }
  }
  assert.equal(candidate.render('digraph {', options('dot')).status, 'failure');
  assert.equal(candidate.render(controls[0], options('dot')).status, 'success');
  assert.ok(maximum > 0, 'A byte-identical historical renderer does not test the new geometry');
  console.log(JSON.stringify({
    baseline_sha256: digest(baselinePath),
    candidate_sha256: digest(candidatePath),
    geometry_cases: compared,
    exact_control_cases: engines.length * controls.length,
    maximum_point_delta: maximum,
    invalid_input_then_retry: 'passed',
  }, null, 2));
}

verify().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
