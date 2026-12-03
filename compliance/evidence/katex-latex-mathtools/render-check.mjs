import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { createContext, runInContext } from 'node:vm';
import assert from 'node:assert/strict';

const [resourcePath, modulePath] = process.argv.slice(2);
const publisher = await import(pathToFileURL(modulePath));
const bytes = readFileSync(resourcePath);
const hash = payload => createHash('sha256').update(payload).digest('hex');
const sandbox = createContext({ console, setTimeout, clearTimeout });
const wrapperEnd = 'return RGe(yNt);})();';
const source = bytes.toString();
assert.equal(source.split(wrapperEnd).length, 2);
const exposed = source.replace(wrapperEnd, 'oJ();globalThis.reviewedKatex=AWe;' + wrapperEnd);
runInContext(exposed, sandbox, { timeout: 6000, filename: 'mermaid-probe.js' });
const distributed = sandbox.reviewedKatex;
assert.equal(distributed.version, publisher.version);

const tex = String.raw;
const mathtools = [
    'ordinarycolon', 'vcentcolon', 'dblcolon', 'coloneqq', 'Coloneqq', 'coloneq', 'Coloneq',
    'eqqcolon', 'Eqqcolon', 'eqcolon', 'Eqcolon', 'colonapprox', 'Colonapprox', 'colonsim', 'Colonsim',
];
const aliases = [
    'ratio', 'coloncolon', 'colonequals', 'coloncolonequals', 'equalscolon', 'equalscoloncolon',
    'colonminus', 'coloncolonminus', 'minuscolon', 'minuscoloncolon', 'coloncolonapprox', 'coloncolonsim',
    'simcolon', 'simcoloncolon', 'approxcolon', 'approxcoloncolon',
];
const fixtures = [
    ...[...mathtools, ...aliases].map(name => tex`x ` + '\\' + name + ' y'),
    tex`a \hspace{2em} b \hspace*{.3em} c`,
    tex`e^{a \hspace{-0.2em} b}`,
    tex`\TeX \quad \LaTeX \quad \KaTeX`,
    tex`\text{\TeX{} and \LaTeX{}}`,
    tex`\text{\lq side\rq, \aa \AA ~ words}`,
    tex`\copyright + \textregistered`,
    tex`\text{\copyright{} \textregistered{}}`,
    tex`\vdots \quad a \neq b \quad x \notin Y\quad x\ne y`,
    tex`\underbar{x} + \mathstrut + \frac{x}{y}`,
    tex`\begin{array}{l|rc} \sum_{i=1}^n i & A & B \\ E & F & G \end{array}`,
    tex`\begin{darray}{l|rc} \sum_{i=1}^n i & A & B \\ E & F & G \end{darray}`,
    tex`\begin{gathered}a+b=c \\ \sum_{n=0}^2 n\end{gathered}`,
    tex`\begin{aligned}x &= y \\ z &= w\end{aligned}`,
    tex`\begin{pmatrix*}[l] a & b \\ c & d \end{pmatrix*}`,
    tex`p∷q \quad a≔b \quad x≕y \quad f⩴g`,
];
const valid = [];
for (const expression of fixtures) {
    for (const displayMode of [false, true]) {
        for (const output of ['html', 'mathml', 'htmlAndMathml']) {
            const options = { displayMode, output, throwOnError: true, strict: 'ignore', trust: false };
            const expected = publisher.renderToString(expression, options);
            const actual = distributed.renderToString(expression, options);
            assert.equal(actual, expected, JSON.stringify([expression, options]));
            valid.push({ expression, displayMode, output, sha256: hash(actual) });
        }
    }
}
const invalid = [];
for (const expression of [tex`x \hspace{wat} y`, tex`\begin{darray}{Q} x \end{darray}`]) {
    const verdict = engine => {
        try {
            engine.renderToString(expression, { throwOnError: true, strict: 'ignore', trust: false });
        } catch (error) {
            assert.equal(error.name, 'ParseError');
            return error.message;
        }
        throw new Error('Invalid case rendered');
    };
    const message = verdict(distributed);
    assert.equal(message, verdict(publisher));
    invalid.push({ expression, message });
}
console.log(JSON.stringify({ resource_sha256: hash(bytes), module_sha256: hash(readFileSync(modulePath)),
    fixtures: fixtures.length, byte_equal_outputs: valid.length, exact_error_matches: invalid.length, readback_sha256: hash(JSON.stringify({ valid, invalid })), invalid
}, null, 2));
