# F-35 Phase 3 Security Gate

**Reviewer:** Switch · **Date:** 2026-12-03  
**Verdict:** No blocking findings. Recorded after the conductor confirmed
[Trin QA PASS](PHASE3_QA.md), all 11 scoped checks, final 667 tests passed /
5 existing skips / 0 failures, and lint PASS.

## Scope and method

One bounded manual diff pass covered `calendar_controller.dart`, new
`schedule_snapshot.dart` and `calendar_fetch_budget.dart`, optional explicit
coverage in `calendar_service.dart`, minimal account ownership in `app.dart`,
and relevant regression coverage. A focused follow-up reviewed only the refrozen
monotonic-deadline correction. Subsequent guard braces/import ordering were
reported as style-only. Existing unrelated diagnostics were preserved.

Assets are appointment confidentiality, account-scoped schedule integrity and
bounded transport availability. Reviewed threats are cross-account disclosure,
removed-source reappearance, obsolete/expired publication, raw-request exhaustion
and provider-error leakage. Authentication protocol, client ownership and
provider endpoints are unchanged; no dependency, persistence or privilege is added.

## Boundary assessment

| Boundary | Assessment |
| --- | --- |
| In-memory knowledge | PASS: immutable source/schedule snapshots retain last-good events, original success time and coverage on failure. Successful-empty clears only the eligible source. Unknown/all-failed is distinct from successful-empty; the transitional list projection emits null when retained knowledge disappears. Coverage does not claim provider completeness. |
| Account and selection isolation | PASS: current controller generation, attempt identity and latest attempt govern publication. Selection removes excluded sources immediately; disposal retires attempts and clears facts. Sign-out changes the opaque epoch, disposes the old controller and clears visible account state before awaiting auth cleanup. Mounted/epoch guards reject obsolete startup/sign-in continuations; the account-only builder key resets retained stream state across accounts. |
| Raw-request permits | PASS: one app-owned budget is shared across replacement/retired controllers. Limits are two raw requests per opaque epoch/source and eight globally. Permits release idempotently only from the original raw success/error callback, never from logical timeout, selection retirement or disposal. Exhaustion records unavailable rather than queuing unbounded requests. |
| Deadlines and late completion | PASS: 15s logical expiry settles attempts independently of transport. A monotonic per-attempt deadline is checked before accepting both success and failure, including completion before an overdue timer callback. Overdue completion retains last-good facts and cannot advance knowledge. Retired/older results have no publication rights. |
| Errors and external effects | PASS: raw errors have handlers installed immediately and are consumed even after retirement. New fetch diagnostics use a generic categorized message, excluding provider error objects, event payloads and credentials. Explicit coverage preserves the existing provider query boundary; there is no unexpected external call or shared-client cancellation. |

## Findings and next action

No security findings or risk acceptance. Asynchronous budgets do not interrupt a
blocked synchronous process; permanently hung raw calls can exhaust the bounded
budget. Freshness UI/atomic snapshot consumer migration remains Phase 4, and
native/manual/soak and unattended-use acceptance remain pending.

Switch ran no tests, builds, scans or credential searches and made no application,
runtime or git edits. Execution evidence belongs to Neo/Trin. Per the owner and
[SDLC](../../SDLC.md), automatic Gitleaks precommit remains the secret check;
this report claims no new scan result.

**Next:** Morpheus performs the bounded Phase 3 lead review before Mouse opens
the next phase. Re-review is required if account, publication or permit ownership changes.

security gate (phase 3): No blocking findings

Severity: Info | Verdict: No blocking findings | Owner: Morpheus
