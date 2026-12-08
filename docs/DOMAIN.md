# Domain Model: Trustworthy Awareness of Time and Commitments

* **Bounded Context:** Time and Commitment Awareness
* **Status:** Active domain direction — schedule snapshot, scope generation, last-good retention, and single-coordinator foundations implemented locally in F-35; standalone countdown/reminder policy extraction and out-of-band health alerting remain proposed follow-on work (`unattended reliability PENDING`).
* **Domain Owners:** Cypher (*pm), Morpheus (*lead)
* **Last Updated:** 2026-12-05

## 1. Executive Summary & Strategic Context

Happening helps a person understand the current time, their commitments and the
time remaining before a relevant commitment boundary. Trust requires retaining
what is known while making uncertainty about schedule freshness and display
progress explicit. This model records the accepted domain direction for the
reliability sprint; it does not certify unattended reliability or select alert,
recovery or native rendering mechanisms.

> **F-35 Sprint Implementation Note (2026-12-05):** Phases 1–9 implemented scoped `ScheduleSnapshot` / `CalendarController` per-source last-good retention and generation/epoch isolation, `AsyncGate` typed retryable `RequestSettlementResult`, single `StripController` visibility ownership, sole `WindowService` native mutation lane (`WindowIntent`), and `WindowObservationProbe` / `WindowResult` evidence (`730/5/0`, lint `0`; see [F-35 Architecture](sprints/F-35-reliability/ARCHITECTURE.md)). Standalone `CountdownController` / `ReminderPolicy` extraction and an out-of-band frozen-strip notification/recovery channel remain follow-on protection gaps, and hardware sleep/wake + 48h soak remain **`PENDING`**.

* **In-Scope Capabilities:** commitment meaning and identity; schedule knowledge
  and freshness; countdown target selection; reminder eligibility and existing
  preferences; rules for truthful reliability claims.
* **Out-of-Scope:** authentication/token storage; provider transport and retry
  orchestration; window visibility, animation, geometry and placement; GTK clocks,
  compositor behavior and presentation probes; notification delivery mechanisms.
* **Upstream Contexts:** authenticated account and selected calendars; calendar
  provider; system time; user reminder preferences; application health evidence.
* **Downstream Consumers:** timeline and mini-strip views, countdown display,
  reminder delivery and any later approved reliability warning interface.

The [reliability review](TIMELINE_RELIABILITY_REVIEW.md) explains the incident and
proposed technical responses. [SDLC](SDLC.md) governs local verification and later
delivery. Sprint architecture follows the story gate separately; this document
does not preselect classes, folders, processes or a new framework.

## 2. Ubiquitous Language (Glossary)

“Existing” means the concept has the cited current representation. “Proposed”
means an explicit contract to introduce through separately planned work, not an
assertion that today's app enforces it. Source references describe the working
tree on the date above.

