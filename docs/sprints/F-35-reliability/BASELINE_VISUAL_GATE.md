# F-35 Phase 1: Two golden reference corrections

**Reviewer:** Smith · **Date:** 2026-12-03  
**Verdict: APPROVE the two reviewed reference corrections only.**

Read [baseline triage](BASELINE_TRIAGE.md) and the current fixture diff in
`app/test/goldens/timeline_strip_golden_test.dart`. Visually inspected the final
`testImage`, `masterImage` and `isolatedDiff` PNGs for both cases under
`app/test/goldens/failures/`, after the conductor confirmed final-image readiness.
Smith did not run tests or change source, fixtures, references or the live app.

| Reference under `app/test/goldens/goldens/` | Visual finding and disposition |
| --- | --- |
| `hover_card_alignment.png` | APPROVE. Actual and master retain the same blue card outer shape, position, width, event attachment and controls. Differences are concentrated in text/glyph rows and their rasterized edges; no new card clipping or geometry shift is visible. Neo's final run reports the event identity and bounded rect x=80, y=47, width=400 assertions PASS, with 10,421 differing pixels (5.21%), matching historical triage. |
| `timeline_strip_mini_widget.png` | APPROVE. Show control and mini background/extent remain in place. Differences are localized to the two countdown text areas, with an approximately one-pixel vertical text shift. Neo's final run reports show-only controls, no hover card and CountdownDisplay untilNext/38 minutes assertions PASS; 534 differing pixels (2.14%), matching historical triage. |

The final fixture explicitly uses the prior effective Material Android `Roboto`
family with Flutter's test-font rendering, fixed locale/text scale/DPR/time/theme
and per-test cleanup. This review accepts the current text-rendering baseline for
these characterized fixtures. It does **not** identify the original SDK/font
cause: original reference-generation provenance remains unknown. Test-font block
glyphs do not demonstrate real-font legibility or actual desktop accessibility.

Approval is bound to the reviewed final actual PNG SHA-256 values:

- Hover: `1cac9152fd5e97a2f6eeac09db531f97b89c4a699f65b6859807e4c0e55469c1`
- Mini: `0cd22b65c8ce3af8f44aaf3a19eed3bf5aabdaa18782a1dd4625c50913cbaf43`

Neo may replace only those two selected references with the approved actuals,
preserving product styling/behavior, semantic assertions and comparison strictness.
No directory-wide regeneration or comparator tolerance change is approved. Focused
goldens, complete tests/lint, recorded platform skips and independent phase gates
remain necessary before extraction. This visual decision is neither a full green
baseline claim nor native presentation or unattended-use acceptance. PID 237798,
local native/sleep/soak gaps and the unknown freeze trigger remain untouched.
