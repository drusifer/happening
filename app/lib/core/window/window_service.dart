import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/window/interaction_strategy/window_interaction_strategy.dart';
import 'package:happening/core/window/request_result.dart';
import 'package:happening/core/window/resize_strategy/window_resize_strategy.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/window_adapter.dart';
import 'package:happening/core/window/window_intent.dart';
import 'package:happening/core/window/window_result.dart';
import 'package:logging/logging.dart';

// ── WindowService ────────────────────────────────────────────────────────────
//
// TLDR:
// Overview: Owns all native OS window reconciliation on one serialized lane.
// Problem: Setter return values and cached getters hid geometry mismatches,
//          surface swaps, timeouts, and presentation stalls without quarantine.
// Solution: Add WindowService.reconcile/lastResult with provenance-tagged
//           readback, <= 1 physical-px tolerance, effect-key dedup with force
//           bypass, injectable 5s/15s/2s@50ms budgets, and hung-lane quarantine.
// Breaking Changes: Removed reverse `reapplyHandler` callback.
//
// ---------------------------------------------------------------------------

/// Immutable snapshot of logical/display inputs consumed by native window
/// execution helpers.
@immutable
class WindowExecutionInputs {
  const WindowExecutionInputs({
    required this.fontSizePx,
    required this.windowMode,
    required this.dpr,
    required this.screenWidth,
    required this.activeDisplay,
    required this.collapsedHeight,
    required this.expandedHeight,
    required this.miniWidth,
  });

  final double fontSizePx;
  final WindowMode windowMode;
  final double dpr;
  final double screenWidth;
  final DisplayInfo? activeDisplay;
  final double collapsedHeight;
  final double expandedHeight;
  final double miniWidth;

  /// Target window geometry in logical pixels for [state].
  Size sizeFor(StripState state) {
    switch (state) {
      case StripState.collapsedShown:
        return Size(screenWidth, collapsedHeight);
      case StripState.expandedShown:
        return Size(screenWidth, expandedHeight);
      case StripState.hidden:
        return Size(miniWidth, collapsedHeight);
    }
  }
}

class _NativeDeadlineException implements Exception {
  const _NativeDeadlineException(this.category, [this.operation = 'native']);
  final String category;
  final String operation;

  @override
  String toString() => 'Native deadline exceeded ($category: $operation)';
}

class _NativeQuarantinedException implements Exception {
  const _NativeQuarantinedException();

  @override
  String toString() => 'Window lane is quarantined';
}

class _NativeDisposedException implements Exception {
  const _NativeDisposedException();

  @override
  String toString() => 'WindowService is disposed';
}

class _ExecutionToken {
  _ExecutionToken(this.generation, this._isCurrentFn);

  final int generation;
  final bool Function() _isCurrentFn;
  bool invalidated = false;

  bool get isCurrent => !invalidated && _isCurrentFn();
}

/// Forwards [WindowAdapter] calls through [WindowService] per-command budget
/// and quarantine tracking without mutating Mockito signatures on caller mocks.
class _BoundedWindowAdapter implements WindowAdapter {
  _BoundedWindowAdapter(this._raw, this._owner);

  final WindowAdapter _raw;
  final WindowService _owner;

  @override
  double getDevicePixelRatio() => _raw.getDevicePixelRatio();

  @override
  Future<void> configureInitialWindow({
    required Size size,
    required Color backgroundColor,
    required bool alwaysOnTop,
    required bool skipTaskbar,
    required bool hideTitleBar,
  }) =>
      _owner._runBoundedCommand(
        'configureInitialWindow',
        () => _raw.configureInitialWindow(
          size: size,
          backgroundColor: backgroundColor,
          alwaysOnTop: alwaysOnTop,
          skipTaskbar: skipTaskbar,
          hideTitleBar: hideTitleBar,
        ),
      );

  @override
  Future<void> setAsFrameless() =>
      _owner._runBoundedCommand('setAsFrameless', _raw.setAsFrameless);

  @override
  Future<void> setBackgroundColor(Color color) => _owner._runBoundedCommand(
      'setBackgroundColor', () => _raw.setBackgroundColor(color));

  @override
  Future<void> setResizable(bool isResizable) => _owner._runBoundedCommand(
      'setResizable', () => _raw.setResizable(isResizable));

  @override
  Future<void> setMinimumSize(Size size) => _owner._runBoundedCommand(
      'setMinimumSize', () => _raw.setMinimumSize(size));

  @override
  Future<void> setMaximumSize(Size size) => _owner._runBoundedCommand(
      'setMaximumSize', () => _raw.setMaximumSize(size));

  @override
  Future<void> setSize(Size size, {bool animate = false}) =>
      _owner._runBoundedCommand(
          'setSize', () => _raw.setSize(size, animate: animate));

  @override
  Future<Size> getSize() => _owner._runBoundedCommand('getSize', _raw.getSize);

  @override
  Future<void> setPosition(Offset position, {bool animate = false}) =>
      _owner._runBoundedCommand(
          'setPosition', () => _raw.setPosition(position, animate: animate));

  @override
  Future<Offset> getPosition() =>
      _owner._runBoundedCommand('getPosition', _raw.getPosition);

  @override
  Future<void> setAlwaysOnTop(bool isAlwaysOnTop) => _owner._runBoundedCommand(
      'setAlwaysOnTop', () => _raw.setAlwaysOnTop(isAlwaysOnTop));

  @override
  Future<void> setAlwaysOnBottom(bool isAlwaysOnBottom) =>
      _owner._runBoundedCommand(
          'setAlwaysOnBottom', () => _raw.setAlwaysOnBottom(isAlwaysOnBottom));

  @override
  Future<void> setHasShadow(bool hasShadow) => _owner._runBoundedCommand(
      'setHasShadow', () => _raw.setHasShadow(hasShadow));

  @override
  Future<void> show({bool inactive = false}) =>
      _owner._runBoundedCommand('show', () => _raw.show(inactive: inactive));

  @override
  Future<void> focus() => _owner._runBoundedCommand('focus', _raw.focus);

  @override
  Future<void> blur() => _owner._runBoundedCommand('blur', _raw.blur);
}

class WindowService with WidgetsBindingObserver {
  static final _log = Logger('WindowService');
  static final Object _laneZoneKey = Object();

  WindowService({
    required WindowAdapter windowManager,
    required DisplayService displayService,
    WindowInteractionStrategy? interactionStrategy,
    Duration? displayPollInterval,
    this.commandTimeout = const Duration(seconds: 5),
    this.executionTimeout = const Duration(seconds: 15),
    this.observationTimeout = const Duration(seconds: 2),
    this.observationPollInterval = const Duration(milliseconds: 50),
    Duration Function()? elapsed,
    Future<void> Function(Duration)? sleep,
    int Function()? dartFrameCount,
  })  : _rawWm = windowManager,
        _displayService = displayService,
        _displayPollInterval = displayPollInterval ??
            (Platform.environment.containsKey('FLUTTER_TEST')
                ? null
                : const Duration(seconds: 5)),
        _sleep = sleep ?? Future<void>.delayed,
        _dartFrameCount = dartFrameCount {
    final clock = Stopwatch()..start();
    _elapsed = elapsed ?? () => clock.elapsed;
    _wm = _BoundedWindowAdapter(windowManager, this);
    _interactionStrategy =
        interactionStrategy ?? WindowInteractionStrategy.create(wm: _wm);
    _strategy = WindowResizeStrategy.create(wm: _wm);
  }

