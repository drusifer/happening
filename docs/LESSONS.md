# Lessons Learned: What's Happening?

This document records hard-won insights, gotchas, and reusable patterns discovered during development.

---

## L-001: GTK3 silently ignores `gtk_window_resize` on non-resizable windows
**Sprint**: F-28 Linux Reserved Space  
**Date**: 2026-05-18

On GTK 3, if `setResizable(false)` has been called, `gtk_window_resize()` is a silent no-op.
The window size is pinned to the Flutter widget's preferred size instead. This caused the
collapsed strip to leave a transparent ~280px band below it that blocked clicks on underlying
windows.

**Fix**: `LinuxResizeStrategy` calls `setResizable(true)` in `initialize()`. The window
remains effectively non-resizable to the user because it is frameless (no resize handles) and
has `_NET_WM_WINDOW_TYPE_DOCK`. See DEC-007.

---

## L-002: `window_manager.dock()` only works for left/right edges on Linux
**Sprint**: F-28 Linux Reserved Space  
**Date**: 2026-05-16

`window_manager`'s `dock()` API only supports docking to left and right edges; it cannot
reserve space at the top of the screen. `_NET_WM_STRUT_PARTIAL` must be set directly via
a custom Flutter plugin (`linux_dock_window_manager`). See DEC-006.

---

## L-003: Never use the `Opacity` widget on Linux for painting layers
**Sprint**: F-29 Astronomical Theme  
**Date**: 2026-05-24

The `Opacity` widget triggers a keyboard input regression on Linux (GTK): wrapping a
`TimelinePainter` in `Opacity` causes keyboard events to stop reaching the strip after the
first paint.

**Fix**: Use `canvas.saveLayer` with `BlendMode.dstIn` inside the `CustomPainter` instead
of `Opacity` in the widget tree. See feedback memory `feedback_opacity_gtk_regression.md`.

---

## L-004: Z-order save/restore pattern for hide/show features
**Sprint**: F-31 Timestrip Hide/Show  
**Date**: 2026-06-11

When implementing a hide/show cycle that coexists with a send-to-back (z-order lowering)
feature, the mini/hidden widget must guarantee always-on-top regardless of the pre-hide
z-order state.

**Pattern** (implemented in `_TimelineStripState._hideStrip` / `_showStrip`):

1. **Before hiding**: capture `_preHideSentToBack = _focusController.isSentToBack`.
   If `true`, call `restoreToFront()` so the mini widget starts at always-on-top.
2. **Hide**: proceed with animation and window resize.
3. **Before showing**: full strip is about to be visible — no z-order action needed yet.
4. **After show animation completes**: if `_preHideSentToBack` was `true`, re-apply
   `sendToBack()` and clear the flag.

This restores the user's interaction mode (H4 — Consistency) while ensuring the mini widget
is never accidentally hidden behind other windows.

---

## L-005: On Windows, `setMaximumSize(Size.infinite)` floors the window to the OS-min size
**Sprint**: F-31 Timestrip Hide/Show
**Date**: 2026-06-16

Bracketing a Windows resize with `wm.setMaximumSize(Size.infinite)` (intending "no max")
leaves a **broken max-track size**: `window_manager` casts `double.infinity` to a native
`LONG`, producing garbage. Win32 then clamps the window down to its OS-minimum tracking
size (~`136×39`) on the *next* `setBounds`/`setSize`, **regardless of the requested size** —
even when the request (e.g. `268×72.5`) is well above the floor.

**Symptom**: the hide/show mini strip looked correct momentarily (mini widget painted inside
the still-wide window), then truncated to `136×39` once `resizeToMiniStrip` ran. The
full-width (`3840`) strip happened to survive the same broken bracket; only the narrow mini
request exposed it. Misleading red herrings along the way: suspected DPR mismatch (ruled out —
`wmDpr == appDpr == 1.0`) and a delayed post-`setBounds` reset (ruled out — floored on the
*immediate* read).

**Fix**: pin `min == max == target` before sizing — the exact idiom
`WindowResizeStrategy.collapse/expand` already use (`setMinimumSize(target)` /
`setMaximumSize(target)` / size). With a sane max-track, `setBounds` reaches the target
exactly. `_resizeViaBounds` uses `setBounds` (not `setSize`) only because it also repositions
the window to the work-area origin in the same call. Corollary: the older
"`setSize` is clamped on Windows, use `setBounds`" comments were wrong — `setSize` works fine
*with the correct min/max bracket*.

**Two instances of this bug existed:**
1. `_resizeViaBounds` (hide/show mini strip) — truncated the narrow 268px window.
2. `_reserveCollapsedSpace` (full-mode AppBar reservation) — the long-standing "full mode
   shows up truncated on Windows" bug. The AppBar's `ABM_SETPOS` *usually* force-sizes the
   window to the full 3840 rect, masking the garbage max-track — but whenever that force
   doesn't fully take (focus loss, multi-monitor, show-after-hide), Win32 truncated it. The
   "force a refresh" workaround made it worse: re-running `_reserveCollapsedSpace` re-applied
   `setMaximumSize(Size.infinite)`, re-corrupting the max-track every time.

