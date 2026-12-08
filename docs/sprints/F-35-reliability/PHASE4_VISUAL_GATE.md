# F-35 Phase 4 Visual & Usability Gate

- **Reviewer:** Smith · **Date:** 2026-12-04
- **Verdict:** **APPROVE** — implemented Phase 4 mini/full UI and single golden reference update (`timeline_strip_mini_widget.png`), with real-OS physical presentation deferred to Phases 10–12.

## Reviewed inputs

1. User direction (2026-12-04): drop calendar freshness status/details view; keep full and mini refresh controls strictly calendar-only; attach UX reset and window-placement refresh to every Send-to-Back (`Icons.flip_to_back`) click.
2. Rendered mini strip PNGs in `build/f35-phase4/` (`mini-f{11,15,22}-{now,1s,30s,60s,120s,38min,1h12,99h59,1000h59}.png` and `mini-light-f15-38min.png`) with `F35Real` fonts across `11px`, `15px`, `22px`, `textScale` `1.0`/`1.25`, dark and light themes (`0.1` idle opacity).
3. Golden diff artifacts in `build/f35-phase4/golden-candidates/`:
   - `timeline_strip_mini_widget_masterImage.png` (prior Show + countdown)
   - `timeline_strip_mini_widget_testImage.png` (new Show + circular calendar-only Refresh + `38 min`)
   - `timeline_strip_mini_widget_isolatedDiff.png`
4. Full-strip `S4-31` golden (`hover_card_alignment.png`): **PASSED unmodified** (`nowIndicatorX == 280`, SHA-256 `1cac9152fd5e97a2f6eeac09db531f97b89c4a699f65b6859807e4c0e55469c1`).

## Visual & UX assessment

- **Mini layout & ergonomics (`kMiniFixedAllocation = 102`):** `[>]` Show (`34×34` at `x=8..42`), `8px` gap, `[↻]` Refresh (`34×34` at `x=50..84` with `Icons.refresh`, tooltip `'Refresh calendar'`, focus border ring), `4px` clearance before countdown shadow/shake envelope, `14px` trailing inset. Zero overlap, zero clipping across `now` through `1000 h 59 min` at `f=11/15/22`, `textScale=1.0/1.25`, both countdown modes, and all four shake phases.
- **Urgency & contrast:** Base `1.5f` scale is never shrunk below `1.0`. Urgency scaling fills the available padded envelope (`~1.25×` at `30s`) without overflowing window bounds or hitting controls. Dark and light `0.1`-opacity themes remain crisp and legible.
- **Control clarity & independence:** Full-strip `Icons.refresh` triggers only calendar refresh and never collapses open hover cards or alters placement; mini `Icons.refresh` activates cleanly via pointer and keyboard (`Tab` + `Enter`) without revealing the strip, changing audio mute state, or awaiting native placement. Send-to-Back (`Icons.flip_to_back`) owns the clean collapsed UX reset + placement reassertion.

## Approved golden reference identity

| Golden file | Action | Final SHA-256 |
| --- | --- | --- |
| `app/test/goldens/goldens/hover_card_alignment.png` | Preserved unmodified (Phase 1 reference passes strictly) | `1cac9152fd5e97a2f6eeac09db531f97b89c4a699f65b6859807e4c0e55469c1` |
| `app/test/goldens/goldens/timeline_strip_mini_widget.png` | Updated via targeted `--plain-name "F-31"` only | `9b4eb22eaefdd488f2adf7a87695a7abbfe353e360b534559b6227847a63a3be` |

Widget tests establish layout/hit bounds and Flutter raster golden parity; live GTK/compositor presentation, sleep/wake recovery, and unattended soak remain outside this gate (Phases 10–12).
