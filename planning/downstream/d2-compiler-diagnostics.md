# Show readable D2 compiler messages

This amends the export diagnostic handoff for [#11](https://github.com/Joncallim/mostlytext/issues/11#issuecomment-8189140571).
The [build 9 source](https://github.com/Joncallim/mostlytext/commit/c7e2e0fc679329d14e3c3d7aeb831d617a87282f)
and [first report](https://github.com/Joncallim/mostlytext/issues/11#issuecomment-8189140571)
are the baseline. Follow the existing [hardening checks](../RELEASE_HARDENING.md#12-test-evidence-and-flakiness-policy).

## Reproduction and scope

Put `Left -> Right` in a D2 fence and export PDF. D2 reserves the name
`Left`. The installed app preserved the source and counted one issue, but
the warning included a serialized array, field names and escaped quotes.
The accessibility value carried the same data. A working diagram must
continue to export with the same geometry. The valid 334-byte pagination
fixture is a separate control.

## Decision

Handle the pinned compiler's error representation once in D2Rendering.
Read only an entire known array of ranges and messages. Keep every
literal compiler message in order with its location, punctuation, Unicode
and explicit line breaks. Unknown fields, invalid entries or incomplete
reports preserve the entire original. Do not infer a failure category
from message wording. Keep existing typed runtime, timeout, size and
syntax behavior and the app's localized wrapper.

This applies to the common renderer used by Preview and export.
Leave Quick Look's native fallback, installed resources, authored text alone. No external calls
or automatic retries. Reverting restores the earlier wording only.

## Evidence required

Use the exact observed payload, a second multi-message control and
malformed inputs. Exercise a real D2 page with bad syntax followed by
a valid diagram. Recheck the visible alert and saved text in the ordinary
app, with the normal diagram timeout. Record installed and development
results separately. Preserve the original error and failed test results.
