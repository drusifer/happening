# Architecture Document: F-35 Trustworthy Timeline Foundations

* **Status:** Proposed — awaiting Smith Gate2 and Switch design review
* **Author:** Morpheus
* **Last Updated:** 2026-12-03
* **Scope:** Six accepted [stories](USER_STORIES.md); planning, not runtime approval

## 1. Executive Summary & System Overview

Keep `StripController` as the single presentation coordinator and `WindowService`
as the single native mutation executor. Repair request settlement and calendar
failure semantics explicitly; perform structural moves in separate diffs with
behavioral parity. Introduce only the observation and freshness foundations
needed by the stories, not a general health framework. [DOMAIN](../../DOMAIN.md),
[SDLC](../../SDLC.md), [Gate1](STORY_GATE.md) and [baseline triage](BASELINE_TRIAGE.md)
govern implementation. Gate1 is APPROVE for planning only.

## 2. System Context & Boundaries

Google Calendar supplies timed commitments through the existing authenticated
service. An account session owns schedule data; selection/coverage changes retire
its source generation. Clock sampling and calendar refresh never await window
reconciliation. Flutter renders presentation state; platform strategies perform
native operations. GTK/engine counters supply limited evidence, not proof that
the user saw current pixels. No new persistence, alerts, observer service,
automatic restart, missed-cue policy or production freeze threshold is selected.

## 3. Component & Container Architecture

| Component / Neo ownership | Responsibility and interface |
| --- | --- |
| `core/window/async_gate.dart`; new adjacent result type if useful | Last-wins request settlement; `send(value, force) → Future<RequestResult>`; one raw handler at a time. |
| `core/window/strip_controller.dart` | Own desired visibility, transition generation, animation phase and last geometry-confirmed state. Existing collapse/expand/hide/show/refresh methods return typed results. |
| `features/timeline/timeline_strip.dart` | Input and rendering; owns mechanical AnimationController, reports cancellation/completion through a small animation port. No independent logical `_isHidden`. |
| `core/window/window_service.dart`, platform subclasses/strategies | Own all native mutation, placement preparation and reservation; `reconcile(WindowIntent) → Future<WindowResult>`. Internal helpers never enqueue/await the same executor. |
| `features/timeline/focus/timeline_focus_controller.dart` | Retain existing timer/preferences; send mode/z-order intent to executor, without direct native mutation or a second confirmed-state truth. |
| `core/window/window_adapter.dart` | Native commands and readback; observations report their provenance and surface identity. |
| `features/calendar/calendar_controller.dart`; new `schedule_snapshot.dart` | Publish immutable per-source last-good knowledge, outcomes and freshness; enforce generation/attempt eligibility. |
| `features/calendar/calendar_service.dart`, `app.dart`, strip freshness widget | Keep provider translation; capture coverage; migrate list consumer to snapshots and accessible retry/freshness. Auth client ownership remains unchanged. |
| Existing logging and Linux runner/plugin | Correlated diagnostic evidence and isolated native experiment; no shipped private GTK memory access or autonomous recovery. |

Neo owns implementation of these files sequentially, with matching existing test
modules and narrowly scoped new contract tests. Trin owns independent validation,
Smith visible wording/visual gates, Switch data/native review, Tank build changes.
No parallel edits to the shared strip/service files without explicit ownership.

## 4. Runtime Interaction & Critical Flows

**Visibility:** input updates desired state/generation immediately. The coordinator
sequences the current collapse/fade/native/show behavior using a generation-aware
animation port. New intent cancels obsolete animation waiters; after every await,
check ownership before another effect or publication. Preserve hide's collapse →
fade → mini resize and show's content preparation → native show → fade → z-order
restore. Preserve 300ms animation, 250ms hover grace and current mini-renderer
selection throughout the pure move. Hidden intent ignores incidental expansion.

**Native reconciliation:** merge visibility, refresh, display, font, mode and
z-order inputs into one latest desired intent. Execute preparation and mutations
in one lane, including Linux undock/clean-top measurement and Windows mode changes.
Remove `reapplyHandler` reverse entry and the separate placement execution lane.
Replace callbacks such as Windows `onWindowModeChanged → reassertAppBar` with
in-lane helpers. Display notifications update inputs/dirty flags; they never wait
for a callback that needs the lane they hold. Startup bootstrap has exclusive
ownership before runtime submissions; disposal fences later work.

**Schedule:** capture account session, source generation, coverage and per-source
attempt ID. Eligible success atomically replaces that source's snapshot, including
successful-empty; failure keeps last-good and records failure. Publish combined
data and metadata in one revision. Retired/older results have no publication
rights. Selection changes remove excluded sources immediately; sign-out/account
replacement disposes old publication rights and clears visible old-account data.

## 5. Interface & Contract Specifications

Types below are proposed small immutable Dart values, not a framework or event bus:

