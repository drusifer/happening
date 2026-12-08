# Mouse Sprint Log

## F-35 — Trustworthy timeline foundations · planned 2026-12-03

**State:** Phases 1–12 local execution & gates complete (16/16 local execution tasks recorded: `L1=0, L2=4, L3=12, L4=0`); user-scheduled real-hardware sleep/wake (`20` cycles), `1,000` transition stress, and `48h` soak remain **`PENDING`** (`unattended-use readiness withheld`). Stage 3 Closeout (`C.1–C.4`) recorded below.
**Evidence:** Root `task.md`; approved F-35 story/architecture/design/phase gates in `docs/sprints/F-35-reliability/`. `docs/SDLC.md` conformed (`Last verified: 2026-12-05`). No build-mechanism changes, commits, pushes, tags, installs, or deploys performed.
**Preservation:** Prior F-33 unfinished board saved at `docs/sprints/F-33/F33_TASK_BOARD_PRESERVED_2026-12-03.md`; `PID 237798`, `build/frozen-*`, `/home/drusifer/.config/happening/`, and `flatpak/works.gs.happening.yml` preserved untouched.

| Phase | Architecture / typed loop | Counted tasks | Planned levels |
| --- | --- | --- | --- |
| 1 | A / baseline `fix` | 2 | L2, L2 |
| 2 | B / typed settlement `fix` | 2 | L2, L3 |
| 3 | C1 / snapshots + bounded refresh `fix` | 2 | L3, L3 |
| 4 | C2 / snapshot consumer, mini fit, cal refresh & send-to-back reset `impl` | 1 | L3 |
| 5 | D1 / characterization + pure `refactor` | 2 | L2, L3 |
| 6 | D2 / intent/cancellation `fix` | 1 | L3 |
| 7 | E1 / pure helper `refactor` | 1 | L3 |
| 8 | E2 / sole native lane `fix` | 1 | L3 |
| 9 | E3 / observation/deadlines `fix` | 1 | L3 |
| 10 | F1 / native `uat` plan | 1 | L3 |
| 11 | F2 / isolated native `spike` | 1 | L3 |
| 12 | F3 / coordinated `uat` | 1 | L3 |

This is a planning/history summary, not a secondary task board. Root `task.md` owns current status and acceptance. Actual execution tally matches planned: **16 counted execution tasks (`L1=0, L2=4, L3=12, L4=0`)**. Separate Trin → Switch → Morpheus gates closed every phase (`PHASE1_*`..`PHASE12_*`); Smith UX/visual gates closed Phases 1, 4, 10, 12.

**Phase1 result (2026-12-03):** tasks 1.1/1.2 verified by `PHASE1_QA.md` PASS (5/5), `PHASE1_SECURITY.md` No blocking findings, `PHASE1_LEAD.md` APPROVE, and Smith `BASELINE_VISUAL_GATE.md` exact two-reference approval. Focused 2 PASS, full `624 PASS / 5 macOS OAuth skips / 0 FAIL`, lint PASS.

**Phase2 result (2026-12-03):** tasks 2.1/2.2 verified by `PHASE2_QA.md` PASS (6 ACs), `PHASE2_SECURITY.md` No blocking findings, `PHASE2_LEAD.md` APPROVE. Window `173` / hide `12` / focus `7` PASS, full `648 PASS / 5 macOS skips / 0 FAIL`, lint PASS (retained nonfatal `AsyncGate.send` complexity 25 note).

**Phase3 result (2026-12-03):** tasks 3.1/3.2 verified by `PHASE3_QA.md` PASS (11 checks), `PHASE3_SECURITY.md` No blocking findings, `PHASE3_LEAD.md` APPROVE. Calendar `89` / app `6` / full `667 PASS / 5 macOS skips / 0 FAIL`, lint PASS (zero new calendar warnings).

