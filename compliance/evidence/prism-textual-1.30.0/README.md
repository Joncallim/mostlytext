# Prism 1.30.0 in Textual

## Owner summary

Textual's syntax highlighter moves from Prism 1.29.0 to 1.30.0, which fixes
[GHSA-x7hr-w5r2-h6wg](https://github.com/advisories/GHSA-x7hr-w5r2-h6wg)
(DOM clobbering in `Prism.util.currentScript`, CVE-2024-53382). Between the two
releases only `prism-core` changed; all 57 bundled language components are
byte-identical. Highlighting output is unchanged in the comparison below.

The fork change is Textual
[`d50e97cd`](https://github.com/Joncallim/textual/commit/d50e97cdba4024f881ae7d33268ba2d16253c1ad),
a child of the previously pinned `4814b3ee`. It changes only
`Scripts/bundle-prism.sh`, its contributor note and the regenerated
`prism-bundle.js`. Textual's MIT text and every Swift source, test, font and
other resource are unchanged.

## What changed in the bundle

The 1.29.0 bundle began with cdnjs's `prism.min.js`. That file is minified by
cdnjs and cannot be reproduced from Prism's npm package, and cdnjs is not a
verifiable source for a new release. The script now downloads
`prismjs-1.30.0.tgz` from npm, checks it against the published `sha512`
integrity value pinned in the script, and builds the bundle from the
package's own minified files:

1. Textual's generated header (three lines; the first records the build date).
2. Prism's default build in its documented order: `prism-core`, `prism-markup`,
   `prism-css`, `prism-clike`, `prism-javascript` and the `file-highlight`
   plugin, each followed by a newline.
3. The same 57 language components, in the same order, each followed by a newline.
4. Textual's token-flattening helpers, unchanged.

## Files

- `audit-bundle.py`: complete-byte proof. It verifies the npm integrity and
  sha1, checks that every Prism range equals the npm file and the `v1.30.0`
  tag tree, and writes `bundle-audit.json`. It executes no downloaded code.
- `bundle-audit.json`: the receipt. All 138,222 bytes (SHA-256
  `6be22354…0e4c`) are accounted for; nothing is unaccounted.
- `compare-tokens.js` and `token-comparison.json`: the old (`22b70192…`) and
  new bundles loaded in separate empty Node.js VM contexts. `tokenizeCode`
  output is identical for all 84 registered grammar keys across 8 fixed
  samples (704 checks), and the registered grammar set is the same.

## Provenance

- npm `prismjs@1.30.0`: integrity
  `sha512-DEvV2ZF2r2/63V+tK8hQvrR2ZGn10srHbXviTlcv7Kpzw8jWiNTqbVgjO3IY8RxrrOUF8VPMQQFysYYYv0YZxw==`,
  gitHead `93cca40b364215210f23a9e35f085a682a2b8175`.
- Annotated tag `v1.30.0` (object `5d7a861f…`) points to
  `76dde18a575831c91491895193f56081ac08b0c5` ("Release 1.30.0"), a child of
  the npm gitHead that changes only `package.json` and `package-lock.json`.
  Every bundled file equals both trees.
- Prism's MIT licence is byte-identical to 1.29.0
  (`2b947f09…4d2b`); `compliance/licenses/prismjs--LICENSE.txt` is unchanged.
  Lea Verou's copyright and Textual's Guille Gonzalez MIT text are preserved.

## Reproduce

1. Check out Joncallim/textual at `d50e97cd`, download
   `https://registry.npmjs.org/prismjs/-/prismjs-1.30.0.tgz` and
   `https://registry.npmjs.org/prismjs/1.30.0`, and fetch the two Prism commits
   above from `https://github.com/PrismJS/prism`.
2. `python3 -I audit-bundle.py TEXTUAL prismjs-1.30.0.tgz METADATA.json PRISM_GIT bundle-audit.json`
3. `node compare-tokens.js OLD_BUNDLE NEW_BUNDLE TEXTUAL/Scripts/bundle-prism.sh`

## Limits

- The token comparison runs Prism in Node.js, not JavaScriptCore. Textual's own
  CI runs `CodeTokenizerTests` on macOS, and MostlyText's CI builds the app
  with the new pin.
- Pre-existing and unchanged: `prism-sparql` extends the `turtle` grammar,
  which is not bundled, so evaluation stops there and diff, git, http, regex,
  docker and nginx never register. Both bundles behave the same way.
- The 1.29.0 audit in `../prism-textual-1.29.0/` stays as history of the
  bundle it describes.
