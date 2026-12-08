# F-35 Phase 11 QA Gate: Reviewed Local Native Experiment

- **Reviewer / date:** Trin, 2026-12-05.
- **Verdict: PASS** — [NATIVE_FINDING.md](NATIVE_FINDING.md) completes `Task 11.1` / `F35-06 AC1–2,5` (`UAT-F35-01..03`) using isolated headless `mutter` Xwayland runs (`HOME` + `DISPLAY=:2` isolated), clean release builds (`build-linux.out`, `build-linux-clean.out`), deterministic native-stall verification (`stall-probe.out`: **10 PASS / 0 FAIL**), and verified reversion of the temporary `Arm B` toggle.

## Executed Checks & Evidence Audit

| Check | Evidence & Result | Verdict |
| --- | --- | --- |
| Clean baseline release build (`bobp make build-linux`) | `build/f35-phase11/build-linux.out` (`exit 0`, built `app/build/linux/x64/release/bundle/happening`) + post-revert `build/f35-phase11/build-linux-clean.out` (`exit 0`). | PASS |
| `UAT-F35-01` incident preservation | `build/frozen-*` intact; `/home/drusifer/.config/happening/` untouched (`Dec 4 13:47` / `Dec 2 11:08`); zero signals sent to `PID 237798`. | PASS |
| `UAT-F35-02` isolated `frame_sync` A/B (`66s` each) | Symmetric headless `1920x1080` runs (`build/f35-phase11/arm{A,B}/`): Arm A `frames 61->91`, `draws 59->89`, `3.2% CPU`, `_NET_WORKAREA 0,55,1920,1025`; Arm B explicit marker logged, `frames 31->62`, `draws 31->62`, `3.0% CPU`, `DOCK`, `_NET_WM_STRUT_PARTIAL = 0,0,55,0,0,0,0,0,0,1918,0,0`. Limitations and unproven freeze cause explicitly stated. | PASS |
| `UAT-F35-03` Dart-progress + native-stall probe | `build/f35-phase11/stall-probe.out` (`bobp make test FILE=test/core/window/window_service_observation_test.dart`): **10 PASS / 0 FAIL**, proving advancing Dart frames with native stall keeps `PresentationEvidenceStatus.degraded` / `!isApplied` and refuses `StripController` confirmation. | PASS |
| Temporary spike code purge | Verified `git diff -- app/linux/` retains only pre-existing `HappeningDiagnostics` lines; zero `frame_sync` workaround or private GTK offsets remain. Missing `app/integration_test/` and `xwininfo`/`xdotool` noted honestly. | PASS |

**Handoff:** `@Switch *sec review phase-11`, followed by `@Morpheus *lead review phase-11`.
