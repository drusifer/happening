# F35-01 baseline repair

- Author: Neo, 2026-12-03.
- Status: implementation/self-validation complete; independent Phase 1 gates pending.
- Scope: `app/test/goldens/timeline_strip_golden_test.dart` and its two selected
  references under `app/test/goldens/goldens/`; no product source changes.

## Diagnosis and fixture changes

The prior tests shared settings/calendar/clock fixtures, checked pixels without
semantic preconditions, and performed explicit cleanup after the golden assertion.
The revised tests construct their own services and register teardown before
pumping/assertions. Teardown removes the pointer, unmounts the strip, disposes
injected service owners, and restores surface/DPR even when the golden fails.

The fixture fixes local time at 2026-02-27 10:00, English US locale, 12-hour time,
unscaled text, dark Material 3 with Android typography and its default Roboto
family, Linux strip behavior, 15px application font size, an eight-hour timeline,
full idle opacity, reserved mode and disabled repeating animations. Flutter test
substitutes its Ahem block font; no real application font is loaded. Logical
surfaces remain 800×250 and 250×100, with explicit DPR 3. These inputs retain the
previous effective rendering.

The hover test now proves that the selected event object/title is present and
that its card starts at (80,47), is 400px wide, and fits within the surface. This
uses the existing event-edge alignment contract: the four-hour event occupies
400px of an eight-hour viewport and starts 200px before the x=280 now line. The
test description now reflects event alignment instead of claiming mouse-relative
movement that the old single snapshot never demonstrated.

The mini test proves show control present, hide control absent, hover overlay
absent, and exactly one `CountdownDisplay` with 38 minutes remaining in
`untilNext` mode and the text `38 min`.

## Execution evidence and remaining difference

`bobp make test FILE=test/goldens/timeline_strip_golden_test.dart` after fixture
changes reaches both golden comparisons: all new semantic/geometry preconditions
pass, and no teardown or pending-timer failure is reported. The two pixel failures
are exactly the saved historical counts:

| Image | Current difference from checked reference | Inspected appearance |
| --- | --- | --- |
| Hover | 10,421px / 5.21% | Same event/card geometry; localized text metrics/rasterization drift. |
| Mini | 534px / 2.14% | Same mini state/control/background; countdown text differs by approximately one vertical pixel. |

Log: `build/f35-baseline-fixtures.out`. Inspected actual/master/diff images:

- `app/test/goldens/failures/hover_card_alignment_testImage.png`
- `app/test/goldens/failures/hover_card_alignment_masterImage.png`
- `app/test/goldens/failures/hover_card_alignment_isolatedDiff.png`
- `app/test/goldens/failures/timeline_strip_mini_widget_testImage.png`
- `app/test/goldens/failures/timeline_strip_mini_widget_masterImage.png`
- `app/test/goldens/failures/timeline_strip_mini_widget_isolatedDiff.png`

One preliminary fixture run explicitly assigned Ahem as the theme family and
changed the diff counts (hover 13,543px, mini 350px). That input was corrected to
the original Roboto family before final review; the restored exact historical
counts are evidence that the fixture repair preserves the previous appearance.
This is a deliberate investigation of the same known drift, not repeated repair
attempts or a claim that the reference provenance is known.

Toolchain read from `/var/home/drusifer/flutter/bin/cache/flutter.version.json`:
Flutter 3.50.1 stable, Dart 3.14.0, framework
`ae9b586f34a8443573f82ef57c3bf914a908cbf7`, engine
`4d35714800b9266b6693a58e1225ecd7e9e45ed7`. Original reference-generation
SDK/font provenance remains unproven. No comparator tolerance was changed.

## Approved references and final verification

Smith's [visual gate](BASELINE_VISUAL_GATE.md) explicitly approved only these two
reference corrections after inspecting the final actual/master/diff images.
The conductor authorized this correction; each generated reference must match
the corresponding SHA-256 approved there. A preliminary lint run passed analysis
and metrics but identified only this edited test's formatting; `bobp make format`
then changed that file alone.

Only the two selected references were regenerated using the focused test file:
`bobp make test FILE=test/goldens/timeline_strip_golden_test.dart ARGS=--update-goldens`.
Both generated PNGs were inspected again and exactly match Smith's approved
actual-image SHA-256 values:

- Hover: `1cac9152fd5e97a2f6eeac09db531f97b89c4a699f65b6859807e4c0e55469c1`
- Mini: `0cd22b65c8ce3af8f44aaf3a19eed3bf5aabdaa18782a1dd4625c50913cbaf43`

| Final command | Result | Saved log |
| --- | --- | --- |
| Focused `bobp make test FILE=test/goldens/timeline_strip_golden_test.dart` without update flag | 2 passed, 0 failed | `build/f35-baseline-focused.out` |
| `bobp make test` | 624 passed, 5 skipped, 0 failed | `build/f35-baseline-tests.out` |
| `bobp make lint` | PASS: analysis, metrics and formatting (113 files, zero format changes); existing complexity warnings remain | `build/f35-baseline-lint.out` |

The five skips are existing `app/test/features/auth/oauth_redirect_handler_test.dart`
macOS `ASWebAuthenticationSession` cases, gated by `skip: !_isMacOS` on this Linux
host: start redirect scheme, successful callback, cancellation, unrelated platform
failure, and no-op cancel. No new skip was introduced. Whitespace diff checks pass.
The generated-reference run is saved in `build/f35-baseline-reference-update.out`;
the initial lint/format diagnosis is in `build/f35-baseline-lint-initial.out`.

No application source, dependency, comparator tolerance or other reference was
changed. Trin verification, Switch scoped security review and Morpheus Phase 1
approval remain separate gates. A green Dart baseline does not verify native GTK
presentation, sleep/wake, other host platforms or unattended reliability.
Existing diagnostics and live PID237798 remain untouched.
