# F-35 Phase 3 Lead Review

**Reviewer:** Morpheus · **Date:** 2026-12-03  
**Verdict: APPROVE — Phase 3 scoped calendar knowledge and bounded refresh.**

Prerequisites: conductor-confirmed persisted [Trin QA PASS, 11 cases](PHASE3_QA.md),
then [Switch No blocking findings](PHASE3_SECURITY.md). Reviewed the bounded new
snapshot/budget/controller/service/app changes and regression evidence in
[the repair report](CALENDAR_SNAPSHOT_REPAIR.md), preserving earlier work. No
production edits, test reruns, builds, scans or runtime actions by this review.

| F35-03 criterion / phase boundary | Lead assessment |
| --- | --- |
| AC1 Last-good retention | PASS. Failure/deadline/capacity preserves immutable source data, success time and requested coverage; later outcome remains explicit. |
| AC2 Successful-empty | PASS. Eligible empty success replaces only that source and advances its success metadata; another source's failure cannot clear it. |
| AC3 Partial/all failure | PASS for foundations. Snapshot facts distinguish knowledge, unknown coverage, partial/all failure, pending and successful-empty. Nullable transitional projection cannot express all freshness facts; Phase 4 must consume snapshots. |
| AC4 Visible freshness/retry | NOT COMPLETED HERE. Initial unavailable knowledge still renders the existing loading view; retained stale data lacks final visible status. Full/mini freshness/details/retry and Smith approval remain Phase 4. |
| AC5 Finite attempts / late exclusion | PASS. Concurrent starts, 15s logical deadline and bounded cycle, source generation/attempt identity and monotonic expiry checks exclude obsolete publication. Late raw success or failure cannot beat delayed timer delivery. |
| AC6 Account/source isolation | PASS. Selection removal retires excluded facts synchronously. App epoch/mounted fences and retirement before sign-out await prevent old publication. Shared raw budget spans retired owners; disposal/timeout cannot return raw permits. |
| AC7 Time independence | PASS for phase foundations. Calendar refresh does not await window placement; existing clock/countdown behavior remains covered. This dependency check cannot prove physical presentation. |

Raw work is capped at two futures per opaque epoch/source and eight across the
app-lifetime budget. Only actual raw success/error returns a permit, including
after retirement. Capacity rejection is explicit and admission rotation preserves
published source/event order and existing bare-ID dedup. This bounds resources;
it does not guarantee indefinite recovery from stuck transport.

Coverage captures the existing local-midnight-to-UTC plus 48 elapsed hours query
and is passed explicitly. It is requested coverage, not provider completeness:
pagination and named-zone/recurrence enrichment were not introduced. Auth protocol,
endpoints, client ownership, event translation, reminder policy and persistence
remain unchanged.

The nullable projection clears removed last-known data while the account-only
StreamBuilder key preserves the same strip State and hidden state within that
account. A source-generation widget key would reset unrelated visibility/focus/
mute ownership; the regression guards against that coupling.

Final evidence: calendar **89 passed**, app integration **6 passed**, full suite
**667 passed / 5 existing macOS-only skips / 0 failed**; lint **PASS**, analysis
zero issues, no unused files, formatting 116 files/zero changes. Three prior
nonfatal gate/strip complexity warnings remain; no new calendar warnings. Saved
expected-red runs reproduce deletion/serialization defects and the final elapsed
deadline race before correction. No checks were weakened.

**Next:** Mouse may close Phase 3 and open Phase 4. Removing the transitional
nullable-list bridge/getter and mechanically migrating matching tests is accepted
as part of full snapshot consumption, with no fetch-policy change. Preserve the
account-only identity and existing strip state. Mini geometry is not automatically
expanded: demonstrate fit first; any geometry change requires Morpheus and Smith
review separately. Freshness wording/accessibility/real layout still require Smith.

Native GTK presentation, actual pixels, sleep/wake/soak and unattended reliability
remain unverified. Current PID and incident evidence are preserved.

rubric LOOP_IMPL: TFIRST=PASS VERIF=PASS MODUL=PASS REGRESS=PASS BUDGET=PASS