  final WindowAdapter _rawWm;
  late final WindowAdapter _wm;
  final DisplayService _displayService;
  late final WindowInteractionStrategy _interactionStrategy;
  late final WindowResizeStrategy _strategy;
  final Duration? _displayPollInterval;
  final Duration commandTimeout;
  final Duration executionTimeout;
  final Duration observationTimeout;
  final Duration observationPollInterval;
  late final Duration Function() _elapsed;
  final Future<void> Function(Duration) _sleep;
  final int Function()? _dartFrameCount;
  Timer? _displayPollTimer;

  /// Whether this platform must drive [DisplayService] refreshes itself.
  @protected
  bool get refreshDisplaysOnMetrics => false;

  /// The platform resize strategy routed through [_wm].
  @protected
  WindowResizeStrategy get strategy => _strategy;

  double _fontSizePx = kDefaultFontSizePx;
  double _desiredFontSizePx = kDefaultFontSizePx;
  WindowMode _windowMode = WindowMode.reserved;
  WindowMode _desiredWindowMode = WindowMode.reserved;
  StripState _stripState = StripState.collapsedShown;
  StripState _desiredStripState = StripState.collapsedShown;
  bool _sentToBack = false;
  bool _desiredSentToBack = false;
  int _intentGen = 0;
  WindowIntent _intent = const WindowIntent(generation: 0);

  /// Sole serialized native executor chain; at most one mutator runs at once.
  Future<void>? _laneTail;
  Completer<void>? _pendingPlacement;
  bool _reassertRequested = false;
  bool _displayChangePending = false;
  bool _needsPlacement = false;
  bool _disposed = false;

  // Phase 9 budget, quarantine, baseline, and dedup state.
  int _executionGen = 0;
  int _hungRawCount = 0;
  bool _quarantined = false;
  bool _needsFreshBaseline = true;
  String? _baselineSurfaceId;
  WindowEffectKey? _lastAppliedEffectKey;
  WindowResult? _lastResult;
  _ExecutionToken? _activeToken;
  Duration? _activeExecutionDeadline;
  final Set<Timer> _activeTimers = {};
  final List<VoidCallback> _disposeWaiters = [];

  @protected
  bool get isDisposed => _disposed;

  bool get isQuarantined => _quarantined;

  WindowResult? get lastResult => _lastResult;

  bool get _hasProbe => _rawWm is WindowObservationProbe;

  bool get _isInSoleLane => identical(Zone.current[_laneZoneKey], this);

  double _dpr = 1.0;
  double _screenWidth = 0;
  DisplayInfo? _activeDisplay;

  void _syncIntent({String? surfaceId}) {
    _intent = WindowIntent(
      generation: ++_intentGen,
      stripState: _desiredStripState,
      windowMode: _desiredWindowMode,
      fontSizePx: _desiredFontSizePx,
      sentToBack: _desiredSentToBack,
      reassertRequested: _reassertRequested,
      displayDirty: _displayChangePending,
      surfaceId: surfaceId ?? _baselineSurfaceId,
    );
  }

  // ── Protected accessors & executor seam for subclasses ────────────────────

  @protected
  WindowAdapter get wm => _wm;

  @protected
  double get dpr => _dpr;

  @protected
  double get screenWidth => _screenWidth;

  @protected
  double toLogicalWidth(double reportedWidth, double dpr) => reportedWidth;

  @protected
  DisplayInfo? get activeDisplay => _activeDisplay;

  /// Latest merged native reconciliation intent.
  WindowIntent get currentIntent => _intent;

  /// Captures the current explicit inputs consumed by native helper bodies.
  @protected
  WindowExecutionInputs captureExecutionInputs({
    double? fontSizePx,
    WindowMode? windowMode,
  }) {
    final effectiveFont = fontSizePx ?? _fontSizePx;
    return WindowExecutionInputs(
      fontSizePx: effectiveFont,
      windowMode: windowMode ?? _windowMode,
      dpr: _dpr,
      screenWidth: _screenWidth,
      activeDisplay: _activeDisplay,
      collapsedHeight: effectiveFont * 2.5 + 17.5,
      expandedHeight: effectiveFont * 10.0 + 170.0,
      miniWidth: getMiniWidth(effectiveFont),
    );
  }

  /// Expected logical origin per platform when verifying native geometry.
  @protected
  Offset expectedOriginFor(
    StripState state,
    WindowExecutionInputs inputs,
    Offset? reservedOrigin,
  ) =>
      reservedOrigin ?? inputs.activeDisplay?.workAreaOrigin ?? Offset.zero;

  /// Serializes [action] onto the sole native mutation lane, or executes
  /// directly when already holding the active lane zone. Disposals settle
  /// safely without invoking queued work.
  @protected
  Future<T> runInLane<T>(Future<T> Function() action) {
    if (_disposed) {
      if (null is T) return Future<T>.value(null as T);
      return Future<T>.error(StateError('WindowService is disposed'));
    }
    if (_isInSoleLane) {
      return action();
    }
    Future<T> run() {
      if (_disposed) {
        if (null is T) return Future<T>.value(null as T);
        throw StateError('WindowService is disposed');
      }
      return runZoned(action, zoneValues: {_laneZoneKey: this});
    }

    final prev = _laneTail;
    final result =
        prev == null ? Future<T>.sync(run) : prev.then<T>((_) => run());
    late final Future<void> tail;
    tail = result.then<void>(
      (_) {
        if (identical(_laneTail, tail)) _laneTail = null;
      },
      onError: (Object _, StackTrace __) {
        if (identical(_laneTail, tail)) _laneTail = null;
      },
    );
    _laneTail = tail;
    return result;
  }

  /// Executor seam routing native helper execution through the sole lane.
  @protected
  Future<T> executeNativeStep<T>(Future<T> Function() action) =>
      runInLane(action);

  // ── Budget & quarantine internals ─────────────────────────────────────────

  Duration _remainingCommandBudget() {
    final execDeadline = _activeExecutionDeadline;
    if (execDeadline == null) return commandTimeout;
    final remaining = execDeadline - _elapsed();
    if (remaining <= Duration.zero) return Duration.zero;
    return remaining < commandTimeout ? remaining : commandTimeout;
  }

  Future<T> _runBoundedCommand<T>(String opName, Future<T> Function() fn) {
    if (_disposed) {
      return Future<T>.error(const _NativeDisposedException());
    }
    if (_quarantined) {
      return Future<T>.error(const _NativeQuarantinedException());
    }
    final budget = _remainingCommandBudget();
    if (budget <= Duration.zero) {
      _enterQuarantine(null, opName, 'execution_timeout');
      return Future<T>.error(
          _NativeDeadlineException('execution_timeout', opName));
    }

    final completer = Completer<T>();
    late final Future<T> rawFuture;
    try {
      rawFuture = fn();
    } catch (e, st) {
      return Future<T>.error(e, st);
    }

    var settled = false;
    late final Timer timer;
    late final VoidCallback onDispose;

    void cleanup() {
      timer.cancel();
      _activeTimers.remove(timer);
      _disposeWaiters.remove(onDispose);
    }

    onDispose = () {
      if (settled || completer.isCompleted) return;
      settled = true;
      cleanup();
      completer.completeError(const _NativeDisposedException());
    };
    _disposeWaiters.add(onDispose);

    timer = Timer(budget, () {
      if (settled || completer.isCompleted) return;
      settled = true;
      cleanup();
      final category = _activeExecutionDeadline != null &&
              _elapsed() >= _activeExecutionDeadline!
          ? 'execution_timeout'
          : 'native_command_timeout';
      _enterQuarantine(rawFuture, opName, category);
      completer.completeError(_NativeDeadlineException(category, opName));
    });
    _activeTimers.add(timer);

    unawaited(rawFuture.then((value) {
      if (settled || completer.isCompleted) return;
      settled = true;
      cleanup();
      completer.complete(value);
    }, onError: (Object error, StackTrace stack) {
      if (settled || completer.isCompleted) return;
      settled = true;
      cleanup();
      completer.completeError(error, stack);
    }));

    return completer.future;
  }

