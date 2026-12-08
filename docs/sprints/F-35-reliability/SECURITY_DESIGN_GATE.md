# F-35 Security Design Gate

**Reviewer:** Switch · **Date:** 2026-12-03  
**Verdict:** No blocking findings — design only.  
**Prerequisite:** [Smith Gate 2 APPROVE](ARCHITECTURE_GATE.md), confirmed before this verdict was recorded.

Reviewed [architecture](ARCHITECTURE.md) §§2–8 and [stories](USER_STORIES.md)
F35-02/03/05 against [SDLC](../../SDLC.md). Bounded manual artifact review;
implementation and native acceptance remain pending. No findings or risk acceptance.

The assets are appointment confidentiality, current-account schedule integrity and
bounded execution availability. Boundaries are the existing authenticated provider,
account/selection ownership, asynchronous completion, native execution and diagnostics.
Relevant threats are cross-account disclosure, obsolete-result publication,
resource exhaustion, overlapping native effects and sensitive error leakage.

| Design boundary | Assessment and required implementation contract |
| --- | --- |
| Retained calendar data | PASS: memory-only last-good events retain source/coverage/success facts. Account replacement/sign-out clears old visible data; selection removal immediately excludes removed sources. No new persistence. |
| Late asynchronous results | PASS: account session, source generation, coverage and per-source attempt determine publication eligibility. Retired or older results cannot commit; timeout/disposal invalidates publication rights. |
| Hung provider work | PASS: 15s logical expiry releases refresh progress without pretending to cancel transport. Raw work is capped at two futures/source and eight/session, including retired controllers; capacity returns unavailable/busy rather than accumulating retries. |
| Native execution | PASS: one mutation lane; timed-out raw work quarantines that lane until drained, with fresh readback before current work resumes. Commit fencing, disposal and surface/generation identity exclude obsolete confirmation. Permanently hung work remains unavailable, without retry storms or private GTK manipulation. |
| Logging and errors | PASS: opaque generations and categorized summaries; tokens, event payloads and raw provider errors are excluded from diagnostic/UI summaries. Existing authentication and endpoint boundaries remain. |

No dependencies, endpoints, persistence, cryptography or privilege changes are
proposed. Scans, credential searches, code/runtime changes, tests, builds and git
actions were not performed. Per the owner and SDLC, automatic Gitleaks precommit
remains the secret check; this verdict does not claim a new scan result.

| Who | Next action | Trigger |
| --- | --- | --- |
| Mouse | Plan bounded implementation phases preserving these contracts. | Design gate complete. |
| Neo | Implement ownership/fencing, session-wide raw-work accounting and safe summaries. | Relevant phase preflight and implementation. |
| Trin | Verify old account/selection/attempt rejection, retired-owner cap accounting, disposal and timeout quarantine. | Relevant phase verification. |
| Switch | Re-review implemented data/resource/native/logging boundaries. | Each scoped phase security gate. |

Planning may proceed. This does not establish runtime reliability or unattended-use readiness.

security gate (design): No blocking findings

Severity: Info | Verdict: No blocking findings | Owner: Mouse
