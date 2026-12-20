'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

require('./test-katex.cjs');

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

const intersectRectangle = load('rectangle.js', 'intersectRectangle');
const rectangle = { x: 3, y: 9, width: 8, height: 6 };
const verticalSegment = { ...rectangle, width: 0 };
for (const [box, sample, allowCenter, expected] of [
  [rectangle, point(27, 27), true, point(7, 12)],
  [rectangle, point(-1, -15), false, point(2.5, 6)],
  [rectangle, point(3, 9), true, point(7, 9)],
  [verticalSegment, point(3, 0), true, point(3, 9)],
  [verticalSegment, point(3, 0), false, point(3, 6)],
]) {
  const hit = intersectRectangle(box, sample, allowCenter);
  near(hit.x, expected.x);
  near(hit.y, expected.y);
}
for (const sample of [point(3, 9), point(NaN, 9)]) {
  assert.throws(() => intersectRectangle(rectangle, sample, false), /Not possible to find intersection/);
}

const naturalControlPoints = load('natural-spline.js', 'naturalControlPoints');
const [peakStarts, peakEnds] = naturalControlPoints([0, 1, 0]);
assert.deepEqual(Array.from(peakStarts), [0.5, 1]);
assert.deepEqual(Array.from(peakEnds), [1, 0.5]);
for (const knots of [[5, 8, 8, -3, 12], [4, 4, 4, 4], [1, 2, 3, 4, 5]]) {
  const [first, second] = naturalControlPoints(knots);
  const startCurvature = index => knots[index] - 2 * first[index] + second[index];
  const endCurvature = index => knots[index + 1] - 2 * second[index] + first[index];
  near(startCurvature(0), 0);
  near(endCurvature(knots.length - 2), 0);
  for (let knot = 1; knot < knots.length - 1; knot++) {
    near(knots[knot] - second[knot - 1], first[knot] - knots[knot]);
    near(endCurvature(knot - 1), startCurvature(knot));
  }
}

const wrapVennLabels = load('venn-wrap.js', 'wrapVennLabels');
for (const [radius, label, expected] of [
  [8, 'one two three', ['one two', 'three']],
  [0, ' one   two  ', [' one two']],
  [1, '', ['']],
  [1, '<long-word>', ['<long-word>']],
]) {
  const text = {
    children: [], namespaceURI: 'http://www.w3.org/2000/svg',
    ownerDocument: {
      createElementNS(namespace, name) {
        assert.equal(namespace, text.namespaceURI);
        assert.equal(name, 'tspan');
        return {
          attributes: {},
          setAttribute(key, value) { this.attributes[key] = value; },
          getComputedTextLength() { return this.textContent.length; },
        };
      },
    },
    getAttribute(name) { return name === 'x' ? '7' : '9'; },
    replaceChildren(span) { this.children = [span]; },
    append(span) { this.children.push(span); },
  };
  wrapVennLabels({ A: { radius } }, () => label).call(text, { sets: ['A'] });
  assert.deepEqual(text.children.map(span => span.textContent), expected);
  for (const [index, span] of text.children.entries()) {
    assert.equal(span.attributes.x, '7');
    assert.equal(span.attributes.y, '9');
    near(parseFloat(span.attributes.dy), 0.35 + (index - (expected.length - 1) / 2) * 1.1);
  }
}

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
const uniqueSections = load('gantt.js', 'uniqueGanttSections');
for (const [labels, expected] of [
  [[], []],
  [['Build', 'Ship', 'Build', 'Review', 'Ship'], ['Build', 'Ship', 'Review']],
  [['', '0', 'constructor', 'constructor', ''], ['', '0', 'constructor']],
  [['β', 'β', '0', 'Beta', 'beta'], ['β', '0', 'Beta', 'beta']],
  [['__proto__', 'Build', '__proto__', 'Build'], ['__proto__', 'Build', '__proto__']],
]) {
  assert.deepEqual(uniqueSections(labels), expected);
}

const hslRgbChannels = load('hsl.js', 'hslRgbChannels');
for (const [hue, saturation, lightness, expected] of [
  [0, 1, 0.5, [255, 0, 0]],
  [1 / 12, 1, 0.5, [255, 128, 0]],
  [1 / 6, 1, 0.5, [255, 255, 0]],
  [1 / 3, 1, 0.5, [0, 255, 0]],
  [1 / 2, 1, 0.5, [0, 255, 255]],
  [2 / 3, 1, 0.5, [0, 0, 255]],
  [5 / 6, 1, 0.5, [255, 0, 255]],
  [1, 1, 0.5, [255, 0, 0]],
  [1 / 3, 0, 0.5, [128, 128, 128]],
  [1 / 3, 1, 0, [0, 0, 0]],
  [1 / 3, 1, 1, [255, 255, 255]],
  [Number.NaN, 0.5, 0.75, [159, 159, 159]],
]) {
  assert.deepEqual(Array.from(hslRgbChannels(hue, saturation, lightness)), expected);
}

