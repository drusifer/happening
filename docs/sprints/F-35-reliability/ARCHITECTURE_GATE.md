# F-35 Smith Gate 2: Architecture UX review

**Reviewer:** Smith · **Date:** 2026-12-03  
**Verdict: APPROVE — proceed to Switch design review.**

Planning approval only. Reviewed the author-ready [architecture](ARCHITECTURE.md)
against [stories](USER_STORIES.md), [Gate 1](STORY_GATE.md),
[DOMAIN](../../DOMAIN.md), [SDLC](../../SDLC.md) and the ARCH rubric in
`agents/templates/_template_ARCH.md`. No source, runtime, tests, builds or native
probes were changed or executed for this review; no build acceptance is granted.

| ARCH dimension | Verdict | Concrete evidence |
| --- | --- | --- |
| BOUND | PASS | StripController owns visibility intent; WindowService owns native mutation. View animation is subordinate. Clock/calendar processing remains independent. Startup, disposal and account ownership have explicit boundaries. |
| FLOW | PASS | Visibility and native flows preserve current sequencing, and all native paths converge on one lane without reverse callbacks or waits on their own lane. Schedule publication captures generation, source, coverage and attempt order. |
| FAIL | PASS | Identical failed actions retry; joined callers await real settlement; superseded/disposed callers settle. Concrete injected deadlines invalidate commit rights. Timed-out native raw work quarantines its lane until drained, with unavailable outcomes rather than overlap. Timeout does not claim cancellation or interruption of synchronous FFI. |
| USER | PASS | Retained failed data differs from successful empty and unavailable knowledge. Persistent text plus semantic labels, keyboard details/retry and per-source dated success times support recovery without color alone. Command, geometry and presentation evidence remain distinct. |
| DECS | PASS | Typed results, quarantine, in-memory scoped snapshots and effect-key dedup have stated tradeoffs. Pure moves precede separately verified changes to authority, routing and failure behavior. No framework, recovery policy or alert threshold is introduced. |
| FEAS | PASS | Existing toolchain/SDLC applies; baseline test/lint green gates extraction. Getter provenance, caps and animation details have bounded phase preflights. Native harness changes route to Tank; manual/native acceptance remains pending. |

No blocking design findings. The proposed freshness wording is acceptable for
implementation: “Calendar updated at {time}”, “Updating calendar…”, “Some calendars
couldn't update — showing saved events”, and “Calendar unavailable” for no accepted
data. Mini-strip compact status must retain full accessible details. Final layout,
countdown legibility, focus behavior and retry interaction require Smith's actual
interface review in phase C; this document does not replace that gate.

Implementation must retain the following reviewed contracts:

- Only eligible same-generation/source/coverage/attempt results publish. Account
  change clears old visible data; removed sources cannot return through late work.
  Retained coverage limits and original per-source success times remain visible
  facts. No arbitrary age cutoff or merged success timestamp is implied.
- Countdown choice, labels, task/tie/mute/audio semantics, hover grace and platform
  reservation/geometry order remain characterized. Any changed behavior is a named
  fix with separate verification, not folded into a pure extraction.
- Missing or stalled native evidence remains uncertain/degraded even with advancing
  Dart frames. Cached readback, command return and parent draws cannot certify
  current visible pixels or independent warning delivery.
- Local debug/release native checks, reviewed GTK A/B experiment, user-coordinated
  sleep/wake and longer-use evidence are pending. Counts/durations need agreement;
  recurrent silent staleness blocks dependable unattended-use acceptance. Preserve
  the current app instance; no install, deployment or publication is authorized.

Switch next reviews the account/late-result, bounded raw-work and native execution
boundaries. Mouse may plan execution after that design gate; Trin and Smith retain
their implementation and live acceptance gates.
