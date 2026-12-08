# F-35 Phase 3 QA: scoped calendar knowledge and bounded refresh

- **Reviewer / date:** Trin, 2026-12-03.
- **Verdict: PASS** for all 11 scoped Phase 3 checks. No blocking QA findings.
- **Scope:** Tasks 3.1–3.2, F35-03 AC1–3,5–7 foundations, architecture §5 and the approved minimal app lifetime-budget/account-retirement plumbing. Full snapshot UI/freshness/details/retry acceptance (AC4) remains Phase 4.
- **Method:** Independent review of the conductor-frozen implementation, its one refrozen deadline delta, named test assertions and final captured self-validation evidence against accepted stories/task board/architecture. Reused exact successful evidence; Trin ran no tests/builds or production operations.

## Acceptance matrix

All final case verdicts below follow the named source/assertion trace and successful final focused/full/lint evidence recorded in this report. Test executions belong to Neo; Trin independently reviewed their evidence without rerunning unchanged code.

| Case / trace | Preconditions and review scenario | Required observable outcome | Final evidence / verdict |
| --- | --- | --- | --- |
| C1 last-good retention; AC1 | Accept source A with events, success time and coverage; fail its next fetch. Inspect immutable snapshot and transitional event publication. | A retains exactly its accepted events/success time/coverage, while attempt status reports failure/stale knowledge. Failure is distinct from successful-empty. | PASS |
| C2 source-local successful-empty; AC2 | Establish A/B data, then A succeeds with empty while B fails. | Only A's facts clear and its success metadata advances; B's last-good facts and metadata remain. Combined data and status belong to one snapshot revision. | PASS |
| C3 partial/all-unknown outcomes; AC3 | Mix per-source success/failure; separately fail all initial sources with no accepted data. | Available accepted facts publish with partial-failure metadata; all-initial-failure is unavailable/unknown, never a successful empty schedule. Transitional list consumers cannot turn unknown failure into successful-empty. | PASS |
| C4 immutable ordered publication; tasks 3.1/architecture | Use primary plus selected sources, duplicates across sources, and snapshots retained before later refresh. | Published source/list data cannot mutate afterward. Primary/selected order and existing bare event-ID dedup winner remain stable; rotated admission does not reorder published events. Facts/outcomes/coverage publish atomically per revision. | PASS |
| C5 coverage/query contract; task 3.1/architecture | Inject hermetic query capture for a chosen local calendar day and accepted response; inspect provider translation regression cases. | Preserve the existing local-midnight → UTC query start and 48-hour horizon, and event/provider translation. Accepted source coverage describes that attempted query; failed attempts do not overwrite last-good coverage. No new clock-dependent expectation or changed identity semantics. | PASS |
| C6 source/cycle deadlines; AC5,7 | Hold primary raw work, allow selected source to finish; advance injected monotonic time to source expiry and cycle bound; retry with the original raw future still held. | Other sources progress independently. Each accepted source attempt expires at 15 seconds; logical refresh cycle settles within 16 seconds. Only nonexpired active attempts join; old expired raw work cannot hold the logical slot or later publish. Calendar progress does not wait for window reconciliation. | PASS |
| C7 bounded raw resources across retirement; task 3.2/security design | Hold raw calls across retries and retired controllers using the same app-lifetime budget. Exercise two calls per source and eight globally; dispose owners and expire timers before releasing raw futures. | Raw admission never exceeds 2 per source / 8 app-wide, including retired owners. Timeout/disposal releases logical publication rights, not raw occupancy. Capacity releases only when original raw work actually drains. Over-cap sources return explicit unavailable/busy, retain last-good data, and create no retry queue or shared OAuth-client cancellation. | PASS |
| C8 fair admission with stable output; task 3.2 | Configure more than eight selected sources, saturate capacity, then allow later cycles/admissions. | Admission rotates so the same first sources cannot permanently starve later sources. Unscheduled sources are explicit unavailable and retain facts. Primary/selected output order and dedup are unchanged by admission order. | PASS |
| C9 attempt/selection fences; AC5,6 | Complete an older same-generation attempt after a newer one, remove/re-add a selected source, and dispose a controller while old raw work remains held. | Attempt ID plus source/selection generation and owner eligibility prevent obsolete publication. Removed-source facts disappear immediately; old work cannot repopulate them or notify after disposal. Legitimate raw occupancy remains charged until drain. | PASS |
| C10 account/app lifecycle; AC6 and approved app plumbing | Hold old-account fetches, start sign-out/account replacement before its async work resolves, then complete old work; unmount while initial authentication/controller start is pending. | Old controller publication rights and visible retained account data retire before awaiting sign-out. Account epoch plus mounted checks prevent stale controller start/replacement. StreamBuilder account key resets retained AsyncSnapshot data. App-lifetime budget survives controller replacement; no cross-account appointment leak. | PASS |
| C11 actual time remains independent; AC7 foundations | Hold/fail calendar refresh while advancing the clock in appropriate hermetic controller/app fixtures; inspect calendar/window dependencies. | Calendar failure does not block actual-time/countdown input progression or await native placement. Existing countdown/audio behavior remains covered. This is deterministic state evidence, not physical presentation or Phase 4 freshness UI acceptance. | PASS |

