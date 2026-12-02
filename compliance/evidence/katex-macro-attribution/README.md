# KaTeX macro and notation sources in Mermaid

The exact `dist/katex.mjs` member of the KaTeX 0.16.47 publisher archive
matches the Mermaid source map's `sourcesContent` at index 67. The
[receipt](receipt.json) records those hashes, the historical and currently
shipped Mermaid bundles, and the mapped source ranges.

## Braket

The retained `\bra`, `\ket`, `\braket`, `\Bra`, and `\Ket` macro
expansions match Donald Arseneau's `braket.sty` dated 12 September 2006
character for character. All five name/expansion pairs are present in the
emitted bundle. The mapping reaches 20 positions in those five definitions.
The [CTAN package](https://ctan.org/pkg/braket) identifies the public-domain
status. The [distributed credit](../../licenses/katex-braket--PUBLIC-DOMAIN.txt)
preserves the exact source permission statement, author and source reference.

The neighboring helper and its registered macros have 173 mapped positions
together. The helper implements the referenced typesetting behavior with
KaTeX's token context, grouping and lookahead. The supplier's `braket.sty`
implements that behavior with TeX definitions and active characters. The scoped
record credits the five identical expansions and retains KaTeX's licence for
its JavaScript.

## Other references checked in the same pass

- The [Statmath source](https://github.com/ankargren/statmath/blob/4c7f2285092cc12bbae08731d84a179da9effdd7/statmath.sty)
  defines `\argmin`, `\argmax` and `\plim` with `\DeclareMathOperator`.
  The 12 mapped KaTeX positions share their notation labels and thin
  spacing. KaTeX uses its own operator construction and limit handling.
- The KaTeX source cites Unicode's Mathematical Alphanumeric Symbols chart
  above 39 mapped positions. Its two tables choose KaTeX's own CSS and font
  classes for the standardized character groups. Some groups explicitly
  receive no KaTeX font. The original chart stays an upstream reference.

Mermaid carries KaTeX's licence alongside this scoped source credit.