**Phase4 result (2026-12-04, revised user direction):** task 4.1 dropped `calendar_freshness.dart` / `intentRevision` details UI per 2026-12-04 user direction; made full/mini `Icons.refresh` strictly calendar-only; attached `_resetToFreshCollapsedState()` + `refreshPlacement()` to `_toggleSendToBack()`; shipped direct `ScheduleSnapshot` consumption, `nowIndicatorX` `0.35` clamp, and 2-control `mini_countdown_fit.dart` (`kMiniFixedAllocation = 102`). Gates: `PHASE4_VISUAL_GATE.md` APPROVE (`timeline_strip_mini_widget.png` updated; `hover_card_alignment.png` unmodified), `PHASE4_QA.md` PASS, `PHASE4_SECURITY.md` No blocking findings, `PHASE4_LEAD.md` APPROVE. Full `686 PASS / 5 macOS skips / 0 FAIL`, lint PASS.

**Phase5 result (2026-12-04):** tasks 5.1/5.2 characterized hide/show/hover/audio (`694/5/0` pre-move, lint PASS) and purely moved visibility orchestration into `StripController` via `StripVisibilityPort` (`697/5/0` post-move, zero preexisting assertions changed, lint PASS). Gates: `PHASE5_{QA,SECURITY,LEAD}.md` (`LOOP_REFACTOR` all **S**).

**Phase6 result (2026-12-04):** task 6.1 Step 0 RED (`+32 -6` / `+18 -1`), shipped `PresentationState`, generation fencing, `1s` `animationTimeout`, `verifyState` no-op rollback, and `TickerFuture.orCancel` (`43/20/34` focused, `712 PASS / 5 macOS skips / 0 FAIL`, lint PASS). Gates: `PHASE6_{QA,SECURITY,LEAD}.md` (`LOOP_FIX`: `S/S/S/S/A`).

**Phase7 result (2026-12-05):** task 7.1 purely moved native helper inputs (`WindowExecutionInputs`, `*WithInputs`) under the executor seam (`192/0` pre/post window, `712/5/0`, lint PASS, zero test edits). Gates: `PHASE7_{QA,SECURITY,LEAD}.md` (`LOOP_REFACTOR` all **S**).

**Phase8 result (2026-12-05):** task 8.1 Step 0 RED (`192/6` / `9/1`), shipped sole `WindowIntent` / `_laneTail` mutation lane, removed `reapplyHandler` and `_runPlacementLane`, and replaced reentrant Windows callbacks (`198/0` window, `10/0` focus, `720 PASS / 5 macOS skips / 0 FAIL`, lint PASS with `WindowService._onDisplayChangedInner` complexity 21 note). Gates: `PHASE8_{QA,SECURITY,LEAD}.md` (`LOOP_FIX` all **S**).

**Phase9 result (2026-12-05):** task 9.1 preflighted `cnativeapi` cached getters (`PHASE9_PREFLIGHT.md`), captured RED (`199/2`), shipped `WindowObservationProbe` / `WindowResult` / `WindowEffectKey` (`5s`/`15s`/`2s@50ms`), and quarantine drain (`208/0` window, `20/0` hide, `730 PASS / 5 macOS skips / 0 FAIL`, `lint` exit `0`: `125/0` formatted, `0` analyzer issues/unused files, `0` new complexity warnings). Gates: `PHASE9_{QA,SECURITY,LEAD}.md` (`LOOP_FIX` all **S**).

**Phase10 result (2026-12-05):** task 10.1 authored `UAT_PLAN.md` (`UAT-F35-01`..`05`), explicitly recording missing `app/integration_test/` coverage, `HOME` + headless `mutter` Xwayland isolation, telemetry limits, and `PENDING` soak candidates. Gates: `PHASE10_{QA,SECURITY,LEAD}.md` (`UAT`: all **S** + Smith UX).

**Phase11 result (2026-12-05):** task 11.1 executed symmetric `66s` headless `mutter 51.1` Xwayland A/B runs (`Arm A` default vs `Arm B` `frame_sync=FALSE`), `stall-probe.out` (`10/0` PASS), cleanly reverted throwaway `my_application.cc` toggle, and rebuilt clean release (`build-linux-clean.out`). Retained default `frame_sync=TRUE` in production pending real sleep/soak proof. Gates: `NATIVE_FINDING.md` + `PHASE11_{QA,SECURITY,LEAD}.md` (`LOOP_SPIKE` all **S**).

