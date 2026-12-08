# F-35 Phase 4 freshness UX preflight

Smith · 2026-12-03 · Design consultation only; Phase 4 remains closed.

Read the approved freshness section in [ARCHITECTURE.md](ARCHITECTURE.md),
[ARCHITECTURE_GATE.md](ARCHITECTURE_GATE.md), root `task.md` Phase 4, and the
current full/mini refresh, countdown and show/hide controls. Targeted adjacent
reads established actual sizing and countdown formatting. No source/tests,
builds, runtime, native process or git actions; PID 237798 remains untouched.
This is implementation guidance, not UI acceptance or another task board.

## Measured source constraints

All dimensions below are logical pixels derived from current source, not a
rendered fit measurement. For setting font size `f`, mini width is `9f + 70`
and height is `2.5f + 17.5`:

| Setting | Mini width × height | Mini countdown font |
| --- | --- | --- |
| Minimum, 11 | 169 × 45 | 16.5 |
| Default, 15 | 205 × 55 | 22.5 |
| Maximum, 22 | 268 × 72.5 | 33 |

Mini currently contains a show arrow (8px left inset) and countdown (12px right
inset); it has **no refresh button**. Buttons have a 24px icon, 4px padding and
1px border, approximately 34px square. The whole mini background shows the full
strip; tapping its countdown additionally mutes the current meeting start.
Freshness activation must not fall through to either action.

Both countdowns scale up to 3× and shake ±2px; mini starts at `1.5f`.
An added second text row cannot be presumed clear of that painted envelope.
Keep the countdown's current font, text, urgency behavior, target and mute/audio
behavior. Do not obtain fit by shrinking, clipping, ellipsizing or covering it.

Full toolbar starts at x=54, with refresh → send-to-back → optional display
indicator → settings. Hide is x=8 and painted last; quit is right=8. The now-line
clearance calculation still assumes a fixed three-button toolbar. Adding status
requires measuring/reserving the actual toolbar width, including the optional
display indicator and status, rather than retaining that estimate. Check both
until-next countdown to the left of now and until-end countdown to its right.

## Minimal presentation

1. **Full:** one compact status/details control immediately beside refresh,
   within the toolbar's measured space. Use an opaque readable backing consistent
   with existing controls; do not let idle transparency erase its text or focus
   ring. Prefer short text where it fits, otherwise a meaningful state icon with
   the complete semantic status and keyboard details. Status is subordinate to
   the countdown: one stable line, no ticker,
   pulse, new animation or unsolicited opening. Long failure explanation lives
   in details. Keep hide, quit and existing toolbar controls independently usable.
2. **Mini:** prefer a compact, persistent state icon/details control near the
   show arrow, with its own hit area, complete semantic status and keyboard
   details/retry. Different icon shapes convey success, pending, failure and
   unavailable; color alone is insufficient. This is the mini calendar entry;
   details contain calendar-only Retry. The approved optional compact failure
   text is “Calendar update failed”; lengthy visible text must not compete with
   the countdown. **Fit remains unproven**, particularly with the 3× urgent
   countdown. Do not shrink the existing show/countdown hit areas to make room.
   If their painted/hit bounds intersect, bring a precise mini sizing/layout
   decision to Morpheus/Smith; wider native geometry is an explicit Phase 4 UX
   decision, not incidental refactoring. Tooltip-only meaning is insufficient.

Details need only source name, current update outcome, last successful refresh,
and Retry/Close. Use the existing details surface mechanism where it can actually
fit; a popup clipped to the native mini window is not usable. Do not make calendar
retry wait for a resize, native placement, or successful full-strip reveal. If
the chosen details surface needs more native space, keep a keyboard-accessible
calendar-only retry entry available independently and prove that path under
placement failure. This is a layout constraint, not a new native recovery flow.

Use the approved meanings: “Calendar updated at {time}”, “Updating calendar…”,
“Some calendars couldn't update — showing saved events”, and “Calendar unavailable”
when there is no accepted data. An updated-at timestamp must clearly belong to
its source; never choose a newest/oldest source time and imply merged success.
Multiple-source details enumerate original success facts. Include a date when
not today. Pending retained data keeps its last-success fact; successful-empty
is a successful refresh, not unavailable. Expose actual coverage expiry/failure;
add no age cutoff. Details use safe fixed outcome wording, never raw provider
errors, credentials or event payloads.

Provide a named focusable status/details button and calendar-only Retry button;
Tab/Shift+Tab traversal, Enter/Space activation, Escape close and focus return
must work in full and mini. Keep focus stable on status updates. Semantic names
include the full failure/pending meaning when visible text is compact, with
per-source success facts available in details. Announce meaningful update-state
changes politely, not countdown ticks or repeated pending rebuilds. Use text
and meaningful icons with visible focus; color alone cannot carry status.

## Phase 4 acceptance cases

- At actual full and mini bounds for f=11/15/22, inspect normal `38 min`, longest
  supported hour text, `120s` boundary, `60s`, `30s`, `1s` and `now`, in both target
  modes. Include the 3× painted/shaking envelope, text scaling, light/dark and
  minimum idle opacity. Countdown and status remain readable; bounds and hit
  areas do not overlap or escape the native mini surface.
- Full width includes optional display indicator; narrow transitional frames
  during hide/show do not clip controls, leave orphan hit areas or paint status
  over the countdown. Hide/show and countdown mute retain their behavior.
- Show accepted success (including empty), initial pending/no data, retained
  pending, one-source failure with saved events, all-source failure with saved
  events, unavailable without accepted data, and explicit coverage expiry.
  Verify visible/semantic wording matches knowledge; no invented combined time.
- Two sources with different last-success dates retain distinct facts through
  failure, pending and retry. Account/source removal reveals no retired facts.
- Activate full/mini status and Retry by pointer and keyboard. No accidental
  show, hide, mute or send-to-back. Escape restores focus; async updates preserve
  focus and do not repeatedly announce the clock.
- With native placement failing or pending, calendar retry still starts and its
  result updates calendar status independently; repeated retry joins/rejects
  according to the calendar contract without an automatic retry storm.
- Read full failure meaning with semantics and without color. Verify details
  remain operable at actual mini native bounds; widget overlay assertions alone
  cannot establish an OS-clipped popup is visible.

Neo/Trin's Phase 4 strip/integration/golden checks and Smith's actual interface
review remain required. A frozen strip can also freeze or hide its warning;
this in-strip presentation does not establish independent warning delivery or
dependable unattended operation.
