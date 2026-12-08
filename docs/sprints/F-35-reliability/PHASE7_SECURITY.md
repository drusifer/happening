# F-35 Phase 7 Security Gate

**Reviewer:** Switch · **Date:** 2026-12-05  
**Verdict:** No blocking findings. Recorded after [Trin QA PASS](PHASE7_QA.md), pre/post window `192 PASS`, full `712 passed / 5 skips / 0 failed` (`build/f35-phase7/post-test.out`), and `bobp make lint` PASS (`build/f35-phase7/post-lint.out`).

## Scope and Method

Bounded security review of Phase 7 Task `7.1` across `app/lib/core/window/window_service.dart`, `linux_window_service.dart`, `windows_window_service.dart`, and `macos_window_service.dart`.

Reviewed boundaries: immutability of captured inputs (`WindowExecutionInputs`), preservation of disposal/hidden-no-reservation guards during extraction, native FFI surface invariance (no new syscalls/FFI/unsafe primitives/private GTK access), and automatic Gitleaks precommit reliance per [SDLC](../../SDLC.md).

## Boundary Assessment

| Boundary | Assessment |
| --- | --- |
| Immutable input boundary (`WindowExecutionInputs`) | PASS: `@immutable class WindowExecutionInputs` (`window_service.dart#L31-L64`) captures scalar/display inputs (`fontSizePx`, `windowMode`, `dpr`, `screenWidth`, `activeDisplay`, heights, `miniWidth`) cleanly before execution without exposing mutable service state or FFI handles. |
| Hidden-no-reservation & disposal guards | PASS: `LinuxWindowService._measureCleanTopWithInputs` preserves `isDisposed` checks before continuing measurement (`linux_window_service.dart#L201`); `applyReservationWithInputs` preserves Linux undock when not shown and Windows `_appBar.dispose()` when hidden/overlay (`windows_window_service.dart#L112-L117`). |
| Native surface & dependency invariance | PASS: Zero changes to `window_adapter.dart`, C++/GTK runner/plugins, `windows_app_bar.dart`, `linux_dock_window_manager.dart`, `pubspec.yaml`, or network/auth paths. `executeNativeStep` is a pure pass-through seam (`window_service.dart#L161`). |
| Complexity, static analysis & hygiene | PASS: `bobp make lint` clean with 0 analyzer issues, 0 unused files, 122/0 formatted, and zero new complexity warnings (`git diff --check` clean). Automatic pre-commit Gitleaks remains enabled per owner instruction. |

## Findings and Next Action

No blocking findings or accepted risks in Phase 7 scope. Single-lane serialization / reentrant callback removal (Phase 8) and readback provenance / timeout quarantine (Phase 9) remain subsequent gated phases. Live process `PID 237798` and unrelated uncommitted work remain untouched.

**Next:** Morpheus performs the bounded Phase 7 lead review (`PHASE7_LEAD.md`) before Mouse closes Phase 7.

security gate (phase 7): No blocking findings

Severity: Info | Verdict: No blocking findings | Owner: Morpheus
