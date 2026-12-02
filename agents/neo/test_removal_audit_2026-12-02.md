# Test removal audit — 2026-12-02

Scope: all 45 `app/test/**/*_test.dart` files scanned for duplicate bodies,
empty/skipped tests and overlap; candidate bodies, fixtures and replacement
assertions inspected. Static scan found 626 test declarations (loops generate
additional cases). The user approved all ten removals and commit/push after
reviewing the recommendations. All ten have now been removed.

## Recommended removals

| Candidate | Remove | Coverage retained |
| --- | ---: | --- |
| `app/test/core/window/strip_controller_test.dart:232` and `:247` | 2 tests | Exact copies of the test at line 217, including hide, collapse/expand/hover ignored, and show returning to collapsed. Keep the first copy. |
| Six overlapping cases in `app/test/app_test.dart:64` through `:131` | 6 tests | `features/timeline/timeline_focus_controller_test.dart` covers mode delegation, send, restore, auto-restore, timer reset and notifier values with equivalent fake-service expectations. Keep the dedicated controller suite. |
| `app/test/core/window/window_service_display_change_repro_test.dart` | 1 test / file | `window_service_display_loop_test.dart:264` uses LinuxWindowService, changes the probe without firing events, invokes didChangeMetrics, and asserts both a fresh read and width 1280. The separate repro repeats that scenario with much more setup. |

Optional tenth removal: `app/test/app_test.dart:54` verifies `initialize()` is
a no-op and the controller starts in its default state. The implementation is
an empty method; the dedicated suite checks the initial state at line 54.
Removing the whole misleadingly named `app_test.dart` would remove seven
tests overall, including this one, and its duplicated fixtures. There is no
app-widget smoke test in that file to preserve.

## Keep

- The two failing goldens in `goldens/timeline_strip_golden_test.dart`: widget
  behavior tests cover hover bounds and mini-widget interaction, but do not
  replace pixel/layout checks. Repair or deliberately update their baselines
  in separate work after inspecting the image differences. Prior QA reproduced
  these failures on HEAD.
- The five macOS-only redirect-handler tests: skipped on Linux intentionally;
  they test platform-specific behavior and belong in macOS runs.
- Similar resize-strategy tests: identical bodies instantiate different
  platform strategy classes via their group fixtures; deleting those loses
  platform coverage.
- New measurement safeguard tests: the agreement check, superseding target,
  disposal and failure recovery exercise distinct behavior, including transient
  reads and reservation restoration. Controller and widget refresh tests cover
  different boundaries from the platform service tests.

Applied: removed all ten tests, including the no-op test and the entire
`app_test.dart`. Visual and platform coverage retained. Validation results
for the display-change additions are recorded in `agents/neo/state.md`.