const khromaSource = fs.readFileSync(path.join(__dirname, 'khroma-channel.js'), 'utf8');
const khroma = vm.runInNewContext('({' + khromaSource + '})', { s: fn => fn }, { timeout: 1000 });
for (const [hue, expected] of [
  [0, [255, 0, 0]],
  [30, [255, 127.5, 0]],
  [60, [255, 255, 0]],
  [120, [0, 255, 0]],
  [180, [0, 255, 255]],
  [240, [0, 0, 255]],
  [300, [255, 0, 255]],
  [-60, [255, 0, 255]],
  [360, [255, 0, 0]],
]) {
  for (const [index, channel] of ['r', 'g', 'b'].entries()) {
    near(khroma.hsl2rgb({ h: hue, s: 100, l: 50 }, channel), expected[index]);
  }
}
for (const channel of ['r', 'g', 'b']) {
  near(khroma.hsl2rgb({ h: 40, s: 0, l: 50 }, channel), 127.5);
  near(khroma.hsl2rgb({ h: NaN, s: 40, l: 50 }, channel), 76.5);
}
assert.equal(khroma.hsl2rgb({ h: 0, s: 100, l: 50 }, 'invalid'), undefined);
for (const [rgb, hsl] of [
  [[255, 0, 0], [0, 100, 50]],
  [[255, 255, 0], [60, 100, 50]],
  [[0, 255, 255], [180, 100, 50]],
  [[0, 0, 255], [240, 100, 50]],
  [[255, 0, 255], [300, 100, 50]],
  [[127.5, 127.5, 127.5], [0, 0, 50]],
  [[255, 255, 255], [0, 0, 100]],
  [[30, 50, 55], [192, 100 * 25 / 85, 100 * 42.5 / 255]],
]) {
  const [r, g, b] = rgb;
  for (const [index, channel] of ['h', 's', 'l'].entries()) {
    near(khroma.rgb2hsl({ r, g, b }, channel), hsl[index]);
  }
}


for (const rgb of [
  { r: 255, g: 254.99999999999997, b: 255 },
  { r: 255, g: 254.999999999999, b: 255 },
  { r: 1e-15, g: 0, b: 0 },
]) {
  // Each color touches a gamut boundary. Its saturation stays at 100%.
  near(khroma.rgb2hsl(rgb, 's'), 100);
}


const twoNearWhiteChannels = { r: 254.99999999999997, g: 254.99999999999994, b: 254.99999999999997 };
near(khroma.rgb2hsl(twoNearWhiteChannels, 's'), 50);

const YAMLException = load('yaml-error.js', 'YAMLException', {
  Error,
  formatError: (error, compact) => {
    const reason = error.reason || '(unknown reason)';
    return error.mark && !compact ? `${reason}\n${error.mark.snippet}` : reason;
  },
});
const mark = { snippet: '1 | title: [one, two' };
const yamlError = new YAMLException('unexpected end of stream', mark);
assert(yamlError instanceof Error);
assert.equal(yamlError.constructor, YAMLException);
assert.equal(YAMLException.length, 2);
assert.equal(yamlError.name, 'YAMLException');
assert.equal(yamlError.reason, 'unexpected end of stream');
assert.equal(yamlError.mark, mark);
assert.equal(yamlError.message, `unexpected end of stream\n${mark.snippet}`);
assert(Object.keys(yamlError).includes('message'));
assert.equal(yamlError.toString(), `YAMLException: unexpected end of stream\n${mark.snippet}`);
assert.equal(yamlError.toString(true), 'YAMLException: unexpected end of stream');
assert(yamlError.stack.startsWith(yamlError.toString()));
assert.equal(new YAMLException().message, '(unknown reason)');
class NestedYAMLException extends YAMLException {}
assert(new NestedYAMLException('nested') instanceof NestedYAMLException);

