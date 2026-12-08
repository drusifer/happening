# F-35 Phase 4 freshness layout decision

Smith · 2026-12-03 · **UX APPROVE the bounded implementation contract below.**

This is a design decision supported by executed RED evidence, not acceptance of
the implemented interface or native behavior. It refines
[FRESHNESS_UX_PREFLIGHT.md](FRESHNESS_UX_PREFLIGHT.md). Morpheus owns the technical
review in `FRESHNESS_LAYOUT_LEAD.md`. Smith made no production/tests/build/runtime/
git changes; PID 237798 remains untouched.

## Observed defect and evidence limits

Reviewed Neo's `build/f35-mini-fit-red.out` and all three
`build/f35-mini-urgent-{11,15,22}-before.png` images. At 30 seconds and 3× urgency:

| f | Native-sized surface | Painted countdown L/T/R/B | Painted text L/T/R/B |
| --- | --- | --- | --- |
| 11 | 169 × 45 | −32.1/−19.5/155.1/64.5 | −14.1/−13.5/137.1/58.5 |
| 15 | 205 × 55 | −50.1/−26.5/191.1/81.5 | −32.1/−20.5/173.1/75.5 |
| 22 | 268 × 72.5 | −81.6/−40.3/254.1/112.8 | −63.6/−34.3/236.1/106.8 |

Every case extends beyond the native-sized surface and overlaps the show icon
at x=13…37. The large solid glyph blocks in the images use Flutter's Ahem test
font: this proves transformed-bound overflow under that fixture, not production
font legibility or physical desktop presentation. New status controls were not
included; their fit remains unproven.

## Approved bounded change

- **Mini urgency:** preserve the 1.5f base font and exact countdown text, target,
  urgency timing, mute/audio and ±2px shake behavior. Bound only the additional
  urgency enlargement to the largest scale that fits the measured available
  countdown rectangle. Include the entire padded countdown paint and shake
  envelope, and exclude independent show/status/retry hit areas and focus rings.
  Use the existing requested urgency scale when it fits, including 3×; otherwise
  cap enlargement, never below 1× base size. If the base size cannot fit, report
  that measured conflict rather than reducing the base font or clipping text.
  Full-strip urgency/font/animation behavior remains unchanged.
- **Native sizing:** keep current mini width and height for this fix. No widening,
  height/reservation formula change or new window is approved. If added controls
  or long base-size text cannot fit, supply their exact paint/hit rectangles and
  request a separate bounded lead/Smith sizing decision through the conductor.
- **Freshness:** a persistent meaningful status/details icon with full semantic
  status is sufficient in mini; full may use short text beside refresh. Preserve
  show and countdown-mute hit areas. State shapes/text must convey meaning
  without color. Keep approved wording, original per-source dated success facts,
  and safe fixed outcomes; no combined success time, age cutoff or new alert.
- **Details entry:** intentionally reveal the existing shown/expanded surface
  through the existing controller route, then expose readable scrollable
  per-source details with Close and Retry. Do not place an ordinary dialog into
  a 45/55/72.5px mini native window and call it accessible. Commit entry only
  after successful controller settlement; failure keeps a truthful recoverable
  state and never reports that details opened. Do not add independent native
  mutation routing; technical ownership remains Morpheus's boundary.
- **Details close/ownership:** remember the entry presentation and restore it on
  Close/Escape only while that details interaction still owns the transition.
  A later explicit user show/hide/settings action takes precedence; stale Close
  must not override it. Return focus to the initiating control when present, or
  a stable visible control. Failed restore remains visible/retryable and is not
  reported as successful mini return.
- **Direct mini Retry:** retain an explicitly named, independently activatable
  pointer and keyboard action at actual mini bounds. A separate compact Retry
  button is the clearest candidate; its fit must still be proved. Tab focuses
  it and Enter/Space retries calendars immediately without first opening details,
  showing the full strip, muting the countdown, or awaiting native placement.
  This remains available when details entry fails. A hidden shortcut, long press,
  right-click-only action or clipped dialog button is insufficient. Calendar
  pending/rejection updates status truthfully without stealing focus.

## Required implementation proof

Neo must demonstrate complete paint containment and disjoint controls at
f=11/15/22 for long-hour text, normal `38 min` and urgent seconds in both target
modes, including padded scale/shake/focus envelopes. Measure the new controls;
this approval does not claim they fit. Retain RED failure and corresponding
green geometry assertions, plus actual selected-font images before asserting
legibility. Do not quietly refresh references to hide overlap or clipping.

Verify full/mini keyboard traversal, Enter/Space, Escape and focus return; details
entry failure, close failure and intervening user intent; direct mini Retry while
placement is pending/failing; per-source dates and retained pending/failure
meaning; successful-empty versus unavailable; and no retirement-data leak.
Actual Smith Phase 4 interface review and all phase gates remain required.
A frozen strip can also hide its warning; this does not establish independent
warning delivery or dependable unattended operation.
