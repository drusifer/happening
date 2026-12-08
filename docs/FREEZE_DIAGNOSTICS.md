# Diagnosing a frozen Linux strip

Release builds record diagnostics automatically. This instrumentation observes
activity; it does not request extra frames, recover the window or restart it.

- `~/.config/happening/debug.log`: `AppDiagnostics` heartbeat every 30 seconds,
  lifecycle and metrics changes, pointer-down counts, frame counts/age, wall-clock
  gaps and monotonic uptime. Startup includes version, PID and build mode.
  Flutter/platform errors include their exception and stack trace.
- The user journal: `HappeningDiagnostics GTK heartbeat` every 30 seconds,
  counting native GTK view draws and the age of the last draw. This runs
  independently of Dart. For a toolbox shell, inspect it with:

  ```bash
  flatpak-spawn --host journalctl --user --grep='HappeningDiagnostics' --since today
  ```

Before restarting a frozen instance, save both logs and the approximate freeze,
sleep and wake times. Compare the last healthy heartbeats with the frozen state:

| Evidence | What it narrows down |
| --- | --- |
| GTK heartbeat continues, Dart heartbeat stops | Dart/engine task execution needs investigation. |
| Dart heartbeat continues, frame count stops | Check lifecycle, `framesEnabled`, frame scheduling and raster output. |
| Both heartbeats continue; frame/draw counts advance | Check presentation, window geometry and input routing. |
| Both heartbeats stop while the process remains alive | Inspect native main-loop/thread stacks. |
| Large wall-clock gap after sleep | Correlate with host suspend/resume timestamps; the gap alone does not prove a defect. |

These are investigation clues, not conclusive diagnoses. Input logs contain
counts and ages, not typed text or pointer coordinates.

On 2026-12-03 the installed 1.6.1 Flatpak was still alive but frozen after an
overnight suspend (22:49:16 to 10:55:37). Captured native main/raster stacks
showed idle event loops rather than an obvious GPU wait. The prior release
logged only startup information, so it could not establish exactly when or
why drawing stopped. The root cause remains unconfirmed.

**F-35 update (2026-12-05):** Isolated `66s` headless `mutter` Xwayland release
and debug validation confirmed steady `AppDiagnostics` + GTK
`HappeningDiagnostics` heartbeats, `DOCK` / `55px` strut preservation, and zero
`[ERR]`/`[WRN]` entries ([NATIVE_FINDING.md](sprints/F-35-reliability/NATIVE_FINDING.md),
[PHASE12_UAT_RESULTS.md](sprints/F-35-reliability/PHASE12_UAT_RESULTS.md)), and
Phase 9 added `WindowObservationProbe` rejection when Dart frames advance
while GTK presentation stalls. Real-hardware suspend/resume and `48h` soak logs
remain **`PENDING`** user scheduling; continue capturing both logs before any
freeze restart.
