# Timeline reliability and refactoring review

**Status:** Initial baseline rejected unattended readiness; **2026-12-05 F-35 Sprint Closeout:** local foundations implemented (`R1–R4` + initial `R6` effect-key dedup), **dependable unattended-use readiness remains WITHHELD / `PENDING`** user hardware sleep/wake & 48h soak.  
**Author:** Morpheus (updated 2026-12-05 by Oracle at F-35 closeout)  
**Date:** 2026-12-03 (groomed 2026-12-05)  
**Scope:** Time/calendar updates, strip visibility, native window transitions and failure detection. Original baseline audit preserved below.

> **F-35 Closeout Summary (2026-12-05):** Phases 1–12 resolved golden baseline debt (`730 PASS / 5 macOS OAuth skips / 0 FAIL`, lint `0`), shipped typed retryable `AsyncGate` settlement (`R2`), scoped per-source last-good `ScheduleSnapshot` + `15s`/`16s` bounded fetch caps (`R4`), single `StripController` visibility ownership + sole `WindowService` native lane (`R3`), and `WindowObservationProbe` deadlines/quarantine/effect-key dedup (`R1`, partial `R6`). Isolated `66s` headless `mutter` Xwayland release & debug UAT runs passed (`PHASE12_UAT_RESULTS.md`), and the disposable Phase 11 `frame_sync=FALSE` spike was reverted (`NATIVE_FINDING.md`). Remaining follow-on gaps: `R5` out-of-band health alert channel & standalone `CountdownController` extraction, missing `app/integration_test/` suite, and **`PENDING`** user-scheduled `20` sleep/wake cycles, `1,000` transition stress, and `48h` soak.

## 1. Outcome and evidence

Yes: a focused refactor can remove several avoidable failure paths. It will not,
by itself, establish that the GTK freeze is fixed. Treat preventing presentation
failure, detecting failure and protecting a user when detection/recovery fails
as separate requirements. A plausible-looking stale timeline is a critical
defect for this product.

The recorded local incident establishes a failure beyond the Dart paint loop:
Dart timers, input and frame timings continued; the GDK frame counter stopped,
its clock freeze count was 1, and native drawing resumed after one diagnostic
clock thaw without a process restart. The user confirmed visible recovery.
The last native draw coincided with expand/collapse. These observations do not
prove that a particular app call, a missing compositor acknowledgment, sleep,
Flatpak or Impeller caused the freeze. Parent-widget draw age alone would not
establish it: a child surface can repaint independently. The stopped GDK clock
and the before/after intervention are stronger evidence in this incident.

Source: `agents/neo/state.md`, section “Confirmed GTK clock freeze”, and saved
`build/frozen-local-clock-before.txt`, `build/frozen-local-clock-thaw.txt` and
`build/frozen-local-clock-after-thaw.txt`. This review did not repeat or extend
those debugger interventions.

## 2. Findings, ranked by reliability impact

### R1 — Critical: issuing a window command is treated as confirmation

`app/lib/core/window/window_adapter.dart:150` returns after a native setter;
it does not wait for the requested geometry or a native paint. `WindowService`
applies commands and logs geometry at `window_service.dart:270`; geometry
mismatch is diagnostic output, not a failed operation (`:290`).
`StripController` then commits logical state (`strip_controller.dart:143`).
Consequently, “hide complete” can coexist with an unchanged full-width window,
exactly as recorded in the incident. Advancing Flutter frame counters cannot
certify that those frames reached GTK or the compositor.

**Correction:** distinguish requested state, command completion, observed native
geometry and native paint progress. Do not describe one as proof of another.
Give transitions a bounded observation phase and explicit degraded outcomes.
This changes behavior and requires tests; it is not just moving methods.

### R2 — High: the async gate can suppress a retry after failure

`async_gate.dart:89` eagerly sets `_settled` before awaiting the handler. If the
handler throws, the catch at `:95` completes the future with an error but leaves
that value marked settled. A later identical request is dropped by `:54`.
The same branch can complete a duplicate request while the original handler
is still running. Superseded requests complete normally (`:64`) and disposal
does not settle a queued request (`:103`). Those outcomes are indistinguishable
to an awaiting caller. A hanging handler also blocks the lane without a deadline.

