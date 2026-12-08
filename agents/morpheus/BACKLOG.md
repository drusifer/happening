# Morpheus Technical Backlog

Queued architectural and UX-maintainability items for upcoming sprint planning (`@Cypher *pm story` / `@Mouse *sm plan`).

---

## Next Sprint Queue — TimelineStrip UX Simplification (F-36 candidate)

Requested by Drew (2026-12-07) following F-35 local closeout and the all-day `outOfOffice` hover defect (`L-008`). Builds on `StripController` / `WindowService` / `ScheduleSnapshot` so `TimelineStrip` (`app/lib/features/timeline/timeline_strip.dart`, currently 1,558 lines) becomes a thin view over focused controllers.

### 1. `UX-01` (`R5`) — Unify Countdown & Audio Target Policy
- **Problem:** `_buildMiniWidget` and `_buildCountdownPositioned` in `app/lib/features/timeline/timeline_strip.dart` duplicate nearly identical active-event, next-overlap, next-to-start, color-urgency, and `_audioService.updateRemainingSeconds` logic inside widget `StreamBuilder`s.
- **Target Shape:** Extract a pure, standalone countdown & reminder target policy (`CountdownController` / `ReminderPolicy` per `docs/DOMAIN.md` & `PM_CLOSEOUT_REVIEW.md` `R5`) consumed by both full-strip and mini-strip widgets.
- **Why Now:** Removes two-place UX drift and gives `F-33` (Countdown Swing) a clean single owner instead of adding swing state into `_TimelineStripState`.
- **Invariants:** Preserve 1Hz tick isolation, `CountdownMetrics` / `kMiniFixedAllocation = 102` footprint sizing, tap-to-mute per target start timestamp, and back-to-back upcoming start audio behavior.

### 2. `UX-02` — Extract Hover, Latch & Strip UI Interaction State
- **Problem:** `_TimelineStripState` mixes widget rendering with mutable UX interaction state (`_hoveredEvent`, `_astroHit`, `_isHoveringStrip`, `_lastPointerEvent`, `_isSettingsOpen`, `_lastSentExpansionState`, `_computeEventBoundsMap`, `_findHoveredEvent`) and manual synchronization (`_prepareHideCollapse`, `_resetToFreshCollapsedState`).
- **Target Shape:** Extract pointer hit-testing, card-latching, and hover/panel UI state into a focused, unit-testable interaction coordinator/state helper driven by `TimelineLayout` (preserving `TimelineLayout.isEventVisible` single visibility source of truth per `L-008`) and feeding `StripController`.
- **Invariants:** Preserve strip-zone precision switching vs. card-zone latching (`ExpansionLogic.shouldPrioritizeLatch`), `Send-to-Back` collapsed UX reset, `hidden` guard against incidental hover expansion, and 250ms hover collapse grace.

---

## Carried Queued Work (Existing)
1. **`F-33` Countdown Swing (Final 10s):** Queued in `docs/PRD.md` and `agents/cypher/next_steps.md`; sequence cleanly after or alongside `UX-01` (`R5`).
2. **`F-35` Hardware Soak (`UAT-F35-05` / `F35-06 AC4, AC6`):** User-scheduled 20 host sleep/wake cycles, 1,000 transitions, 48h soak, and monitor hotplug before unattended-use sign-off (`docs/sprints/F-35-reliability/PM_CLOSEOUT_REVIEW.md`).
3. **Automated Linux Integration Harness & Cross-Platform Hardware Checks:** `app/integration_test/` suite for `bobp make integration-test-linux`, plus Windows/macOS verification and Snap/Flatpak version-sync cleanup.
