# Finding: Two existing timeline golden failures

- **Type:** Research / baseline triage
- **Date / author:** 2026-12-03 / Trin
- **Status:** Follow-up needed; extraction gate remains closed
- **Related work:** F35-01; [SDLC §5](../../SDLC.md#5-quality-gates-and-known-baseline)

## Question and Context

Can the two existing failures be repaired without concealing a behavioral regression? The hypothesis was stale visual expectations or fixture/rendering drift rather than the native freeze. This investigation reads saved output, source and PNGs only; it does not repair references, rerun tests, or touch the running app.

## Method and Evidence

Sources: `build/freeze-diagnostics-tests.out` (2026-12-03 11:06 run), `app/test/goldens/timeline_strip_golden_test.dart`, checked references under `app/test/goldens/goldens/`, and saved `app/test/goldens/failures/`. Actual and master images were visually inspected; PNG pixels were also decoded read-only to measure differences. Both captured masters exactly match the checked nested references, including file hashes. The additional parent-directory `hover_card_alignment.png` has a different hash and is not the reference selected by these tests.

The saved suite reports **622 passing, 5 skipped, 2 failed**. This is historical evidence, not a new test execution. Current SDK cache identifies Flutter 3.50.1, Dart 3.14.0, engine `4d35714800b9266b6693a58e1225ecd7e9e45ed7`; the log records the SDK path but does not print its version. Original reference-generation SDK/font provenance is absent.

| Case | Expected behavior and observed difference | Assessment |
|---|---|---|
| S4-31 hover-card / BUG-13 | Mouse at (140,10), 800×250 surface, active four-hour event: show its detail card at the intended location. Saved images both show the card at the same apparent outer position/size. Exactly 10,421 differing pixels (5.21%), bounds x28–799/y1–112; none below y124. Visible differences include text rows: the first bright card-title row moves y28→27. | Geometry/state corruption is not demonstrated. Glyph-heavy differences suggest text metrics/rasterization drift; exact cause remains unproven. The snapshot alone does not establish the named “follows mouse X” behavior. |
| F-31 hidden mini | Hide at 250×100: retain compact show control and upcoming countdown (38 min). Both images show the mini widget. Exactly 534 differing pixels (2.14%), confined to x49–187/y15–40 around countdown text; arrow and surrounding background are unchanged. Main bright text rows shift approximately y17–39→16–38. | This failure is localized to text rendering, not the strip selecting full versus mini state. Original rendering provenance is still required to distinguish stale expectation from changed text layout. |

Fixtures already fix time (local 2026-02-27 10:00), disable repeating animations and settle transitions. They inherit `ThemeData` defaults and default settings, do not load an explicit font, and share clock/settings/calendar fixtures. Both images show test-font block glyphs. Neither test asserts semantic state/geometry before its golden. Surface reset and pointer cleanup occur after the assertion, so a failed expectation bypasses those explicit cleanup statements. The painter-only `golden_helper.dart` is not used here.

## Alternatives

| Approach | Benefit | Cost / limitation |
|---|---|---|
| Stabilize and characterize fixtures, then review only these two references | Smallest recommended baseline repair; preserves both visual tests and makes their intended state observable | If differences remain, requires an explicit decision that current text layout is intended and a reviewed reference update with SDK provenance |
| Reproduce original reference environment and repair an unintended text-layout change | Preserves the former pixel contract if it is authoritative | Original environment is unknown; restoring old fonts/metrics without evidence could encode an obsolete expectation |

## Conclusion and Follow-up

**Triage is complete; root cause and baseline repair are not.** The evidence supports a narrow text-rendering investigation, not deleting tests, increasing comparator tolerance, or regenerating the entire golden directory.

Neo's baseline task, before extraction:

1. Make fixture inputs explicit and per-test; register cleanup before assertions. Record SDK, pixel ratio, locale, theme and font used. Preserve the fixed-time/animation controls; do not change product styling merely to match pixels.
2. Add preconditions to the existing goldens: hover card present, event identity and bounded expected geometry; mini has show control, no hide control and a `CountdownDisplay` with remaining 38 minutes. Retain existing separate hover and hide/show behavioral tests. If adding a second mouse position, derive expected alignment from the documented positioning contract rather than inventing one.
3. After fixture changes, run `bobp make test FILE=test/goldens/timeline_strip_golden_test.dart`. Review any remaining actual/master differences. If current intended geometry/content is confirmed and only the approved rendering baseline differs, regenerate **this test file's two references only**, record why, and review both PNG changes. Otherwise fix the unintended layout instead. No reference change is pre-approved by this triage.
4. Then obtain passing focused goldens, complete `bobp make test` and `bobp make lint`; record platform/reason for all skips. Unresolved failures block structural extraction. Do not infer macOS/Windows golden health from a Linux pass.

These tests fake `WindowService.applyState` by sending a metrics notification. They cannot verify GTK frame delivery, physical window bounds, sleep/resume, or clicks reaching a native window. Intended hidden mini state and a stale full-width native surface require distinct assertions and local native evidence. Native reliability acceptance remains open even after a green baseline; recovered PID 237798 must remain untouched by this task.

**Temporary code:** None. No app, test, reference, runtime or deployment changes were made by this investigation.
