# F-35 Phase 7 Lead Review

**Reviewer:** Morpheus · **Date:** 2026-12-05  
**Verdict: APPROVE — Phase 7 pure native helper and explicit-input extraction (`Task 7.1`).**

Prerequisites verified on disk:
- [PHASE7_REFACTOR_PLAN.md](PHASE7_REFACTOR_PLAN.md) boundaries and Two-Hats invariants respected.
- [Trin QA PASS](PHASE7_QA.md) (4/4 parity checks PASS, 0 failures).
- [Switch Security Gate: No blocking findings](PHASE7_SECURITY.md).
- Pre-move green baseline (`build/f35-phase7/pre-window.out` **192/0**, `pre-test.out` **712/5/0**, `pre-lint.out` **PASS**) and post-move parity evidence (`build/f35-phase7/post-window.out` **192/0**, `post-test.out` **712/5/0**, `post-lint.out` **PASS** — 0 analyzer issues, 0 unused files, 122 files formatted / 0 changed, only the 3 pre-existing complexity warnings).

## Architecture & Refactoring Rubric Assessment (`LOOP_REFACTOR`)

| Criterion | Grade | Lead assessment |
| --- | --- | --- |
| `TWOHAT` — Two-Hats Invariant | **S** | 100% pure structural extraction. `executeNativeStep` is strictly a pass-through; zero Phase 8 single-lane routing, `reapplyHandler` removal, or Windows mode callback replacement, and zero Phase 9 readback/timeout changes were mixed in. |
| `BASELN` — Baseline Verification | **S** | Trin recorded `pre-window.out` (`192/0`), `pre-test.out` (`712/5/0`), and `pre-lint.out` (`PASS`) immediately before any `app/lib/` extraction edits began. |
| `PARITY` — Behavioral & Test Parity | **S** | All 712 pre-move assertions (including 192 window tests) pass unmodified after formatting (`post-window.out`, `post-test.out`), with zero Phase 7 test edits and zero new analyzer/complexity/format issues (`post-lint.out`). Exact `DEC-009` / `DEC-012` platform ordering is preserved. |
| `DESIGN` — Design Improvement | **S** | Introduces clean `@immutable WindowExecutionInputs`, `captureExecutionInputs()`, explicit `*WithInputs` delegates, and the `executeNativeStep` seam across `WindowService`, `LinuxWindowService`, `WindowsWindowService`, and `MacOSWindowService` while preserving backward compatibility for every `@protected` hook and test fake. |
| `ATOMIC` — Micro-Step Cadence | **S** | Bounded 1-task pure move touching only `WindowService` and its three platform subclasses, verified immediately before and after via serial `bobp make` checks. |

## Phase 8 Readiness

The explicit-input and executor seam is now cleanly in place across `WindowService` and its platform subclasses. Phase 8 (`8.1`: sole native mutation lane, removal of `reapplyHandler` and `_runPlacementLane`, in-lane replacement of reentrant `onWindowModeChanged → reassertAppBar`, startup exclusive ownership & disposal fences) is ready to open under Mouse. Live process `PID 237798` and all incident artifacts remain preserved; no build/deploy/commit/push performed.

**Next:** Mouse may mark Task `7.1` and Phase 7 gate cells `[x]` in `task.md`, close Phase 7 (`11/16` tasks complete), and open Phase 8 (`8.1` E2 `*fix`).

rubric LOOP_REFACTOR: TWOHAT=S BASELN=S PARITY=S DESIGN=S ATOMIC=S
