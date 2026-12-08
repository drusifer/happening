# F-35 Phase 11 Lead Review

**Reviewer:** Morpheus · **Date:** 2026-12-05  
**Verdict: APPROVE — Phase 11 local native `frame_sync` spike (`Task 11.1`, `*spike`).**

Prerequisites verified on disk:
- [NATIVE_FINDING.md](NATIVE_FINDING.md) audited against the `FINDING` & `LOOP_SPIKE` rubrics.
- [Trin QA PASS](PHASE11_QA.md) and [Switch Security Gate: No blocking findings](PHASE11_SECURITY.md).
- Clean post-revert diff (`git diff -- app/linux/` shows only baseline `HappeningDiagnostics`) and clean release build (`build/f35-phase11/build-linux-clean.out`, exit `0`).

## Method, Finding & Spike Rubric (`LOOP_SPIKE`)

| Criterion | Grade | Lead assessment |
| --- | --- | --- |
| `TIMEBX` — Timebox Bounding | **S** | Formulated falsifiable question (`frame_sync=FALSE` effect on geometry/strut/cadence/CPU) and executed symmetric `66s` (`>= 2` heartbeat intervals) isolated runs plus controlled stall verification. |
| `DISPOS` — Disposable Isolation | **S** | Isolated compositor (`mutter --headless --virtual-monitor 1920x1080`, `DISPLAY=:2`) and isolated `HOME` protected user desktop/`~/.config/happening/`; temporary C++ toggle completely reverted and clean release bundle rebuilt. |
| `EMPIR` — Empirical Evidence | **S** | Recorded concrete numbers for both arms (`frames 61->91` / `draws 59->89` / `3.2% CPU` vs `frames 31->62` / `draws 31->62` / `3.0% CPU`), `_NET_WM_STRUT_PARTIAL` (`0,0,55,0,... 0,1918`), `_NET_WORKAREA`, and controlled stall probe (`10/10` PASS). |
| `ARTIFACT` — Deliverable Quality | **S** | Structured [NATIVE_FINDING.md](NATIVE_FINDING.md) compares conservative baseline, `frame_sync=FALSE` candidate, and banned private-offset thaw with explicit causal limits and temporary-code disposition. |
| `CLARITY` — Actionable Direction | **S** | Explicitly avoids automatic production selection of `frame_sync=FALSE` from 66s virtual-monitor pacing alone, reserving it as a documented candidate pending hardware suspend/soak data. |

## Next

Mouse marks Task `11.1` and Phase 11 gate cells `[x]` in `task.md` (`15/16 = 93.75%`), closes Phase 11, and opens **Phase 12 (`12.1` · F3 · `*uat`)** for Smith and Trin to execute local debug/release verification and record user-scheduled hardware gates honestly.

rubric LOOP_SPIKE: TIMEBX=S DISPOS=S EMPIR=S ARTIFACT=S CLARITY=S