**Phase12 result (2026-12-05):** task 12.1 executed isolated `66s` Clean Release (`pid=921801`) and Debug (`pid=943370`) headless `mutter` Xwayland runs confirming `DOCK`/`55px` strut, `_NET_WORKAREA=0,55,1920,1025`, steady `10s` paints, `AppDiagnostics` (`+30`/`+33`), GTK `HappeningDiagnostics` (`+30`/`+33`), and zero `[ERR]`/`[WRN]` (`PHASE12_UAT_RESULTS.md`). User-scheduled sleep/wake & `48h` soak kept strictly **`PENDING`**. Gates: `PHASE12_{QA,SECURITY,LEAD}.md` (`LOOP_UAT: REALIS=A MATRIX=S ERGON=A DEFECT=S GOAL=S`).

## Team Retrospective & Follow-on Protection Gaps (feeds Cypher backlog)

- **Neo (`*swe`):** Two-hats pure extractions (Phases 5 & 7) + Step 0 RED discipline made complex window/gate changes safe cleanly (`0` test regressions at `730/5/0`); isolating headless `mutter` Xwayland allowed clean Linux native A/B & UAT without risking the host session. Remaining technical debt: `4` retained pre-existing complexity warnings (`AsyncGate.send`, `WindowService._onDisplayChangedInner`, calendar/timeline helpers) and `CountdownController` extraction.
- **Trin (`*qa`):** Test health grew cleanly `624 -> 730 PASS` (`5` documented macOS OAuth skips, `0` FAIL) with strict `LOOP_FIX` RED->GREEN traceability. Major test gap: `app/integration_test/` directory still does not exist (`integration-test-linux` lacks a real suite), and host/container lacked `xdotool`/`xwininfo` for headless pointer simulation.
- **Morpheus (`*lead`):** `WindowService` sole-lane + `StripController` sole visibility owner eliminated split ownership cleanly; `WindowObservationProbe` separates command completion from native readback and GTK stall detection (`R1–R4`, partial `R6`). Still unimplemented: `R5` out-of-band frozen-strip user notification/recovery path and standalone countdown/reminder policy boundary.
- **Oracle (`*ora`):** Groomed `SDLC.md`, `DOMAIN.md`, `TIMELINE_RELIABILITY_REVIEW.md`, `FREEZE_DIAGNOSTICS.md`, and recorded `L-007` (separating Dart frames/setter futures from native pixel progress).
- **Smith (`*user`):** Preserved 2-control mini countdown legibility (`kMiniFixedAllocation=102`), verified isolated runtime progression, and guarded ADHD time-awareness truthfulness by refusing unattended-use sign-off until real hardware soak completes.
- **Mouse (`*sm`):** `12` small phases (`1–2` tasks each, `L2=4, L3=12`, zero unsplit `L4`) prevented context overflow and mid-sprint surprises, while cleanly absorbing the Dec 4 Phase 4 scope adjustment without corrupting Phases 5–12.
- **Cypher Follow-on Protection Backlog Items:**
  1. **User-scheduled Hardware Soak (`F35-06 AC4/AC6`):** `20` sleep/wake cycles, `1,000` transition stress, `48h` release soak, and physical monitor hotplug before any unattended-use sign-off or `1.6.2`/Flatpak install decision.
  2. **Out-of-band Health Alerting & Countdown Extraction (`R5` / `docs/DOMAIN.md`):** Standalone `CountdownController` / `ReminderPolicy` outside widget builders + OS-level out-of-band frozen-strip notification/recovery UX (with Smith/user consent).
  3. **Automated Linux Integration Harness:** Tank preflight + Trin/Neo creation of `app/integration_test/` suite so `bobp make integration-test-linux` runs automatically, plus `xdotool`/`xwininfo` test harness availability check.
  4. **Cross-platform Hardware Verification & Release Hygiene:** Real Windows/macOS verification + Snap/Flatpak version-sync cleanup under an explicit release task when authorized.