| Business Term | Kind | Definition in this context | Current Code Mapping / Status |
| --- | --- | --- | --- |
| Commitment | Entity | A scheduled item with a start and end, including currently supported task items. Display attributes do not establish identity. | Existing `CalendarEvent`, [calendar_event.dart](../app/lib/features/calendar/calendar_event.dart), lines 15–56. Reuse it; do not create a parallel event model. |
| Calendar source | Entity | The calendar supplying commitments within the current account. A display name is descriptive, not an identity. | Existing `calendarId`, `calendarName`; `CalendarMeta` in [calendar_service.dart](../app/lib/features/calendar/calendar_service.dart), line 19. Account scope remains external. |
| Schedule scope | Value | The current account session, selected source set and requested time coverage. | Proposed explicit value. Current controller always includes `primary` plus selected IDs: [calendar_controller.dart](../app/lib/features/calendar/calendar_controller.dart), line 77. |
| Source generation | Value | A revision of schedule scope that makes older results ineligible for publication after account, selection or coverage changes. This is distinct from the provider event ID. | Proposed; no explicit generation exists in `CalendarController`. |
| Calendar snapshot | Value | A source's last successfully accepted commitments, coverage and success time, together with its latest refresh outcome. A valid snapshot may contain zero commitments. | Proposed. Current `_lastEvents` stores only a merged list (`calendar_controller.dart`, line 29). |
| Schedule snapshot | Consistency root | An immutable view of the current scope and its per-calendar knowledge. Consumers receive commitments and their provenance/freshness together. | Proposed replacement contract around the existing list stream; not a new persistence system. |
| Refresh outcome | Value | The result of an attempt: success with data, success with zero data, failure, or still pending. Failure does not assert absence of commitments. | Proposed explicit outcome; today exceptions become empty source lists (`calendar_controller.dart`, line 93). |
| Freshness | Policy / Value | How recently knowledge was successfully obtained for a particular source and coverage, and whether a newer attempt failed or remains pending. | Proposed structured metadata; no accepted stale-age threshold. |
| Wall time | Value | The current civil instant against which scheduled start/end instants are compared. | Existing `ClockService.now`, `tick1s`, `tick10s`: [clock_service.dart](../app/lib/core/time/clock_service.dart), line 15. |
| Elapsed time | Value | Duration measured independently of wall-clock corrections for deadlines and evidence ages. It is not the source of scheduled event time. | Proposed injectable monotonic time boundary; no such domain abstraction currently exists. Suspend behavior must be defined for each later technical use. |
| Countdown target | Value | A chosen commitment boundary (start or end) with its instant and schedule provenance. Absence of a target differs from a target whose remaining duration is zero. | Existing implicit `tickTarget` in [timeline_strip.dart](../app/lib/features/timeline/timeline_strip.dart), lines 865 and 1028; proposed explicit result. |
| Remaining time | Value | `max(target instant − sampled wall time, zero)`. A fresh sample recalculates it; missed timer callbacks do not accumulate it. | Existing `TimelineLayout.countdownTo`: [timeline_layout.dart](../app/lib/features/timeline/timeline_layout.dart), line 149. |
| Reminder policy | Policy | Decides whether a countdown is eligible for an existing time-awareness cue, using the target and user preference/mute state. It does not play sound or schedule native notifications. | Existing decisions mixed into strip builders, lines 881–892 and 1044–1054; proposed extraction. |
| Muted target | Value / State | The countdown start instant the user has silenced during the current strip lifetime. | Existing `_mutedMeetingStartTime`, `timeline_strip.dart`, line 319. Preserve timestamp-based behavior initially. |
| Reliability assessment | Policy / Value | A qualified statement of what is known about schedule knowledge, current-time progress and presentation evidence, with unknowns retained. | Proposed. Current logging counters are evidence inputs, not this business assessment. |

“Empty,” “loading,” “unknown” and “failed” are not synonyms. Likewise a newly
sampled time, newly fetched calendar data and newly presented scene describe
different facts. “Hidden” currently means a mini strip remains available; it is
an application presentation term, not a commitment lifecycle state.

## 3. Context Map and Model

Calendar provider → transport/translation → schedule snapshot → countdown and
reminder policy → presentation and delivery adapters. Identity supplies account
scope; the clock supplies sampled time; health adapters supply limited evidence.
Dependencies on Flutter builders or a native window do not belong in countdown
or schedule policy.

### Entities vs. Value Objects Summary

* **Entities:** existing `CalendarEvent` and account-scoped calendar sources.
  Current `CalendarEvent` equality/hash use only `id` (lines 100–104), and current
  merged dedup uses only `id` (`calendar_controller.dart`, line 118). The proposed
  snapshot must preserve source/account provenance so unrelated sources cannot
  accidentally overwrite each other. Canonicalizing the `primary` alias or
  deduplicating copies across calendars needs explicit provider rules; do not
  change existing equality globally as an incidental extraction.
* **Values:** schedule scope and its generation, calendar snapshots, target
  instant/boundary, sampled time, remaining duration and freshness facts. These
  proposed values need no database, event store or global domain registry.

Provider translation currently excludes all-day items, requests a 48-hour range
starting at local midnight converted to UTC, and expands recurring instances
(`calendar_service.dart`, lines 65–107). It converts timed start/end values to
local `DateTime` and defaults missing end to start (lines 149–150). Preserve
these boundaries during extraction: compare instants, retain zero-duration items,
and do not reinterpret an event as a floating local time. `CalendarEvent` does
not retain the provider's named timezone or recurrence master metadata; this
model does not claim it does. DST/range semantics, all-day support and provider
pagination/completeness require separate transport decisions; a successful
current response is not proof of an account's complete schedule.

## 4. Aggregates & Business Invariants

### Aggregate Root: Schedule Snapshot (proposed)

* **Root:** a schedule snapshot for one scope/generation and publication revision.
* **Boundary Members:** source snapshots, requested coverage, accepted commitment
  lists, per-source attempt/success facts and derived coverage summary.
* **Consistency Boundary:** validate one result against its captured scope,
  source and request ordering before publishing a new immutable revision. Slow
  sources may complete independently; this is not a provider-wide transaction.

1. A result from a retired account/selection/coverage generation cannot change
   current knowledge. Repeated refreshes in one generation also need ordering so
   a late older result cannot replace a newer success.
