'use strict';
const assert = require('node:assert/strict');
const {createHash} = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const sha = body => createHash('sha256').update(body).digest('hex');
const [baselinePath, candidatePath] = process.argv.slice(2).map(value => path.resolve(value));

const validGraphs = [
  'digraph { a [style=filled,fillcolor="/accent3/1"]; b [fontcolor="/svg/red"]; a -> b [color="#01b222"] }',
  'digraph { a [label=<&alpha; &copy; &euro;>,style=filled,fillcolor=lightblue]; a -> b }',
  'digraph { graph [compound=true]; subgraph cluster_left { a; b; a -> b; }; subgraph cluster_right { c; }; b -> c [ltail=cluster_left,lhead=cluster_right,style=tapered,penwidth=4] }',
  'digraph { a [xlabel="Glyph &amp; λ",fontname="Times-Roman"]; b [shape=box,style=filled,fillcolor=transparent]; a -> b }',
  'graph { a [pos="0,0!",xlabel="one"]; b [pos="2,2!",xlabel="two"]; c [label=<A &le; B>]; a -- b; a -- c }',
];

(async () => {
  const baseline = await require(baselinePath).instance();
  const candidate = await require(candidatePath).instance();
  const controls = [];
  for (const engine of ['dot', 'neato', 'fdp', 'sfdp', 'twopi', 'circo', 'osage', 'patchwork']) {
    for (const source of validGraphs) {
      const options = {engine, format: 'svg'};
      const before = baseline.render(source, options);
      const after = candidate.render(source, options);
      assert.equal(before.status, 'success');
      assert.deepEqual(after, before, engine);
      assert.match(after.output, /<svg\b/);
      controls.push({engine, source_sha256: sha(source), svg_sha256: sha(after.output)});
    }
  }

  assert.equal(candidate.render('digraph {', {engine: 'dot', format: 'svg'}).status, 'failure');
  const retry = candidate.render(validGraphs[0], {engine: 'dot', format: 'svg'});
  assert.equal(retry.status, 'success');
  assert.equal(sha(retry.output), controls[0].svg_sha256);

  const dot = 'digraph { a [style=filled,fillcolor=red]; a -> b [color="#02a201"] }';
  const before = baseline.render(dot, {engine: 'dot', format: 'pov'});
  const after = candidate.render(dot, {engine: 'dot', format: 'pov'});
  assert.equal(before.status, 'success');
  assert.equal(after.status, 'success');
  assert.match(before.output, /color Red transmit/);
  assert.doesNotMatch(after.output, /color Red transmit/);
  assert.match(after.output, /color rgb<\s*0\.996,\s*0\.000,\s*0\.000> transmit/);
  console.log(JSON.stringify({baseline_sha256: sha(fs.readFileSync(baselinePath)),
    candidate_sha256: sha(fs.readFileSync(candidatePath)), controls,
    malformed_retry: 'passed', optional_pov_numeric_colour: {before: sha(before.output), after: sha(after.output)}}, null, 2));
})().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