  void _enterQuarantine(
      Future<Object?>? rawFuture, String opName, String category) {
    _quarantined = true;
    _lastAppliedEffectKey = null;
    _needsFreshBaseline = true;
    _activeToken?.invalidated = true;
    _lastResult = WindowResult(
      outcome: WindowOutcome.timedOut,
      generation: _intentGen,
      commandApplied: false,
      presentation: PresentationEvidence(
        status: PresentationEvidenceStatus.unknown,
        generation: _intentGen,
        surfaceId: _baselineSurfaceId,
        dartFrameCount: _dartFrameCount?.call(),
      ),
      hasObservationProbe: _hasProbe,
      failureCategory: category,
      diagnostic: '$opName exceeded budget',
    );
    if (rawFuture == null) return;
    _hungRawCount++;
    unawaited(rawFuture.then<void>((_) => _releaseHungRaw(),
        onError: (Object _, StackTrace __) => _releaseHungRaw()));
  }

  void _releaseHungRaw() {
    if (_hungRawCount > 0) _hungRawCount--;
    if (_hungRawCount == 0 && _activeToken == null) {
      _quarantined = false;
      _needsFreshBaseline = true;
    }
  }

  WindowResult _unavailableResult(int gen, String diagnostic) {
    final result = WindowResult(
      outcome: WindowOutcome.unavailable,
      generation: gen,
      commandApplied: false,
      presentation: PresentationEvidence(
        status: PresentationEvidenceStatus.unknown,
        generation: gen,
        surfaceId: _baselineSurfaceId,
        dartFrameCount: _dartFrameCount?.call(),
      ),
      hasObservationProbe: _hasProbe,
      failureCategory: 'lane_quarantined',
      diagnostic: diagnostic,
    );
    _lastResult = result;
    return result;
  }

  // ── Public API ────────────────────────────────────────────────────────────

  WindowMode get windowMode => _windowMode;

  Future<void> sendToBack() {
    if (_disposed) return Future<void>.value();
    _desiredSentToBack = true;
    _syncIntent();
    if (_quarantined || _hungRawCount > 0) {
      _unavailableResult(_intentGen, 'sendToBack blocked by quarantine');
      return Future<void>.value();
    }
    return runInLane(() async {
      if (_disposed || _quarantined) return;
      try {
        await _interactionStrategy.sendToBack();
        if (!_disposed && !_quarantined) {
          _sentToBack = true;
          _lastAppliedEffectKey = null;
        }
      } on _NativeDeadlineException catch (e) {
        _log.warning('sendToBack timed out: ${e.category}');
      } on _NativeQuarantinedException {
        _unavailableResult(_intentGen, 'sendToBack quarantined');
      } on _NativeDisposedException {
        return;
      }
    });
  }

  Future<void> restoreToFront() {
    if (_disposed) return Future<void>.value();
    _desiredSentToBack = false;
    _syncIntent();
    if (_quarantined || _hungRawCount > 0) {
      _unavailableResult(_intentGen, 'restoreToFront blocked by quarantine');
      return Future<void>.value();
    }
    return runInLane(() async {
      if (_disposed || _quarantined) return;
      try {
        await _interactionStrategy.restoreToFront();
        if (!_disposed && !_quarantined) {
          _sentToBack = false;
          _lastAppliedEffectKey = null;
        }
      } on _NativeDeadlineException catch (e) {
        _log.warning('restoreToFront timed out: ${e.category}');
      } on _NativeQuarantinedException {
        _unavailableResult(_intentGen, 'restoreToFront quarantined');
      } on _NativeDisposedException {
        return;
      }
    });
  }

  Future<void> focus() {
    if (_disposed) return Future<void>.value();
    if (_quarantined || _hungRawCount > 0) {
      _unavailableResult(_intentGen, 'focus blocked by quarantine');
      return Future<void>.value();
    }
    return runInLane(() async {
      if (_disposed || _quarantined) return;
      try {
        await _wm.focus();
      } on _NativeDeadlineException catch (e) {
        _log.warning('focus timed out: ${e.category}');
      } on _NativeQuarantinedException {
        _unavailableResult(_intentGen, 'focus quarantined');
      } on _NativeDisposedException {
        return;
      }
    });
  }

  /// Re-places the window from scratch (the refresh button): releases the
  /// platform reservation, re-reads the connected displays, moves, and
  /// re-applies the current tracked state inside the sole native lane.
  Future<void> reassertAppBar() {
    if (_disposed) return Future<void>.value();
    _reassertRequested = true;
    _lastAppliedEffectKey = null;
    _syncIntent();
    if (_quarantined || _hungRawCount > 0) {
      _unavailableResult(_intentGen, 'reassertAppBar blocked by quarantine');
      return Future<void>.error(const RequestSettlementException(
        RequestResult(RequestStatus.failed,
            failure: RequestFailure.unavailable),
      ));
    }
    return _enqueuePlacementBatch();
  }

  @protected
  Future<void> reassertInLane() => _reassertInner();

  Future<void> _reassertInner() async {
    if (_disposed) return;
    _log.info('WindowService.reassertAppBar: re-placing the window');
    await releaseReservation();
    if (_disposed) return;
    await _displayService.refreshNow();
    if (_disposed) return;

    final nextActive = _displayService.activeDisplay;
    if (nextActive == null) {
      await reapplyCurrentState();
      return;
    }

    _needsPlacement = true;
    final target =
        await preparePlacementWithInputs(nextActive, captureExecutionInputs());
    if (_disposed) return;
    if (target == null) {
      _displayChangePending = true;
      _syncIntent();
      return;
    }
    _needsPlacement = false;

    _dpr = _wm.getDevicePixelRatio();
    _screenWidth = toLogicalWidth(target.size.width, _dpr);
    _activeDisplay = target;
    final inputs = captureExecutionInputs();

    await _strategy.moveToDisplay(target,
        origin: displayOriginForWithInputs(target, inputs));
    if (_disposed) return;
    await onDisplayChangedExtraWithInputs(moved: true, inputs: inputs);
    if (_disposed) return;
    await reapplyCurrentState();
  }

