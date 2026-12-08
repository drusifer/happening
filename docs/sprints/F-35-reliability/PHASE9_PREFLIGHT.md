# F-35 Phase 9 Preflight: Adapter Provenance, Units, Origins & Surface Identity

- **Author / Date:** Neo · 2026-12-05
- **Trace:** [task.md](../../../task.md) (Phase 9 · `9.1`), [USER_STORIES.md](USER_STORIES.md) (`F35-02 AC5`, `F35-05 AC3–6`), [ARCHITECTURE.md](ARCHITECTURE.md) (`§§3, 5, 6`).

## 1. `WindowAdapter` & `cnativeapi` Getter Provenance

Verified against [window_adapter.dart](../../../app/lib/core/window/window_adapter.dart) and resolved `cnativeapi-0.6.2` (`nativeapi-0.6.2` / `window_manager 0.7.1`):

| Method / Property | Backing Implementation | Actual Provenance & Caveats | Phase 9 Classification Rule |
| --- | --- | --- | --- |
| `NativeWindowAdapter._window` | `_cachedWindow ??= WindowManager.instance.getCurrent()!` | Cached single instance with no refresh if the current native window handle changes (`w.id`). | Refresh via `getCurrent()` on native observation; track `surfaceId = '${w.id}'`. |
| `w.size` / `getSize()` | `Window::GetSize()` (`window_linux.cpp:1691`) | On Linux when `!gtk_widget_get_mapped(widget_) && requested_content_size_.width > 0`, returns **cached `requested_content_size_`**, NOT OS geometry. When unviewable, returns `gdk_window_get_width/height`. Only when mapped + viewable (`gtk_widget_get_mapped && gdk_window_is_viewable`) does it read live `GetLayout(...)`. | Legacy `getSize()`/`getPosition()` or `!isVisible` reads MUST be labeled `GeometryObservationSource.adapterReported`, never `nativeVerified`. |
| `w.position` / `getPosition()` | `Window::GetPosition()` (`window_linux.cpp:2061`) | Returns `{0,0}` if `gdk_window_ == nullptr`, `gdk_window_get_frame_extents` if unviewable, or `GetLayout(...).frame.{x,y}` when viewable. | Same: cached/unmapped reads remain `adapterReported`; missing/error stays `missing`/`unavailable`. |
| `w.id` / `w.isVisible` | `Window::GetId()`, GTK `gtk_widget_get_visible` / Win32 `IsWindowVisible` | Identifies native window surface handle (`id`) and mapped/visible status (`isVisible`). | Reject/flag any observation whose `surfaceId` differs from the active window or baseline. |
| `getDevicePixelRatio()` | `PlatformDispatcher.instance.views.first.devicePixelRatio` | Flutter view DPR (`1.0` default if `views` empty). | Used in `<= 1` physical px rounding tolerance: `(deltaLogical * dpr).abs() <= 1.0`. |
| Flutter `FrameTiming` (`AppDiagnostics`) | `WidgetsBinding.addTimingsCallback` | Engine/Dart frame completion only; continues during GTK frame-clock stalls (`docs/FREEZE_DIAGNOSTICS.md`). | Advancing Dart frames NEVER count as native presentation; `PresentationEvidence` remains `unknown`/`degraded` without a verified native presentation probe. |

## 2. Units, DPR & Expected Origins per Platform

- **Logical vs. physical units:**
  - `WindowAdapter` (`setSize`, `getSize`, `setPosition`, `getPosition`), `WindowResizeStrategy`, and `WindowExecutionInputs.sizeFor(state)` operate in **logical pixels**.
  - Linux `_NET_WM_STRUT_PARTIAL` (`linux_window_service.dart`, `linux_dock_window_manager_plugin.cc`) converts to **physical pixels** via `((baseTop + collapsedHeight) * dpr).round()` (and `gdk_monitor_get_scale_factor`).
  - Windows `screen_retriever` reports physical width (`toLogicalWidth` divides by `dpr`); `WindowsAppBar` reserves **physical pixels** (`_bandWidthPxFor` `round`, `_bandHeightPxFor` `ceil`) and returns physical `rcTop` (`_reservedTop = rcTop / dpr`).
- **Geometry match tolerance:** Compare both size (`width`, `height`) and origin (`dx`, `dy`) against `expectedSize` and `expectedOrigin` using `<= 1` **physical pixel** rounding tolerance:
  `max(|actual - expected|) * dpr <= 1.0 + 1e-6`.
- **Expected origin per platform:**
  - **Linux:** `reservedOrigin ?? inputs.activeDisplay?.workAreaOrigin ?? Offset.zero` (`Offset(display.workAreaOrigin.dx, _baseTopForInputs(inputs))` when reserved; clean top remembered in `_memo` excluding our own strut).
  - **Windows:** `reservedOrigin ?? Offset(xOffset, 0)` when AppBar enabled (`Offset(xOffset, _reservedTop)` when `shown + reserved`; `Offset(xOffset, 0)` when `hidden` or `overlay`), or `workAreaOrigin` when AppBar disabled.
  - **macOS / Base:** `inputs.activeDisplay?.workAreaOrigin ?? Offset.zero`.

## 3. Native Budgets, Quarantine & Effect-Key Dedup Rules

- **Injectable monotonic budgets:** `commandTimeout = 5s`, `executionTimeout = 15s`, `observationTimeout = 2s` at `50ms` polling (using monotonic `Stopwatch`/injected `elapsed`, independent of wall-clock jumps and non-blocking for `ClockService`/`CalendarController`).
- **Quarantine on timeout:** When raw native work exceeds `5s` command or `15s` execution budget, settle caller immediately (`WindowOutcome.timedOut`), quarantine the lane (`_quarantinedRaw`) so subsequent calls return explicit `WindowOutcome.unavailable` immediately (retaining latest `_intent` without stacking raw calls or retry storms). When raw work later settles, drop obsolete commits, clear quarantine, invalidate cached effect keys, and require a fresh baseline read on the next explicit/current execution.
- **Effect-key dedup & `force`:** Deduplicate on full `@immutable WindowEffectKey` (`stripState`, `windowMode`, `fontSizePx`, `displayKey`/`expectedOrigin`/`expectedSize`, `miniWidth`, `sentToBack`, `shadowEnabled`). Skip only when prior outcome achieved a clean applied baseline and `force == false`; never suppress `force: true` (`reapplyState`, `reassertAppBar`, forced `reconcile`) or retries after failure/timeout/mismatch/surface-change.
