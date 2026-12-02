import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/window/interaction_strategy/linux_window_interaction_strategy.dart';
import 'package:happening/core/window/linux_dock_window_manager.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/window_service.dart';
import 'package:logging/logging.dart';

/// Linux-specific WindowService with GTK strut (work-area reservation) support.
class LinuxWindowService extends WindowService {
  static final _log = Logger('LinuxWindowService');

  LinuxWindowService({
    required super.windowManager,
    required super.displayService,
    LinuxDockWindowManager? linuxDockWindowManager,
    Duration? positionSettleTimeout,
    this.positionPollInterval = const Duration(milliseconds: 25),
    Duration? workAreaPollInterval,
    Duration? workAreaTimeout,
    super.displayPollInterval,
  })  : _linuxDock = linuxDockWindowManager ?? LinuxDockWindowManager(),
        // Waits are disabled (single check) under `flutter test`, like
        // probeGeometryLater, unless a test opts in.
        positionSettleTimeout = positionSettleTimeout ??
            _unlessTest(const Duration(milliseconds: 400)),
        workAreaPollInterval = workAreaPollInterval ??
            _unlessTest(const Duration(milliseconds: 500)),
        workAreaTimeout =
            workAreaTimeout ?? _unlessTest(const Duration(seconds: 3)),
        super(
          interactionStrategy:
              LinuxWindowInteractionStrategy(wm: windowManager),
        );

  final LinuxDockWindowManager _linuxDock;

  /// How long to wait, after moving the window to another monitor, for GDK to
  /// report the window at its new position before the strut is evaluated. The
  /// X server's ConfigureNotify lags `setPosition`, and a strut set while GDK
  /// still thinks the window is on the old monitor reserves the wrong x-range.
  final Duration positionSettleTimeout;
  final Duration positionPollInterval;

  /// Spacing of the work-area reads used to measure the clean top, and the
  /// bound on the whole measurement.
  final Duration workAreaPollInterval;
  final Duration workAreaTimeout;

  /// True while the strut is released for a measurement: nothing may dock.
  bool _measuring = false;

  static Duration _unlessTest(Duration d) =>
      Platform.environment.containsKey('FLUTTER_TEST') ? Duration.zero : d;

  // ── Overrides ─────────────────────────────────────────────────────────────

  /// nativeapi's Linux DisplayManager never emits display events, so we drive
  /// refreshes from `didChangeMetrics` and a safety poll.
  @override
  bool get refreshDisplaysOnMetrics => true;

  @override
  Future<void> afterWindowShown(WindowMode mode) async {
    if (mode == WindowMode.reserved) {
      await _reserveLinuxStrut();
    }
  }

  @override
  void onDispose() => unawaited(_linuxDock.undock());

  @override
  Future<void> onWindowModeChanged(WindowMode mode) async {
    if (mode == WindowMode.reserved) {
      await _reserveLinuxStrut();
    } else {
      await _linuxDock.undock();
    }
  }

  /// Only waits for the window to land on the (new) monitor. It does NOT dock:
  /// `applyState` (reached via `reapplyCurrentState`) is the single place that
  /// docks/undocks, and it is state-aware (a hidden strip must stay undocked).
  @override
  Future<void> onDisplayChangedExtra({required bool moved}) async {
    // Nothing to settle unless the window was actually moved.
    if (!moved || windowMode != WindowMode.reserved) return;
    final display = activeDisplay;
    if (display == null) return;
    await _awaitWindowAt(displayOriginFor(display));
  }

  /// Polls the window position until it is within 2 logical px of [target] on
  /// both axes, bounded by [positionSettleTimeout]; logs and continues on
  /// timeout.
  Future<void> _awaitWindowAt(Offset target) async {
    final deadline = DateTime.now().add(positionSettleTimeout);
    while (true) {
      final pos = await wm.getPosition();
      if ((pos.dx - target.dx).abs() <= 2 && (pos.dy - target.dy).abs() <= 2) {
        return;
      }
      if (!DateTime.now().isBefore(deadline)) {
        _log.warning(
            'window did not settle at $target (last $pos); continuing');
        return;
      }
      await Future<void>.delayed(positionPollInterval);
    }
  }

  /// Releases the strut and measures the clean work-area top of [target] from
  /// fresh reads. A single read taken mid-reconfiguration (panel not applied
  /// yet, or a stale/clipped work area) must never become the remembered top.
  @override
  Future<DisplayInfo?> preparePlacement(DisplayInfo target) async {
    if (windowMode != WindowMode.reserved) return target;
    _measuring = true;
    try {
      await _linuxDock.undock();
      return await _measureCleanTop(target);
    } finally {
      _measuring = false;
    }
  }

  @override
  Future<Offset?> applyReservation(StripState state) async {
    if (windowMode != WindowMode.reserved) return null;
    if (state.isShown) {
      await _reserveLinuxStrut();
    } else {
      await _linuxDock.undock();
    }
    // Always place the strip at the top we reserved from. The probe's work
    // area moves below the strip once our strut is active, so falling back to
    // it would walk the strip down the screen.
    return Offset(activeDisplay?.workAreaOrigin.dx ?? 0, _baseTop());
  }

  @override
  Offset displayOriginFor(DisplayInfo d) =>
      Offset(d.workAreaOrigin.dx, _baseTopFor(d));

  // ── Internals ─────────────────────────────────────────────────────────────