  /// Call once, before [runApp], to set up the window with exclusive startup
  /// ownership on the sole native lane.
  Future<void> initialize({
    double initialFontSizePx = kDefaultFontSizePx,
    WindowMode initialWindowMode = WindowMode.reserved,
  }) {
    return runInLane(() async {
      if (_disposed) return;
      _fontSizePx = initialFontSizePx;
      _desiredFontSizePx = initialFontSizePx;
      _windowMode = initialWindowMode;
      _desiredWindowMode = initialWindowMode;
      _stripState = StripState.collapsedShown;
      _desiredStripState = StripState.collapsedShown;
      _syncIntent();

      final double realDpr = _wm.getDevicePixelRatio();
      _dpr = realDpr;
      final width = await _readActiveDisplayWidth();
      if (_disposed) return;
      _screenWidth = toLogicalWidth(width, _dpr);
      final inputs = captureExecutionInputs();
      final size = Size(width, inputs.collapsedHeight);

      _log.fine(
          'WindowService.initialize: dpr=$_dpr activeDisplay=$_activeDisplay '
          'size=$size collapsedHeight=${inputs.collapsedHeight} '
          'expandedHeight=${inputs.expandedHeight}');

      await _initializeInSeam(size, inputs);
      if (_disposed) return;

      _log.fine('WindowService.initialize: registering WidgetsBindingObserver');
      WidgetsBinding.instance.addObserver(this);
      _displayService.addListener(_onDisplayServiceChanged);
      final poll = _displayPollInterval;
      if (refreshDisplaysOnMetrics && poll != null) {
        _displayPollTimer =
            Timer.periodic(poll, (_) => _displayService.requestRefresh());
      }
    });
  }

  Future<void> _initializeInSeam(
      Size size, WindowExecutionInputs inputs) async {
    await _wm.configureInitialWindow(
      size: size,
      backgroundColor: Colors.transparent,
      alwaysOnTop: true,
      skipTaskbar: true,
      hideTitleBar: true,
    );
    if (_disposed) return;

    await _strategy.initialize(size, inputs.dpr);
    if (_disposed) return;
    if (inputs.activeDisplay != null) {
      await _strategy.moveToDisplay(inputs.activeDisplay!);
      if (_disposed) return;
    }
    await beforeShow(size, inputs.dpr, inputs.windowMode);
    if (_disposed) return;
    await _wm.setAsFrameless();
    if (_disposed) return;
    await performShow();
    if (_disposed) return;
    await afterWindowShownWithInputs(inputs);
    if (_disposed) return;
    await _interactionStrategy.initialize(inputs.windowMode);
    if (_disposed) return;
    await afterReadyToShow(inputs.windowMode);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _reassertRequested = false;
    _displayChangePending = false;
    _activeToken?.invalidated = true;
    _displayPollTimer?.cancel();
    _displayPollTimer = null;
    for (final timer in List.of(_activeTimers)) {
      timer.cancel();
    }
    _activeTimers.clear();
    for (final cb in List.of(_disposeWaiters)) {
      cb();
    }
    _disposeWaiters.clear();
    _displayService.removeListener(_onDisplayServiceChanged);
    WidgetsBinding.instance.removeObserver(this);
    _strategy.dispose();
    onDispose();
  }

  void _onDisplayServiceChanged() {
    if (_disposed) return;
    _reportPlacement(_onDisplayChanged());
  }

  @override
  void didChangeMetrics() {
    if (_disposed) return;
    if (refreshDisplaysOnMetrics) _displayService.requestRefresh();
    _reportPlacement(_onDisplayChanged());
  }

  void _reportPlacement(Future<void> pending) {
    unawaited(pending.catchError((Object error, StackTrace stack) {
      _log.severe('background placement failed', error, stack);
    }));
  }

  Future<void> setWindowMode(WindowMode mode) {
    if (_disposed || _desiredWindowMode == mode) {
      return Future<void>.value();
    }
    _desiredWindowMode = mode;
    _lastAppliedEffectKey = null;
    _syncIntent();
    if (_quarantined || _hungRawCount > 0) {
      _unavailableResult(_intentGen, 'setWindowMode blocked by quarantine');
      return Future<void>.value();
    }
    return runInLane(() async {
      if (_disposed || _quarantined || _windowMode == mode) return;
      final previousMode = _windowMode;
      try {
        _windowMode = mode;
        _syncIntent();
        final inputs = captureExecutionInputs(windowMode: mode);
        await onWindowModeChangedWithInputs(mode, inputs);
        if (_disposed || _quarantined) return;
        await _interactionStrategy.initialize(mode);
      } on _NativeDeadlineException catch (e) {
        _windowMode = previousMode;
        _syncIntent();
        _log.warning('setWindowMode timed out: ${e.category}');
      } on _NativeQuarantinedException {
        _windowMode = previousMode;
        _syncIntent();
        _unavailableResult(_intentGen, 'setWindowMode quarantined');
      } on _NativeDisposedException {
        return;
      } catch (_) {
        _windowMode = previousMode;
        _syncIntent();
        rethrow;
      }
    });
  }

  Future<void> updateHeights(double fontSizePx) {
    if (_disposed || _desiredFontSizePx == fontSizePx) {
      return Future<void>.value();
    }
    _desiredFontSizePx = fontSizePx;
    _lastAppliedEffectKey = null;
    _syncIntent();
    if (_quarantined || _hungRawCount > 0) {
      _unavailableResult(_intentGen, 'updateHeights blocked by quarantine');
      return Future<void>.value();
    }
    return runInLane(() async {
      if (_disposed || _quarantined || _fontSizePx == fontSizePx) return;
      _fontSizePx = fontSizePx;
      _syncIntent();
      _log.fine('WindowService.updateHeights: fontSizePx=$fontSizePx');
      try {
        await reapplyStateInLane(_stripState);
      } on RequestSettlementException catch (e) {
        _log.warning('updateHeights reapply failed: $e');
      } on _NativeDeadlineException catch (e) {
        _log.warning('updateHeights timed out: ${e.category}');
      } on _NativeQuarantinedException {
        _unavailableResult(_intentGen, 'updateHeights quarantined');
      } on _NativeDisposedException {
        return;
      }
      _log.fine('WindowService.updateHeights: reapply complete');
    });
  }

  /// Returns collapsed height in logical pixels (for window_manager APIs).
  double getCollapsedHeight() => _fontSizePx * 2.5 + 17.5;

  /// Returns expanded height in logical pixels (for window_manager APIs).
  double getExpandedHeight() => _fontSizePx * 10.0 + 170.0;

  /// Reconciles an explicit [WindowIntent] through the sole native lane and
  /// returns a typed [WindowResult] with provenance-tagged observation and
  /// presentation evidence.
  Future<WindowResult> reconcile(WindowIntent intent, {bool force = false}) {
    if (_disposed) {
      return Future.value(WindowResult(
        outcome: WindowOutcome.disposed,
        generation: intent.generation,
        commandApplied: false,
        presentation: PresentationEvidence(
          status: PresentationEvidenceStatus.unknown,
          generation: intent.generation,
        ),
        hasObservationProbe: _hasProbe,
      ));
    }
    _desiredStripState = intent.stripState;
    _desiredWindowMode = intent.windowMode;
    _desiredFontSizePx = intent.fontSizePx;
    _desiredSentToBack = intent.sentToBack;
    if (intent.reassertRequested) _reassertRequested = true;
    if (intent.displayDirty) _displayChangePending = true;
    _syncIntent(surfaceId: intent.surfaceId);

    if (_quarantined || _hungRawCount > 0) {
      return Future.value(
          _unavailableResult(intent.generation, 'lane quarantined'));
    }

    return runInLane(() => _reconcileExecutionInLane(
          intent,
          force: force || intent.reassertRequested,
        ));
  }