**Rule of thumb**: on Windows, *never* leave a window with `setMaximumSize(Size.infinite)`.
Always pin `min == max == target` around a resize. To later grow/shrink, the next resize
sets its own bracket first (see `WindowResizeStrategy.expand/collapse`).

**Normalization (the real fix)**: the bug existed in multiple copies because six code paths
each re-implemented the min/max-and-resize dance. These were unified into a single primitive,
`WindowResizeStrategy.applySize(size, {position})`, which owns the bracket
(`setMinimumSize(Size.zero)` → `setMaximumSize(size)` → geometry → `setMinimumSize(size)`).
The geometry call (`applyGeometry`) uses `setPosition` + `setSize` on **all** platforms.
`expand`, `collapse`, `resizeToMiniStrip`, `resizeToFullStrip`, and the Windows AppBar
reservation (`_reserveCollapsedSpace`) all route through `applySize`, so the bracket is correct
in exactly one place. Regression guard: `window_resize_strategy_test.dart` asserts `applySize`
caps max at the target and never calls `setMaximumSize(Size.infinite)`.

**Do NOT use `setBounds` for the geometry** (an earlier version of this refactor did, as a
Windows override). On Windows `setBounds` flakes on first show — it lands the window at ~1px,
and `setMinimumSize` cannot force-grow it back — so the initial layout came up 1px tall. The
only reason `setBounds` ever seemed necessary was that the broken `setMax(∞)` bracket floored
`setSize` to 136; once the bracket caps max at the target, plain `setSize` reaches even narrow
widths reliably, which is what `_handleFirstShow` already documented ("setSize via performResize
forcibly snaps the window; setBounds flakes on first show").

Footgun avoided: pinning `min == max` with the *target* set as the FIRST `setMinimumSize`
(i.e. `setMinimumSize(full)` before resizing) intermittently produced a 1px-tall window in
the AppBar path. `applySize` deliberately lowers the floor to `Size.zero` first, then pins it
up after the geometry call.

**Files**: `app/lib/features/timeline/timeline_strip.dart` (`_hideStrip`, `_showStrip`),
`app/lib/core/window/window_service.dart` (`prepareToHide`, `completeShow` hooks).

---

## L-006: Make regression tests by modeling the OS *reaction* in a fake — not by asserting calls
**Sprint**: Window State-Machine Refactor
**Date**: 2026-06-19

When a bug comes from how an external system (the OS, a native API) **reacts** to our calls,
a mock that only records the call is worthless — it will pass while the real app fails. We hit
this repeatedly on Windows: the unit tests asserted we *called* `setPosition(0,0)` /
`setSize(...)`, stayed green, and the strip still landed below the strut. The mock had no model
of the actual Win32 behavior: **a top AppBar window resized taller than its reserved band gets
relocated by Windows into the work area (below its own strut).**

The init "present" nudge grew the window 1px past the band (`73.5 > 73`), so Windows moved it to
`y=73`. `applyState` had positioned it correctly at `(0,0)` first; the nudge stranded it. The
`GEO[...]` trace from a real run showed `pos=(0,0)` after `applyState` then `pos=(0,73)` after
the present — that trace is what revealed the true OS rule to encode.

**How to make the regression test actually bite:**
1. **Model the OS reaction in a stateful fake.** `FakeWin32Desktop` tracks `position`/`size`/
   reserved band and applies the rule: `if (position.dy <= band && size.height.round() > band)
   position = Offset(position.dx, band)`. Wire it to the `WindowManager` mock's
   `setSize`/`setPosition`/`getPosition` and to the AppBar fake's `reserveTopBand`/`dispose`.
2. **Assert the resulting modeled state**, e.g. `expect(desktop.position, Offset.zero)` — not
   "was `setPosition` called".
3. **Ground the model in an observed real run** (the `GEO[...]` trace), so the fake matches
   reality, not a guess.
4. **Prove the test fails on the bug**: temporarily reintroduce the regression (grow-past-band)
   and confirm the test goes red (it reported `Actual: Offset(0.0, 55.0)`), then restore the fix.
   *A regression test you have never seen fail is not yet trustworthy.*

**The fix the test now guards**: the present nudge shrinks (`h-1 → h`) so it never exceeds the
band, and pins the origin afterward (`presentInitialFrame` in `windows_window_service.dart`).

**Corollary**: genuinely OS-only effects with no observable proxy (e.g. whether a frame actually
*composited*) still require a real run / integration test — be explicit in the test about what is
and isn't covered. See feedback memory `feedback_model_os_behavior_in_fakes.md`.

**DPI rounding (same lesson, extended)**: once the fake modeled the relocation, making it
**DPI-aware** exposed a second bug. The reserved band was `(h*dpr).round()` physical px, but the
window is sized in *logical* px and window_manager rounds it to physical independently — at
fractional DPI the window can round UP while the band rounds DOWN, so the window is 1px taller
than its band → relocation again. Fix: reserve the band with `(h*dpr).ceil()` so band ≥ window
physical height for any rounding. The fake models window physical as `ceil(size*dpr)` (worst case)
and a `dpr=1.1` test catches a `round()`-band (proven: fails with `Offset(0, 57.3)` = `63/1.1`,
passes with `ceil`).

**Files**: `app/test/core/window/windows_window_service_test.dart` (`FakeWin32Desktop`,
"init + present leaves the strip IN the strut").

---
## [2026-02-27] Flutter Snap Hijacks LLVM PATH — Cannot Be Fixed With PATH Override

> **Tags:** #Build #Linux #Flutter #LLVM #Neo

### Context
Sprint 2 Linux build via `make run` failed immediately after adding `flutter_secure_storage`.

### The Issue
Flutter snap's `env.sh` unconditionally prepends `/snap/flutter/150/usr/bin` to `$PATH` at startup. `flutter_tools` runs `which clang++`, resolves symlinks, then looks for `ld.lld` in the *same directory* as the resolved binary — which ends up being `/snap/flutter/150/usr/lib/llvm-10/bin/` (no linker there). Prepending system LLVM 20 to PATH in the Makefile has no effect because the snap re-prepends its own dirs first.

### The Solution
Removed the Flutter snap entirely (`sudo snap remove flutter`) and reinstalled via `git clone https://github.com/flutter/flutter.git -b stable ~/flutter`. For ARM64 (aarch64/Snapdragon X1E) there is no pre-built tarball — git clone is the correct install method.

### The Rule
**NEVER install Flutter via snap on Linux for desktop development.** Use git clone from the stable branch. The snap bundles LLVM 10 without a linker and its PATH injection cannot be overridden.

### References
- **Commit:** N/A (build system fix)
- **Files:** `Makefile`

---

## [2026-02-27] google_sign_in Has No Linux Desktop Implementation

> **Tags:** #Auth #Linux #Flutter #GoogleSignIn #Neo

### Context
After switching from snap to git Flutter, `make run` succeeded but clicking the sign-in strip threw `MissingPluginException` for `google_sign_in`.

### The Issue
The `google_sign_in` package supports Android, iOS, and Web only. It has no platform channel implementation for Linux desktop. The exception fires at runtime on first use.

### The Solution
Replaced `google_sign_in` (and `extension_google_sign_in_as_googleapis_auth`) with `googleapis_auth: ^2.0.0` + `url_launcher: ^6.2.0`. Used `clientViaUserConsent()` which starts a local loopback HTTP server, opens the browser for consent, and captures the auth code automatically.

### The Rule
**NEVER use `google_sign_in` for Linux desktop.** Use `googleapis_auth`'s `clientViaUserConsent` (loopback redirect flow) instead. Store client credentials in `assets/client_secret.json` (gitignored).

### References
- **Commit:** N/A (Sprint 2 auth refactor)
- **Files:** `app/lib/app.dart`, `app/pubspec.yaml`

---

## [2026-02-27] flutter_secure_storage_linux Bundles Old nlohmann/json — Breaks LLVM 20

> **Tags:** #Build #Linux #LLVM #Dependencies #Neo

### Context
After reinstalling Flutter from git, build failed with `-Werror,-Wdeprecated-literal-operator` inside `json.hpp`.

### The Issue
`flutter_secure_storage_linux 1.2.3` bundles an old version of nlohmann/json that uses the deprecated C++ literal operator syntax (`_json`). LLVM 20 compiles with `-Werror` and rejects it.

### The Solution
Removed `flutter_secure_storage` from `pubspec.yaml` entirely. The `TokenStore` abstract class stays (for future use); the concrete `FlutterSecureTokenStore` implementation was removed. Token persistence deferred to Sprint 3.

### The Rule
**Do NOT add `flutter_secure_storage` until upstream ships a version with json.hpp compatible with LLVM 20.** Track as S3-token. Use in-memory or file-based token storage as a temporary workaround.

### References
- **Commit:** N/A
- **Files:** `app/pubspec.yaml`, `app/lib/features/auth/token_store.dart`

---

## [2026-02-27] Window Height: Use Logical Pixels, Not `30.0 / dpr`

> **Tags:** #WindowManager #Linux #GTK #DPI #Neo

### Context
After reinstalling Flutter (snap → git), the window height was too tall again despite the BUG-03 fix (`30.0 / dpr`).

### The Issue
The BUG-03 fix assumed window_manager required physical pixels and pre-divided by DPR. With non-snap Flutter + proper GTK integration, `window_manager` takes **logical pixels** and GTK applies the system scale factor internally. Passing `30.0 / dpr` double-compensates and produces a window that is too short or too tall depending on the scale factor.

### The Solution
Changed `logicalHeight = 30.0 / dpr` → `logicalHeight = _kStripHeightLogical` (30.0). Let window_manager + GTK handle DPI.

### The Rule
**On Linux, `window_manager.setSize()` takes logical pixels.** Do not pre-divide by DPR. GTK applies the system scale factor automatically. The DPR division was a workaround for snap Flutter's broken GTK integration.

### References
- **Commit:** N/A (post-Sprint 2 fix)
- **Files:** `app/lib/core/window/window_service.dart`

---

## [2026-02-27] X11 Strut Requires Explicit libX11 Link in Runner CMakeLists

> **Tags:** #Build #Linux #X11 #CMake #Neo

### Context
Added `_NET_WM_STRUT_PARTIAL` hint to `my_application.cc` using `XInternAtom` / `XChangeProperty`. Build failed with: `libX11.so.6: error adding symbols: DSO missing from command line`.

### The Issue
GTK links X11 transitively but the linker (clang++ on arm64) requires all DSOs used directly to be listed explicitly. Using Xlib symbols without declaring the dependency causes a linker error even though `libX11.so` is present on the system.

### The Solution
Added `target_link_libraries(${BINARY_NAME} PRIVATE X11)` to `app/linux/runner/CMakeLists.txt`.

### The Rule
**Any direct use of Xlib symbols (`XInternAtom`, `XChangeProperty`, etc.) requires `target_link_libraries(... PRIVATE X11)` in the runner's CMakeLists.** Do not rely on GTK's transitive X11 dependency.

### References
- **Files:** `app/linux/runner/CMakeLists.txt`, `app/linux/runner/my_application.cc`

---

## [2026-03-16] X11 DOCK Type Must Be Set Before gtk_widget_show

> **Tags:** #Linux #X11 #WindowManager #Positioning #Neo

### Context
On startup the strip occasionally appeared too low with empty space above it. Restarting fixed it, indicating a race condition.

### The Issue
In `first_frame_cb`, `gtk_widget_show(toplevel)` was called before `set_x11_strut()`. The WM saw the window as a normal window type first and positioned it accordingly (e.g. below the desktop panel). Setting `_NET_WM_WINDOW_TYPE_DOCK` and `_NET_WM_STRUT_PARTIAL` after the window was already mapped didn't always trigger a reposition.

### The Solution
Swap the order: call `set_x11_strut()` before `gtk_widget_show()`. The toplevel is already realized (via `gtk_widget_realize` on the view), so `gtk_widget_get_window()` returns a valid GdkWindow. The WM sees the DOCK type from the first map event and never mispositions it.

### The Rule
**Set `_NET_WM_WINDOW_TYPE_DOCK` and `_NET_WM_STRUT_PARTIAL` before mapping the window.** A window's type hint must be applied before `gtk_widget_show` to guarantee the WM places it correctly from the start.

### References
- **Files:** `app/linux/runner/my_application.cc`

---

## [2026-04-25] Linux Shell Reservation Removed

> **Tags:** #Linux #Wayland #X11 #WindowManager #Architecture #Neo

### Context
The Linux runner previously reserved desktop space using X11 struts/DOCK hints
and optional Wayland `gtk-layer-shell`. Transparent Timestrip changed the product
goal from "reserve pixels" to "stay visible without getting in the user's way."

### The Issue
Shell reservation is compositor-specific and forced Happening to carry native
startup code, direct X11 linkage, optional layer-shell detection, and C++ parsing
of Dart settings.

### The Solution
Remove Happening-owned Linux shell reservation. Keep normal Flutter GTK startup
in `my_application.cc`, and keep capability policy in Dart:
`WindowInteractionStrategy`, `AppSettings.effectiveWindowMode(...)`, and
`SettingsPanel` availability filtering.

### The Rule
**Do not reintroduce Linux X11 struts, DOCK type, or Wayland layer-shell without
a new architecture decision.** Linux transparent mode must stay hidden unless a
real X11/XWayland or Wayland session validates pass-through behavior.

### References
- **Files:** `app/linux/runner/my_application.cc`,
  `app/linux/runner/CMakeLists.txt`,
  `agents/morpheus.docs/LINUX_WAYLAND_SIMPLIFICATION_ARCH_2026-04-25T16:41.md`

---

## [2026-02-27] Google OAuth Test Users Required for Unverified Apps

> **Tags:** #Auth #GoogleOAuth #Setup #Drew

### Context
After successfully opening the Google consent screen, sign-in was blocked with "Access blocked: Happening has not completed the Google verification process."

### The Issue
OAuth apps in "External" testing mode can only be used by accounts explicitly listed as Test Users in the Google Cloud Console OAuth consent screen.

### The Solution
In Google Cloud Console → APIs & Services → OAuth consent screen → Test users → Add Gmail address of the user.

### The Rule
**Add test user emails in Cloud Console before testing OAuth.** Unverified apps require explicit test user allowlisting. No app changes needed — this is a Cloud Console configuration step.

### References
- **Commit:** N/A
- **Files:** `assets/client_secret.json` (gitignored)

---

## [2026-03-03] Direct vs. Serialized Window Management (KISS Protocol)

> **Tags:** #Architecture #WindowManager #KISS #Morpheus

### Context
A complex asynchronous serialization queue was implemented in `WindowService` to prevent race conditions during rapid window resizing.

### The Issue
The serialization queue added significant architectural complexity and introduced state synchronization bugs where the window would get "stuck" if a platform call failed or if focus events fired in rapid succession. For low-frequency events like window resizing, the overhead was unjustified.

### The Solution
Reverted to a "KISS" approach: direct platform calls gated by simple boolean UI state checks. The `WindowService` became a stateless proxy for the platform, and the `TimelineStrip` became the sole arbiter of when to trigger a transition.

### The Rule
**Prefer direct, idempotent calls over complex serialization queues for low-frequency OS interactions.** Gating logic should live in the UI controller, not the service proxy, to ensure the physical window state always reflects the intended UI state.

### References
- **Files:** `app/lib/core/window/window_service.dart`, `app/lib/features/timeline/timeline_strip.dart`

---

## [2026-03-03] Context-Aware Hover Bounding (The Latch Logic)

> **Tags:** #UX #Hover #Collision #Neo

### Context
Users found it difficult to click action buttons on hover cards because moving the mouse horizontally toward a button would often trigger an adjacent overlapping event, causing the original card to vanish.

### The Issue
Standard 1D horizontal hit-testing is too sensitive for overlapping events. A single bounding box logic for both the strip and the card zone cannot satisfy both "precision navigation" and "stable interaction."

### The Solution
Implemented "Context-Aware Bounding Boxes":
1.  **Strip Zone**: Bounds match the exact event column width for precision selection.
2.  **Card Zone**: Bounds expand to the full width of the hover card.
3.  **The Latch**: The UI prioritizes the currently hovered event as long as the mouse remains within its (expanded) bounds, effectively "latching" the card open while the user moves toward buttons.

### The Rule
**Interaction bounds should adapt to the UI state.** Once a detail view is open, expand the "hit zone" to cover the entire interactive surface of that view to prevent focus-stealing from adjacent elements.

### References
- **Files:** `app/lib/features/timeline/timeline_strip.dart`, `app/lib/features/timeline/expansion_logic.dart`

---

## [2026-03-19] Windows ABM_SETPOS Mutates AppBarData Struct Fields

> **Tags:** #Windows #AppBar #Win32 #WindowManager #Neo

### Context
After collapse, the window was rendering at 140px wide instead of the full 3840px screen width.

### The Issue
`_reserveCollapsedSpace()` was being called twice: once at init (correct) and once on every `_doCollapse()` (wrong). On the second call, `ABM_SETPOS` had already mutated `rcLeft`/`rcRight` in the `_AppBarData` struct. Reading `rcLeft` (now ~3700) as the window X position placed the window at x=3700 with width=3840 — only 140px visible on a 3840-wide display.

### The Solution
Removed the redundant `_reserveCollapsedSpace()` call from `_doCollapse()`. AppBar reservation is a one-time init operation. `WindowsResizeStrategy.collapse()` correctly positions the window; there is no need to re-register with the AppBar system on every collapse.

### The Rule
**Call `SHAppBarMessage(ABM_SETPOS)` only once, at init.** After `ABM_SETPOS`, `rcLeft`/`rcRight` in the struct are unreliable — Windows adjusts them. Only `rcTop` is trustworthy post-SETPOS. Never re-invoke `_reserveCollapsedSpace` on state transitions.

### References
- **Files:** `app/lib/core/window/window_service.dart`

---

## [2026-03-19] Windows Expanded Window Area Must Be Transparent

> **Tags:** #Windows #Transparency #Flutter #UI #Neo

### Context
The expanded hover card window area appeared dark navy (light mode: white) behind and around the hover card on Windows.

### The Issue
The background `Container` in `TimelineStrip` filled the full expanded window height with `stripBackgroundColor` (opaque). On Linux, transparency isn't supported so this is correct. On Windows, DWM compositing supports per-pixel transparency — the expanded area outside the hover card should show the desktop.

### The Solution
Made the background container use `Colors.transparent` when `isExpanded && Platform.isWindows`. The strip painter and hover card each render their own opaque backgrounds, so no visual regression on the strip itself.

### The Rule
**On Windows, expanded window area below the hover card must be `Colors.transparent`.** Use `Platform.isWindows` to gate transparency. Linux keeps the opaque background since it doesn't support DWM-style transparency.

### References
- **Files:** `app/lib/features/timeline/timeline_strip.dart`

---

## [2026-03-03] Tiered UI Update Frequency for CPU Optimization

> **Tags:** #Performance #Flutter #CPU #Neo

### Context
The application was consuming 10-15% of a CPU core while idle, primarily due to full timeline repaints occurring 1-5 times per second.

### The Issue
1.  **Cascading Repaints**: High-frequency animation updates (5Hz) were triggering sibling repaints of the entire 3000px timeline canvas.
2.  **Over-driven Layout**: The heavy `TimelinePainter` was recalculating and redrawing everything at 1Hz, even when only the countdown text needed to change.

### The Solution
1.  **Repaint Isolation**: Wrapped the `CustomPaint` in a `RepaintBoundary` to decouple it from animation updates.
2.  **Tiered Clock Streams**: Updated `ClockService` to provide `tick1s` (for precise countdowns) and `tick10s` (for coarse timeline updates).
3.  **Conditional Animation**: Modified the animation timer to only run when an event is within a "critical" 2-minute window.

### The Rule
**Deactivate high-frequency timers when idle and isolate heavy painters behind a `RepaintBoundary`.** Use tiered update frequencies to match the precision requirements of different UI elements (e.g., 1s for text, 10s for backgrounds).

### References
- **Files:** `app/lib/core/time/clock_service.dart`, `app/lib/features/timeline/timeline_strip.dart`, `app/lib/features/timeline/timeline_painter.dart`

---

## [2026-03-23] GTK Window Expand: setMaximumSize First, Then setMinimumSize

> **Tags:** #Linux #GTK #WindowManager #Resize #Morpheus

### Context
Linux expand was flaky — "all black" or "no cards" on hover. Both symptoms caused by `isExpandedNotifier=true` while GTK never actually grew the window.

### The Issue
`LinuxResizeStrategy.expand()` used the order: `setSize → setMinimumSize → setMaximumSize`. This creates a `min > max` invalid constraint which GTK resolves unpredictably (compositor-dependent). Sometimes it grows the window, sometimes it clamps min to max and stays collapsed.

### The Solution
Swap to: `setMaximumSize(target) → setMinimumSize(target)`. This works because:
1. `setMaximumSize(target)`: lifts cap, constraints valid (`min < max`), window stays put
2. `setMinimumSize(target)`: raises floor to `min = max = target`, with `window < min` — **GTK must grow** (well-defined standard behavior, not compositor-dependent)

Drop the `setSize` advisory call — it is ignored when max-cap is still in place.

### The Rule
**On Linux GTK, expand via `setMaximumSize(target)` then `setMinimumSize(target)`.** The reliable forcing mechanism is GTK's guarantee that `window_size >= min_size`, NOT the `min > max` invalid constraint trick (which is unpredictable across compositor versions). Collapse order (setSize → setMinimumSize → setMaximumSize) remains correct.

### References
- **Files:** `app/lib/core/window/resize_strategy/linux_resize_strategy.dart`

---

## [2026-04-14] Refresh Screen Size and DPI on Metrics Changes

> **Tags:** #Windows #AppBar #DPI #WindowManager #Flutter #Morpheus

### Context
The Windows AppBar reservation correctly pushed maximized windows below the strip at launch, but could become stale after changing DPI scaling or screen dimensions while Happening was already running.

### The Issue
`WindowService` cached `_dpr` and `_screenWidth` at initialization. The Windows AppBar rect is expressed in physical pixels, so a post-launch DPI or display-size change made the cached rect stale. Once stale, Windows could stop enforcing the strip's work-area reservation and new windows could overlap the strip.

### The Solution
`WindowService` now implements `WidgetsBindingObserver.didChangeMetrics()` and refreshes display state from live APIs:
1. `window_manager.getDevicePixelRatio()` for DPR.
2. `screen_retriever.getPrimaryDisplay().size.width` for primary display width.
3. `_reserveCollapsedSpace()` on Windows to re-run `ABM_QUERYPOS`/`ABM_SETPOS` with updated physical-pixel values.
4. `_doExpand()` or `_doCollapse()` so the visible window matches the current display state.

The refresh button also calls `WindowService.reassertAppBar()`, which performs a full `ABM_REMOVE` -> `ABM_NEW` -> `_reserveCollapsedSpace()` cycle for manual recovery when another app overlaps the strip.

### The Rule
**Never treat DPR or primary-display width as launch-only constants.** Observe Flutter metric changes, refresh live display values, and reapply both the OS reservation and current window size. On Windows, use `_screenWidth * _dpr` for AppBar physical-pixel width, and trust only `rcTop` after `ABM_SETPOS`.

### References
- **Files:** `app/lib/core/window/window_service.dart`, `app/lib/features/timeline/timeline_strip.dart`

---

## [2026-04-02] Settings Panel Overflow: Positioned Needs a `bottom` Anchor for Bounded Height

> **Tags:** #Flutter #Layout #Settings #UI #Bob

### Context
The settings panel (opened from the timeline strip) was overflowing by 11px at some font sizes, and the calendar list had no vertical room to grow into.

### The Issue
The `Positioned` widget in `timeline_strip.dart` that housed `SettingsPanel` had only a `top` constraint and no `bottom`. Without both `top` and `bottom`, Flutter gives the child unbounded vertical space — so `Expanded` inside the panel had nothing to expand against, and the panel could grow beyond the window.

### The Solution
Added `bottom: 8` to the `Positioned`. This gives the panel a bounded height equal to `(windowHeight - collapsedHeight - 8)`. Inside the panel, the Calendars column uses `Expanded(child: ListView(...))` to fill that space.

### The Rule
**A `Positioned` child that contains `Expanded` or `Spacer` must have both `top` and `bottom` (or `height`) set.** Without a `bottom` anchor, height is unbounded and `Expanded` has nothing to fill against. The symptom is overflow or widgets that don't fill available space.

### References
- **Files:** `app/lib/features/timeline/timeline_strip.dart`, `app/lib/features/timeline/settings_panel.dart`

---

## [2026-04-02] Sign-In Screen Must Live Inside TimelineStrip as a Compositor Layer

> **Tags:** #Architecture #Auth #UI #Flutter #Bob

### Context
On first open (pre-auth), the app window had the wrong size. The sign-in prompt was rendered as a separate widget (`_SignInStrip`) that replaced `TimelineStrip` entirely when unauthenticated.

### The Issue
`windowService.collapse()` is called in `TimelineStrip.initState()`. When sign-in was a separate widget, `TimelineStrip` was never mounted — so `collapse()` never fired and the window started at the wrong height. Additionally, swapping the root widget on auth-state change caused a jarring visual transition.

### The Solution
Added `SignInLayer` as a `TimelineLayer` in the compositor pipeline (following the same pattern as `FetchingLayer`). `TimelineStrip` is now always mounted regardless of auth state. When `onSignIn != null`, the painter sets `isSignIn: true` and a `GestureDetector` overlay captures taps. All calendar-only UI (countdown, refresh, settings) is suppressed when in sign-in mode.

### The Rule
**The `TimelineStrip` must always be mounted.** Auth and loading states are painter layers, not widget swaps. This guarantees `windowService.collapse()` runs at startup and the window is sized correctly from the first frame.

### References
- **Files:** `app/lib/features/timeline/painters/sign_in_layer.dart` (new), `app/lib/features/timeline/timeline_painter.dart`, `app/lib/features/timeline/timeline_strip.dart`, `app/lib/app.dart`

---

## [2026-04-02] `Future.wait` on Per-Calendar Fetches: One 404 Poisons the Whole Batch

> **Tags:** #API #Calendar #ErrorHandling #Bob

### Context
Calendar events appeared in the debug log but the timeline strip showed nothing. The log showed: `Initial fetch failed. Emitting empty list to unblock UI` / `Fetch failed error: DetailedApiRequestError(status: 404, message: Not Found)`.

### The Issue
`CalendarController._fetch()` used `Future.wait(idsToFetch.map((id) => _service.fetchEvents(id)))`. If any single calendar ID returns a 404 (e.g. a group calendar the account no longer has access to), `Future.wait` throws and the entire result set is discarded. All events — including valid ones from other calendars — are lost.

### The Solution
Wrapped each per-calendar future with `.catchError`: if `fetchEvents(id)` throws, it logs a warning and returns `<CalendarEvent>[]`. The batch still completes and valid calendars contribute their events.

### The Rule
**Never use bare `Future.wait` on a list of independently-failable API calls.** Add `.catchError` (or equivalent) per item so one bad result doesn't discard all good ones. Log the failure at warn level so stale/invalid IDs are discoverable.

### References
- **Files:** `app/lib/features/calendar/calendar_controller.dart`

---

## [2026-04-02] Clear `selectedCalendarIds` on Sign-Out to Prevent Account Bleed

> **Tags:** #Auth #Settings #Calendar #Bob

### Context
After signing out and signing in with a different Google account, the app tried to fetch calendars from the previous account (group calendars, shared calendars), causing 404 errors on every fetch.

### The Issue
`selectedCalendarIds` is persisted in `settings.json`. Sign-out cleared the OAuth token but left the calendar ID list intact. On the next sign-in (potentially a different account), those stale IDs were fetched and failed.

### The Solution
In `_signOut()` in `app.dart`, call `settingsService.update(...)` with `selectedCalendarIds: const []` before transitioning state. The new account starts with no explicit selection, which defaults to `primary` only.

### The Rule
**Clear `selectedCalendarIds` on sign-out.** Calendar IDs are account-scoped. Any settings that reference server-side resources specific to a Google account must be reset when credentials change.

### References
- **Files:** `app/lib/app.dart`

---

## [2026-04-02] Don't Set Loading Auth State During OAuth — Strip Disappears

> **Tags:** #Auth #UX #Flutter #Bob

### Context
When the user tapped "sign in", the timeline strip disappeared and was replaced with a blank `SizedBox`. If the OAuth window was closed without completing, there was no way to exit the app.

### The Issue
`_signIn()` called `setState(() => _authState = _AuthState.loading)` immediately. The `loading` case in `build()` renders a `SizedBox(height: fontSize + 20)` — effectively invisible. The OAuth `await` is non-blocking (Flutter event loop runs fine), but the *display* was cleared, removing the power button and all other controls.

### The Solution
Removed the `setState` call from `_signIn()`. The strip stays in unauthenticated state (showing the sign-in prompt) throughout the OAuth flow. Auth state only changes to `authenticated` after `signIn()` resolves successfully.

### The Rule
**Never hide the strip UI during an async operation that the user may need to interrupt.** The `loading` display state is appropriate only for app startup (before first render). During user-initiated flows like OAuth, keep the UI interactive so the user retains control.

### References
- **Files:** `app/lib/app.dart`

---

## [2026-04-02] OAuth `server.first` Blocks Forever — Store `_pendingServer` for Cancellation

> **Tags:** #Auth #OAuth #UX #Async #Bob

### Context
If the user opened the OAuth browser window and then closed it without completing sign-in, the app hung indefinitely waiting for a redirect that would never come.

### The Issue
`HttpServer.bind()` starts a local loopback server; `await server.first` blocks until the browser redirects back with an auth code. If the user closes the browser, no redirect occurs and the future never resolves — permanently.

### The Solution
Store the server as `_pendingServer` (instance field on `GoogleAuthService`). Expose `cancelSignIn()` on the `AuthService` interface — it calls `_pendingServer?.close(force: true)`, which causes `server.first` to throw, which the catch block intercepts to return `false`. In the app, track `_isSigningIn` state and pass `onCancelSignIn` to `TimelineStrip`. The strip shows "Signing in… tap to cancel" during the flow and calls cancel on tap.

### The Rule
**Any `await` on an external event (OAuth redirect, file picker, etc.) needs a cancellation path.** Store the waitable resource as an instance field; expose a `cancel()` method that closes/completes it. Keep the UI interactive throughout so the user is never stuck.

### References
- **Files:** `app/lib/features/auth/auth_service.dart`, `app/lib/app.dart`, `app/lib/features/timeline/timeline_strip.dart`, `app/lib/features/timeline/painters/sign_in_layer.dart`

---

## Send-to-Back on Linux silently did nothing — undeclared runtime tool (2026-10-09)

### Context
On a fresh Fedora Silverblue toolbox the Send-to-Back button stopped lowering the strip. No error was shown.

### The Issue
`sendToBack()` shelled out to `xdotool` and `python3` (see DEC-011). `xdotool` was not installed.
The `Process.run` exception is caught and logged at `fine`, so the lower step was skipped invisibly.
Nothing — `setup.sh`, the README, the packaging manifests — listed `xdotool` as a dependency, and the
reason for using it over native code lived only in Drew's memory. Neo began rewriting it natively,
repeating an approach that had already failed under Wayland.

### The Solution
Declared the dependency: `scripts/setup.sh` now checks `xdotool`. Recorded the decision as DEC-011.
Installing it exposed two further faults (a ctypes pointer segfault, and `XLowerWindow` being unable
to move a dock window out of Mutter's dock layer); the fix was the `BELOW` state — see DEC-011.

### The Rule
**A tool the app shells out to is a dependency: declare it where setup and packaging will see it.**
And before replacing a workaround that looks odd, ask Oracle why it exists — if there is no record,
ask Drew and write the answer down before touching the code.

### References
- **Files:** `app/lib/core/window/interaction_strategy/base_window_interaction_strategy.dart`, `scripts/setup.sh`
- **Decision:** DEC-011

---

## L-007: Advancing Dart frame counts or setter `Future`s never prove native pixels rendered
**Sprint**: F-35 Reliability Foundations
**Date**: 2026-12-05

> **Tags:** #Linux #GTK #WindowManager #Observability #Reliability #Oracle

### Context
During the 2026-12-03 freeze incident and F-35 Phases 9–12, Flutter timers, pointer events, and Dart frame counters kept advancing (`>8,000` frames) and `WindowAdapter` setter `Future<void>`s completed immediately, yet the visible Linux window remained stuck at its old size (`3840x57` instead of `214x57.5`) because `GdkFrameClockIdle` had `freeze_count=1` and `cnativeapi` cached the last requested bounds instead of reading live OS state.

### Observation and Cause
Treating native setter completion or Dart `SchedulerBinding` frame counts as presentation truth conflates three separate facts: (1) Flutter engine scheduling, (2) async platform-channel dispatch, and (3) native compositor mapping/GTK frame-clock progress. A missing compositor `FRAME_DRAWN` ack, async WM geometry clamping, or cached adapter getters can all make Dart appear "applied" while the OS surface never changed or stopped drawing.

### Rule
**When executing native window transitions or evaluating display health, keep Dart command completion, live native geometry/surface readback, and GTK draw progression strictly separated:**
1. Route all window mutations through one intent lane (`WindowService`) paired with `WindowObservationProbe` generation/surface-fenced polling, reporting `degraded` / `uncertain` (`isApplied == false`) whenever native presentation stalls even if Dart frame counters advance.
2. Never allow mocked Dart unit tests or short headless runs to certify unattended OS sleep/wake reliability; require real-hardware soak telemetry (`AppDiagnostics` + GTK `HappeningDiagnostics`) before sign-off.

### Evidence and Scope
- **References:** `app/lib/core/window/window_result.dart`, `app/lib/core/window/window_service.dart`, `app/test/core/window/window_service_observation_test.dart`, `docs/sprints/F-35-reliability/NATIVE_FINDING.md`, `docs/FREEZE_DIAGNOSTICS.md`
- **Applies when:** Changing `WindowService`, native adapters, visibility transitions, health monitors, or signing off desktop reliability stories.

---

## L-008: All-day `outOfOffice` uses `dateTime` and unpainted spanning events must never hit-test
**Date**: 2026-12-07

> **Tags:** #Calendar #Timeline #Hover #HitTesting

### Context
An all-day Google Calendar `outOfOffice` event did not render on the timeline strip, yet moving the pointer over empty gaps between timed meetings opened its `HoverDetailOverlay` card.

### Observation and Cause
1. Google Calendar API v3 encodes regular all-day events with `start.date` (`start.dateTime == null`), whereas `outOfOffice` events always populate `start.dateTime`/`end.dateTime` (local midnight to next midnight for all-day spans). Filtering only `e.start?.dateTime != null` let all-day `outOfOffice` events into the schedule.
2. [`EventsLayer.paint`](../app/lib/features/timeline/painters/events_layer.dart) skipped events where neither endpoint fell inside `[windowStart, windowEnd]`, leaving a 24h `00:00–24:00` block unpainted on a 9h strip, while [`TimelineStrip._handleMouse`](../app/lib/features/timeline/timeline_strip.dart) and [`TimelineLayout.eventAtX`](../app/lib/features/timeline/timeline_layout.dart) still generated off-screen-wide hit bounds for every event.

### Rule
1. Exclude `eventType == 'outOfOffice'` and local-midnight-to-midnight full-day `dateTime` spans in `GoogleCalendarService.fetchEvents`.
2. Share one visibility predicate ([`TimelineLayout.isEventVisible`](../app/lib/features/timeline/timeline_layout.dart)) across painting, semantics, hover bounds, and `eventAtX` so an unpainted event can never intercept pointer hover.
