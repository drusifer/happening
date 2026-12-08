# F-35 Phase 2 Security Gate

**Reviewer:** Switch · **Date:** 2026-12-03  
**Verdict:** No blocking findings. Recorded after the conductor confirmed
[Trin QA PASS](PHASE2_QA.md), six acceptance criteria and final full-suite/lint PASS.

Bounded manual diff review covered `async_gate.dart`, `request_result.dart`,
`strip_controller.dart`, minimal WindowService typed callback/placement-error
propagation, result-aware timeline continuations and their contract tests. One
focused follow-up covered the final hover-budget change. Prior diagnostics from
the initial working-tree patch were excluded from this phase's changes.

The protected assets are truthful request settlement, bounded local execution
and current-owner state publication. Relevant threats are indefinite waiters,
unbounded queued work, late state commits and failures mislabeled as success.

| Boundary | Assessment |
| --- | --- |
| Resource bounds | PASS: each AsyncGate retains one active raw handler and one latest queued request, with bounded deadline timers. Default settlement budget is 20 seconds from submission. Shared monotonic elapsed time includes hover grace; remaining budget cannot extend the configured budget. Expired submissions allocate no handler/timer. |
| Disposal and late completion | PASS: terminal outcomes revoke commit rights; disposal settles active/queued/hover waiters and cancels deadline/grace timers. Controller publication checks current context and disposal after awaiting work. |
| Raw-work quarantine | PASS within each gate: timeout returns a typed failure while the raw handler remains active; new submissions return unavailable until it drains. No overlapping replacement handler is launched. Timeout does not cancel raw work or interrupt synchronous native calls. |
| Failure propagation | PASS: unsuccessful work is not cached as success; identical failures remain retryable. The placement batch preserves its first error through compensation/coalesced success. Background placement errors are consumed, and widget continuations inspect typed completion. |
| Logging and external boundaries | PASS: new result summaries contain operation labels, request IDs and outcome/failure enums. Existing native exception diagnostics remain; this path introduces no calendar payload/auth handling or unexpected external call. No new dependency, endpoint, persistence or privilege is introduced. |

No security findings or risk acceptance. The existing placement/native routing,
physical-presentation observation and later ownership migration remain outside
this gate; per-gate quarantine does not certify global native serialization.
Native/manual/soak and unattended-use acceptance remain pending.

Switch ran no tests, builds, scans or credential searches and made no application,
runtime or git edits. Test/lint evidence belongs to Neo/Trin; automatic Gitleaks
precommit remains the owner's authorized secret check, with no new scan claimed.

**Next:** Morpheus reviews Phase 2 before Mouse opens the next bounded phase.

security gate (phase 2): No blocking findings

Severity: Info | Verdict: No blocking findings | Owner: Morpheus
