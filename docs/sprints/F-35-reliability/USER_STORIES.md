# F-35 User Stories: Trustworthy timeline foundations

* **Tier:** 1 — separate stories and architecture because failures cross calendar, application state and native presentation boundaries.
* **Workspace:** existing `main` working tree; source-control publication remains owner-directed under [SDLC](../../SDLC.md).
* **Source:** User's 2026-12-03 reliability requirement, accepted domain-model direction and `/sprint reliability refactor`; [Morpheus review](../../TIMELINE_RELIABILITY_REVIEW.md).
* **Status:** Draft — awaiting Smith Gate 1. Architecture and execution plan follow their required gates.

## Goal

Reduce avoidable ways that Happening can silently misrepresent the user's time or appointments. Deliver explicit domain ownership, correct request and calendar failure behavior, and a smaller verifiable window-transition boundary. Produce local evidence about native presentation failure while keeping an honest distinction between an implemented improvement and dependable unattended-use readiness.

The user depends on this app for ADHD time awareness. A plausible-looking stale strip is a critical failure, not acceptable cosmetic debt. Neither a refactor nor a finite passing test run establishes an absolute reliability guarantee.

## Assumptions made for the owner

- This sprint preserves the existing visual interaction, reminder timing, mute behavior and platform reservation rules unless a story explicitly corrects failure behavior.
- Last-good calendar data is retained in memory for the current account/selection context; this sprint adds no event-data persistence.
- Local implementation and verification are authorized. The observed local instance remains untouched unless the user directs a restart or test; builds do not install or deploy it.
- New notification sounds, external observers/background services, automatic restarts and reminder catch-up changes need separate user/product decisions.
- The first sprint is a foundations increment. Independent failure notification and full reminder isolation remain follow-on work; unattended reliability sign-off remains withheld while those fault-coverage gaps or a reproducible native freeze remain unresolved.

## Commitment and sequence

| Order | Story | Work type | Dependency |
| --- | --- | --- | --- |
| 1 | F35-01 Shared model and trustworthy verification baseline | Specification + separate baseline defect fix | SDLC Stage0 ready |
| 2 | F35-02 Retriable, truthful action outcomes | Defect fix | Agreed terms; can precede structural extraction |
| 3 | F35-03 Appointments survive refresh failures | Defect fix + explicit freshness behavior | Agreed schedule-snapshot contract |
| 4 | F35-04 One owner of visibility intent | Behavior-preserving extraction | F35-01 green baseline, F35-02 |
| 5 | F35-05 Window state reflects observed outcomes | Structural extraction, then separately verified failure-contract changes | F35-04; separate changes/verification for each hat |
| 6 | F35-06 Native failure evidence and local acceptance | Investigation + native acceptance | Characterization can start early; final acceptance follows implemented slices |

Mouse splits these into phases of one to three executable tasks with Trin, Switch and Morpheus gates. This table is scope ordering, not a second task board.

---

## F35-01: Establish shared meaning and a trustworthy baseline

**As a** maintainer protecting users' time awareness,
**I want** shared reliability rules and a passing characterization baseline,
**so that** extraction preserves intended behavior and failures cannot be dismissed as expected noise.

### Acceptance Criteria

1. `docs/DOMAIN.md` defines schedule snapshot, time/countdown, reminder policy and reliability status; maps existing concepts accurately and labels proposed concepts as unimplemented. It separates domain meaning from visibility orchestration and platform presentation evidence.
2. The domain invariants explicitly distinguish successful-empty calendar data from failed fetch, command return from observed presentation, and failure from successful settled state.
3. The two known golden failures follow [baseline triage](BASELINE_TRIAGE.md): fixture/semantic characterization and inspected text-metrics differences are resolved deliberately, with cause, intended behavior and correction recorded. Triage does not prove exact provenance. References are not blindly regenerated or tests removed merely to obtain green output; any intended reference change receives visual review.
4. The complete baseline test suite and lint pass before a behavior-preserving extraction begins. Legitimate platform skips are recorded by platform and reason. An unresolved failure blocks extraction and is reported as a defect, not accepted silently.
5. Existing incident evidence, diagnostics and unrelated pending work remain preserved. The running local app is not restarted or modified by baseline verification.

## F35-02: Retry an action after failure and receive its real outcome