  /// The single applier: maps a [StripState] to geometry + platform
  /// reservation, idempotently. Routed through the sole native lane.
  Future<void> applyState(StripState state) {
    if (_disposed) return Future<void>.value();
    _desiredStripState = state;
    _syncIntent();
    if (_quarantined || _hungRawCount > 0) {
      _unavailableResult(_intentGen, 'applyState blocked by quarantine');
      return Future<void>.error(const RequestSettlementException(
        RequestResult(RequestStatus.failed,
            failure: RequestFailure.unavailable),
      ));
    }
    return runInLane(() => applyStateInLane(state, force: true));
  }

  @protected
  Future<void> applyStateInLane(StripState state, {bool force = false}) async {
    if (_disposed) return;
    _desiredStripState = state;
    _syncIntent();
    final intent = WindowIntent(
      generation: _intentGen,
      stripState: state,
      windowMode: _windowMode,
      fontSizePx: _fontSizePx,
      sentToBack: _sentToBack,
      surfaceId: _baselineSurfaceId,
    );
    final result = await _reconcileExecutionInLane(intent, force: force);
    if (result.isFailure) {
      throw RequestSettlementException(
        RequestResult(
          RequestStatus.failed,
          failure: _requestFailureFor(result.outcome),
        ),
      );
    }
  }

  RequestFailure _requestFailureFor(WindowOutcome outcome) {
    if (outcome == WindowOutcome.timedOut) return RequestFailure.deadline;
    if (outcome == WindowOutcome.unavailable) return RequestFailure.unavailable;
    return RequestFailure.handler;
  }

  Future<WindowResult> _reconcileExecutionInLane(
    WindowIntent intent, {
    bool force = false,
  }) async {
    final requestGeneration = intent.generation;
    if (_disposed) {
      return _disposedResult(requestGeneration);
    }
    if (_quarantined || _hungRawCount > 0) {
      return _unavailableResult(requestGeneration, 'lane quarantined');
    }

    final execGen = ++_executionGen;
    final token = _createExecutionToken(execGen);
    _activeExecutionDeadline = _elapsed() + executionTimeout;

    final outerCompleter = Completer<WindowResult>();
    final execTimer = _startExecutionTimer(
      executionTimeout,
      token,
      outerCompleter,
      requestGeneration,
    );

    final rawFuture = _runReconcileTurn(token, intent, force: force);

    var rawCompleted = false;
    rawFuture.then((result) {
      rawCompleted = true;
      _finishReconcileTurn(execTimer, token, outerCompleter, result);
    }, onError: (Object error, StackTrace stack) {
      rawCompleted = true;
      final result = _translateReconcileError(error, requestGeneration);
      _finishReconcileTurn(execTimer, token, outerCompleter, result);
    });

    final result = await outerCompleter.future;
    if (!rawCompleted &&
        !token.isCurrent &&
        result.outcome == WindowOutcome.timedOut) {
      _enterQuarantine(rawFuture, 'execution', result.failureCategory!);
    }
    return result;
  }

  _ExecutionToken _createExecutionToken(int execGen) {
    _activeToken?.invalidated = true;
    final token = _ExecutionToken(execGen, () => !_disposed && !_quarantined);
    _activeToken = token;
    return token;
  }

  Timer _startExecutionTimer(
    Duration timeout,
    _ExecutionToken token,
    Completer<WindowResult> completer,
    int requestGeneration,
  ) {
    late final Timer timer;
    timer = Timer(timeout, () {
      _activeTimers.remove(timer);
      if (completer.isCompleted || !token.isCurrent) return;
      token.invalidated = true;
      final timedOutResult = WindowResult(
        outcome: WindowOutcome.timedOut,
        generation: requestGeneration,
        commandApplied: false,
        presentation: PresentationEvidence(
          status: PresentationEvidenceStatus.unknown,
          generation: requestGeneration,
          surfaceId: _baselineSurfaceId,
          dartFrameCount: _dartFrameCount?.call(),
        ),
        hasObservationProbe: _hasProbe,
        failureCategory: 'execution_timeout',
        diagnostic: 'native execution exceeded $executionTimeout',
      );
      _lastAppliedEffectKey = null;
      _needsFreshBaseline = true;
      _lastResult = timedOutResult;
      completer.complete(timedOutResult);
    });
    _activeTimers.add(timer);
    return timer;
  }

  void _finishReconcileTurn(
    Timer execTimer,
    _ExecutionToken token,
    Completer<WindowResult> completer,
    WindowResult result,
  ) {
    execTimer.cancel();
    _activeTimers.remove(execTimer);
    if (identical(_activeToken, token)) {
      _activeToken = null;
      _activeExecutionDeadline = null;
    }
    if (!completer.isCompleted) {
      completer.complete(result);
    }
    if (_hungRawCount == 0 && _activeToken == null) {
      _quarantined = false;
    }
  }

  WindowResult _disposedResult(int generation) {
    final result = WindowResult(
      outcome: WindowOutcome.disposed,
      generation: generation,
      commandApplied: false,
      presentation: PresentationEvidence(
        status: PresentationEvidenceStatus.unknown,
        generation: generation,
      ),
      hasObservationProbe: _hasProbe,
    );
    _lastResult = result;
    return result;
  }

  WindowResult _translateReconcileError(Object error, int generation) {
    if (error is _NativeDisposedException) return _disposedResult(generation);
    if (error is _NativeQuarantinedException) {
      return _unavailableResult(generation, 'lane quarantined');
    }
    if (error is _NativeDeadlineException) {
      return _lastResult ??
          WindowResult(
            outcome: WindowOutcome.timedOut,
            generation: generation,
            commandApplied: false,
            presentation: PresentationEvidence(
              status: PresentationEvidenceStatus.unknown,
              generation: generation,
              dartFrameCount: _dartFrameCount?.call(),
            ),
            hasObservationProbe: _hasProbe,
            failureCategory: error.category,
            diagnostic: error.toString(),
          );
    }
    _lastAppliedEffectKey = null;
    var outcome = WindowOutcome.failed;
    var category = 'native_error';
    if (error is RequestSettlementException) {
      if (error.result.failure == RequestFailure.deadline) {
        outcome = WindowOutcome.timedOut;
        category = 'native_command_timeout';
      } else if (error.result.failure == RequestFailure.unavailable) {
        outcome = WindowOutcome.unavailable;
        category = 'lane_quarantined';
      }
    }
    final result = WindowResult(
      outcome: outcome,
      generation: generation,
      commandApplied: false,
      presentation: PresentationEvidence(
        status: PresentationEvidenceStatus.unknown,
        generation: generation,
        dartFrameCount: _dartFrameCount?.call(),
      ),
      hasObservationProbe: _hasProbe,
      failureCategory: category,
      diagnostic: '$error',
    );
    _lastResult = result;
    return result;
  }

