# F-35 Phase 4: Technical fit and details decision

**Owner:** Morpheus · **Date:** 2026-12-03  
**Verdict:** APPROVE the named bounded Phase 4 behavior fixes below.
This is implementation direction, not final layout/native acceptance.

## Evidence reviewed

Read `build/f35-mini-fit-red.out` and viewed all three
`build/f35-mini-urgent-{11,15,22}-before.png` images. The unchanged-layout
30-second, 3× urgency capture fails its containment assertion:

| Font | Actual native-sized test surface | Transformed countdown bounds | Text bounds |
| --- | --- | --- | --- |
| 11 | (0,0)–(169,45) | (-32.1,-19.5)–(155.1,64.5) | (-14.1,-13.5)–(137.1,58.5) |
| 15 | (0,0)–(205,55) | (-50.1,-26.5)–(191.1,81.5) | (-32.1,-20.5)–(173.1,75.5) |
| 22 | (0,0)–(268,72.5) | (-81.6,-40.3)–(254.1,112.8) | (-63.6,-34.3)–(236.1,106.8) |

All three countdown envelopes escape vertically/leftward and intersect the
show-icon region x=13–37. The images visibly lose glyph/control content at these
bounds. These are widget-test captures with substituted test-font rendering,
not a live native process or real-font legibility certification. They establish
the existing urgent-mini fit defect; they do **not** establish fit of new status
and retry controls or all countdown strings.

## 1. Explicit mini urgency fit correction

Approve a **mini-only painted-envelope limit on existing urgency enlargement**.
Keep base font `1.5f`, countdown formatting/target/mode, urgency timing, audio/mute,
existing shake amplitude and the full-strip countdown behavior unchanged.

Compute the largest scale whose actual unscaled countdown paint rectangle fits
the allocated mini slot after existing padding, control clearances and ±2px shake
envelope are included. Apply `min(existingUrgencyScale, fitScale)`; retain 3×
where it fits. The fit scale must be at least 1: do not shrink below the current
base font, clip/ellipsize time or hide controls to satisfy the assertion. If the
unscaled content plus controls cannot fit, stop and return exact bounds for a
separate decision. This named fit fix is not behavior-preserving extraction.

Native mini width/height/reservation formulas remain unchanged by this approval.
New status/retry control fit requires its own measured paint/hit evidence at all
three fonts and normal/urgent/long time strings. A demonstrated remaining failure
may justify a precisely sized alternative, requiring Morpheus and Smith review;
the present urgency evidence alone does not authorize native enlargement.

## 2. Real details surface through existing visibility orchestration

Approve an explicit details action using the existing full expanded surface.
From mini, use existing show orchestration backed by StripController, then expand;
from full, expand as needed. Preserve existing fade/platform sequencing. No direct
WindowService geometry/reservation calls, second native lane or new window.

Record entry presentation and a local details-operation token. Show readable
scrollable per-source details only after the required transition succeeds; keep
its expansion reason while details is open using the existing content/expansion
pattern. Details state describes content, not a second authoritative visibility.
Every async continuation checks mounting, account and current interaction ownership.
Later explicit user visibility intent supersedes details entry/return.

If entry fails, do not claim details opened or place an ordinary dialog inside
the 45/55/72.5px mini window. Stop the sequence and report truthful failure through
the available status. If partial entry changed presentation, a bounded return
through existing collapse/hide orchestration is allowed only while that details
interaction still owns the transition; no retry loop. Close/Escape returns to
entry mini/collapsed state only under the same ownership condition. Failed return
must not be labeled successful mini restoration. Return focus to the originating
status/details control if it still exists. Expanded entry stays expanded on close
unless newer intent dictates otherwise.

### Minimal ownership observation

Allow a read-only `StripController.intentRevision` for this UI lease. Increment it
synchronously at each new visibility/refresh intent boundary, including same-state
and queued requests; geometry-only reapply does not advance it. Internal execution
of an already accepted intent retains its revision. This exposes ordering, not a
second source of visibility state or a new framework.

For every details-owned show/expand/collapse/hide operation, submit the intent,
capture its controller revision synchronously before awaiting, then require both
successful settlement and that unchanged revision before the next step. Keep the
last owned revision while details is open and check it before close/return; after
each own subsequent intent capture its new revision. Account/mount checks still
apply. Any intervening explicit intent, including a same-state request, revokes
the lease. State equality alone is insufficient; a completed RequestContext is
not a persistent lease. Do not restore through a view-local hidden/shown flag.