  /// Reads the work area every [workAreaPollInterval] until two consecutive
  /// reads agree and look trustworthy, bounded by [workAreaTimeout]. Returns
  /// null when a newer display change superseded [target].
  ///
  /// Implausible reads (work area under half the monitor's width, or its top
  /// outside the upper quarter) are ignored. Suspect reads (the bottom of our
  /// last strut, i.e. not yet released; or no panel at all on the primary,
  /// which is what a not-yet-applied panel looks like) are only accepted once
  /// they have persisted to the timeout. That makes a one-shot re-verification
  /// unnecessary: a re-check would have to release the strut again, which
  /// visibly reflows maximized windows.
  Future<DisplayInfo?> _measureCleanTop(DisplayInfo target) async {
    final deadline = DateTime.now().add(workAreaTimeout);
    DisplayInfo? previous;
    DisplayInfo? lastPlausible;
    while (true) {
      await Future<void>.delayed(workAreaPollInterval);
      if (isDisposed) return null;
      final read = await refreshActiveDisplay();
      if (read == null || !read.isSameMonitorAs(target)) return null;

      if (_isPlausible(read)) {
        if (previous != null &&
            previous.workAreaOrigin == read.workAreaOrigin &&
            previous.workAreaSize == read.workAreaSize &&
            !_isOwnStrutEcho(read) &&
            !_isBarePrimary(read)) {
          return _accept(read, read.workAreaOrigin);
        }
        previous = lastPlausible = read;
      } else {
        previous = null;
      }
      if (!DateTime.now().isBefore(deadline)) break;
    }
    return _acceptOnTimeout(target, lastPlausible);
  }

  DisplayInfo _acceptOnTimeout(DisplayInfo target, DisplayInfo? read) {
    final memo = _memo;
    final remembered = memo != null && _isMemoMonitor(target) ? memo : null;
    if (read != null && !(remembered != null && _isOwnStrutEcho(read))) {
      return _accept(read, read.workAreaOrigin);
    }
    _log.warning('no usable work-area read for ${target.id}; falling back');
    return _accept(
      target,
      Offset(
        read?.workAreaOrigin.dx ?? target.monitorOrigin.dx,
        remembered?.baseTop ?? target.monitorOrigin.dy,
      ),
    );
  }

  /// Remembers [origin] as the clean top of [d]'s monitor and returns [d]
  /// carrying it.
  DisplayInfo _accept(DisplayInfo d, Offset origin) {
    _log.fine('measured clean work-area origin $origin for ${d.id}');
    _memo = _StrutMemo(
      monitorX: d.monitorOrigin.dx,
      strutPx: ((origin.dy + getCollapsedHeight()) * wm.getDevicePixelRatio())
          .round(),
      baseTop: origin.dy,
    );
    return d.withWorkAreaOrigin(origin);
  }

  bool _isPlausible(DisplayInfo d) {
    final inset = d.workAreaOrigin.dy - d.monitorOrigin.dy;
    return d.workAreaSize.width >= d.size.width / 2 &&
        inset >= -1 &&
        inset <= d.size.height / 4;
  }

  bool _isBarePrimary(DisplayInfo d) =>
      d.isPrimary && d.workAreaOrigin.dy - d.monitorOrigin.dy < 1;

  bool _isOwnStrutEcho(DisplayInfo d) {
    final memo = _memo;
    return memo != null &&
        (d.workAreaOrigin.dy * wm.getDevicePixelRatio() - memo.strutPx).abs() <=
            2;
  }

  bool _isMemoMonitor(DisplayInfo d) {
    final memo = _memo;
    return memo != null && (d.monitorOrigin.dx - memo.monitorX).abs() <= 2;
  }

  /// Last strut sent to the WM, with the clean top it was measured from. Kept
  /// after undock: the probe can still report the reserved work area until it
  /// refreshes. Keyed to a monitor by its x origin.
  _StrutMemo? _memo;

  /// Top of [d]'s work area *excluding our own strut* — where the strip
  /// belongs. Non-zero when a desktop panel (e.g. GNOME's top bar) sits above
  /// the strip.
  ///
  /// Once our strut is active the OS work area top moves down to our strut's
  /// bottom, so a read at or above that line (within a couple of physical px of
  /// WM rounding) is our own strut — or stale — and is replaced by the
  /// remembered clean top. A taller read, or a different monitor, is clean.
  double _baseTopFor(DisplayInfo d) {
    final top = d.workAreaOrigin.dy;
    final memo = _memo;
    if (memo != null && _isMemoMonitor(d) && top * dpr <= memo.strutPx + 2) {
      return memo.baseTop;
    }
    return top;
  }

  double _baseTop() {
    final d = activeDisplay;
    return d == null ? 0 : _baseTopFor(d);
  }

  Future<void> _reserveLinuxStrut() async {
    // A measurement needs the strut released; it docks when it is done.
    if (_measuring) return;
    // Struts are measured from the screen edge, so reserve down to the strip's
    // bottom edge, not just its height — otherwise a panel above the strip
    // leaves maximized windows overlapping it.
    final baseTop = _baseTop();
    final height = ((baseTop + getCollapsedHeight()) * dpr).round();
    _log.fine('LinuxWindowService._reserveLinuxStrut: height=$height '
        '(baseTop=$baseTop dpr=$dpr)');
    await _linuxDock.dock(height: height);
    _memo = _StrutMemo(
      monitorX: activeDisplay?.monitorOrigin.dx ?? 0,
      strutPx: height,
      baseTop: baseTop,
    );
  }
}

class _StrutMemo {
  const _StrutMemo({
    required this.monitorX,
    required this.strutPx,
    required this.baseTop,
  });
  final double monitorX;
  final int strutPx;
  final double baseTop;
}