const entityWrites = [];
let decoderCreations = 0;
const decodeEntities = load('entity-decode.js', 'decodeEntities', {
  entityTextDecoder: undefined,
  document: {
    createElement(name) {
      assert.equal(name, 'textarea');
      decoderCreations++;
      return {
        set innerHTML(text) { entityWrites.push(text); },
        get textContent() {
          const encoded = entityWrites.at(-1);
          return encoded.replace(/&(?:lt|#13|percnt);/g,
            (entity) => ({ '&lt;': '<', '&#13;': '\r', '&percnt;': '%' })[entity]);
        },
      };
    },
  },
});
assert.equal(decodeEntities('<b>\r\n\u0000'), '<b>\r\n\u0000');
assert.equal(decoderCreations, 0);
assert.equal(decodeEntities('&percnt;41\u0000</textarea>\r\n&percnt;'), '%41\u0000</textarea>\r\n%');
assert.deepEqual(entityWrites, ['&percnt;41', '&lt;/textarea>&#13;\n&percnt;']);
assert.equal(decoderCreations, 1);

// js-yaml 4.3.3 merge budget, bounded keys and omap duplicate checks.
class LoaderFailure extends Error {}
const loaderHelpers = {
  throwError(state, message) { throw new LoaderFailure(message); },
  common: { isObject: value => value !== null && typeof value === 'object' },
  _hasOwnProperty: Object.prototype.hasOwnProperty,
  _class: value => Object.prototype.toString.call(value),
  setProperty(object, key, value) { object[key] = value; },
};
const yamlLoader = load('yaml-merge-keys.js', '({ normalizeKey, storeMappingPair, mergeMappings })', loaderHelpers);
const yamlState = (budget = -1) => ({ json: false, maxTotalMergeKeys: budget, totalMergeKeys: 0, line: 0, lineStart: 0, position: 0 });
const yamlFails = (run, message) => assert.throws(run, error => error instanceof LoaderFailure && error.message.startsWith(message));
assert.equal(yamlLoader.normalizeKey(['a', null, { b: 1 }, 2]), 'a,,[object Object],2');
assert.equal(yamlLoader.normalizeKey(Array.from({ length: 40 }, (_, i) => 'k' + i)),
  Array.from({ length: 20 }, (_, i) => 'k' + i).join(',') + '...');
assert.equal(yamlLoader.normalizeKey(['z'.repeat(400)]), 'z'.repeat(256) + '...');
assert.equal(yamlLoader.normalizeKey([[1]]), null);
assert.equal(yamlLoader.normalizeKey(new Uint8Array([1])), null);
assert.equal(yamlLoader.normalizeKey({ toString() { throw new Error('called'); } }), '[object Object]');
yamlFails(() => yamlLoader.storeMappingPair(yamlState(), null, {}, null, [[1]], 'v'), 'nested arrays are not supported inside keys');
yamlFails(() => yamlLoader.storeMappingPair(yamlState(), null, {}, null, new Uint8Array([1]), 'v'), 'binary keys are not supported');
const merged = yamlLoader.storeMappingPair(yamlState(), { y: 3 }, {}, 'tag:yaml.org,2002:merge', null, [{ x: 1, y: 2 }]);
assert.deepEqual(merged, { y: 3, x: 1 });
yamlFails(() => yamlLoader.storeMappingPair(yamlState(), null, {}, 'tag:yaml.org,2002:merge', null,
  Array.from({ length: 101 }, () => ({}))), 'abnormal merge sequence size');
const emptyBudget = yamlState(5);
yamlFails(() => { for (let i = 0; i < 6; i++) yamlLoader.mergeMappings(emptyBudget, {}, {}, {}); },
  'merge keys exceeded maxTotalMergeKeys (5)');
yamlFails(() => yamlLoader.storeMappingPair(yamlState(), { a: 1 }, {}, null, 'a', 2), 'duplicated mapping key');

const resolveYamlOmap = load('yaml-omap.js', 'resolveYamlOmap', {
  _hasOwnProperty: Object.prototype.hasOwnProperty,
  _toString: Object.prototype.toString,
});
assert.equal(resolveYamlOmap(null), true);
assert.equal(resolveYamlOmap([{ a: 1 }, { b: 2 }]), true);
assert.equal(resolveYamlOmap([{ a: 1 }, { a: 2 }]), false);
assert.equal(resolveYamlOmap([{ __proto__: null, toString: 1 }, { __proto__: null, hasOwnProperty: 2 }]), true);
assert.equal(resolveYamlOmap([{ a: 1, b: 2 }]), false);
assert.equal(resolveYamlOmap([{}]), false);
const largeOmap = Array.from({ length: 50000 }, (_, i) => ({ ['k' + i]: i }));
const omapStart = process.hrtime.bigint();
assert.equal(resolveYamlOmap(largeOmap), true);
assert(process.hrtime.bigint() - omapStart < 500000000n, 'omap duplicate check should stay linear');

console.log('Mermaid replacement controls passed for RNG, curve bounds, tangent corners, rectangle intersections, natural splines, Venn labels, Gantt, color channels, YAML errors, YAML merge and key limits, YAML ordered maps, and entity decoding.');
