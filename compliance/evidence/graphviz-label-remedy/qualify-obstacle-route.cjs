'use strict';
const assert = require('node:assert/strict');
const {createHash} = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const sha = value => createHash('sha256').update(value).digest('hex');
const baselineSha = 'e5a392d6ccfb21472e7319f8826575790e49a3a0a4f589b749ca799721b4482c';
const [before, after] = process.argv.slice(2);

function fixture(style, obstacles, vertical) {
  const position = (x, y) => vertical ? [y, x] : [x, y];
  const node = (name, x, y) => `${name} [pos="${position(x, y).join(',')}!"];`;
  return `graph {
     graph [splines=${style}, overlap=true, start=42];
     node [shape=box, fixedsize=true, width=1, height=1, label=""];
     ${node('start', 0, 0)} ${node('finish', 8, 0)}
     ${obstacles.map(([x, y], idx) => node(`obstacle${idx}`, x, y)).join('\n')}
     start -- finish;
  }`;
}

function render(renderer, source, engine, format) {
  const result = renderer.render(source, {engine, format});
  assert.equal(result.status, 'success', JSON.stringify(result.errors));
  assert.deepEqual(result.errors, []);
  return result.output;
}

async function main() {
  const predecessor = await require(path.resolve(before)).instance();
  const predecessorHash = sha(fs.readFileSync(before));
  assert.equal(predecessorHash, baselineSha);
  const candidate = after ? await require(path.resolve(after)).instance() : null;
  const candidateHash = candidate ? sha(fs.readFileSync(after)) : null;
  if (candidate) assert.notEqual(predecessorHash, candidateHash);
  const cases = [];
  for (const engine of ['neato', 'fdp']) {
    for (const vertical of [false, true]) {
      for (const obstacles of [[], [[4, 0]], [[3, -0.1], [5, 0.1]]]) {
        for (const style of ['line', 'spline', 'polyline']) {
          const source = fixture(style, obstacles, vertical);
          const oldJson = render(predecessor, source, engine, 'json');
          const oldSvg = render(predecessor, source, engine, 'svg');
          const points = JSON.parse(oldJson).edges[0]._draw_
            .find(drawing => drawing.op === 'b').points;
          assert.ok(points.flat().every(Number.isFinite));
          if (obstacles.length > 0 && style !== 'line') {
            assert.ok(points.length > 4, `${engine}, ${style}, ${obstacles.length} obstacles`);
          } else {
            assert.equal(points.length, 4);
          }
          if (candidate) {
            assert.equal(render(candidate, source, engine, 'json'), oldJson);
            assert.equal(render(candidate, source, engine, 'svg'), oldSvg);
          }
          cases.push({engine, style, orientation: vertical ? 'vertical' : 'horizontal',
            obstacles: obstacles.length, points: points.length,
            sourceSha256: sha(source), svgSha256: sha(oldSvg), jsonSha256: sha(oldJson)});
        }
      }
    }
  }
  let controls = 0;
  for (const engine of ['dot', 'twopi', 'circo', 'osage', 'patchwork']) {
    const source = 'digraph { overlap=true; a [shape=cylinder]; a -> b -> c; b -> d }';
    const expected = render(predecessor, source, engine, 'svg');
    if (candidate) assert.equal(render(candidate, source, engine, 'svg'), expected);
    ++controls;
  }
  if (candidate) {
    assert.equal(candidate.render('digraph {', {engine: 'dot'}).status, 'failure');
    render(candidate, 'digraph { a -> b }', 'dot', 'svg');
  }
  console.log(JSON.stringify({predecessorHash, candidateHash, controls, cases}, null, 2));
}

main().catch(error => { console.error(error); process.exitCode = 1; });