* `RequestResult`: request ID, `completed | superseded | failed | disposed`,
  failure category and diagnostic context. Completion means handler settlement;
  it does not imply native geometry or presentation. Expected outcomes are values;
  unexpected exceptions are logged and converted at the owner boundary.
* `PresentationState`: desired StripState, generation, phase, animation target,
  last geometry-confirmed state and last WindowResult. View animation progress is
  subordinate, not a second visibility authority. Failed observation retains the
  previous confirmation and desired intent, permitting an explicit identical retry.
* `WindowIntent/WindowPlan`: generation, input revision, surface ID, visibility,
  size/origin, mode, reservation, z-order and existing decoration effects. Compare
  effect keys, not only StripState; force refresh bypasses dedup. Preserve current
  shadow behavior initially; stabilizing decorations is a separate evidence-led fix.
* `WindowResult`: settlement plus command evidence, geometry observation/mismatch
  and presentation evidence independently. Readback includes source, timestamp,
  surface ID and current execution generation. A cached adapter property is labeled
  adapter-reported; only verified native readback qualifies as native geometry.
  Unsupported/absent evidence remains uncertain, never silently successful.
* `ScheduleSnapshot`: scope/generation, publication revision, ordered source map;
  each source has last-good events/coverage, last-success time, latest attempt ID,
  pending flag and outcome. Derive partial/all-failed/unknown without losing facts.
  Preserve CalendarEvent and current flattening/order/dedup behavior initially;
  scoped provenance prevents cross-account mixing without globally changing equality.

**Gate migration:** AsyncGate has one production consumer, StripController. Change
both and their tests atomically, then update strip/focus callers to inspect results;
fire-and-forget paths use one logging helper. Do not retain a compatibility wrapper
that converts superseded/failed outcomes into success. Matching in-flight requests
join its eventual outcome; matching pending requests share it; forced requests
guarantee a subsequent run. Cache only successful current settlement. Superseded
queued requests and all disposed waiters settle; same-value failure remains retryable.

**Injectable engineering budgets:** caller settlement 20s from submission; native
command 5s; whole native execution 15s; geometry observation 2s with 50ms polling;
animation completion 1s; per-source refresh 15s. These are initial implementation
constants for review/local tuning, not freshness/freeze-warning product thresholds.
Retain existing bounded Linux measurement/position waits within execution budget.
Use injected monotonic elapsed time; wall time remains appointment meaning. On
resume invalidate stale observation assumptions and resample time; no cue replay.

**Timeout and late work:** timeout settles the caller, invalidates its commit
token and stops subsequent commands. It does not cancel native work. Hold the
native lane quarantined until the original raw command/handler finishes; reject
or boundedly settle new submissions as unavailable while retaining latest intent.
After draining, read a fresh baseline before processing a new explicit/current
request. No obsolete success cache/state publication and no automatic retry storm.
If raw work never returns, this executor remains unavailable; same-isolate timers
cannot interrupt blocked synchronous FFI. Disposal prevents further effects even
if raw completion arrives later. Nonhung partial placement failure may perform
the existing one-shot reservation compensation in-lane, within remaining budget.

**Hung network calls:** expire a source's publication token at 15s and release its
logical refresh slot; other calendars and later refresh attempts proceed. Because
the shared auth client cannot be closed per request, cap outstanding raw futures
at two per source and eight per app session budget (including retired controllers).
At capacity return explicit unavailable/busy immediately, never accumulate retries.
An accepted refresh cycle joins only nonexpired attempts and settles within 16s;
unscheduled sources record unavailable, retaining last-good. Rotate admission order
between cycles without changing published event order. No guarantee of indefinite
recovery from permanently stuck transport; per-request cancellation can be a later
scoped change. Gate preflight validates these resource caps against selected-source
fixtures; no shared OAuth client cancellation or secret-bearing error text in UI.

**Freshness UI for Smith Gate2:** keep a persistent status beside the existing
refresh control in full and mini strips, without obscuring countdown or show/hide.
Use compact text plus a semantic label and keyboard-accessible details/retry:
“Calendar updated at {time}”; “Updating calendar…”; “Some calendars couldn't
update — showing saved events”; “Calendar unavailable” when no accepted data.
Details show per-source last successful refresh, with date when not today; never
invent a merged success timestamp. Retained data with pending update keeps its
last-success fact. Use text/icon, not color alone; retry reuses existing refresh
entry without requiring native placement to succeed. Mini may use compact
“Calendar update failed” with full accessible details. Layout/goldens need Smith
visual approval. No arbitrary age-based “stale” cutoff; coverage expiry/failed
refresh is explicit. A frozen strip may not display this message.

## 6. Cross-Cutting Concepts & Resilience

Preserve reserve-before-size, hidden-no-reservation, Linux clean-top identity and
position settle, resizable=true, Windows finite min/max bracket and present/pin
sequence. Keep native preparation within the sole executor. Geometry matching
uses documented adapter units/DPR and at most one physical pixel rounding
tolerance; preflight verifies getter provenance and expected origin per platform.

