# F-35 Phase 10 QA & UX Gate: Executable Local Native Acceptance Plan

- **Reviewer / date:** Trin (QA) + Smith (HCI / UX review), 2026-12-05.
- **Verdict: PASS** — [UAT_PLAN.md](UAT_PLAN.md) covers all six acceptance criteria (`F35-06 AC1–6`), resolves the missing `app/integration_test/` harness honestly without adding unapproved Makefile targets or fake suites, enforces strict isolation from `PID 237798` and `~/.config/happening/`, states telemetry limitations explicitly, and preserves unscheduled hardware runs as `PENDING`.

## UAT Rubric Self-Check (`UAT`)

| Criterion | Assessment | Verdict |
| --- | --- | --- |
| Every in-scope AC links to scenario with preconditions, steps/task, expected outcome | `UAT-F35-01` (`AC1`), `UAT-F35-02` (`AC2`), `UAT-F35-03` (`AC5`), `UAT-F35-04` (`AC3`), `UAT-F35-05` (`AC4`, `AC6`) all trace directly with concrete commands and observable outcomes. | PASS |
| Executed/planned outcomes, PASS/FAIL/BLOCKED/PENDING & evidence ledger | Planned ledger (§5) initializes every case honestly (`PENDING` prior to Phases 11–12 execution), with explicit stop criteria (§4) and telemetry limitation boundaries (§2). | PASS |
| Negative/rejection paths & isolated non-production environment | `UAT-F35-03` covers Dart-progress + native-stall degraded outcome; `HOME` isolation and separate headless/nested `mutter` Xwayland session isolate test logs/settings/struts from user session and `PID 237798`. | PASS |
| Missing harness & unagreed soak candidates | Explicitly records absence of `app/integration_test/` (blocks naive `bobp make integration-test-linux` false claims) and keeps `1,000` transitions / `20` sleep cycles / `48h` soak as unagreed user-scheduled candidates. | PASS |

## Smith UX / Usability Review (`*user feedback`)

- **HCI alignment:** Focuses Phase 12 user-coordinated testing on ADHD time-awareness dependability — clock currency, visible strip transitions (`expand`/`collapse`, `send-to-back`, `hide`/`show`, `refresh`), and honest degraded presentation over misleading animations.
- **No intrusive automation:** Prohibits silent restarts or automatic host suspend (`systemctl suspend`), preserving user control over live desktop state.
- **Handoff:** `@Switch *sec review phase-10`, then `@Morpheus *lead review phase-10`.

rubric UAT: COVER=S STEPS=S FAIL=S DATA=S EVID=S