  Future<WindowResult> _runReconcileTurn(
    _ExecutionToken token,
    WindowIntent intent, {
    required bool force,
  }) async {
    final baselineClock = await _refreshBaselineIfNeeded(token);
    if (!token.isCurrent || _disposed) {
      return _abortedResult(token, intent.generation);
    }

    final skipped = _maybeDeduplicate(token, intent, force: force);
    if (skipped != null) return skipped;

    _fontSizePx = intent.fontSizePx;
    if (!await _syncModeForTurn(token, intent.windowMode)) {
      return _abortedResult(token, intent.generation);
    }
    if (!await _syncZOrderForTurn(token, intent.sentToBack)) {
      return _abortedResult(token, intent.generation);
    }

    final applyInputs = captureExecutionInputs();
    final reservedOrigin =
        await _applyStateWithInputs(intent.stripState, applyInputs);
    if (!token.isCurrent || _disposed) {
      return _abortedResult(token, intent.generation);
    }

    final expectedOrigin =
        expectedOriginFor(intent.stripState, applyInputs, reservedOrigin);
    final postKey = _effectKeyFor(
      intent.stripState,
      applyInputs,
      expectedOrigin,
      sentToBack: _sentToBack,
    );

    final result = await _observeOutcome(
      token: token,
      expectedBounds: expectedOrigin & applyInputs.sizeFor(intent.stripState),
      dpr: applyInputs.dpr,
      expectedSurfaceId: intent.surfaceId ?? _baselineSurfaceId,
      baselineClock: baselineClock,
    );
    if (!token.isCurrent || _disposed) {
      return _abortedResult(token, intent.generation);
    }

    _commitOutcome(intent.stripState, postKey, result);
    return result;
  }

  Future<int?> _refreshBaselineIfNeeded(_ExecutionToken token) async {
    if (!_needsFreshBaseline || !_hasProbe) return null;
    final baseline = await _readProbeBaseline(token);
    if (!token.isCurrent || _disposed) return null;
    if (baseline?.surfaceId != null) {
      _baselineSurfaceId = baseline!.surfaceId;
    }
    _needsFreshBaseline = false;
    return baseline?.frameClock;
  }

  WindowResult? _maybeDeduplicate(
    _ExecutionToken token,
    WindowIntent intent, {
    required bool force,
  }) {
    if (force ||
        _displayChangePending ||
        _reassertRequested ||
        !_hasProbe ||
        _lastResult?.outcome != WindowOutcome.applied) {
      return null;
    }
    final inputs = captureExecutionInputs(
      fontSizePx: intent.fontSizePx,
      windowMode: intent.windowMode,
    );
    final preKey = _effectKeyFor(
      intent.stripState,
      inputs,
      expectedOriginFor(intent.stripState, inputs, null),
      sentToBack: intent.sentToBack,
    );
    if (_lastAppliedEffectKey != preKey) return null;

    final skipped = WindowResult(
      outcome: WindowOutcome.applied,
      generation: token.generation,
      commandApplied: false,
      deduplicated: true,
      geometry: _lastResult?.geometry,
      presentation: _lastResult?.presentation ??
          PresentationEvidence(
            status: PresentationEvidenceStatus.unknown,
            generation: token.generation,
            dartFrameCount: _dartFrameCount?.call(),
          ),
      hasObservationProbe: _hasProbe,
    );
    _lastResult = skipped;
    return skipped;
  }

  Future<bool> _syncModeForTurn(_ExecutionToken token, WindowMode mode) async {
    if (mode == _windowMode) return true;
    final inputs = captureExecutionInputs(windowMode: mode);
    await onWindowModeChangedWithInputs(mode, inputs);
    if (!token.isCurrent || _disposed) return false;
    await _interactionStrategy.initialize(mode);
    if (!token.isCurrent || _disposed) return false;
    _windowMode = mode;
    return true;
  }

  Future<bool> _syncZOrderForTurn(
      _ExecutionToken token, bool sentToBack) async {
    if (sentToBack == _sentToBack) return true;
    if (sentToBack) {
      await _interactionStrategy.sendToBack();
    } else {
      await _interactionStrategy.restoreToFront();
    }
    if (!token.isCurrent || _disposed) return false;
    _sentToBack = sentToBack;
    return true;
  }

  WindowResult _abortedResult(_ExecutionToken token, int requestGeneration) {
    if (_disposed) return _disposedResult(requestGeneration);
    return _lastResult ??
        WindowResult(
          outcome: WindowOutcome.superseded,
          generation: requestGeneration,
          commandApplied: false,
          presentation: PresentationEvidence(
            status: PresentationEvidenceStatus.unknown,
            generation: requestGeneration,
            dartFrameCount: _dartFrameCount?.call(),
          ),
          hasObservationProbe: _hasProbe,
        );
  }

  void _commitOutcome(
      StripState state, WindowEffectKey effectKey, WindowResult result) {
    _lastResult = result;
    if (result.outcome == WindowOutcome.applied) {
      _stripState = state;
      _lastAppliedEffectKey = effectKey;
      return;
    }
    _lastAppliedEffectKey = null;
    if (result.outcome == WindowOutcome.uncertain && !_hasProbe) {
      _stripState = state;
    }
    if (result.geometry?.staleSurface == true) {
      _needsFreshBaseline = true;
    }
  }

  Future<NativeWindowObservation?> _readProbeBaseline(
      _ExecutionToken token) async {
    final probe = _rawWm as WindowObservationProbe;
    return _runBoundedCommand('observeBaseline',
        () => probe.observeWindow(generation: token.generation));
  }

  WindowEffectKey _effectKeyFor(
    StripState state,
    WindowExecutionInputs inputs,
    Offset expectedOrigin, {
    required bool sentToBack,
  }) =>
      WindowEffectKey(
        stripState: state,
        windowMode: inputs.windowMode,
        fontSizePx: inputs.fontSizePx,
        displayKey: inputs.activeDisplay?.id.value ?? 'none',
        expectedOrigin: expectedOrigin,
        expectedSize: inputs.sizeFor(state),
        miniWidth: inputs.miniWidth,
        sentToBack: sentToBack,
        shadowEnabled: Platform.isLinux && state == StripState.collapsedShown,
      );

  Future<WindowResult> _observeOutcome({
    required _ExecutionToken token,
    required Rect expectedBounds,
    required double dpr,
    required String? expectedSurfaceId,
    required int? baselineClock,
  }) async {
    if (!_hasProbe) {
      return _observeLegacyAdapter(token, expectedBounds, dpr, baselineClock);
    }
    final probe = _rawWm as WindowObservationProbe;
    final start = _elapsed();
    var deadline = start + observationTimeout;
    final execDeadline = _activeExecutionDeadline;
    if (execDeadline != null && execDeadline < deadline) {
      deadline = execDeadline;
    }

    NativeWindowObservation? latestRaw;
    GeometryObservation? latestGeo;

    while (token.isCurrent && !_disposed) {
      final raw = await _runBoundedCommand('observeWindow',
          () => probe.observeWindow(generation: token.generation));
      latestRaw = raw;
      if (!token.isCurrent || _disposed) {
        return _abortedResult(token, token.generation);
      }
      final geo = evaluateGeometryObservation(
        observation: raw,
        expectedBounds: expectedBounds,
        dpr: dpr,
        observedAt: _elapsed(),
        generation: token.generation,
        expectedSurfaceId: expectedSurfaceId,
      );
      latestGeo = geo;
      if (geo.isNativeVerified) {
        return _resultFromObservation(token, raw, geo, baselineClock);
      }
      final remaining = deadline - _elapsed();
      if (remaining <= Duration.zero) break;
      final step = remaining < observationPollInterval
          ? remaining
          : observationPollInterval;
      await _sleep(step);
    }

    return _resultFromExpiredObservation(
        token, latestRaw, latestGeo, baselineClock);
  }

