# F-35 Phase 1 QA: deliberate baseline repair

- **Reviewer / date:** Trin, 2026-12-03.
- **Verdict: PASS** for the Phase 1 deterministic baseline repair. No blocking QA findings.
- **Scope:** Tasks 1.1–1.2; F35-01 AC3–5, architecture phase A, [baseline triage](BASELINE_TRIAGE.md), [Smith visual approval](BASELINE_VISUAL_GATE.md), and [Neo repair evidence](BASELINE_REPAIR.md).
- **Method:** Independent final diff, fixture, reference-hash and captured-log review. Reused Neo's successful current-code executions under the serial make-lane rule; Trin ran no tests/builds or native app operations.
- **Environment:** Linux; Flutter 3.50.1 stable / Dart 3.14.0, framework `ae9b586f34a8443573f82ef57c3bf914a908cbf7`, engine `4d35714800b9266b6693a58e1225ecd7e9e45ed7` as recorded by Neo. Original reference-generation provenance remains unknown.

## Acceptance evidence

| Case / criterion | Preconditions and review steps | Expected observation | Actual result / evidence | Verdict |
| --- | --- | --- | --- | --- |
| QA-1 fixture isolation; task 1.1 / AC3,5 | Inspect final `app/test/goldens/timeline_strip_golden_test.dart` diff and the pre-reference failure log. | Per-test services and explicit rendering inputs; teardown registered before assertions and available on failure; both original cases retained. | Helper creates fresh clock/settings/calendar/display/window/audio owners; teardown unmounts and disposes injected owners, restores DPR/surface; mouse removal registered before pointer use. Fixed local time, locale en_US, 12-hour time, no scaling, DPR 3, dark Material 3/Android Roboto typography, Linux strip mode, font size 15, eight-hour viewport, reserved mode/full opacity and disabled repeating animations. The pre-reference run reaches both known pixel failures without teardown/timer errors. | PASS |
| QA-2 hover semantic contract; task 1.1 / AC3 | Inspect assertions before `matchesGoldenFile`, compare existing event alignment code, read focused log. | Exactly the intended event/card, bounded established geometry, retained strict golden comparison. | Same event object and `Long Meeting` title; rect left 80 / top 47 / width 400 and right/bottom bounds asserted. Geometry follows the existing event-edge alignment contract. The description now accurately states event alignment. Focused run passes. | PASS |
| QA-3 hidden mini contract; task 1.1 / AC3 | Inspect hide/tap fixture and pre-golden assertions; read focused log. | Show-only mini controls, no hover card, one countdown until next event with 38 minutes. | Show present, hide absent, overlay absent, exactly one `CountdownDisplay`, `untilNext`, remaining 38 minutes and `38 min` text asserted. Focused run passes. | PASS |
| QA-4 narrow approved correction; task 1.2 / AC3 | Compare `git diff --name-only -- app/test/goldens`, strict comparator calls and SHA-256 against Smith's persisted approval. | Only the two selected reference PNGs change; their bytes match visual approval; no tolerance increase/test removal/product styling change. | Exactly the fixture plus two nested references changed. Both hashes below match Smith's final reviewed actuals. `matchesGoldenFile` remains in both cases. Pre-reference log reproduces historical 10,421 / 534 pixel drift. | PASS |
| QA-5 green baseline; task 1.2 / AC4 | Inspect final focused, full test and lint logs for the unchanged final fixture. | Focused and complete tests pass, legitimate skips recorded, lint passes before extraction. | Focused 2 pass / 0 fail; full 624 pass / 5 skip / 0 fail. Lint passes: analysis has no issues, unused-file check passes, formatting checks 113 files with zero changes. Two existing complexity warnings remain. | PASS |

Final fixture SHA-256: `bf1ec221fec73c59741c5a79c992ddc3daa94989ddeda5ee1ac1f8a2b1f7e439`.

| Selected reference | Current SHA-256 = Smith-approved actual |
| --- | --- |
| `app/test/goldens/goldens/hover_card_alignment.png` | `1cac9152fd5e97a2f6eeac09db531f97b89c4a699f65b6859807e4c0e55469c1` |
| `app/test/goldens/goldens/timeline_strip_mini_widget.png` | `0cd22b65c8ce3af8f44aaf3a19eed3bf5aabdaa18782a1dd4625c50913cbaf43` |

## Execution logs and platform skips

| Exact command run by Neo | Saved log | Observed result |
| --- | --- | --- |
| `bobp make test FILE=test/goldens/timeline_strip_golden_test.dart` before reference correction | `build/f35-baseline-fixtures.out` | Only the two known pixel failures: hover 10,421px / 5.21%, mini 534px / 2.14%; semantic preconditions reached/passed. |
| `bobp make test FILE=test/goldens/timeline_strip_golden_test.dart` after correction, without update flag | `build/f35-baseline-focused.out` | 2 passed, 0 failed. |
| `bobp make test` | `build/f35-baseline-tests.out` | 624 passed, 5 skipped, 0 failed; `All tests passed!` |
| `bobp make lint` | `build/f35-baseline-lint.out` | PASS; analysis 0 issues, no unused files, format 113 files / 0 changed. Existing `_buildMiniWidget` and `_buildCountdownPositioned` complexity warnings remain. |

All five skips are `OAuthRedirectHandler (macOS ASWebAuth)` tests in `app/test/features/auth/oauth_redirect_handler_test.dart`, each guarded by `skip: !_isMacOS` because `OAuthRedirectHandler.create()` selects that native authentication path only on macOS. Linux does not exercise it:

1. `start returns the reverse-client-ID custom scheme redirect` (line63).
2. `authenticate returns the parsed callback URI on success` (line73).
3. `authenticate returns null when the user cancels (AC-6)` (line81).
4. `authenticate returns null on an unrelated platform failure` (line91).
5. `cancel is a no-op that does not throw` (line96).

The saved full-suite runner interleaves test progress; the skip total comes from its final summary, while names/platform reasons are confirmed directly in the five explicit source guards. No macOS/Windows execution is claimed. No persona/skill text changed, and `trace-annotate` does not cover this Codex review; no numeric TES is asserted.

## Gate and limits

**5 acceptance checks passed; 0 failed; 0 blocked.** The deterministic green-baseline prerequisite is satisfied for this tested code. Handoff: `@Switch *sec review Phase1`, then Morpheus lead review before Mouse opens a later phase. Every later pure extraction still requires its own immediately preceding and following green baseline. The two existing complexity warnings are recorded debt in unchanged product code, not newly introduced Phase 1 findings.

Widget tests substitute native window application with a metrics notification. This gate cannot certify GTK frame delivery, physical window bounds, real-font legibility/accessibility, sleep/resume, show/hide interaction or unattended reliability. The unknown original rendering provenance and freeze trigger remain documented uncertainty; native/manual/soak acceptance remains open. Incident evidence and PID237798 are outside this review. Trin changed only this report, Trin state and protocol chat/derived chat diagram, preserving all shared work.