2. Successful empty replaces that source's prior data for the accepted coverage;
   failure retains its last-good data and records failure. Never retain another
   account's or removed source's data as current fallback.
3. Last-good means last successful observation, not still correct or complete.
   Its timestamp advances only on success, never on a failed attempt or a paint.
   If retained coverage no longer includes the relevant period, mark that limit.
4. The published commitments and their metadata belong to the same revision;
   consumers must not combine a new success flag with an older list by accident.
5. Coverage summary retains per-source facts: all current sources successful,
   partially available, all latest attempts failed, or knowledge still unknown.
   “All failed” may retain prior data; “unknown” means no accepted knowledge for
   the relevant source/coverage. During refresh, pending is orthogonal to these
   facts. No single boolean may erase these distinctions.
6. Account/source identity and event instants survive merging. No cross-account
   cache reuse or silent identity change is introduced by this model.

These are proposed reliability semantics. Current list-only publication and
failure-to-empty behavior do not satisfy them and require explicit bugfix work,
separate from behavior-preserving extraction.

### Consistency Boundary: Countdown and Reminder Evaluation

Use one schedule revision, one wall-time sample and one preference/mute snapshot
per evaluation. Return a target/remaining-time result and reminder eligibility;
delivery failures cannot alter the commitments or their freshness.

1. Preserve current target choice initially: first active event in supplied list
   order (`start <= now < end`); while active, choose the earliest future start
   at/before that event's end, otherwise its end; without an active event, choose
   the earliest future start. Do not silently introduce sorting or new tie rules.
2. Preserve the existing `untilEnd` mode whenever an event is active, even when
   the target is an overlapping start. Changing that label is separate UX work.
3. Preserve `CalendarEvent.isNow` strict-start behavior (line 64) separately from
   `TimelineLayout.activeEvent` inclusive-start behavior (line 139). Unifying
   them is a behavioral decision, not a harmless naming change.
4. Recompute remaining time from sampled wall time after delayed ticks/resume or
   clock changes. Do not replay elapsed ticks to move the target or countdown.
5. Existing audio eligibility is enabled preference, a target instant matching
   any event start, and no mute for that instant. Existing timestamp-based mute
   applies to equal start instants, not a newly invented per-event identity.
6. Full and mini views should consume one policy result. Audio playback remains
   a delivery effect, outside view building; schedule/window transitions must
   not be a prerequisite to evaluating time.

The current [CountdownAudioService](../app/lib/core/audio/countdown_audio_service.dart)
implements startup, beat and end-cue behavior (lines 73–133), including its own
play-state conditions. Extraction must preserve the existing setting, mute,
cue thresholds and delivery sequence through characterization. This model does
not authorize new sounds or additional cue frequency. Preserving a cue policy
does not make same-process audio an independent reliability guarantee.

### Policy Boundary: Truthful Reliability Assessment (proposed)

Keep schedule freshness, time progress and presentation evidence separate.
Unknown evidence cannot support a “healthy” claim. A time tick does not certify
presentation; a native draw does not certify calendar freshness or physical
display delivery. A failed refresh does not by itself establish a frozen view.
Do not change reminder eligibility for stale/unknown schedules without an
accepted product rule: retaining knowledge and choosing how to warn/use it are
separate decisions.

## 5. Lifecycle

The following transitions are proposed schedule contracts, not an implemented
state machine. “Refreshing” is an attempt state alongside retained knowledge;
it does not replace known data with a loading-only state.

| Current Knowledge / Attempt | Trigger | Result | Guard / Required Fact |
| --- | --- | --- | --- |
| Unknown or known | Refresh begins | Pending; retain current knowledge | Capture current generation, source, coverage and attempt ordering |
| Pending | Success with items | Known items; latest attempt successful | Result still belongs to current scope and accepted order |
| Pending | Success with zero items | Known empty for that coverage | Same validation; empty is evidence, not an error substitute |
| Pending with last-good | Fetch fails | Retain last-good; latest attempt failed | Last-success time unchanged |
| Pending without last-good | Fetch fails | Unknown knowledge; latest attempt failed | No claim that the calendar is empty |
| Any | Account/selection/coverage changes | Retire generation; construct current scope | Exclude retired sources; reject their late results |
| Any | Old/retired attempt completes | No current change | Discard as ineligible; do not emit false success |

Countdown targets are derived, not persisted appointments. A new schedule,
wall-time sample or relevant preference/mute change causes reevaluation; its
result may have no target, a future target or a reached boundary. There is no
accepted new missed-reminder catch-up policy. Native show/hide phases and GTK
clock states belong to application/infrastructure lifecycle documentation.