  WindowResult _resultFromObservation(
    _ExecutionToken token,
    NativeWindowObservation raw,
    GeometryObservation geo,
    int? baselineClock,
  ) {
    final presentation = buildPresentationEvidence(
      observation: raw,
      generation: token.generation,
      baselineFrameClock: baselineClock,
      dartFrameCount: _dartFrameCount?.call(),
    );
    return WindowResult(
      outcome: WindowOutcome.applied,
      generation: token.generation,
      commandApplied: true,
      geometry: geo,
      presentation: presentation,
      hasObservationProbe: true,
    );
  }

  WindowResult _resultFromExpiredObservation(
    _ExecutionToken token,
    NativeWindowObservation? raw,
    GeometryObservation? geo,
    int? baselineClock,
  ) {
    final stale = geo != null && (geo.staleSurface || geo.staleGeneration);
    final presentation = buildPresentationEvidence(
      observation: raw,
      generation: token.generation,
      baselineFrameClock: baselineClock,
      dartFrameCount: _dartFrameCount?.call(),
      stale: stale,
    );
    final outcome = _outcomeForObservation(geo);
    return WindowResult(
      outcome: outcome,
      generation: token.generation,
      commandApplied: true,
      geometry: geo,
      presentation: presentation,
      hasObservationProbe: true,
      failureCategory: _failureCategoryForObservation(geo),
      diagnostic: geo?.diagnostic,
    );
  }

  WindowOutcome _outcomeForObservation(GeometryObservation? geo) {
    if (geo == null) return WindowOutcome.uncertain;
    if (geo.staleSurface || geo.staleGeneration || geo.mismatch) {
      return WindowOutcome.failed;
    }
    if (geo.source == GeometryObservationSource.unavailable) {
      return WindowOutcome.unavailable;
    }
    return WindowOutcome.uncertain;
  }

  String _failureCategoryForObservation(GeometryObservation? geo) {
    if (geo == null) return 'missing_observation';
    if (geo.staleSurface) return 'stale_surface';
    if (geo.staleGeneration) return 'stale_generation';
    if (geo.mismatch) return 'geometry_mismatch';
    if (geo.source == GeometryObservationSource.adapterReported) {
      return 'adapter_reported_only';
    }
    if (geo.source == GeometryObservationSource.unavailable) {
      return 'observation_unavailable';
    }
    return 'missing_observation';
  }

  Future<WindowResult> _observeLegacyAdapter(
    _ExecutionToken token,
    Rect expectedBounds,
    double dpr,
    int? baselineClock,
  ) async {
    Size? actualSize;
    Offset? actualPos;
    var source = GeometryObservationSource.adapterReported;
    String? diag;
    try {
      actualSize = await _wm.getSize();
      actualPos = await _wm.getPosition();
    } on _NativeDeadlineException {
      rethrow;
    } on _NativeDisposedException {
      rethrow;
    } catch (e) {
      source = GeometryObservationSource.missing;
      diag = 'legacy adapter readback failed: $e';
    }
    final raw = NativeWindowObservation(
      source: source,
      size: actualSize,
      position: actualPos,
      generation: token.generation,
      diagnostic: diag,
    );
    final geo = evaluateGeometryObservation(
      observation: raw,
      expectedBounds: expectedBounds,
      dpr: dpr,
      observedAt: _elapsed(),
      generation: token.generation,
    );
    return WindowResult(
      outcome: WindowOutcome.uncertain,
      generation: token.generation,
      commandApplied: true,
      geometry: geo,
      presentation: buildPresentationEvidence(
        observation: raw,
        generation: token.generation,
        baselineFrameClock: baselineClock,
        dartFrameCount: _dartFrameCount?.call(),
      ),
      hasObservationProbe: false,
      failureCategory: source == GeometryObservationSource.adapterReported
          ? 'adapter_reported_only'
          : 'missing_observation',
      diagnostic: diag,
    );
  }

  Future<Offset?> _applyStateWithInputs(
      StripState state, WindowExecutionInputs inputs) async {
    if (_disposed) return null;
    final size = inputs.sizeFor(state);
    await updateShadow(state);
    if (_disposed) return null;
    final reservedOrigin = await applyReservationWithInputs(state, inputs);
    if (_disposed) return null;
    final origin =
        reservedOrigin ?? inputs.activeDisplay?.workAreaOrigin ?? Offset.zero;
    _log.fine('applyState: $state → size=$size origin=$origin '
        '(reserved=$reservedOrigin)');
    await _strategy.applySize(size, position: origin);
    if (_disposed) return reservedOrigin;
    await logGeometry('applyState:$state');
    probeGeometryLater('applyState:$state');
    return reservedOrigin;
  }

  /// Logs the window's actual position + size. Diagnostic instrumentation;
  /// failures are swallowed so it is safe under test mocks.
  @protected
  Future<void> logGeometry(String label) async {
    if (_disposed || _quarantined) return;
    try {
      final pos = await _wm.getPosition();
      final size = await _wm.getSize();
      _log.fine('GEO[$label]: pos=$pos size=$size '
          'workAreaOrigin=${_activeDisplay?.workAreaOrigin} dpr=$_dpr');
    } on _NativeDeadlineException {
      rethrow;
    } on _NativeDisposedException {
      return;
    } catch (e) {
      _log.warning('GEO[$label]: failed: $e');
    }
  }

  @protected
  void probeGeometryLater(String label) {
    if (_disposed || Platform.environment.containsKey('FLUTTER_TEST')) return;
    for (final ms in const [150, 500, 1200]) {
      Future.delayed(
        Duration(milliseconds: ms),
        () => unawaited(logGeometry('$label +${ms}ms')),
      );
    }
  }

  // ── Virtual hooks & explicit-input seam delegates ─────────────────────────

  @protected
  Future<DisplayInfo?> preparePlacementWithInputs(
          DisplayInfo target, WindowExecutionInputs inputs) =>
      preparePlacement(target);

  @protected
  Future<DisplayInfo?> preparePlacement(DisplayInfo target) async => target;

  @protected
  Future<DisplayInfo?> refreshActiveDisplay() => _displayService.refreshNow();

  @protected
  Offset displayOriginForWithInputs(
          DisplayInfo d, WindowExecutionInputs inputs) =>
      displayOriginFor(d);

  @protected
  Offset displayOriginFor(DisplayInfo d) => d.workAreaOrigin;

  @protected
  Future<void> beforeShow(Size size, double dpr, WindowMode mode) async {
    return;
  }

  @protected
  Future<void> performShow() async {
    await _wm.show();
    if (_disposed) return;
    await _wm.focus();
  }

  @protected
  Future<void> afterWindowShownWithInputs(WindowExecutionInputs inputs) =>
      afterWindowShown(inputs.windowMode);

  @protected
  Future<void> afterWindowShown(WindowMode mode) async {
    return;
  }

  @protected
  Future<void> afterReadyToShow(WindowMode mode) async {
    return;
  }

  @protected
  void onDispose() {
    return;
  }

  @protected
  Future<void> onWindowModeChangedWithInputs(
          WindowMode mode, WindowExecutionInputs inputs) =>
      onWindowModeChanged(mode);