**As a** user changing the strip or retrying a failed action,
**I want** the latest requested action to remain actionable and to settle truthfully,
**so that** a previous failure cannot make an identical retry silently ineffective.

### Acceptance Criteria

1. Given an action fails, requesting the same action again executes a new attempt; failure is not remembered as successful application.
2. Given matching action requests arrive while the original is still executing, their callers observe its actual completion or failure; none is told it succeeded before it finishes.
3. A pending request superseded by newer intent receives a distinct superseded outcome. Completed application, failure and disposal/cancellation are distinguishable to callers and diagnostics.
4. Disposing the owner settles every pending waiter. A documented asynchronous operation/observation deadline produces an explicit failure outcome instead of an indefinitely pending caller.
5. A timed-out or superseded operation that completes later cannot commit obsolete logical state or overwrite newer observed intent. Verification explicitly acknowledges that timing out a Future does not cancel underlying work and cannot interrupt blocked synchronous native calls.
6. Existing last-wins coalescing, forced reapplication and hover grace behavior remain covered. A failure is observable through existing diagnostics and does not falsely advance confirmed state.

## F35-03: Keep known appointments when refresh fails

**As a** user relying on the strip to know what is next,
**I want** known appointments retained with clear freshness information when a calendar cannot refresh,
**so that** connectivity or provider failure does not look like an empty day.

### Acceptance Criteria

1. Given a calendar has successful data, a subsequent failed fetch retains its last-good events and last-success timestamp. The resulting schedule reports that source as stale/unavailable rather than successful-empty.
2. A successful empty response clears only that source's events and records a successful refresh. Failure of another source cannot clear the successfully refreshed calendar or its metadata.
3. Mixed success/failure publishes the available combined schedule with partial-failure information. Failure of all sources with no prior data reports schedule unavailable; it never claims a successfully empty schedule.
4. When rendering works, the user can distinguish current data, retained stale data and unavailable data, see the last successful refresh when one exists, and retry. Smith reviews wording, visibility and accessibility; new sounds or notifications are not implied.
5. A hung refresh has a documented finite asynchronous deadline. Later refresh/selection changes can make progress; late results from an older account or selection generation cannot overwrite the current context.
6. Removing a calendar or changing account removes data that no longer belongs to the current context. Retention must not leak appointments across accounts. `@Switch` reviews this network/account-data boundary.
7. Time/countdown progression continues from actual current time during calendar failure; refreshing data does not wait for window reconciliation. This does not claim physical presentation if the native window is stalled.

## F35-04: Keep visibility coherent through rapid interaction

**As a** user hiding, showing or expanding the strip,
**I want** one coherent interpretation of my latest visibility intent,
**so that** animation, widget and native transition timing do not leave the app contradicting itself.

### Acceptance Criteria

1. The behavior-preserving extraction removes competing logical hidden/shown ownership from the view. The view renders the agreed presentation state and animation progress without maintaining an independent visibility truth.
2. Characterization tests preserve hide/show, expansion, refresh, settings-open, focus-loss, hover grace and countdown/mute behavior throughout extraction; visual design and native platform ordering do not change as incidental cleanup.
3. Show→hide→show and hide→show→hide, including requests during animation or refresh, settle to the latest intent or a distinct failure/superseded outcome. Animation cancellation cannot leave an unresolved caller or permanently veto later intent.
4. Disposal during an animation or transition causes no later widget mutation, notification or native request from the disposed owner.
5. Native rejection/no-op does not silently become confirmed visibility. Introducing or changing this failure contract is a separately tested behavioral correction, not hidden inside the extraction.

## F35-05: Reconcile native changes and distinguish intention from observation

**As a** user whose strip reacts to displays, settings and visibility changes,
**I want** those changes reconciled coherently with truthful completion evidence,
**so that** overlapping native actions cannot silently commit an obsolete or unobserved window state.

### Acceptance Criteria

