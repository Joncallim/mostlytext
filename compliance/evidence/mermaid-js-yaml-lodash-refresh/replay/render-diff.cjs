// Render the same Mermaid sources with two bundles in jsdom (stubbed text metrics) and compare SVG output.
const fs = require('fs');
const { JSDOM } = require(process.env.JSDOM_PATH || 'jsdom');
async function renderAll(bundlePath, sources) {
  const dom = new JSDOM('<!doctype html><body></body>', { runScripts: 'dangerously', pretendToBeVisual: true });
  const w = dom.window;
  // Exercise Mermaid's MathML path in jsdom. This compares generated markup,
  // not native browser layout. The pie renderer also needs structuredClone.
  w.MathMLElement ??= w.Element;
  w.structuredClone ??= structuredClone;
  w.SVGElement.prototype.getBBox = function () { const t = (this.textContent || '').length; return { x: 0, y: 0, width: 8 * t + 10, height: 16 }; };
  w.SVGElement.prototype.getComputedTextLength = function () { return 8 * (this.textContent || '').length; };
  w.TextEncoder = TextEncoder; w.TextDecoder = TextDecoder;
  const s = w.document.createElement('script'); s.textContent = fs.readFileSync(bundlePath, 'utf8'); w.document.body.appendChild(s);
  const m = w.mermaid; m.initialize({ startOnLoad: false, deterministicIds: true, securityLevel: 'strict' });
  const out = [];
  for (const [i, src] of sources.entries()) {
    const { svg } = await m.render('d' + i, src);
    if (!svg.includes('<svg') || (src.includes('$$') && !svg.includes('<math '))) {
      throw new Error('Missing diagram or math output in case ' + i);
    }
    out.push(svg);
  }
  w.close();
  return out;
}
(async () => {
  const [a, b] = process.argv.slice(2);
  const sources = [
    '---\ntitle: Front matter\nconfig:\n  theme: forest\n  flowchart:\n    curve: linear\n---\nflowchart TD\n  A[Start] --> B{Choice}\n  B -->|yes| C[Done]\n  B -->|no| D[Again]',
    'sequenceDiagram\n  Alice->>Bob: Hello\n  Bob-->>Alice: Hi',
    'flowchart LR\n  A@{ shape: rounded, label: "Meta node" } --> B',
    'pie title Pets\n  "Dogs" : 3\n  "Cats" : 2',
    'stateDiagram-v2\n  [*] --> Still\n  Still --> Moving\n  Moving --> [*]',
    'flowchart TD\n  A["$$x^2$$"] --> B',
    'sequenceDiagram\n  Alice->>Bob: $$x^2$$',
  ];
  const [x, y] = [await renderAll(a, sources), await renderAll(b, sources)];
  let diff = 0;
  x.forEach((svg, i) => {
    const same = svg === y[i];
    if (!same) diff++;
    console.log((same ? 'identical ' : 'DIFFERENT ') + i + ' ' + Buffer.byteLength(svg) + ' bytes');
  });
  process.exit(diff ? 1 : 0);
})();
