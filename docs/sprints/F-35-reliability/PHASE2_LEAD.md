# F-35 Phase 2 Lead Review

**Reviewer:** Morpheus · **Date:** 2026-12-03  
**Verdict: APPROVE — Phase 2 truthful request settlement.**

Prerequisites: [Trin QA PASS](PHASE2_QA.md), then
[Switch No blocking findings](PHASE2_SECURITY.md), persistence confirmed by the
conductor before this verdict. Bounded review of the new gate/result/controller,
result-aware widget continuations, approved service error plumbing and regression
diffs against [repair evidence](REQUEST_SETTLEMENT_REPAIR.md). Preserved earlier
diagnostic edits; no broad audit, tests, source edits, scans or runtime actions.

| F35-02 criterion | Lead assessment |
| --- | --- |
| AC1 Retry after failure | PASS. Success cache is invalidated when work starts and written only after current success; failed identical and partial-effect retries execute. |
| AC2 Matching callers await outcome | PASS. Current active/pending requests share the real settlement and ID; no premature completed result. |
| AC3 Distinct outcomes | PASS. Completed/superseded/failed/disposed propagate to consumers. Result carrier preserves noncompletion through the old void callback boundary. |
| AC4 Bounded settlement/disposal | PASS. Submission budget is 20s with monotonic clock injection; hover's 250ms grace consumes that budget. Expired submissions start neither handler nor timer. Disposal settles active/joined/queued callers; refresh has a bounded private workflow gate. |
| AC5 Late work fenced | PASS within this phase's cooperative boundary. Context invalidation prevents obsolete successful cache/controller publication; timed-out raw work quarantines its gate until drain. Late refresh collapse cannot start placement. No cancellation or synchronous-FFI interruption is claimed. |
| AC6 Existing policy and observable failure | PASS. Last-wins, forced subsequent execution and hover grace remain covered; widget success-only continuations inspect outcomes and expected failure is reported. Direct focus/native ownership remains later work. |

The private refresh gate serializes and bounds refresh attempts only; it does not
create the global native executor. The approved placement correction latches the
first error for the existing coalesced batch, retains existing one-shot
compensation and does not erase failure after a later pass succeeds. All batch
joiners conservatively receive noncompletion; the next lane can retry. Background
display/metrics submissions consume the propagated errors. Native execution
bodies and routing were not migrated in this slice.

Verified current-code evidence: window directory **173 passed**, hide **12 passed**,
focus **7 passed**, full suite **648 passed / 5 existing macOS-only skips / 0
failed**, lint **PASS** with zero analysis/unused-file issues and 114 files/zero
format changes. Expected-red evidence reproduced the original gate/controller
defects before correction. No checks or thresholds were disabled.

`AsyncGate.send` now has a nonfatal complexity warning (25); this is explicit
maintainability debt alongside the two prior strip warnings, not hidden by a
suppression. The narrow result/state contract remains reviewable; do not grow it
into a generic framework during later phases.

Legacy native method bodies already entered can continue after caller timeout.
Global native ownership, per-command deadlines/observations, authoritative view
animation and native/physical presentation acceptance remain later gates. This
approval does not certify the GTK freeze fixed or dependable unattended use.

**Next:** Mouse may close Phase 2 and open Phase 3. Account/snapshot generation
and bounded raw-fetch accounting must be session-wide, including retired owners.
Minimal `app.dart` account-epoch/budget ownership and retirement-before-sign-out
plumbing is accepted in Phase 3; snapshot consumer/freshness layout stays Phase 4.
Matching fake coverage-parameter signatures may migrate atomically without changing
their fixture behavior. Existing auth protocol/client ownership stays unchanged.

rubric LOOP_IMPL: TFIRST=PASS VERIF=PASS MODUL=PASS REGRESS=PASS BUDGET=PASS
