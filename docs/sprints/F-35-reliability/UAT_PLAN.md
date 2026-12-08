# UAT Plan: F-35 Native Presentation Characterization & Local Acceptance

- **Stories / criteria:** [F35-06 AC1–AC6](USER_STORIES.md#f35-06-characterize-the-native-freeze-and-validate-locally), [ARCHITECTURE.md §5–8](ARCHITECTURE.md), [DOMAIN.md](../../DOMAIN.md), [TIMELINE_RELIABILITY_REVIEW.md](../../TIMELINE_RELIABILITY_REVIEW.md), [FREEZE_DIAGNOSTICS.md](../../FREEZE_DIAGNOSTICS.md)
- **Environment and build:** Linux (`x64`), GNOME/Wayland host with `GDK_BACKEND=x11` (XWayland), Flutter `3.50.1` / Dart `3.14.0`, `app/assets/version.txt` `1.6.1`, `bobp make build-linux` (isolated release bundle) and `bobp make run-linux` (isolated debug run), existing deterministic suite `730 PASS / 5 macOS OAuth skips / 0 FAIL`, `bobp make lint` exit `0`.
- **Date / author:** 2026-12-05 · **Trin** (QA) with **Smith** (UX / Usability review), **Switch** (Security / Native safety review), **Morpheus** (Method / Architecture review)
- **Entry conditions:** Phases 1–9 complete and gate-approved (`13/16 = 81.25%`); [task.md](../../../task.md) Phase 10 open; live **PID 237798**, `/home/drusifer/.config/happening/{debug.log,settings.json}`, `flatpak/works.gs.happening.yml`, and all `build/frozen-*` incident logs preserved untouched.
- **Exit conditions:** Every local non-sleep/non-soak scenario executed with exact observed logs, geometry/strut readings, frame/draw counts, and limitations recorded; unexecuted user-scheduled sleep/wake and longer-use soak runs explicitly marked **`PENDING`** (never forged); **dependable unattended-use sign-off stays withheld** until any open `PENDING` / fault-coverage items pass under user scheduling.

---

## 1. Integration Harness Gap & Isolated Execution Rules

1. **Explicit `app/integration_test/` coverage gap:**
   - [Makefile](../../../Makefile) defines `integration-test-linux` (`cd app && ... flutter test integration_test/ -d linux`) and conditionally includes `integration_test` in `ANALYZE_DIRS`, while **`app/integration_test/` currently does NOT exist**.
   - Running `bobp make integration-test-linux` without a harness produces zero integration coverage (and building a brand-new repeatable integration harness or Makefile target requires a dedicated Tank Phase 0 preflight per [task.md](../../../task.md#phase-10--f1-executable-local-native-acceptance-plan--uat-preparation) and [ARCHITECTURE.md §7](ARCHITECTURE.md)).
   - **Resolution for Phases 11–12:** Do not add an unapproved Makefile target or fabricate an integration suite pass. Instead, keep the missing `app/integration_test/` explicitly flagged as a **known coverage gap**, and execute Phases 11–12 through the documented, reproducible **isolated manual/scripted desktop procedure** below using `bobp make build-linux`, `bobp make run-linux`, isolated environment directories, and X11 property tools (`xprop`, `xwininfo`).
2. **Isolation invariants protecting PID 237798 and user session:**
   - **Config & log isolation:** [main.dart](../../../app/lib/main.dart#L36-L37) resolves `Directory('$home/.config/happening')` from `HOME`. Every test run MUST set an isolated directory (e.g. `HOME="$PWD/build/f35-phase11/home"` or `build/f35-phase12/home`) so test runs never append to `/home/drusifer/.config/happening/debug.log` or mutate the user's `settings.json`.
   - **Display / X11 strut isolation:** PID `237798` currently holds top-band reservation on live `DISPLAY=:0` (`_NET_WORKAREA = 0, 70, 3456, 2090`). Automated/scripted runs MUST NOT dock a second test window onto `DISPLAY=:0` because `_NET_WM_STRUT_PARTIAL` would collide with the user's live strip. Run headless/nested compositor sessions instead via host `dbus-run-session -- mutter --headless --virtual-monitor 1920x1080` (with its own Xwayland `DISPLAY` & Xauthority) when executing non-interactive verification, and reserve `DISPLAY=:0` ONLY for explicitly user-hosted/coordinated checks.
   - **Serial `bobp make` wrapper rule:** All `bobp make` invocations share `build/build.out` ([SDLC §3](../../SDLC.md#3-build-and-verification-commands)). Execute build/test/lint wrappers serially and archive logs under `build/f35-phase11/` and `build/f35-phase12/`.
   - **No automatic suspend, restart, or package install:** Never run `systemctl suspend`, never kill/restart PID `237798`, and never run `flatpak install`, `dist-*`, `git commit`, or `git push`.

---

## 2. Evidence Capabilities & Explicit Limitations

| Telemetry source | What it proves | What it CANNOT prove (must be stated) |
| --- | --- | --- |
| `AppDiagnostics` (`debug.log` every `30s`: `frames`, `lastFrameAge`, `pointerDowns`, `wallGapMs`) | Dart isolate responsiveness, timer execution, Flutter `FrameTiming` emission, pointer delivery to Flutter | Does **not** prove GTK clock is running, X11 mapped pixels changed, or physical monitor scanout updated. |
| `HappeningDiagnostics` (`journalctl --user` GTK `draw` signal counter & `lastDrawAgeMs`) | Parent `GtkApplicationWindow`/`FlView` GLib/GTK main-loop & `draw` callback activity | Parent `draw` callbacks alone cannot confirm compositor scanout or child surface commits on screen ([TIMELINE_RELIABILITY_REVIEW.md §1](../../TIMELINE_RELIABILITY_REVIEW.md)). |
| `WindowObservationProbe` / `xprop` / `xwininfo` | Window ID/surface identity, mapped state (`isVisible`/`MapState`), window bounds (`width x height + x + y`), `_NET_WM_STRUT_PARTIAL` top reservation & `_NET_WM_WINDOW_TYPE_DOCK` | Geometry + EWMH properties verify WM layout placement; they do not guarantee visible pixel updates inside a frozen surface. |
| CPU (`ps -p <pid> -o %cpu,etime`) & `FrameTiming` intervals | Process CPU utilization and frame build/raster cadence differences between A/B variants | Headless/virtual-monitor `mutter` frame timings reflect virtual compositor pacing, not necessarily hardware panel VSync behavior after real hardware sleep/resume. |

---

## 3. Acceptance & Experiment Scenarios

### UAT-F35-01: Preserve Historical Native-Clock Freeze Evidence & Shipped Safety Guard
- **Linked criterion:** [F35-06 AC1](USER_STORIES.md#f35-06-characterize-the-native-freeze-and-validate-locally), [F35-05 AC6](USER_STORIES.md#f35-05-reconcile-native-changes-and-distinguish-intention-from-observation)
- **Preconditions:** Live PID `237798`, incident archives under `build/frozen-*`, and production code after Phase 9 (`730/5/0`, lint exit `0`).
- **Steps:**
  1. Confirm read-only presence of `build/frozen-local-2026-12-03-1341.log`, `build/frozen-local-clock-{before,thaw,after-thaw}.txt`, `build/frozen-local-window-freeze-counts.txt`, and `build/frozen-flatpak-2026-12-03-{threads,suspend}.txt`.
  2. Verify PID `237798` process existence is uninterrupted (no kill/signal sent) and `app/linux/` contains zero private GDK struct offsets or `gdk_frame_clock_end_updating` thaw calls.
  3. Confirm `FREEZE_DIAGNOSTICS.md` and spike/UAT docs state the initiating trigger remains unproven.
- **Expected observable outcome:** Incident artifacts match baseline sizes/timestamps, PID `237798` untouched, zero shipped private-offset/thaw workarounds.
- **Actual outcome:** *Pending execution in Phases 11–12.*
- **Verdict / Evidence:** `PENDING`

---

### UAT-F35-02: Isolated GTK `frame_sync` A/B Characterization (`*spike`, Phase 11)
- **Linked criterion:** [F35-06 AC2](USER_STORIES.md#f35-06-characterize-the-native-freeze-and-validate-locally), [ARCHITECTURE.md §7](ARCHITECTURE.md)
- **Preconditions:** Morpheus/Switch review of `UAT_PLAN.md`; release binary built via `bobp make build-linux`; isolated `HOME` (`build/f35-phase11/home-{a,b}`) and isolated headless compositor session (`mutter --headless --virtual-monitor 1920x1080`) with XWayland `DISPLAY`.
- **Steps (disposable local experiment — revert all C++ toggle code before Phase 11 closes):**
  1. **Arm A (Baseline, `frame_sync=TRUE` / default):** Launch isolated release binary (`GDK_BACKEND=x11`) in isolated compositor; wait past `first_frame_cb` map and allow `>= 65s` idle/timer ticks (`>= 2` `AppDiagnostics` heartbeats and `>= 2` `HappeningDiagnostics` GTK heartbeats). Record:
     - `xwininfo` / `xprop` geometry (`width`, `height`, `x`, `y`), `_NET_WM_WINDOW_TYPE`, `_NET_WM_STRUT_PARTIAL`, `_NET_WORKAREA`.
     - `AppDiagnostics` `frames`, `lastFrameAge`, `pointerDowns`, CPU (`ps -o %cpu,rss,etime`).
     - GTK `HappeningDiagnostics` `draws` and `lastDrawAgeMs` (from stderr/journal filtered to the isolated PID/session).
  2. **Arm B (Experimental, `gdk_x11_window_set_frame_sync_enabled(gdk_window, FALSE)` on isolated test binary only):** Apply disposable scoped toggle on X11 `GdkWindow` after realization/map in `app/linux/runner/my_application.cc` (or dedicated throwaway build flag), rebuild cleanly via `bobp make build-linux` to isolated spike log, run identical `>= 65s` cadence + simulated show/hide/resize window interactions if safe, and record identical geometry, strut, frame count, GTK `draws`, and CPU metrics.
  3. **Revert & verify zero leaks:** Revert the disposable C++ toggle immediately (`git diff -- app/linux/` clean or restored to baseline), rerun `bobp make build-linux` (plus `bobp make test` & `bobp make lint` if any tracked file was touched) so no experimental workaround remains in shipped code.
- **Expected observable outcome:** Quantitative A vs B comparison table (`frame_sync=TRUE` vs `FALSE`) in `docs/sprints/F-35-reliability/NATIVE_FINDING.md` showing frame pacing, CPU, geometry, `_NET_WM_STRUT_PARTIAL` reservation, and compositor/evidence limitations, explicitly distinguishing measured behavior from unproven root cause and keeping Arm B **unselected** for automatic production rollout.
- **Actual outcome:** *Pending execution in Phase 11.*
- **Verdict / Evidence:** `PENDING`

---

### UAT-F35-03: Isolated Controlled Native-Stall-with-Dart-Progress Case (Negative Path)
- **Linked criterion:** [F35-06 AC5](USER_STORIES.md#f35-06-characterize-the-native-freeze-and-validate-locally), [F35-05 AC3–AC4](USER_STORIES.md#f35-05-reconcile-native-changes-and-distinguish-intention-from-observation)
- **Preconditions:** Phase 9 observation probe (`WindowObservationProbe`, `evaluateGeometryObservation`, `buildPresentationEvidence`) and isolated debug/test harness (`window_service_observation_test.dart` plus native/X11 observation check).
- **Steps:**
  1. Inject/simulate the exact failure signature observed in the Dec 3 incident: Dart `dartFrameCount` advances (`10 -> 15`) while `nativePresentationStalled == true` / `nativePresentationProgressed == false` (and verify unmapped/cached readback returning stale size vs requested size).
  2. Capture the runtime/test log and native equivalent observation (e.g., X11 unmapped `MapIsUnViewable` or frozen native surface telemetry while Dart timer ticks continue).
- **Expected observable outcome:** `WindowResult` reports `presentationStatus == degraded` (or `uncertain`/`failed`), `isApplied == false`, `StripController.confirmedState` does **not** advance to the unverified state, and diagnostics log the failure cleanly — **never** reported healthy just because Dart frames incremented.
- **Actual outcome:** *Pending execution in Phases 11–12.*
- **Verdict / Evidence:** `PENDING`

---

### UAT-F35-04: Local Debug & Release Desktop Transition, Geometry, Reservation & Idle Verification
- **Linked criterion:** [F35-06 AC3](USER_STORIES.md#f35-06-characterize-the-native-freeze-and-validate-locally), [F35-01 AC5](USER_STORIES.md#f35-01-establish-shared-meaning-and-a-trustworthy-baseline)
- **Preconditions:** Clean codebase (disposable spike code removed); isolated release build (`bobp make build-linux`) and separately approved isolated debug run (`bobp make run-linux` with isolated `HOME` and isolated compositor `DISPLAY`, keeping `PID 237798` untouched).
- **Steps:**
  1. **Release build (`bobp make build-linux` binary):** Launch in isolated compositor (`1920x1080` virtual monitor), wait past startup (`~5s` settle), inspect `debug.log`, `xwininfo`, and `xprop`:
     - Verify visible timeline progression (`TimelinePainter` / `[WindowService]` / `[AppDiagnostics]`), initial strip geometry (`width == 1920`, `height == 57`, `y == 0`), `_NET_WM_WINDOW_TYPE_DOCK`, and `_NET_WM_STRUT_PARTIAL` (`top == 57`, `top_start_x == 0`, `top_end_x < 1920`).
     - Trigger/observe idle period (`>= 65s`), verifying monotonic uptime, `Wall` clock progression, `frames` advancing without silent stall, and clean exit (`exit 0` / no crash on SIGTERM).
  2. **Debug build (`bobp make run-linux` isolated test process):** Launch with isolated `HOME` & isolated compositor `DISPLAY`, capture Flutter debug/INFO logs covering `WindowService.initialize()`, geometry `GEO` observations, `AppDiagnostics` heartbeats, `TimelinePainter` paints, and clean shutdown.
  3. **(As supported in isolated compositor):** Trigger virtual-monitor resolution change (`1920x1080` -> `1600x900` or display metrics change) or `hide`/`show`/mode state check if an isolated interaction driver/hotkey is present; record exact actual scope and any non-interactive limitations (no `xdotool` / no `app/integration_test/` driver installed).
- **Expected observable outcome:** Release and debug runs start cleanly in isolated session, reserve exact top-band X11 strut, settle to requested dimensions without geometry mismatch, continue advancing timeline frames across idle intervals, and state every evidence limitation (e.g., lack of automated pointer injection without `xdotool`/`app/integration_test/`).
- **Actual outcome:** *Pending execution in Phase 12.*
- **Verdict / Evidence:** `PENDING`

---

### UAT-F35-05: User-Coordinated Live Desktop, Suspend/Resume & Multi-Day Soak (Scheduling Candidates)
- **Linked criterion:** [F35-06 AC4, AC6](USER_STORIES.md#f35-06-characterize-the-native-freeze-and-validate-locally), [Open Questions §3](USER_STORIES.md#open-questions)
- **User / task (Smith UX & Ergonomics prompt when scheduled with owner):** *"During normal desktop work and after waking the laptop from suspend, interact with the top strip (expand/collapse, send-to-back, refresh, hide/show) and verify visually whether current clock time, countdown, and clicks remain responsive."*
- **Preconditions:** Explicit owner confirmation and scheduling; owner-directed restart/launch on `DISPLAY=:0` (never automated without permission). Candidate volume targets from [TIMELINE_RELIABILITY_REVIEW.md](../../TIMELINE_RELIABILITY_REVIEW.md) — **unagreed candidates, not automated agent commitments**:
  - Candidate A: `1,000` mixed expand/collapse/hide/show/refresh transitions.
  - Candidate B: `20` host suspend/wake (`sleep/resume`) cycles with `wallGapMs` vs native draw comparison.
  - Candidate C: `48-hour` continuous local-release soak (`debug.log` + `journalctl --user` GTK heartbeat).
- **Steps:** Coordinate schedule with user; inspect `debug.log`, GTK journal, and Smith's visual/ergonomic verdict (`*user test`) after user completes interactive/sleep/soak sessions.
- **Expected observable outcome:** Continuous visible clock/countdown accuracy, zero silent stalls where Dart advances while pixels freeze, accurate intent/confirmed visibility after suspend/resume and display hotplugs.
- **Actual outcome:** *User-scheduled real hardware runs not executed automatically during sprint closeout.*
- **Verdict / Evidence:** **`PENDING`** — blocks dependable unattended-use readiness certification per `F35-06 AC6`.

---

## 4. Stop Criteria & Escalation Policy

1. **Incident protection breach risk:** Abort immediately if any command attempts to signal `PID 237798`, write `/home/drusifer/.config/happening/`, or dock a competing strut on `DISPLAY=:0`.
2. **Recurrent silent stale timeline (`F35-06 AC6`):** If any run shows `AppDiagnostics` `frames` advancing while GTK draws / X11 mapped pixels freeze without explicit `degraded`/`unavailable` surface state, **halt acceptance**, save full `debug.log` + GTK journal + `xprop`, and withhold unattended sign-off.
3. **Anti-loop guard:** Maximum `2` environment/compositor setup retries for isolated Xwayland launch; if isolated display execution fails twice, document the exact host error as `BLOCKED` and escalate cleanly rather than weakening isolation to `:0`.
4. **No scope creep:** Never modify production Dart/C++ fixes inside UAT/spike verification except reverting disposable Phase 11 toggle code; any real behavioral defect spawns a separate named `*fix` loop before re-test.

---

## 5. Planned Results Ledger (To Be Populated in Phases 11–12)

| Scenario | Build / Mode | Scope Executed | Verdict | Evidence / Gap |
| --- | --- | --- | --- | --- |
| `UAT-F35-01` | Preserved logs | Baseline freeze artifacts + code safety | Pending (Phase 11/12) | — |
| `UAT-F35-02` | Release isolated (`A` vs `B`) | `frame_sync` A/B characterization (`*spike`) | Pending (Phase 11) | `NATIVE_FINDING.md` |
| `UAT-F35-03` | Dart + native stall probe | Dart-progress + native-stall degraded check | Pending (Phase 11/12) | — |
| `UAT-F35-04` | Release + Debug isolated | Geometry, `_NET_WM_STRUT_PARTIAL`, idle tick | Pending (Phase 12) | Missing `app/integration_test/` & `xdotool` noted |
| `UAT-F35-05` | User-scheduled live desktop | Interactive/1k/20 sleep/48h soak candidates | **`PENDING` (user schedule)** | Blocks unattended sign-off (`F35-06 AC6`) |

*Plan prepared 2026-12-05 by Trin; subject to Smith UX/usability, Switch security/native safety, and Morpheus method/architecture gates before Phase 11 opens.*
