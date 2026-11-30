'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

function load(file, exports, context = {}) {
  const source = fs.readFileSync(path.join(__dirname, file), 'utf8');
  return vm.runInNewContext(source + '\n' + exports, context, { filename: file, timeout: 1000 });
}

for (const seed of [1, 0, -1, 3.75, 2147483647, Number.NaN]) {
  const state = { seed };
  const nextDouble = load('seed.js', 'nextDouble', { seedState: state });
  const sequence = Array.from({ length: 64 }, () => nextDouble());
  assert(sequence.every(value => value > 0 && value < 1));
  assert.equal(new Set(sequence).size, sequence.length);
  state.seed = seed;
  assert.deepEqual(sequence, sequence.map(() => nextDouble()));
  assert.equal(state.x, sequence.at(-1));
}
const minstd = load('seed.js', 'nextDouble', { seedState: { seed: 1 } });
for (const step of [48271, 182605794, 1291394886]) {
  assert.equal(minstd(), step / 2147483647);
}

const error = load('flatness.js', 'cubicChordError');
assert(error([[0, 0], [1, 1], [2, 2], [3, 3]], 0) < 1e-24);
const curves = [
  [[0, 0], [1, 30], [20, -17], [25, 6]],
  [[1, 1], [1, 5], [3, 2], [1, 1]],
  [[-4, 6], [-45, 6], [28, 6], [5, 6]],
];
for (const curve of curves) {
  const tolerance = error([[0, 0], ...curve], 1) / 9;
  assert(tolerance > 0);
  for (let sample = 0; sample <= 100; sample++) {
    const t = sample / 100;
    const a = 1 - t;
    const weights = [a ** 3, 3 * a * a * t, 3 * a * t * t, t ** 3];
    const squared = [0, 1].map(axis => {
      const bezier = weights.reduce((sum, weight, index) => sum + weight * curve[index][axis], 0);
      const chord = a * curve[0][axis] + t * curve[3][axis];
      return (bezier - chord) ** 2;
    });
    assert(squared[0] + squared[1] <= tolerance + 1e-12);
  }
}

const { prepareCorner, drawPreparedCorner } = load(
  'round.js', '({ prepareCorner, drawPreparedCorner })',
);
const point = (x, y) => ({ x, y });
const origin = point(0, 0);
const near = (actual, expected) => assert(Math.abs(actual - expected) < 1e-9,
  `expected ${expected}, got ${actual}`);

for (const sign of [1, -1]) {
  for (const trueRadius of [true, false]) {
    const corner = prepareCorner(point(-12, 0), origin, point(0, 10 * sign), 3, trueRadius);
    near(corner.radius, 3);
    near(corner.cx, -3);
    near(corner.cy, 3 * sign);
    near(corner.startX, -3);
    near(corner.startY, 0);
    near(corner.stopX, 0);
    near(corner.stopY, 3 * sign);
    assert.equal(corner.counterClockwise, sign < 0);

    const capped = prepareCorner(point(-2, 0), origin, point(0, 10 * sign), 90, trueRadius);
    near(capped.radius, 1);
    const calls = [];
    drawPreparedCorner({ arc: (...args) => calls.push(args) }, capped);
    assert.equal(calls[0][2], capped.radius);
    assert.equal(calls[0][5], sign < 0);
  }
}

const angled = prepareCorner(point(-10, 0), origin, point(12, 9), 2);
near(Math.hypot(angled.cx - angled.startX, angled.cy - angled.startY), angled.radius);
near(Math.hypot(angled.cx - angled.stopX, angled.cy - angled.stopY), angled.radius);
near(angled.stopX * 9 - angled.stopY * 12, 0);
near(angled.radius, 2);
assert(prepareCorner(point(-10, 0), origin, point(12, 9), 2, false).radius > angled.radius);

const override = prepareCorner(point(-10, 0), { ...origin, radius: 2 }, point(0, 10), 3);
near(override.radius, 2);
const sharpCorners = [
  prepareCorner(point(-10, 0), origin, point(10, 0), 3),
  prepareCorner(point(-10, 0), origin, point(-10, 0), 3),
  prepareCorner(origin, origin, point(0, 10), 3),
  prepareCorner(point(-10, 0), { ...origin, radius: 0 }, point(0, 10), 3),
];
for (const corner of sharpCorners) {
  assert.equal(corner.radius, 0);
  assert.equal(corner.startX, 0);
  assert.equal(corner.stopY, 0);
  let called = false;
  drawPreparedCorner({ lineTo: (x, y) => { assert.equal(x, 0); assert.equal(y, 0); called = true; } }, corner);
  assert(called);
}
console.log('Mermaid replacement controls passed for RNG, cubic error bound and tangent corners.');
