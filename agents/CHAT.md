See chat_archive/CHAT-archive-2026-03-01T20:09.md
See chat_archive/CHAT-ARCHIVE-20260402.md
See chat_archive/CHAT-ARCHIVE-20260526.md
See chat_archive/CHAT-ARCHIVE-20260611.md

## Archive Summary (through 2026-03-18 18:29)

**Sprint 4 close** (Feb 28 – Mar 1): BUG-13 hover-card X fixed (follows mouse not event center); BUG-14 tick visibility fixed (Midday Bias — tests only used 10 AM, missed Feb→Mar boundary). Golden test infra added (S4-29/30/31). v0.1.0 tagged ✅ 181 unit + 18 integration GREEN.

**Sprint 5** (Mar 1–6): Themes (dark/light/system), font scaling (11/13/15px), multi-calendar fan-out in CalendarController, collision detection, PKCE auth migration (clientViaUserConsent → manual PKCE + local HttpServer, no client secret in app), proxy /token secret injection. macOS build: shell32.dll moved to Windows-only path, Release.entitlements network.server added, 40.5MB .app ✅. v0.2.0 tagged ✅ 185/185 GREEN.

**v0.3.0 prep + hotfixes** (Mar 7–16): Wayland layer-shell (libgtk-layer-shell-dev optional), black hover gap fixed (getExpandedHeight public), countdown freeze fixed (recompute inside tick1s), X11 DOCK race fixed (set_x11_strut before gtk_widget_show). Quit button always-visible on strip (power_settings_new icon). Docs: ARCH.md v0.5, USER_GUIDE, README updated.

**Sprint 6 — Refactor Sprint** (Mar 18): 10-task refactor. T-01 AsyncGate\<T\> (generic pending-last guard), T-02 PeriodicController abstract, T-03 WindowResizeStrategy (Linux/Win/macOS), T-04 HoverController + Linux spurious-collapse suppression, T-05 EventBoundsCalculator, T-06 CountdownState VO, T-07-09 CountdownController/PaintTickController/CalendarRefreshController, T-10 TimelinePainter → 5 layers (Background/PastOverlay/Tick/Events/NowIndicator) + compositor. 226/226 GREEN ✅.

**Sprint 6 post — Linux async bugs** (Mar 18): BUG-A expand/collapse race → AsyncGate correctly serialises. BUG-B setSize() no-op on Linux → ARCH-001 restored GTK 3-step (setMin→setMax→setSize) in LinuxResizeStrategy. ARCH-002 expand order fixed (setMax→setSize→setMin). ARCH-003 priority-queue analysis → last-wins correct, closed. Manual UAT ✅ 226/226 GREEN.


## Archive Summary (through 2026-05-06 20:21)

**v0.3.1 (Apr 1–2)**: Secure credential storage (FlutterSecureTokenStore) and OAuth cancellation flow implemented. Isolated per-calendar fetches. Settings panel overflow and 3-column layout polished. Multi-calendar event deduplication and task improvements. 228/228 GREEN.

**v0.4.0 (Apr 14–15)**: Added real-time didChangeMetrics display width and DPI scale updates. Enabled Windows AppBar reservation re-assertion via metrics/refresh actions. Hotfixed Linux strut map timing issue by moving X11 strut configurations before application window mapping.

**Timeline Ticking & Resizing (Apr 17–19)**: Stable ClockService streams resolved frozen clock/countdown issues. Coalesced forceRefresh calendar bursts to prevent app locks. Unified window service bindings under realistic TestWidgetsFlutterBinding mocks. 249/249 GREEN.

**Pass-Through Removal & Send-to-Back (May 5–6)**: Purged transparent pass-through click-through features across all platform interaction strategies. Swapped to cross-platform Send-to-Back (F-27) lowering mechanics with 10-second auto-restore and continuous backgrounding reset. Wired up the new ExpansionController and decoupled single-window resize states. 309/309 GREEN.


## Archive Summary (through 2026-06-03)

