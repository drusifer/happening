# F-35 PM Closeout Review (`*pm review F-35`)

- **Reviewer:** Cypher (Product Manager) · **Date:** 2026-12-05
- **Scope:** Local readiness & backlog review against [USER_STORIES.md](USER_STORIES.md) (`F35-01..06`), [PHASE12_UAT_RESULTS.md](PHASE12_UAT_RESULTS.md), [NATIVE_FINDING.md](NATIVE_FINDING.md), and [agents/mouse/sprint_log.md](../../../agents/mouse/sprint_log.md).

## Readiness Decision

1. **Local Foundations & Isolated Desktop Verification — APPROVED (local-only milestone):**
   - **Baseline (`F35-01`):** Pre-existing golden failures repaired; full unit/widget suite stands at **730 PASS / 5 documented macOS OAuth skips / 0 FAIL** (`build/f35-phase9/full-test.out`), and `bobp make lint` exits **0** (`0` analyzer issues, `0` unused files, `125/0` formatted; `build/f35-phase9/lint.out`).
   - **Settlement & Calendar Truth (`F35-02`, `F35-03`):** Typed retryable `AsyncGate` settlement, quarantine drain, scoped per-source last-good `ScheduleSnapshot` retention, `15s`/`16s` bounded fetches, calendar-only refresh, Send-to-Back placement/UX reset, and 2-control mini fit (`kMiniFixedAllocation = 102`) verified.
   - **Visibility & Sole Native Lane (`F35-04`, `F35-05`):** Single `StripController` visibility ownership (`PresentationState`, generation fencing, `1s` `animationTimeout`), sole `WindowService` native intent lane (`WindowIntent`), and `WindowObservationProbe` deadlines/readback/dedup verified.
   - **Local Isolated Linux UAT (`F35-06 AC1–3,5`):** `66s` clean Release (`pid=921801`) & Debug (`pid=943370`) headless `mutter` Xwayland runs passed with `DOCK`/`55px` strut reservation, `_NET_WORKAREA=0,55,1920,1025`, steady `10s` paints, advancing `AppDiagnostics`/`HappeningDiagnostics`, and zero `[ERR]`/`[WRN]`; disposable Phase 11 `frame_sync=FALSE` spike was cleanly reverted (`build/f35-phase11/build-linux-clean.out`).
   - **Session & Artifact Integrity:** `PID 237798`, `build/frozen-*`, `/home/drusifer/.config/happening/`, `flatpak/works.gs.happening.yml`, and `F33` records preserved untouched. Zero unauthorized commits, pushes, merges, tags, installs, deploys, or version bumps occurred.

2. **Dependable Unattended-Use & Release/Deployment Readiness — WITHHELD (`PENDING`):**
   - Per `F35-06 AC6` and [task.md](../../../task.md), deterministic tests and short `66s` isolated virtual-monitor runs **cannot** certify unattended desktop reliability or unlock release/install/deploy.
   - Sprint **remains open at local-closeout** until user-scheduled hardware acceptance closes:
     - `20` host sleep/wake cycles, `1,000` mixed transition stress, `48h` unattended release soak, and physical monitor hotplug (`UAT-F35-05`, **`PENDING`**).

## Accepted Follow-On Backlog Gaps

1. **`R5` Out-of-band Frozen-Strip Alerting & Countdown Extraction:** Standalone `CountdownController` / `ReminderPolicy` outside widget builders plus Smith/user-approved external health notification/recovery path.
2. **Automated Linux Integration Harness:** Tank preflight + Trin/Neo creation of `app/integration_test/` behind `bobp make integration-test-linux`, plus `xdotool`/`xwininfo` harness availability.
3. **Cross-Platform Hardware Verification & Packaging Sync:** Real Windows/macOS verification and Snap/Flatpak version-sync cleanup under an explicit future release task.
4. **Optional GTK `frame_sync` Evaluation:** Revisit only if real-hardware sleep/wake evidence warrants it (`frame_sync=TRUE` default retained now per `NATIVE_FINDING.md`).