The existing error test (`app/test/core/window/async_gate_test.dart:122`) retries
a *different* value, so it does not guard same-value retry. This is a concrete,
small correctness defect independent of the GTK root cause.

**Correction:** track in-flight and successfully applied values separately;
matching in-flight callers join its result. Return explicit applied,
superseded, failed and disposed outcomes. Do not cache failure as success.
Add characterization/regression cases before changing the contract.

### R3 — High: visibility and window mutation have multiple owners

The widget owns `_isHidden` and animation state (`timeline_strip.dart:317`),
while the controller owns `_requested` and `_state` (`strip_controller.dart:36`).
Hide changes widget state before animation/native completion
(`timeline_strip.dart:515`); show reverses it before native completion (`:546`).
There is no shared transition token or rollback for rapid reversal, animation
cancellation, native failure or widget disposal during those awaits. The full
painter is replaced by the mini widget at `timeline_strip.dart:690`, so this
duplication directly chooses what is painted, not just window size.

There are also two lanes: the strip gate and placement lane
(`window_service.dart:464`). The latter performs release/measure/move before
re-entering the strip gate through `reapplyHandler` (`:592`). Hover transitions
can run during that preparation. Mode changes (`:241`), font changes (`:248`)
and focus/z-order operations (`:111`) have further entry paths. Sharing
`applyState` is useful, but sharing a method is not the same as serializing all
native mutations.

**Correction:** one owner of visibility intent and one serialized executor of
native window plans. Keep animation as a subordinate visual effect. Preserve
existing reserve-before-size, hidden-no-reservation, platform constraints and
hover grace-period invariants. Avoid introducing a new deadlock: an executor
must never hold its lane while awaiting a callback that queues work onto that
same lane. Remove the reverse `reapplyHandler` dependency as part of the design.

### R4 — High: failed calendar reads can look like no appointments

`calendar_controller.dart:93` substitutes an empty list for a failed calendar;
`:104` publishes the merged result as normal data. Initial failure can also
publish an empty list (`:108`). `app.dart:263` passes a list and a loading flag,
without per-calendar freshness/failure metadata. Therefore an unavailable
calendar can silently remove its known events from the timeline. An in-flight
read also monopolizes refresh (`calendar_controller.dart:58`) without a
controller-level deadline. The underlying client may fail eventually, but the
controller has no explicit bound.

This is a second concrete correctness problem, not evidence for the native
freeze. **Correction:** retain last-known-good data per calendar; publish
success timestamps and partial/offline/error status. A successful empty fetch
may clear that calendar; a failed fetch must not masquerade as one. Bound and
invalidate late fetch results so stale completion cannot overwrite a newer
selection/account generation.

### R5 — High: health evidence and reminders remain coupled to rendering

`AppDiagnostics` records Dart timers and frame timings
(`core/logging/app_diagnostics.dart:21`), while the independent GTK pulse
(`linux/runner/my_application.cc:19`) records native draw age. These are useful
diagnostics, but there is no evaluator/recovery/user-warning contract yet.
The two counters do not carry a shared scene or transition generation.

Countdown audio target updates are called from both visible/mini builders
(`timeline_strip.dart:888` and `:1050`); the audio service is created/owned by
the widget (`:175`). Thus the current audio path is not an independent reminder
guarantee. It may continue in this particular GTK-only freeze, but it shares
the widget/isolate lifecycle and should not be advertised as a fallback for
all rendering or process failures.

**Correction:** domain countdown/reminder decisions subscribe to time and
calendar state outside widget builders. Rendering and audio consume the same
pure countdown result. Separately define presentation health and a warning
channel that does not require the frozen strip to paint.

### R6 — Medium: native churn and resume behavior need explicit policy

