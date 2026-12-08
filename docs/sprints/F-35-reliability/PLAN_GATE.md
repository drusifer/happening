# F-35 Morpheus Step 3a: Execution plan review

**Reviewer:** Morpheus · **Date:** 2026-12-03  
**Verdict: APPROVE — Mouse may open Phase 1.**

One bounded artifact pass over root `task.md`, the approved architecture and
Smith/Switch design verdicts using `agents/templates/_template_task.md`.
No production source navigation, tests, builds or runtime actions performed.

| PLAN dimension | Verdict | Evidence |
| --- | --- | --- |
| SIZE | PASS | Twelve phases contain one or two executable tasks each. Calendar core/UI, pure visibility move/authority fix, and pure native move/routing/observation are separate increments. |
| GATE | PASS | Existing SDLC Stage0 is confirmed; no new toolchain is selected. A new native harness/target requires Tank preflight; Tank conformance bookends closeout. Every phase requires Trin → Switch → Morpheus in that order. |
| VERIF | PASS | Each task names focused `bobp make` commands or concrete artifact/visual/native inspections. Code gates require full tests/lint; pure moves require green before/after with unchanged assertions. |
| ALIGN | PASS | Tasks trace F35-01–06, architecture A–F and baseline triage. No production workaround, new alert/recovery policy or publishing is implied. Unfinished F-33 is linked to its preserved board. |
| OWNER | PASS | Sequential Neo file ownership is explicit. Trin verification, Smith visual/UAT, Switch security, Tank tooling and Oracle/Mouse/Cypher closeout remain with their specialists. |
| LEVEL | PASS | L2 fixture/characterization and focused review work is separated from L3 contract/migration work. Cross-boundary L3 tasks have narrow deliverables and phase preflights; growth requires replanning rather than an unsplit L4 change. |

The two existing golden failures have no waiver. Phase 1 preserves both cases,
requires semantic fixture assertions, inspects any justified reference correction
and obtains Smith image approval before a full green baseline. Phase 5 first
characterizes behavior, then performs the pure move; Phase 6 changes ownership and
cancellation separately. Phase 7 moves native helpers without routing changes;
Phases 8–9 explicitly correct routing and evidence semantics.

Implementation may begin with Phase 1 only. Later phases remain closed until
their preceding gate chain passes. Per-phase preflight must resolve named getter,
animation and source-cap uncertainties before touching that slice; this approval
does not turn an unverified assumption into a native fact.

Local native/manual/soak acceptance remains pending. The integration-test entry
does not yet exist and must be resolved or recorded as a coverage gap before an
integration command is treated as evidence. Native A/B, sleep/wake scheduling and
proposed counts/durations require the reviewed procedure and owner coordination.
Preserve PID237798; no current-process restart or installation is authorized.
Deterministic passes alone do not approve dependable unattended use.

rubric PLAN: SIZE=PASS GATE=PASS VERIF=PASS ALIGN=PASS OWNER=PASS LEVEL=PASS