  @protected
  Future<void> onWindowModeChanged(WindowMode mode) async {
    return;
  }

  @protected
  Future<Offset?> applyReservationWithInputs(
          StripState state, WindowExecutionInputs inputs) =>
      applyReservation(state);

  @protected
  Future<Offset?> applyReservation(StripState state) async => null;

  @protected
  Future<void> updateShadow(StripState state) async {
    if (Platform.isLinux) {
      await _wm.setHasShadow(state == StripState.collapsedShown);
    }
  }

  @protected
  Future<void> presentInitialFrame() async {
    return;
  }

  @protected
  Future<void> onDisplayChangedExtraWithInputs(
          {required bool moved, required WindowExecutionInputs inputs}) =>
      onDisplayChangedExtra(moved: moved);

  @protected
  Future<void> onDisplayChangedExtra({required bool moved}) async {
    return;
  }

  @protected
  Future<void> releaseReservation() async {
    return;
  }

  // ── Public hide/show API ──────────────────────────────────────────────────

  double? _miniFootprintFontPx;
  double _miniFootprintWidth = 0;

  double getMiniWidth(double fontSizePx) {
    final base = fontSizePx * 9.0 + 12.0 + 8.0 + 24.0 + 16.0 + 10.0;
    return _miniFootprintFontPx == fontSizePx
        ? math.max(base, _miniFootprintWidth)
        : base;
  }

  bool setMiniFootprint(double fontSizePx, double width) {
    if (!width.isFinite || width <= 0) {
      _log.warning('mini footprint rejected: width=$width');
      return false;
    }
    final before = getMiniWidth(fontSizePx);
    _miniFootprintFontPx = fontSizePx;
    _miniFootprintWidth = width;
    final after = getMiniWidth(fontSizePx);
    if (before == after) return false;
    if (_screenWidth > 0 && after > _screenWidth) {
      _log.severe('mini footprint fit blocker: required width=$after exceeds '
          'display width=$_screenWidth');
    }
    return true;
  }

  Future<void> hideStrip() => applyState(StripState.hidden);

  Future<void> showStrip() => applyState(StripState.collapsedShown);

  // ── Internal placement & display refresh ──────────────────────────────────

  Future<void> _onDisplayChanged() {
    if (_disposed) return Future<void>.value();
    _displayChangePending = true;
    _lastAppliedEffectKey = null;
    _syncIntent();
    if (_quarantined || _hungRawCount > 0) {
      _unavailableResult(_intentGen, 'display change blocked by quarantine');
      return Future<void>.value();
    }
    return _enqueuePlacementBatch();
  }

  Future<void> _enqueuePlacementBatch() {
    final pending = _pendingPlacement;
    if (pending != null) return pending.future;
    final batch = _pendingPlacement = Completer<void>();
    unawaited(runInLane(() => _drainPlacementBatch(batch)));
    return batch.future;
  }

  Future<void> _drainPlacementBatch(Completer<void> batch) async {
    Object? firstError;
    StackTrace? firstStack;
    try {
      while ((_reassertRequested || _displayChangePending) &&
          !_disposed &&
          !_quarantined) {
        try {
          if (_reassertRequested) {
            _reassertRequested = false;
            _syncIntent();
            await _reassertInner();
          } else {
            _displayChangePending = false;
            _syncIntent();
            await _onDisplayChangedInner();
          }
        } catch (e, st) {
          firstError ??= e;
          firstStack ??= st;
          _log.severe('window placement failed', e, st);
          await _restoreAfterFailedPlacement();
        }
      }
    } finally {
      if (identical(_pendingPlacement, batch)) {
        _pendingPlacement = null;
      }
      if (!batch.isCompleted) {
        if (firstError != null) {
          batch.completeError(firstError, firstStack);
        } else {
          batch.complete();
        }
      }
    }
  }

  Future<void> _restoreAfterFailedPlacement() async {
    _needsPlacement = false;
    if (_disposed || _quarantined || _hungRawCount > 0) return;
    try {
      await reapplyCurrentState();
    } catch (e, st) {
      _log.severe('re-apply after a failed placement also failed', e, st);
    }
  }

  Future<void> _onDisplayChangedInner() async {
    if (_disposed) return;
    final newDpr = _wm.getDevicePixelRatio();
    final nextActive = _displayService.activeDisplay;
    final newWidth = toLogicalWidth(nextActive?.size.width ?? 0, newDpr);
    final activeChanged = _needsPlacement ||
        !(_activeDisplay?.isSameMonitorAs(nextActive) ?? nextActive == null);
    if (newWidth <= 0) {
      _log.fine(
          'WindowService._onDisplayChangedInner: invalid width ($newWidth), skipping');
      return;
    }
    if (newDpr == _dpr && newWidth == _screenWidth && !activeChanged) {
      _log.fine('WindowService._onDisplayChangedInner: no change, skipping');
      return;
    }

    var moved = false;
    if (activeChanged && nextActive != null) {
      _needsPlacement = true;
      final target = await preparePlacementWithInputs(
          nextActive, captureExecutionInputs());
      if (_disposed) return;
      if (target == null) {
        _displayChangePending = true;
        _syncIntent();
        return;
      }
      _needsPlacement = false;
      _dpr = _wm.getDevicePixelRatio();
      _screenWidth = toLogicalWidth(target.size.width, _dpr);
      _activeDisplay = target;
      moved = true;
      final inputs = captureExecutionInputs();
      final origin = displayOriginForWithInputs(target, inputs);
      await _strategy.moveToDisplay(target, origin: origin);
      if (_disposed) return;
    } else {
      _dpr = newDpr;
      _screenWidth = newWidth;
      _activeDisplay = nextActive;
    }

    final inputs = captureExecutionInputs();
    await onDisplayChangedExtraWithInputs(moved: moved, inputs: inputs);
    if (_disposed) return;
    await reapplyCurrentState();
  }

  Future<double> _readActiveDisplayWidth() async {
    final active = _displayService.activeDisplay;
    if (active != null) {
      _activeDisplay = active;
      return active.size.width;
    }
    _log.warning(
        'WindowService.initialize: DisplayService.activeDisplay is null; '
        'falling back to 1920.0');
    return 1920.0;
  }

  @protected
  Future<void> reapplyCurrentState() => reapplyStateInLane(_stripState);

  Future<void> reapplyState(StripState state) {
    if (_disposed) return Future<void>.value();
    _desiredStripState = state;
    _lastAppliedEffectKey = null;
    _syncIntent();
    if (_quarantined || _hungRawCount > 0) {
      _unavailableResult(_intentGen, 'reapplyState blocked by quarantine');
      return Future<void>.error(const RequestSettlementException(
        RequestResult(RequestStatus.failed,
            failure: RequestFailure.unavailable),
      ));
    }
    return runInLane(() => reapplyStateInLane(state));
  }

  @protected
  Future<void> reapplyStateInLane(StripState state) async {
    if (_disposed) return;
    await applyStateInLane(state, force: true);
    if (_disposed) return;
    final inputs = captureExecutionInputs();
    await afterReapplyStateWithInputs(state, inputs);
  }

  @protected
  Future<void> afterReapplyStateWithInputs(
          StripState state, WindowExecutionInputs inputs) =>
      afterReapplyState(state);

  @protected
  Future<void> afterReapplyState(StripState state) async {
    return;
  }
}