Each `applyState` toggles native shadow (`window_service.dart:407`), reserves
space and reissues geometry (`:270`). The common resize bracket at
`resize_strategy/window_resize_strategy.dart:57` performs four constraints/
geometry operations; it exists for documented platform problems and must not
be removed indiscriminately. Repeated identical plans can nevertheless avoid
unnecessary native changes. Native decoration/shadow should preferably remain
stable over a window's lifetime; visual effects inside Flutter can represent
state when feasible. This is a candidate risk reduction, not a proven freeze fix.

Lifecycle handling currently collapses on loss of activity
(`timeline_strip.dart:341`), with no explicit resume reconciliation of clock,
calendar freshness and presentation. `ClockService` already uses actual
`DateTime.now()` per tick (`core/time/clock_service.dart:15`), which is correct:
preserve that rather than incrementing a cached time by tick counts. Add a
coordinated resume/wall-gap policy; desktop focus becoming inactive alone must
not be treated as OS suspend or a failure.

## 3. Recommended component boundaries

Keep the existing Dart/C++ stack and the useful single `applyState` primitive.
Do not rewrite the timeline painter or replace Flutter as the first response.

| Boundary | Responsibility and contract |
| --- | --- |
| Time source | Wall time for event meaning; monotonic elapsed time for deadlines; explicit resample on resume. Existing 1s/10s cadences remain. |
| Calendar snapshot | Per-calendar last-good events, last successful sync, in-flight generation and partial/error status. |
| Countdown/reminder model | Pure event/target/countdown/mute decisions driven by time + calendar snapshot, outside widget builds. Existing audio behavior is preserved initially. |
| Strip presentation coordinator | Owns visibility intent, transition phase/generation and desired window plan. Widget renders that model and reports animation completion/cancellation. |
| Window plan executor | Sole native mutation owner: reservation, geometry, shadow policy and z-order. Produces typed command/geometry outcomes with deadlines and platform adapters. |
| Presentation health | Correlates expected scene/transition generation, Flutter production and native activity; reports uncertain/degraded progress without inventing screen-delivery proof. |
| Failure notification/recovery | Bounded supported recovery and a separately validated user-warning channel outside the strip. A whole-process/main-loop stall requires a separate observer if that fault is in the promised coverage. |

Model desired, applied and observed states separately; do not create three
competing “current state” setters. Use immutable snapshots and a generation
counter, not a framework-wide event bus. For example:

`WindowPlan(generation, visibility, size, origin, reservation, zOrder)`

`WindowObservation(generation, actualGeometry, nativeFrameCounter, timestamps)`

`TransitionOutcome(applied | superseded | failed | disposed, evidence)`

Visibility operations and display/font/mode changes update desired state and
schedule one reconciliation. The executor prepares a plan, verifies its
generation, applies only changed effects and observes the result. New intent
wins; late acknowledgments may be recorded but cannot commit an obsolete plan.
Preserve platform-specific ordering instead of forcing a universal sequence
that discards the Windows or Linux reservation constraints.

## 4. Reliability invariants and failure behavior

1. A completed command does not imply presentation. Transition success states
   must say exactly what was observed; unknown presentation stays unknown.
2. While the executor event loop is responsive, accepted asynchronous requests
   get bounded, explicit outcomes, including supersession, disposal, timeout
   and failure. A blocked synchronous FFI call cannot be interrupted by a Dart
   timeout; that fault requires an independent observer. The same intent can
   be retried after failure.
3. The widget has no independent logical hidden flag. Animation cancellation
   cannot permanently prevent a newer show/hide request from settling.
4. All native mutation paths use one executor. Clock ticks and calendar fetches
   do not wait for it; native repair does not block the logical time source.
5. Time is resampled from wall time. Recovery does not replay accumulated ticks
   or blindly replay all reminders missed during sleep.
6. Fetch failure never means “no events”. Freshness of calendar data and freshness
   of presentation are separate states and separate user-facing timestamps.
7. The healthy claim requires recent expected progress, not process existence,
   a running timer or an engine frame count. GTK draw callbacks are evidence,
   not proof of physical pixels on the user's screen.
8. Recovery is finite: one supported reconfiguration/repair attempt, then a
   degraded state and notification. No private GTK offsets/thaw calls, retry
   storms, silent restart loops or silent loss of visibility preferences.

