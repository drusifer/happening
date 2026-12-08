# F-35 Phase 9 Security Gate

**Reviewer:** Switch · **Date:** 2026-12-05  
**Verdict:** No blocking findings. Recorded after [Trin QA PASS](PHASE9_QA.md), focused window `208 PASS / 0 FAIL` (`build/f35-phase9/post-window.out`), full `730 PASS / 5 macOS OAuth skips / 0 FAIL` (`build/f35-phase9/full-test.out`), and `bobp make lint` exit `0` (`build/f35-phase9/lint.out`).

## Scope and Method

Bounded security review of Phase 9 Task `9.1` across [window_adapter.dart](../../../app/lib/core/window/window_adapter.dart), [window_result.dart](../../../app/lib/core/window/window_result.dart), [window_intent.dart](../../../app/lib/core/window/window_intent.dart), [presentation_state.dart](../../../app/lib/core/window/presentation_state.dart), [window_service.dart](../../../app/lib/core/window/window_service.dart), [strip_controller.dart](../../../app/lib/core/window/strip_controller.dart), platform subclasses (`linux_`, `windows_`, `macos_window_service.dart`), and tests.

Reviewed boundaries: fail-closed provenance classification, stale surface/generation rejection, bounded timeout quarantine against resource/retry-storm exhaustion, disposal safety under hung native futures, non-blocking clock behavior, and absence of native FFI/secrets/workflow regressions per [SDLC](../../SDLC.md).

## Boundary Assessment

| Boundary | Assessment |
| --- | --- |
| Fail-closed provenance & anti-spoof presentation status | PASS: Cached/invisible `NativeWindowAdapter` reads downgrade to `adapterReported`; missing handles return `missing`; thrown plugin errors fail closed as `unavailable`. `buildPresentationEvidence` refuses to count advancing `dartFrameCount` as native frame progress — presentation stays `unknown` or `degraded` unless verified native clock/telemetry advances (`window_adapter.dart`, `window_result.dart#L95-L129`). |
| Surface & generation fencing | PASS: `WindowService._observeOutcome` passes active transition `generation` and expected `surfaceId` (`Window.id`), rejecting swapped native surfaces (`stale_surface`) and stale generation readbacks (`stale_generation`) and triggering `_needsFreshBaseline` (`window_service.dart#L1240-L1255`). |
| Timeout quarantine & retry-storm prevention | PASS: `5s` command and `15s` execution budgets use monotonic `elapsed` (`Stopwatch`) independent of wall-clock jumps. Hung raw futures set `_quarantined` and increment `_hungRawCount` so follow-on requests fail fast with `WindowOutcome.unavailable` (`lane_quarantined`) while retaining latest `currentIntent` without spawning uncancelled native threads. Late completion clears quarantine safely and forces a fresh baseline read (`window_service.dart#L406-L525`, `#L970-L995`). |
| Disposal, secrets & lint hygiene | PASS: `dispose()` cancels all `_activeTimers` and resolves `_disposeWaiters` immediately without dereferencing hung raw futures. Zero secrets, tokens, network endpoints, private GTK offsets/thaw hacks, `pubspec.yaml`, or C++ runner changes included. `bobp make lint` clean (0 analyzer issues, 0 unused files, `125/0` formatted, 0 new metrics warnings). Automatic pre-commit Gitleaks remains relied upon per SDLC. |

## Findings and Next Action

No blocking findings in Phase 9 scope. Native C++ runner/X11/GTK presentation telemetry remains deferred to Phase 10–11 evidence planning and disposable spike characterization as specified in `task.md`. Live process `PID 237798` and unrelated uncommitted work remain untouched.

**Next:** Morpheus performs the bounded Phase 9 lead review (`PHASE9_LEAD.md`) before Mouse closes Phase 9.

security gate (phase 9): No blocking findings

Severity: Info | Verdict: No blocking findings | Owner: Morpheus