The getter and synchronous increment plumbing are a narrowly approved Phase 4
ownership-observation allowance, not Phase 6 authority consolidation. Delayed view
preludes must acquire/check the lease at the actual controller intent boundary;
do not assume invoking an async widget helper has already submitted an intent.

## 3. Independent direct calendar Retry

Keep a clearly named, separately operable mini calendar Retry action with pointer
and keyboard access at the original mini bounds. It may share a compact visual
group with status, but must have distinct activation/semantic intent; it cannot
fall through to show, mute or details. Tab/Shift+Tab and Enter/Space must reach it.
Retry starts CalendarController admission immediately, independent of native
reveal/expand/placement completion or failure. Details Retry uses the same calendar
action. No new automatic retry policy, alert or background service is introduced.

## 4. Separate base-font and three-control sizing decision

**APPROVE this additional named Phase 4 footprint fix**, following the separate
`build/f35-mini-base-controls-red.out` proof and Smith's explicit formula approval.
The prior urgency-only decision did not authorize it. At 1× base size, three
independent 34px targets plus `38 min` require widths 238.8/274.8/337.8, and
`1 h 12 min` requires 306/366/471 at f=11/15/22, exceeding every old width.
Urgency clamping alone cannot solve that base fit failure.

Use this exact allocation, rounded **up** to a device pixel:

`W = ceilToDevicePixel(max(9*f + 70, 128 + baseCountdownEnvelopeWidth))`

`H = 2.5*f + 17.5` remains unchanged. The 128px allocation is left inset8 +
three34px hit targets + gap2 + left/right shake2 each + right inset12.
`baseCountdownEnvelopeWidth` includes the existing countdown's12px horizontal
padding and measured unscaled text at1.5f with its actual weight, letter spacing,
font/style and text scale. Final paint evidence must include decorative outsets;
do not assume untransformed Text bounds alone establish fit. Preserve separate
show/status/retry targets and countdown mute; no font shrink, ellipsis or merging.

Capacity is a nonshrinking high-water envelope per font/style/account session,
recomputed at snapshot/font/style or actual target-identity boundaries, not normal
minute/second rollovers or urgency ticks. Derive maximum hour-digit count using
the existing formatter's rounding and all relevant snapshot start/end boundaries;
measure a conservative widest-digit advance envelope plus literals, every valid
minute/second form and `now`, also checking actual formatted targets. Handle
`99 h 59 min` and `1000 h 59 min` explicitly; no hardcoded one-hour string limit.
A backward-clock/discontinuity that exceeds capacity permits one growth-only
boundary update. Ordinary countdown/flash ticks never request native geometry.
If the base required width exceeds the active display, report a fit blocker for
separate UX resolution; silently clamping window width would reintroduce clipping.

**Narrow API route:** a synchronous `WindowService.setMiniFootprint(fontSizePx,
width)` stores/validates the width and reports whether the effective size changed;
`getMiniWidth(fontSizePx)` returns the matching approved allocation. It issues no
native commands. A small `StripController.updateMiniFootprint` wrapper requests
forced reapplication of its latest requested hidden state through the existing
gate only when the effective width changes. Shown intent merely stores the future
mini allocation; never enqueue an obsolete hidden state behind a newer show.
Geometry-only footprint updates do not advance `intentRevision`. Coordinate font
and allocation storage before the existing height reapply where feasible, and
dedup equal effects. This is the existing service/applier/gate seam, not a new
native lane or Phase 8 migration. Preserve hidden-no-reservation, platform sizing
order and all full-strip dimensions.

Smith owns the UX sizing record and final images. New measured paint/hit evidence
must prove this conservative envelope, display feasibility and unchanged height,
including real-font/text-scale cases. This approval selects the formula/route,
not a claim that the unimplemented candidate already passes those checks.

## Acceptance and scope

Smith owns the final UX decision in [FRESHNESS_LAYOUT_DECISION.md](FRESHNESS_LAYOUT_DECISION.md)
and actual interface review. Require final painted/hit bounds and images for
f=11/15/22, both target modes, supported long text, urgency boundaries and shake;
distinct show/mute/status/retry interactions; real readable expanded details;
entry/return failure and newer-intent/disposal cases; accessible focus/semantics;
and direct mini Retry with expansion failing or pending. No fresh golden/reference
approval is implied here. Full snapshot freshness/status acceptance remains pending.

This allowance is limited to named Phase 4 UI/fit/failure behavior. Global native
ownership, animation-authority refactoring and full health/recovery mechanisms
remain later or unaccepted scope. No source/tests/runtime/dependency/git/scanning
actions were performed by this review; PID237798 remains untouched. In-strip
warnings still cannot establish independent delivery during a native freeze.