### Detecting failure without misleading the user

First turn diagnostics into structured observations. Track the generation and
time of a requested visual update, engine progress and appropriate native
paint/frame-clock progress for that window generation. A valid idle/static
view, an intentionally hidden view, throttled background behavior and a
destroyed/replaced native surface need different expectations. Parent-only
draw counters must be validated against child rendering before alarming.

For the 10s timeline cadence, a proposed local experiment is a suspicion threshold
after two expected updates plus a 5s margin (25s). This is a test starting point,
not an approved safety guarantee or a global “no paint for 25s” rule. Missing
observations produce uncertainty; repeated healthy observations are needed
before clearing a warning. Reset/rebaseline deadlines after an identified
resume, clock adjustment or native surface generation change while immediately
resampling actual time. Test boundaries and false positives before choosing
production thresholds.

Always-visible “time updated” and “calendar synced” timestamps can aid human
checking, but a new warning inside a frozen strip cannot solve this failure.
For a GTK-clock-only stall, a native observer on a live main loop can trigger a
separately validated OS notification. For a blocked main loop or dead process,
that observer also fails: a small external observer or existing OS scheduling
facility is required if we promise detection of those failures. A second
Flutter isolate in the same process is not sufficient isolation.

The warning channel should say that the timeline may be out of date and offer
an accessible recovery/check-calendar action; keep event titles out of lock-screen
notifications by default. Smith must review intrusiveness, accessibility,
quiet/DND behavior and suppression. Automatic restarts, new audible alerts,
background services and changes to reminder catch-up policy require explicit
product/user agreement. OS notifications can be denied, muted or delayed;
their availability must be reported/tested rather than silently assumed.

## 5. Prevention and repair: GTK experiment versus refactoring