1. Visibility, refresh, display, font, mode and z-order requests use the architecture's one native-mutation ownership boundary. No path holds its execution lane while waiting for work that can only execute on that same lane.
2. Equivalent desired effects avoid redundant native changes. A structural cleanup preserves existing reserve-before-size, hidden-no-reservation and platform-specific geometry constraints; any revised shadow/decoration behavior is a separate verified change.
3. An applied command, observed native geometry and native presentation progress are distinguishable outcomes/evidence. A setter returning or an advancing Flutter counter alone never certifies that the screen is current.
4. A no-op, mismatch, missing observation or asynchronous deadline expiry produces an explicit failed/degraded/uncertain outcome with actionable diagnostics; it cannot silently report observed success.
5. Late observations for a replaced surface or older transition cannot confirm the current request. Time/calendar processing remains independent of native reconciliation delays.
6. No private GTK-memory offsets, debugger thaw calls, retry storms or silent restart loops enter shipped code. Any supported platform workaround needs its own evidence and native regression gate.

## F35-06: Characterize the native freeze and validate locally

**As a** user deciding whether the reliability changes are safe to depend on,
**I want** evidence from the real local desktop and its failure cases,
**so that** mocked tests or a recovered process are not mistaken for dependable presentation.

### Acceptance Criteria

1. The existing native-clock stall evidence is preserved: active Dart timers/input/frame timings, stopped GDK clock/native progress, plain repaint failure, and diagnostic clock-thaw recovery. Initiating cause remains explicitly unproven unless new evidence establishes it.
2. A local-only GTK frame-sync A/B experiment is specified and performed only after architecture review. Its report distinguishes measured prevention/recovery from an unproven hypothesis and records frame pacing, CPU, geometry/reservation and platform effects. It does not require changing the user's current process.
3. Native acceptance verifies visible time progression, final requested visibility, geometry and reservation through mixed expand/collapse/hide/show/refresh, display changes and idle intervals in local debug and local release builds. Parent draw age alone is not physical-presentation proof; the evidence limitations are stated.
4. Local sleep/wake and longer-use checks are coordinated with the user; the laptop is not automatically suspended and the running app is not silently restarted. Counts, duration, outcomes and open failures are recorded against Morpheus/Trin's approved plan.
5. Include the injected/controlled scenario where Dart frames continue but native presentation progress stops. The result must remain uncertain/degraded rather than reported healthy; missing evidence cannot pass this gate.
6. Any recurrent silent stale timeline blocks dependable unattended-use sign-off. Incomplete native or soak evidence remains an explicit pending acceptance item even if source changes and deterministic tests are complete. No deployment, install, version bump or publication occurs as part of this sprint.

## Follow-on scope and remaining protection gap

This increment does not provide a fully independent reminder or failure-warning guarantee. A native-clock stall may prevent a warning inside the same strip from appearing; a blocked main loop/process can also defeat an in-process observer. Independent failure channels, reminder-model extraction, supported bounded recovery and any external observer require separately accepted stories, UX/privacy decisions and platform verification. The current audio path must not be advertised as protection against every rendering/process failure.

## Out of Scope

- Absolute “works every time” claims or sign-off based only on unit tests, Flutter frame counts, parent GTK draws or a single successful restart.
- Changes to authentication flows, new data persistence, new notification sounds, external services, automatic restart/remap loops, or reminder catch-up/replay policy.
- Replacing Flutter, rewriting the painter, a new event bus, new language/package manager or general build-system migration.
- Repairing unrelated F-33 work, release metadata/tooling drift, publishing packages, deploying or changing the installed Flatpak.

## Open Questions

1. Production freshness/presentation thresholds and recovery policy need evidence and Smith/user review; none is selected implicitly by these stories. The review's 25-second example remains an experiment, not a product promise.
2. Independent warning delivery, DND/quiet handling and any missed-reminder catch-up behavior remain unaccepted follow-on product decisions. Existing behavior is preserved for this increment.
3. Morpheus/Trin must turn the review's proposed 1,000 mixed transitions, 20 sleep/wake cycles and 48-hour local-release soak into an executable acceptance plan with user scheduling. These targets have not been run or accepted as an automatic resource commitment.

## Planning handoff

Smith Gate 1 reviews these user outcomes and failure semantics. Morpheus then supplies architecture aligned with `docs/DOMAIN.md`; Smith Gate 2 and Switch's design gate follow. Mouse owns the root `task.md`, preserves the prior unfinished F-33 record and assigns one-to-three-task phases. Each implementation phase needs Trin verification, Switch's scoped review and Morpheus approval. No baseline failure or native acceptance gap is silently waived at closeout.