Native evidence carries surface identity, expected transition/scene generation,
and baseline/subsequent frame-clock readings. Temporal correlation is not a scene
acknowledgment or physical-display proof; parent draw count alone is insufficient.
Keep evidence unknown/degraded when Dart frames advance but native evidence stalls.
Do not add an idle watchdog or claim healthy from a heartbeat. Hidden/static scenes,
child surfaces, lifecycle changes and replaced surfaces must not yield false proof.

Account/session generations are opaque; no tokens, event payloads or raw provider
errors in diagnostic/UI failure summaries. Retention is memory-only and scoped;
Switch reviews late-result exclusion and native/resource boundaries. Existing audio,
countdown ranking, ties, task treatment, labels and timestamp mute stay unchanged;
full reminder isolation is follow-on scope. UI warnings are not independent alerts.

## 7. Technical Stack & SDLC / Build Impact

Existing Dart/Flutter and C++/GTK only; no new dependencies/runtime/package manager.
Use existing `bobp make test FILE=...`, full `test`, `lint`, native integration and
local release build targets per SDLC. Any repeatable native harness/new make target
needs Tank Phase0 approval before introduction. Local GTK frame-sync opt-out is an
isolated, reviewed A/B configuration experiment, not a selected production fix.
Never ship private offsets/thaw calls or change/restart the user's current process.

## 8. Decisions, Migration and Acceptance Gates

This narrows DEC-009/DEC-012 into actual single ownership; their platform order
invariants remain. Typed outcomes beat silent Future<void>; quarantining beats
overlapping an uncancelled native operation. In-memory snapshots beat adding a
database. Tradeoffs: hung native work can leave execution unavailable; capped hung
network work can exhaust capacity; native/physical presentation certainty remains
limited. Those limits require explicit evidence and later product decisions.

Each phase has 1–3 tasks; Mouse owns the executable task board. Neo implements,
Trin verifies, Switch reviews scoped changes, Morpheus approves before next phase.
Green baseline and unchanged existing assertions gate every pure extraction.

| Phase / story | Bounded tasks and hat | Deterministic acceptance examples |
| --- | --- | --- |
| A / 01 | 1. Fix explicit golden fixtures/semantic preconditions. 2. Inspect and approve only justified text-reference corrections; full tests/lint green. | Both failing goldens retained; mini remaining38min and hover identity/geometry asserted; visual diffs reviewed; skips recorded. No baseline waiver. |
| B / 02 | 1. Add focused failure characterization. 2. Fix typed gate settlement and migrate sole consumer. | Same failed value runs again; duplicate active caller waits; queued superseded/disposed settles; timed-out late handler cannot commit or overlap next handler. |
| C / 03 | 1. Fix scoped snapshot/attempt lifecycle and bounded fetches. 2. Migrate app/status/retry UI. 3. Verify data boundary and Smith visual gate. | Success-empty clears one source; partial/all failure preserves facts; old account/selection/attempt ignored; hung source doesn't block others; capacity/disposal bounded. |
| D / 04 | 1. Characterize exact current animation/native sequence. 2. Pure move of existing view orchestration into coordinator/animation port with parity. 3. Separate fix of authoritative desired/observed state and cancellation. | Do not call removal of competing ownership pure refactoring if it changes sequencing. Reversal/disposal tests follow the fix; unchanged hide/show/hover/settings/focus/audio behavior follows the move. |
| E / 05 | 1. Pure move native helper bodies/inputs under executor seam. 2. Separate fix routing all mutations through sole lane, remove reverse callbacks. 3. Fix observation/quarantine/dedup contract. | Reentrant Windows mode/refresh path completes; max one mutator; metrics during undock cannot dock; no-op geometry fails/uncertain; old surface cannot confirm; force reapply works. |
| F / 06 | 1. Reviewed local native characterization/A-B and controlled native-stall case. 2. User-coordinated debug/release interaction, idle, sleep/wake and soak acceptance. | Record actual pixels/time/intent/geometry/reservation; Dart-progress/native-stall never healthy; count/duration/results recorded, no implied completion. |

Per-phase preflight resolves getter provenance, animation-port cancellation details,
source-cap feasibility and optional A/B wiring against current source/tests. If
parity cannot be demonstrated, stop that extraction and split a named fix; do not
expand into a generic framework. Proposals of 1,000 transitions,20 sleep cycles and
48h soak remain scheduling candidates for Trin/user agreement, not executed gates.
All native/manual/soak results are pending. Recurrent silent staleness blocks
dependable unattended-use sign-off even after deterministic tests pass. No install,
deploy, version bump, commit or publication is implied.

**ARCH self-check:** BOUND=PASS; FLOW=PASS; FAIL=PASS; USER=PASS (wording/layout awaits
Smith); DECS=PASS; FEAS=PASS. Proposed design ready for Smith Gate2 and Switch;
this is neither implementation acceptance nor unattended reliability approval.