## Saved reproduction

`build/f35-calendar-red.out` records Neo's tests-first run:
`bobp make test FILE=test/features/calendar/calendar_controller_test.dart`.
Result: **14 passed / 2 expected failures**:

1. `a hung primary does not block a selected source`: expected two started source fetches, observed one.
2. `service error on refresh retains last-good events`: expected event `e1`, observed an empty list.

The old start-on-error test passed by accepting an empty list. That historical behavior is not a waiver for the accepted unknown-versus-successful-empty contract; final tests must explicitly characterize the new truthful outcome.

## Reviewed source and test trace

The initial frozen source/test pass covered immutable snapshot/coverage values, app-session budget, calendar controller/service and minimal app lifecycle/fake signature changes. Concrete trace:

| Matrix cases | Inspected assertions and implementation |
| --- | --- |
| C1–C2 | `success-empty clears only its source; failed source retains all facts` asserts source-local replacement, retained other-source success/coverage, immutable prior snapshots and unmodifiable maps/lists. `service error on refresh retains last-good events` retains `e1`. `CalendarSourceSnapshot.settled` preserves accepted facts; success installs events/coverage/time together. |
| C3 | `all-failed and unknown preserve their independent meanings` distinguishes all-failed/no-knowledge from all-failed/retained-knowledge. `successful empty is accepted knowledge without completeness claims` covers accepted empty. Controller `lastEvents` is null when no selected source has accepted knowledge; `_emitEvents` emits that null to clear an older list. |
| C4 | `published revisions combine source facts with the matching event list` checks revisions 1/2/3, early secondary success and final primary-first order. Snapshot constructors copy maps/lists; flatten preserves source insertion order and first bare ID. Rotation test preserves primary's duplicate winner and original selected order. |
| C5 | `coverage changes retire old attempts and keep old coverage facts` verifies unknown current coverage with retained prior coverage, exact local-midnight UTC start / 48-hour horizon and rejection of late old-coverage data. Hermetic HTTP regression `explicit coverage is the exact provider query and preserves translation` checks query flags, source metadata, task/time translation and deliberately unread next-page token; requested coverage never certifies source completeness. |
| C6 | `15s expiry releases logical cycle; raw work keeps permits` proves selected success progresses while primary hangs, the cycle remains pending at 14 seconds and settles at 15, later attempts proceed and old results cannot revise current facts. `metadata hang expires the entire raw source without closing OAuth` includes both event and metadata work under the same attempt/permit. Final monotonic deadline check and regression also pass, as described below. |
| C7 | `two hung raw calls per source reject a third until raw drain`, `retired accounts share eight raw permits across all owners`, `same-account replacement cannot reset its per-source raw cap`, and disposal case assert caps across deadline/disposal/replacement, late-error consumption and permit release only at raw drain. The budget keys per-source occupancy by opaque account epoch/source while total occupancy spans all owners. Only original raw success/error callbacks release permits. |
| C8 | `admission rotates beyond eight sources without changing event order` uses primary plus nine selected sources; first cycle admits eight, next begins at the rotated cursor and reaches every configured source. Source-map/event order and primary duplicate winner remain stable. |
| C9 | `selection removal is synchronous and rejects removed late data`, coverage-generation case, same-generation old-result case in the 15-second expiry test, and `dispose settles waiters, clears facts and fences late errors`. Publication requires current owner, source generation, identical active attempt and latest attempt ID; retiring attempts cancels logical timers/completes waiters without releasing raw permits. |
| C10 | App cases: `sign-out clears account publication before auth cleanup awaits`, `late sign-in result cannot revive a retired account epoch`, `late restored auth after app disposal cannot start calendar`, and `removing last known source clears events without resetting hidden strip`. Production app owns one lifetime budget, retires/clears before awaiting sign-out, checks mounted/epoch on late auth completion and keys only StreamBuilder by account epoch. Removing the only known secondary while primary is unknown emits null, displays loading rather than successful-empty, retains the identical TimelineStrip state and stays hidden. |
| C11 | Source review finds no native/window dependency in calendar refresh; sources start independently and calendar deadlines/metadata failures do not await placement. The app's existing clock injection remains unchanged; the final full suite includes existing clock/countdown regressions. No new physical presentation or full freshness UI scenario is claimed. |