## 6. Domain Events

These are proposed business occurrences and payload contracts for reasoning and
tests, not instructions to add an event bus, broker or event sourcing.

| Event Name | Trigger Condition | Key Payload Properties | Consumers |
| --- | --- | --- | --- |
| ScheduleScopeChanged | Account, selected sources or requested coverage changes | Scope/generation; prior generation retired | Schedule publication and countdown evaluation |
| CalendarKnowledgeUpdated | Eligible successful result accepted, including empty | Source/scope, revision, coverage, items, success time | Schedule snapshot consumers |
| CalendarRefreshFailed | Eligible attempt fails | Source/scope, attempt, failure category, whether last-good exists | Freshness assessment; later approved warning policy |
| CountdownTargetChanged | Derived target changes | Schedule revision, sampled wall time, previous/new boundary or absent target | Countdown views and reminder policy |
| TargetMuted | User silences current start target | Target instant, current session scope | Reminder policy; delivery stops under existing behavior |

Transport callbacks, paint callbacks and window-command completions are not
business events. They may supply application evidence but cannot assert that a
person saw or heard an appointment reminder.

## 7. Behavior Scenarios and Incremental Extraction

### BDD Scenarios

* **Successful empty:** Given a source with known appointments, when an eligible
  fetch succeeds with no items, then its snapshot is known empty for that
  coverage and its success time advances.
* **Partial failure:** Given two sources with last-good data, when one refresh
  succeeds and the other fails, then publish the new first source and retained
  second source with its failure/freshness facts; do not describe both as fresh.
* **Unknown versus all failed:** Given no accepted data, when every current
  source attempt fails, then report unknown knowledge with all attempts failed;
  do not infer a free schedule. With prior data, retain it with the same failure
  outcome and its original success times.
* **Late account response:** Given a pending account A fetch, when account B
  becomes current and A completes, then no A item, freshness or cue is introduced
  into B's snapshot. The same exclusion applies to a removed calendar.
* **Resume / clock correction:** Given a future target, when time sampling
  resumes or wall time changes, then recompute against the new instant; do not
  advance by counted missed ticks or invent missed-cue playback.
* **Overlapping start:** Given an active event and another starting before it
  ends, when either full or mini view evaluates the same schedule/time, then
  both use that upcoming start as target with the current active-event mode.
* **Mute:** Given audio enabled and a muted start instant, when either view
  evaluates that instant, then existing countdown audio remains disabled for it.
* **Unproven presentation:** Given advancing clock samples and calendar success,
  when native presentation evidence is absent, then presentation remains unknown;
  the domain cannot claim the timeline is visibly advancing.

### Incremental Extraction Mapping

| Existing Location | First Extraction / Preservation Boundary | Later Separately Planned Change |
| --- | --- | --- |
| `CalendarEvent` and provider translation | Reuse event fields, instant semantics, tasks and current identity behavior | Explicit provenance/scoped identity and completeness contracts; do not replace the model wholesale |
| `TimelineLayout.activeEvent/countdownTo`; duplicated strip target logic | One characterized pure target calculation consumed by full/mini views; preserve order, ties, boundaries and labels | Any changed target priority, boundary labels or task eligibility needs product acceptance |
| Strip audio eligibility/mute and `CountdownAudioService` | Separate policy evaluation from builder effects while preserving current cues/preferences/mute lifetime | Independent reminder lifecycle or new missed-target behavior needs accepted rules |
| `CalendarController.events/lastEvents` → app stream builder, `app.dart` line 263 | Introduce snapshot contract through a compatible consumer migration | Last-good/failure semantics, generation rejection and bounded fetch handling are explicit reliability fixes |
| `ClockService` | Preserve sampled wall time and current tick cadences; inject time for policy checks | Monotonic deadline and suspend semantics belong to follow-on orchestration design |
| Diagnostic/native evidence | Keep facts separate from schedule/time policy | Observation, bounded window reconciliation, warning delivery and recovery mechanisms follow story/architecture gates |

There is no accepted threshold for stale data, freeze suspicion or recovery; no
new alert sound, notification permission behavior, background observer service,
automatic restart or catch-up rule is selected here. Cypher/Smith/user decisions
must establish the visible outcomes and consent before those features are
planned. WindowPlan, transition generations, GTK probes and notification
adapters are follow-on architectural concepts, not domain aggregates.

This documentation introduces no runtime, dependency, toolchain or build target.
It supports small extractions and explicit fixes, not a grand rewrite. The
DOMAIN self-check is recorded in Morpheus state; the template rubric is omitted
from this artifact.
