# F-35 Phase 12 QA Gate: Coordinated Local Desktop Acceptance

- **Reviewer / date:** Trin, 2026-12-05.
- **Verdict: PASS (local executed cases) / PENDING (user-scheduled sleep/wake & soak)** — [PHASE12_UAT_RESULTS.md](PHASE12_UAT_RESULTS.md) accurately records all executed Phase 11–12 scenarios (`UAT-F35-01` through `UAT-F35-04` Release & Debug), preserves exact counts, timestamps, X11 properties, coverage gaps (`app/integration_test/` absent; `xdotool`/`xwininfo` absent), and leaves `UAT-F35-05` honestly **`PENDING`** without forging unattended reliability sign-off.

## UAT Rubric Verification (`LOOP_UAT`)

| Criterion | Grade | QA Assessment |
| --- | --- | --- |
| `REALIS` — Real System Execution | **A** | Executed genuine compiled release (`bobp make build-linux`, `pid=921801`) and debug (`bobp make run-linux`, `pid=943370`) native Linux binaries inside headless `mutter 51.1` Xwayland (`DISPLAY=:2`), plus verified EWMH `_NET_WM_WINDOW_TYPE_DOCK` and `_NET_WM_STRUT_PARTIAL`. Real user hardware sleep/soak remains `PENDING` scheduling. |
| `MATRIX` — Scenario Matrix Coverage | **S** | Every scenario `UAT-F35-01`..`UAT-F35-05` mapped explicitly to `F35-06 AC1–6` with exact counts, durations (`66s` each), verdicts (`PASS` / `PENDING`), and zero omitted failures. |
| `ERGON` — HCI & Ergonomic Audit | **A** | Smith UX review captures ADHD time-awareness impact, clean 10s debug painter progression without display-poll creep, telemetry limits, and refusal to certify unattended readiness while sleep/soak stays unexecuted. |
| `DEFECT` — Defect Handling | **S** | Zero `[ERR]` or `[WRN]` entries observed across release/debug `debug.log` and stdout; early debug run (`task-1998`) that exited `4s` after compile settle was cleanly flagged and re-executed with post-startup `66s` observation (`task-2004`). |
| `GOAL` — Business Value Alignment | **S** | Distinguishes verified local foundations (`730/5/0`, lint exit `0`, isolated X11/GTK checks) from unproven unattended durability per `F35-06 AC6`. |

**Handoff:** `@Switch *sec review phase-12`, followed by `@Morpheus *lead review phase-12`.

rubric LOOP_UAT: REALIS=A MATRIX=S ERGON=A DEFECT=S GOAL=S
