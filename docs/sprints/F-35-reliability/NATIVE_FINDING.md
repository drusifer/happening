# Finding: Isolated GTK `frame_sync` A/B & Controlled Native-Stall Spike

- **Type:** Spike (`*spike`, Phase 11 Task `11.1`)
- **Date / author:** 2026-12-05 / Neo
- **Status:** Complete (disposable experiment cleanly reverted)
- **Related work:** [F35-06 AC1–2,5](USER_STORIES.md#f35-06-characterize-the-native-freeze-and-validate-locally), [UAT_PLAN.md](UAT_PLAN.md) (`UAT-F35-01..03`), [ARCHITECTURE.md §§6–7](ARCHITECTURE.md), [FREEZE_DIAGNOSTICS.md](../../FREEZE_DIAGNOSTICS.md), [TIMELINE_RELIABILITY_REVIEW.md §5](../../TIMELINE_RELIABILITY_REVIEW.md)

## Question and Context

- **Question or objective:** In an isolated Linux X11 dock session matching the app's runtime (`GDK_BACKEND=x11` on Mutter), does disabling GTK X11 frame synchronization (`gdk_x11_window_set_frame_sync_enabled(gdk_window, FALSE)`) break geometry, EWMH dock struts, frame pacing, or CPU usage, and does the Phase 9 observation contract reject a controlled native-stall-with-Dart-progress condition?
- **Testable hypothesis:** Setting `gdk_x11_window_set_frame_sync_enabled(gdk_win, FALSE)` prior to `gtk_widget_show(toplevel)` preserves `_NET_WM_WINDOW_TYPE_DOCK` and `_NET_WM_STRUT_PARTIAL` work-area reservation on Mutter headless virtual display without CPU spikes over a 60s cadence, while leaving freeze-prevention unestablished without multi-cycle suspend/soak runs.
- **Trigger and scope:** Follows the 2026-12-03 confirmed incident (`GdkFrameClockIdle` `freeze_count=1`, `draws=5741` while Dart timers/frames continued; preserved in `build/frozen-local-*`). Tested ONLY in isolated headless compositor runs (`Arm A` vs `Arm B`) and Phase 9 controlled probe tests; zero production workarounds, private GTK offsets, or `gdk_frame_clock_end_updating` thaw calls shipped. `app/integration_test/` does not exist (coverage gap recorded in [UAT_PLAN.md](UAT_PLAN.md)).
- **Timebox:** Two symmetric `~66s` (`>= 2` 30s heartbeat intervals) isolated release runs + controlled unit/native verification.

## Method and Evidence

- **Environment & build:**
  - Host compositor: `mutter 51.1` headless (`mutter --headless --virtual-monitor 1920x1080`), isolated Xwayland `DISPLAY=:2`, `GDK_BACKEND=x11`, isolated `HOME` (`build/f35-phase11/home-arm{A,B}`).
  - Release build: Flutter `3.50.1` / Dart `3.14.0`, `happening` `1.6.1`, built via `bobp make build-linux` (`build/f35-phase11/build-linux.out`, `build-linux-armB.out`, `build-linux-clean.out`).
  - Missing harness note: `xwininfo` and `xdotool` are absent in this host/container environment, and `app/integration_test/` does not exist; X11 window/strut/sync properties were collected with `/usr/bin/xprop` and `ps`.
- **Sources / reproduction:**
  - Clean baseline release build (`Arm A`, `frame_sync=TRUE`): `build/f35-phase11/armA/{stdout.log,x11.log,cpu.log,env.txt}`, `build/f35-phase11/home-armA/.config/happening/debug.log`.
  - Disposable Arm B (`gdk_x11_window_set_frame_sync_enabled(gdk_win, FALSE)` inside `first_frame_cb` before `gtk_widget_show(toplevel)`): `build/f35-phase11/armB/{stdout.log,x11.log,cpu.log,env.txt}`, `build/f35-phase11/home-armB/.config/happening/debug.log`.
  - Controlled Dart-progress / native-stall check: `bobp make test FILE=test/core/window/window_service_observation_test.dart` (`build/f35-phase11/stall-probe.out`, **10 PASS / 0 FAIL**).

### Observed Evidence (Separated from Interpretation)

#### 1. `UAT-F35-01` Preserved Incident Baseline & Safety Check
- Preserved logs verified intact on disk (`build/frozen-local-2026-12-03-1341.log`, `build/frozen-local-clock-{before,thaw,after-thaw}.txt`, `build/frozen-local-window-freeze-counts.txt`, `build/frozen-flatpak-2026-12-03-{threads,suspend}.txt`).
- `/home/drusifer/.config/happening/{debug.log,settings.json}` timestamps untouched (`Dec 4 13:47` / `Dec 2 11:08`). Read-only `ps -p 237798` returned empty (no active process `237798` at `12:03`; zero signals sent).

#### 2. `UAT-F35-02` GTK `frame_sync` A vs B Comparison (66s Headless `1920x1080` Run Each)

| Metric | Arm A (`frame_sync=TRUE`, default) | Arm B (`frame_sync=FALSE`, disposable toggle) |
| --- | --- | --- |
| Explicit runtime marker | Standard startup (`pid=915911`) | `HappeningDiagnostics SPIKE arm=B frame_sync_enabled=FALSE xid=0x400003` (`pid=916809`) |
| `AppDiagnostics` heartbeat #1 (`~30s`) | `wallGapMs=30001`, `frames=61`, `lastFrameAge=1s` | `wallGapMs=30745`, `frames=31`, `lastFrameAge=1s` |
| `AppDiagnostics` heartbeat #2 (`~60s`) | `wallGapMs=30000`, `frames=91` (`+30` in 30s), `lastFrameAge=1s` | `wallGapMs=30050`, `frames=62` (`+31` in 30s), `lastFrameAge=0s` |
| GTK `HappeningDiagnostics` #1 (`~30s`) | `draws=59`, `lastDrawAgeMs=721` | `draws=31`, `lastDrawAgeMs=979` |
| GTK `HappeningDiagnostics` #2 (`~60s`) | `draws=89` (`+30` in 30s), `lastDrawAgeMs=721` | `draws=62` (`+31` in 30s), `lastDrawAgeMs=983` |
| Process `%CPU` / `RSS` at `t=6s` | `28.3% CPU`, `226952 KiB` | `25.5% CPU`, `226436 KiB` |
| Process `%CPU` / `RSS` at `t=66s` | `3.2% CPU`, `226788 KiB` | `3.0% CPU`, `226604 KiB` |
| Root `_NET_WORKAREA` (`t=6s` & `t=66s`) | `0, 55, 1920, 1025` (top strut `55px` held) | `0, 55, 1920, 1025` (top strut `55px` held) |
| X11 window properties (`xprop`) | `_NET_CLIENT_LIST = 0x400003` (`xwininfo` missing in container/host) | `0x400003`: `DOCK`, `_NET_WM_STRUT_PARTIAL = 0,0,55,0, 0,0,0,0, 0,1918,0,0`, `STICKY/SKIP_PAGER/SKIP_TASKBAR/FOCUSED`, `WM_NAME="happening"`, `_NET_WM_SYNC_REQUEST_COUNTER = 4194309, 4194310` |

#### 3. `UAT-F35-03` Controlled Native-Stall-with-Dart-Progress Case
- `bobp make test FILE=test/core/window/window_service_observation_test.dart` (`build/f35-phase11/stall-probe.out`): **10 PASS / 0 FAIL**.
- Specifically verified (`+1` & `+5`): when `dartFrameCount` advances (`10 -> 15`) while native telemetry reports `nativePresentationStalled == true` / `nativePresentationProgressed == false` (or readback comes from unmapped/missing handle), `WindowResult` classifies presentation as `PresentationEvidenceStatus.degraded` / `uncertain`, `isApplied` stays `false`, and `StripController` keeps its prior `confirmedState` while retaining retryable `desiredState`.

## Alternatives Considered

| Approach | Evidence-based benefit | Cost / limitation | Outcome |
| --- | --- | --- | --- |
| Keep default `frame_sync=TRUE` in production | Zero change to compositor sync counter; Arm A ran steady at `~1 Hz` draws and `3.2% CPU` with clean `55px` strut over 66s headless run. | Does not address hypothesized missing `FRAME_DRAWN` compositor ack if that triggers stalls on real hardware sleep/hotplug. | **Retained for this sprint** (conservative baseline) |
| Ship `gdk_x11_window_set_frame_sync_enabled(..., FALSE)` immediately | Arm B held identical `1 Hz` steady cadence (`+31` draws / 30s), identical `0,55,1920,1025` `_NET_WORKAREA`, `x_end=1918`, and slightly lower startup frames (`31` vs `61`) and `3.0%` CPU without crashes. | **Unproven cause:** 66s headless virtual `Meta-0` run proves neither suspend/wake freeze prevention nor tearing/latency impact on physical hardware displays; `_NET_WM_SYNC_REQUEST_COUNTER` was still advertised from pre-show `realize`. | **Rejected for automatic rollout**; keep as documented A/B candidate |
| Private GTK struct thaw (`gdk_frame_clock_end_updating`) | Resumed stalled PID 237798 draws (`5741 -> 5810`) during Dec 3 live diagnosis. | Fragile ABI offsets (`+0x20`, `+0x48`), explicitly banned from production by `F35-05 AC6` & Switch security gate. | **Rejected permanently** |

## Conclusion and Follow-up

- **Conclusion:** In isolated `66s` headless Mutter XWayland testing, disabling X11 frame-sync (`Arm B`) preserves dock type, `_NET_WM_STRUT_PARTIAL` (`top=55, x_end=1918`), `~1 Hz` steady-state draw cadence (`+31`/30s), and low steady-state CPU (`3.0%` vs `3.2%`), with fewer initial settle frames (`31` vs `61`). However, headless virtual-monitor execution does **not** prove freeze prevention across hardware suspend/resume or multi-monitor hotplug, and the initiating cause of the Dec 3 `freeze_count=1` freeze remains unproven (`F35-06 AC1–2`). Meanwhile, the Phase 9 probe deterministically rejects Dart-progress-with-native-stall as `degraded`/`uncertain` (`F35-06 AC5`).
- **Recommendation:** **Keep default `frame_sync=TRUE` shipped** (do not inject an unvalidated native workaround without hardware sleep/soak proof). Use Phase 12 + user-scheduled hardware soak to gather real desktop evidence before deciding whether a follow-on feature should adopt a documented `frame_sync=FALSE` setting.
- **Temporary code:** **Completely removed** from `app/linux/runner/my_application.cc`; `git diff -- app/linux/` shows only pre-existing `HappeningDiagnostics` lines, and `bobp make build-linux` rebuilt the clean release bundle (`build/f35-phase11/build-linux-clean.out`, exit `0`).
- **Actions:** Proceed to Phase 11 Trin → Switch → Morpheus gates (`PHASE11_{QA,SECURITY,LEAD}.md`), then Phase 12 (`UAT-F35-04..05`) debug/release verification and user sleep/soak coordination.