The conductor lifted freeze only for a known final deadline correction: a raw-completion microtask can run before an overdue timer callback. Trin reviewed the refrozen delta: an injected elapsed function defaults to a Stopwatch; each attempt captures its monotonic expiry, and `_finishAttempt` converts post-deadline success or error to a deadline outcome before installing accepted facts or publishing. Its retained-facts path is unchanged. Original raw callbacks still release actual permits; logical expiry alone does not.

`build/f35-calendar-elapsed-red.out` records the tests-first focused command `bobp make test FILE=test/features/calendar/calendar_controller_test.dart ARGS="--plain-name 'elapsed deadline'"`: 0 pass / 1 expected failure, expected deadline but observed success. The corrected `elapsed deadline rejects raw success before delayed timer delivery` injects 16 elapsed seconds without a wall wait/busy loop, completes raw work ahead of timer delivery and asserts deadline/null knowledge. The final 89-case calendar run and 667-pass full suite include this correction; the earlier 666-pass suite predates it and is not final verification. Braces/import-order-only lint corrections after the full run do not alter behavior; no redundant full rerun is required.

## Final execution evidence

Independent review uses [Neo's final repair report](CALENDAR_SNAPSHOT_REPAIR.md) and the saved successful executions, without Trin rerunning tests:

| Exact Neo command | Saved log | Result |
| --- | --- | --- |
| `bobp make test FILE=test/features/calendar` | `build/f35-calendar-green.out` | 89 passed; includes retained-knowledge, caps/retirement, query/translation and final monotonic-deadline regressions |
| `bobp make test FILE=test/features/timeline/app_integration_test.dart` | `build/f35-calendar-app-green.out` | 6 passed; includes four new app lifecycle/unknown-clear cases |
| `bobp make test` | `build/f35-calendar-tests.out` | 667 passed / 5 skipped / 0 failed, post-deadline correction |
| `bobp make lint` | `build/f35-calendar-lint.out` | PASS: analysis 0 issues, no unused files, format 116 files / 0 changed; three prior metrics warnings, no new calendar warning |

The five existing Linux skips are the macOS-only ASWebAuth cases in `test/features/auth/oauth_redirect_handler_test.dart`: start redirect, successful callback, user cancellation, unrelated platform failure and no-op cancel, each guarded by `skip: !_isMacOS`. No new skip or macOS/Windows pass is claimed.

The accepted Phase 3 transitional list distinguishes null/no accepted knowledge from accepted empty projection. It cannot describe every source's freshness. All-initial-failure remains the existing loading view, and retained stale data still lacks visible status until Phase 4; this is explicitly not F35-03 AC4 completion. Native presentation and provider pagination completeness remain unproved.

## Results and handoff

**11 scoped checks PASS; 0 FAIL; 0 BLOCKED.** Full suite: 667 passed / 5 existing platform skips / 0 failed. Lint passes with no check/threshold suppression. The three prior nonfatal metrics warnings (`AsyncGate.send` and two TimelineStrip builders) remain; no new calendar warning is reported. The earlier deadline defect has a saved tests-first reproduction and permanent injected-time regression; final green evidence includes its correction.

Handoff: `@Switch *sec review Phase3`, then Morpheus lead review before Mouse opens Phase 4. This is a Phase 3 foundation gate, not completion of the full F35-03 story: freshness/details/retry UI/usability remain Phase 4. Permanent transport hangs can exhaust the bounded raw budget; provider-wide completeness, native GTK physical presentation, sleep/wake/soak and other desktop-platform execution remain unverified. Same-isolate timers cannot interrupt blocked synchronous code.

Trin changed only this report, Trin state and protocol chat/derived diagram. Incident evidence, Phase 1 references, PID 237798 and other contributors' work were preserved; no tests/builds/runtime/source-control/deployment action occurred. Codex is outside `trace-annotate` coverage, so no numeric TES is claimed.