Evaluate the documented X11 frame-sync opt-out for this dock window in an
isolated local A/B test. The API exists:
[GTK frame synchronization](https://docs.gtk.org/gdk3-x11/method.X11Window.set_frame_sync_enabled.html).
Whether compositor synchronization caused this incident is not established by
the freeze count alone. A workaround can reduce this platform failure without
repairing duplicate app state or failed request semantics. Record its tradeoffs
in frame pacing/tearing/CPU and validate resize, monitor changes and suspend.
Apply it only to the intended X11 window, not globally or to other platforms.

Likewise, stable native shadow/decoration policy and plan deduplication can
reduce risky native operations; neither is a substitute for native verification.
Prefer preventing the clock from becoming stuck over adding a periodic private
thaw. No raw GTK memory offsets or private debugger recovery belongs in shipped
code. Any remap/recreate strategy must preserve Flutter renderer ownership,
current intent, geometry and reservation and is a separately tested fallback.

## 6. Ordered implementation and verification plan

This is an ordered recommendation, not a duplicate sprint task board. Mouse
should place accepted work in `task.md`, which currently describes F-33 rather
than this reliability incident.

| Slice | Type | Result and gate |
| --- | --- | --- |
| 0. Freeze characterization | Investigation | Preserve current evidence; native-clock stall scenario and supported frame-sync A/B experiment on the local desktop. Record actual native behavior, not only widget tests. |
| 1. Repair queue semantics | Small behavior-changing bugfix | Same-value failure retry, duplicate in-flight waiters, superseded/disposed outcomes and timeout behavior verified. Keep existing last-wins policy explicit. A Future timeout does not cancel an in-flight native operation: quarantine stale generations and drain/re-establish the adapter before issuing conflicting mutations. |
| 2. Extract presentation model | Behavior-preserving refactor, then separately tested contract change | Move visibility intent/animation sequencing out of the large widget into one coordinator with characterization tests. Remove duplicate logical hidden state. Then implement explicit failure/timeout/observation behavior as a distinct change. |
| 3. Reconcile native plans | Structural refactor + platform fix | Consolidate mutators and remove reverse callback/reentrant lane cycle. Deduplicate equivalent plans, stabilize native decoration where compatible and verify native observations. Run native transition tests before accepting a GTK workaround. |
| 4. Repair calendar failure semantics | Small behavior-changing bugfix | Retain per-calendar last-good results; distinguish successful-empty, partial failure and stale data. Test hung/late/reordered fetches and account/selection generations. No architectural rewrite required for this correction. |
| 5. Extract countdown decisions and health evaluation | Refactor followed by reliability features | Share pure target logic between view/audio; evaluate structured progress independently of widget builds. Approve warning/recovery UX and privacy behavior; add the independent channel with explicit fault coverage. |
| 6. Local operational validation | Acceptance | Meet the gates below in local debug and local release builds. Only then request packaging/deployment verification. |

### Required regression and acceptance gates

- Unit/actor tests: same failed request retried; repeated matching in-flight
  requests do not falsely complete; every superseded/disposed waiter terminates;
  late operations after timeout cannot overwrite newer state; no unbounded lane
  waits or self-reentrant queue deadlocks.
- Widget/coordinator tests: show→hide→show during animation, cancellation,
  disposal, native error and native no-op; refresh overlapping hide; focus loss
  while settings are open; display/font/mode changes during transitions. Verify
  final intent and failure indication, not just called-method counts.
- Data/time tests: failed one/all calendars preserve known events; successful
  empty clears only the correct calendar; hung/late fetch cannot block new
  generations forever; wall-clock jumps and sleep gaps resample time; no replay
  storm; partial/offline state is visible when rendering works.
- Health tests: engine frames advance while native progress is stopped; native
  observer lives while Dart stops; both observers stop; static/mini/hidden views,
  delayed callbacks, denied notifications and surface replacement. Verify a
  warning does not depend on repainting the failed surface and does not falsely
  announce successful recovery.
- Native local gate: characterize the observed GTK clock stall, then demonstrate
  prevention or bounded detection/approved fallback on a real composited desktop.
  Repeat at least 1,000 mixed expand/collapse/hide/show/refresh transitions, with
  monitor changes and at least 20 sleep/wake cycles; log requested state, observed
  geometry, generations and native progress. These are proposed acceptance
  targets, not tests already run or proof that future failure is impossible.
- Soak gate: at least 48 hours of local release use, including long unattended
  intervals, overnight suspend, network loss and event boundaries. Zero silent
  stale displays in that run; any reproduction blocks reliability sign-off and
  yields an actionable trace. Debug-only success is insufficient.
- Preserve existing platform invariants and explain the two known golden
  baseline failures separately; passing the mocked suite cannot replace the
  native/soak gates. Current hide tests use a fake service and three cycles
  (`timeline_strip_hide_test.dart:151` and `:213`); diagnostics tests cover
  subscription/logging lifecycle (`core/app_diagnostics_test.dart:7`), not
  failure detection or physical presentation.

## 7. Build, ownership and review limits

The first corrective/refactoring slices need no new language, runtime or package
manager. New native integration targets, OS notification integration or an
external observer need Tank Phase 0 for repeatable build/run targets and platform
permissions before implementation. `docs/SDLC.md` is currently absent; record
the eventual supported release/verification procedure there through Tank rather
than inventing it inside application code. No SDLC file or build mechanism was
changed by this review.

Neo implements accepted slices; Trin owns deterministic/native/soak verification;
Smith owns warning/reminder/recovery usability; Tank owns any new build/monitor
mechanism. This artifact is a proposed direction, not a new approved ADR.
Do not reopen deployment based on the earlier F-34 code approval: it predates
the reproduced presentation failure and cannot certify this reliability claim.

**Review verdict:** REJECT current dependable unattended-use/release readiness.
APPROVE the focused staged direction for planning, subject to the explicit UX,
fault-coverage and native validation gates above. No absolute “works every time”
guarantee follows from a refactor, a recovered process or a finite soak run.

**Architecture self-check:** boundaries, flows, failure behavior, user impact,
tradeoffs and build feasibility are specified. User-facing warning/channel
decisions remain proposed and need Smith/user review. Evidence is code reading
and existing incident/test artifacts; no code was executed or runtime changed
for this review.