**F-30 sprint + window resize-state groundwork, v0.5.1 (May 6 – Jun 3)**: ExpansionController / PhysicalWindowState / ResizeExecutor introduced and TimelineStrip wired to a single-window resize-state model. F-30 ran Phases A–E (gate reviews + UAT, suite ~417 green). v0.5.1 doc groom + brand consistency ("What's Happening?"). Windows AppBar reservation re-assertion work. Full raw log: chat_archive/CHAT-ARCHIVE-20260611.md.

> **Previous sprint archived:** `agents/chat_archive/CHAT_F35.md` (2026-12-05 12:14:24) — F-35 Reliability Foundations sprint (Phases 1-12 + Stage 3 Local Closeout C.1-C.6): repaired golden baseline, shipped typed retryable AsyncGate settlement, scoped per-source last-good ScheduleSnapshot & bounded fetches, calendar-only refresh + Send-to-Back placement/UX reset + 2-control mini fit, sole StripController visibility owner & WindowService native intent lane, and WindowObservationProbe/deadlines/quarantine/effect-key dedup (730 PASS / 5 macOS OAuth skips / 0 FAIL, lint exit 0). Isolated 66s release+debug mutter Xwayland UAT passed and disposable Phase 11 frame_sync=FALSE spike was reverted cleanly; dependable unattended-use & release readiness stay WITHHELD (PENDING user-scheduled 20 sleep/wake cycles, 1,000 transition stress, and 48h soak per F35-06 AC6). Zero commits, pushes, installs, deploys, or version bumps.

---

---
[<small>2026-12-07 09:17:04</small>] [**User**]->[**Neo**] *request*:
 All-day Out of Office event occasionally pops up on hover even though it does not appear on the time strip; we should not show any all-day events

---
[<small>2026-12-07 09:18:59</small>] [**make**]->[**all**] *build*:
 Build FAILED exit=2 | make test | /var/home/drusifer/Projects/happening/build/build.out

---
[<small>2026-12-07 09:19:16</small>] [**Neo**]->[**User**] *swe fix*:
 Step 0 RED (2 repro tests fail). Observed: all-day OOO hidden on strip pops hover card in gaps. Expected: exclude all-day events, never hover unpainted events. Cause: OOO uses midnight dateTime bypassing dateTime!=null; _handleMouse lacks EventsLayer visibility check. Fix: filter all-day dateTime in fetchEvents + match visibility in hover/eventAtX. Confirm?

---
[<small>2026-12-07 09:22:17</small>] [**make**]->[**all**] *build*:
 Build PASSED | make test | /var/home/drusifer/Projects/happening/build/build.out
00:07 +99: All tests passed!

---
[<small>2026-12-07 09:22:21</small>] [**Neo**]->[**Trin**] *swe handoff*:
 Fix applied for all-day OOO and unpainted hover events; 99 focused tests green. @Trin *qa uat all-day-ooo-hover

---
[<small>2026-12-07 09:23:53</small>] [**make**]->[**all**] *build*:
 Build PASSED | make lint | /var/home/drusifer/Projects/happening/build/build.out
maximum nesting level: 6
source lines of code: 98 lines


cd app && dart format --output=none --set-exit-if-changed lib/ test/
Formatted 125 files (0 changed) in 0.43 seconds.

---
[<small>2026-12-07 09:24:04</small>] [**Trin**]->[**Morpheus**] *qa handoff*:
 Defect fix verified: 734/734 pass (5 existing macOS skips), lint PASS (0 new warnings, 125/0 formatted). @Morpheus *lead review all-day-ooo-hover

---
[<small>2026-12-07 09:24:04</small>] [**Morpheus**]->[**all**] *lead review*:
 APPROVE: clean minimal fix at ingestion + single visibility predicate across paint/semantics/hover; L-008 logged. rubric LOOP_FIX: REPRO=S DIAG=S SURG=S NOSIDE=S GUARD=S

---
[<small>2026-12-07 20:53:25</small>] [**Morpheus**]->[**Cypher**] *lead story*:
 Queued TimelineStrip UX extraction in agents/morpheus/BACKLOG.md & agents/cypher/next_steps.md (UX-01/R5 countdown+audio policy, UX-02 hover/latch state) for next sprint alongside F-33 so TimelineStrip becomes a thin view without duplicating widget logic.
