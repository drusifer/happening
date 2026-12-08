import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/display/display_id.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/window/linux_dock_window_manager.dart';
import 'package:happening/core/window/linux_window_service.dart';
import 'package:happening/core/window/macos_window_service.dart';
import 'package:happening/core/window/request_result.dart';
import 'package:happening/core/window/strip_controller.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/window_adapter.dart';
import 'package:happening/core/window/window_intent.dart';
import 'package:happening/core/window/window_result.dart';
import 'package:happening/core/window/window_service.dart';
import 'package:happening/core/window/windows_app_bar.dart';
import 'package:happening/core/window/windows_window_service.dart';
import 'package:mockito/mockito.dart';

import 'window_service_test.mocks.dart';

DisplayInfo _display({
  String id = '0',
  double width = 1920,
  double height = 1080,
  Offset workAreaOrigin = Offset.zero,
  double dpr = 1.0,
}) =>
    DisplayInfo(
      id: DisplayId(id),
      osName: 'Display-$id',
      size: Size(width, height),
      workAreaOrigin: workAreaOrigin,
      workAreaSize: Size(width, height - workAreaOrigin.dy),
      scaleFactor: dpr,
      isPrimary: true,
    );

class _StubProbe implements DisplayProbe {
  _StubProbe(this.displays);
  List<DisplayInfo> displays;
  @override
  Future<List<DisplayInfo>> getAll() async => List.of(displays);
}

class _StubEvents implements DisplayEvents {
  @override
  void Function() subscribe(void Function() onChange) => () {};
}

Future<DisplayService> _makeDisplayService(List<DisplayInfo> displays) async {
  final svc = DisplayService(
    probe: _StubProbe(displays),
    events: _StubEvents(),
    sleep: (_) async {},
  );
  await svc.initialize();
  return svc;
}

class _FakeClock {
  Duration now = Duration.zero;
  final List<Duration> sleeps = [];

  Duration elapsed() => now;
  Future<void> sleep(Duration step) async {
    sleeps.add(step);
    now += step;
  }
}

class _ProbeAdapter implements WindowAdapter, WindowObservationProbe {
  double dpr = 1.0;
  Size currentSize = Size.zero;
  Offset currentPosition = Offset.zero;
  bool isVisible = true;
  String surfaceId = 'win-1';
  GeometryObservationSource? forcedSource;
  int? forcedGeneration;
  int? frameClock;
  bool? nativePresentationProgressed;
  bool? nativePresentationStalled;
  bool mirrorCommands = true;
  bool omitBoundsOnObserve = false;

  int setSizeCalls = 0;
  int setPositionCalls = 0;
  int observeCalls = 0;
  Completer<void>? setSizeGate;
  Completer<void>? setPositionGate;
  Future<void> Function(int call)? onSetSize;

  @override
  double getDevicePixelRatio() => dpr;

  @override
  Future<void> configureInitialWindow({
    required Size size,
    required Color backgroundColor,
    required bool alwaysOnTop,
    required bool skipTaskbar,
    required bool hideTitleBar,
  }) async {}

  @override
  Future<void> setAsFrameless() async {}

  @override
  Future<void> setBackgroundColor(Color color) async {}

  @override
  Future<void> setResizable(bool isResizable) async {}

  @override
  Future<void> setMinimumSize(Size size) async {}

  @override
  Future<void> setMaximumSize(Size size) async {}

  @override
  Future<void> setSize(Size size, {bool animate = false}) async {
    setSizeCalls++;
    await onSetSize?.call(setSizeCalls);
    await setSizeGate?.future;
    if (mirrorCommands) currentSize = size;
  }

  @override
  Future<Size> getSize() async => currentSize;

  @override
  Future<void> setPosition(Offset position, {bool animate = false}) async {
    setPositionCalls++;
    await setPositionGate?.future;
    if (mirrorCommands) currentPosition = position;
  }

  @override
  Future<Offset> getPosition() async => currentPosition;

  @override
  Future<void> setAlwaysOnTop(bool isAlwaysOnTop) async {}

  @override
  Future<void> setAlwaysOnBottom(bool isAlwaysOnBottom) async {}

  @override
  Future<void> setHasShadow(bool hasShadow) async {}

  @override
  Future<void> show({bool inactive = false}) async {
    isVisible = true;
  }

  @override
  Future<void> focus() async {}

  @override
  Future<void> blur() async {}

  @override
  Future<NativeWindowObservation> observeWindow({int? generation}) async {
    observeCalls++;
    final effectiveGen = forcedGeneration ?? generation;
    if (forcedSource != null) {
      return NativeWindowObservation(
        source: forcedSource!,
        size: omitBoundsOnObserve ? null : currentSize,
        position: omitBoundsOnObserve ? null : currentPosition,
        surfaceId: surfaceId,
        isVisible: isVisible,
        generation: effectiveGen,
        frameClock: frameClock,
        nativePresentationProgressed: nativePresentationProgressed,
        nativePresentationStalled: nativePresentationStalled,
      );
    }
    return buildNativeWindowObservation(
      hasWindow: !omitBoundsOnObserve,
      isVisible: isVisible,
      bounds: omitBoundsOnObserve ? null : (currentPosition & currentSize),
      surfaceId: surfaceId,
    ).copyWith(
      generation: effectiveGen,
      frameClock: frameClock,
      nativePresentationProgressed: nativePresentationProgressed,
      nativePresentationStalled: nativePresentationStalled,
    );
  }
}

class _FakeDock extends LinuxDockWindowManager {
  @override
  Future<bool> isDockable() async => true;

  @override
  Future<void> dock({required int height}) async {}

  @override
  Future<void> undock() async {}
}

class _FakeWinBar implements WindowsAppBar {
  int rcTop = 0;
  bool registered = false;

  @override
  bool get isRegistered => registered;

  @override
  void register() => registered = true;

  @override
  int reserveTopBand({required int widthPx, required int heightPx}) => rcTop;

  @override
  int reassertTopBand({required int widthPx, required int heightPx}) => rcTop;

  @override
  void presentFrame() {}

  @override
  void dispose() => registered = false;
}

MockWindowManager _legacyMockWm() {
  final m = MockWindowManager();
  when(m.getDevicePixelRatio()).thenReturn(1.0);
  when(m.getSize()).thenAnswer((_) async => Size.zero);
  when(m.getPosition()).thenAnswer((_) async => Offset.zero);
  when(m.setSize(any, animate: anyNamed('animate'))).thenAnswer((_) async {});
  when(m.setPosition(any, animate: anyNamed('animate')))
      .thenAnswer((_) async {});
  when(m.setMinimumSize(any)).thenAnswer((_) async {});
  when(m.setMaximumSize(any)).thenAnswer((_) async {});
  when(m.setHasShadow(any)).thenAnswer((_) async {});
  when(m.configureInitialWindow(
    size: anyNamed('size'),
    backgroundColor: anyNamed('backgroundColor'),
    alwaysOnTop: anyNamed('alwaysOnTop'),
    skipTaskbar: anyNamed('skipTaskbar'),
    hideTitleBar: anyNamed('hideTitleBar'),
  )).thenAnswer((_) async {});
  when(m.setResizable(any)).thenAnswer((_) async {});
  when(m.setAsFrameless()).thenAnswer((_) async {});
  when(m.show(inactive: anyNamed('inactive'))).thenAnswer((_) async {});
  when(m.focus()).thenAnswer((_) async {});
  return m;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 9 provenance & presentation separation', () {
    test('native observation classifier refuses cached unmapped getters', () {
      final unmapped = buildNativeWindowObservation(
        hasWindow: true,
        isVisible: false,
        bounds: Offset.zero & const Size(1920, 55),
        surfaceId: '1',
      );
      expect(unmapped.source, GeometryObservationSource.adapterReported);
      expect(unmapped.isNativeVerified, isFalse);

      final missing = buildNativeWindowObservation(
        hasWindow: false,
        isVisible: true,
      );
      expect(missing.source, GeometryObservationSource.missing);

      final errored = buildNativeWindowObservation(
        hasWindow: true,
        isVisible: true,
        bounds: Offset.zero & const Size(1920, 55),
        error: 'ffi failed',
      );
      expect(errored.source, GeometryObservationSource.unavailable);

      final mapped = buildNativeWindowObservation(
        hasWindow: true,
        isVisible: true,
        bounds: Offset.zero & const Size(1920, 55),
        surfaceId: '1',
      );
      expect(mapped.source, GeometryObservationSource.nativeVerified);
      expect(mapped.isNativeVerified, isTrue);
    });

    test('advancing Dart frames never count as native presentation progress',
        () async {
      final clock = _FakeClock();
      final wm = _ProbeAdapter();
      var dartFrames = 10;
      final ds = await _makeDisplayService([_display()]);
      final svc = WindowService(
        windowManager: wm,
        displayService: ds,
        elapsed: clock.elapsed,
        sleep: clock.sleep,
        dartFrameCount: () => dartFrames,
      );
      addTearDown(svc.dispose);
      await svc.initialize();

      dartFrames = 500;
      final res = await svc.reconcile(const WindowIntent(generation: 1));
      expect(res.outcome, WindowOutcome.applied);
      expect(res.commandApplied, isTrue);
      expect(res.geometry?.isNativeVerified, isTrue);
      expect(res.presentation.dartFrameCount, 500);
      expect(res.presentation.status, PresentationEvidenceStatus.unknown);

      wm.nativePresentationStalled = true;
      dartFrames = 1000;
      final stalled = await svc.reconcile(
        const WindowIntent(generation: 2),
        force: true,
      );
      expect(stalled.presentation.status, PresentationEvidenceStatus.degraded);

      wm.nativePresentationStalled = false;
      wm.nativePresentationProgressed = true;
      final progressed = await svc.reconcile(
        const WindowIntent(generation: 3),
        force: true,
      );
      expect(
          progressed.presentation.status, PresentationEvidenceStatus.observed);
    });

    test('legacy adapter without observation probe stays uncertain', () async {
      final mockWM = _legacyMockWm();
      final ds = await _makeDisplayService([_display()]);
      final svc = WindowService(windowManager: mockWM, displayService: ds);
      addTearDown(svc.dispose);
      await svc.initialize();

      final res = await svc.reconcile(const WindowIntent(generation: 1));
      expect(res.outcome, WindowOutcome.uncertain);
      expect(res.hasObservationProbe, isFalse);
      expect(res.geometry?.source, GeometryObservationSource.adapterReported);
      expect(res.geometry?.isNativeVerified, isFalse);
      expect(res.presentation.status, PresentationEvidenceStatus.unknown);
    });
  });

  group('Geometry tolerance, platform origins & StripController retention', () {
    test(
        'accepts <= 1 physical px rounding delta at 1.5x DPR and rejects > 1 px',
        () async {
      final clock = _FakeClock();
      final wm = _ProbeAdapter()..dpr = 1.5;
      final ds = await _makeDisplayService([_display(dpr: 1.5)]);
      final svc = WindowService(
        windowManager: wm,
        displayService: ds,
        elapsed: clock.elapsed,
        sleep: clock.sleep,
      );
      addTearDown(svc.dispose);
      await svc.initialize();

      // Within 1 physical px at 1.5 DPR (0.5 logical * 1.5 = 0.75 physical px).
      wm.mirrorCommands = false;
      wm.currentSize = Size(1920, svc.getCollapsedHeight() + 0.5);
      wm.currentPosition = const Offset(0.5, 0);
      final ok = await svc.reconcile(const WindowIntent(generation: 1));
      expect(ok.outcome, WindowOutcome.applied);
      expect(ok.geometry?.matched, isTrue);

      // Exceeds 1 physical px (1.0 logical * 1.5 = 1.5 physical px > 1.0).
      wm.currentSize = Size(1920, svc.getExpandedHeight() + 1.0);
      final bad = await svc.reconcile(
        const WindowIntent(generation: 2, stripState: StripState.expandedShown),
      );
      expect(bad.outcome, WindowOutcome.failed);
      expect(bad.geometry?.mismatch, isTrue);
      expect(bad.failureCategory, 'geometry_mismatch');
      expect(clock.elapsed(), const Duration(seconds: 2));
      expect(clock.sleeps, everyElement(const Duration(milliseconds: 50)));
    });

    test('verifies expected origins on macOS, Linux, and Windows', () async {
      final clock = _FakeClock();
      final wm = _ProbeAdapter();
      final ds = await _makeDisplayService([
        _display(workAreaOrigin: const Offset(100, 25)),
      ]);

      final mac = MacOSWindowService(
        windowManager: wm,
        displayService: ds,
        elapsed: clock.elapsed,
        sleep: clock.sleep,
      );
      await mac.initialize();
      final macRes = await mac.reconcile(const WindowIntent(generation: 1));
      expect(macRes.geometry?.expectedOrigin, const Offset(100, 25));
      expect(macRes.outcome, WindowOutcome.applied);
      mac.dispose();

      final dsLinux = await _makeDisplayService([
        _display(workAreaOrigin: const Offset(0, 32)),
      ]);
      final linux = LinuxWindowService(
        windowManager: wm,
        displayService: dsLinux,
        linuxDockWindowManager: _FakeDock(),
        elapsed: clock.elapsed,
        sleep: clock.sleep,
      );
      await linux.initialize();
      final linRes = await linux.reconcile(const WindowIntent(generation: 1));
      expect(linRes.geometry?.expectedOrigin, const Offset(0, 32));
      expect(linRes.outcome, WindowOutcome.applied);
      linux.dispose();

      final bar = _FakeWinBar()..rcTop = 30;
      wm.dpr = 1.5;
      final dsWin = await _makeDisplayService([
        _display(width: 2880, workAreaOrigin: Offset.zero, dpr: 1.5),
      ]);
      final win = WindowsWindowService(
        windowManager: wm,
        displayService: dsWin,
        appBar: bar,
        elapsed: clock.elapsed,
        sleep: clock.sleep,
      );
      await win.initialize();
      final shownWin = await win.reconcile(const WindowIntent(generation: 1));
      expect(shownWin.geometry?.expectedOrigin, const Offset(0, 20));
      expect(shownWin.outcome, WindowOutcome.applied);
      final hiddenWin = await win.reconcile(
        const WindowIntent(generation: 2, stripState: StripState.hidden),
      );
      expect(hiddenWin.geometry?.expectedOrigin, Offset.zero);
      expect(hiddenWin.outcome, WindowOutcome.applied);
      win.dispose();
    });

    test(
        'StripController keeps confirmedState and allows retry on geometry failure or unverified probe',
        () async {
      final clock = _FakeClock();
      final wm = _ProbeAdapter();
      final ds = await _makeDisplayService([_display()]);
      final svc = WindowService(
        windowManager: wm,
        displayService: ds,
        elapsed: clock.elapsed,
        sleep: clock.sleep,
      );
      final controller = StripController(windowService: svc);
      addTearDown(() {
        controller.dispose();
        svc.dispose();
      });
      await svc.initialize();

      // Native no-op refuses confirmation.
      wm.mirrorCommands = false;
      wm.currentSize = Size(1920, svc.getCollapsedHeight());
      final failRes = await controller.hide();
      expect(failRes.status, RequestStatus.failed);
      expect(controller.state, StripState.collapsedShown);
      expect(controller.presentationState.desiredState, StripState.hidden);
      expect(controller.presentationState.lastWindowResult?.outcome,
          WindowOutcome.failed);

      // Cached-only (!isVisible) on a probe remains uncertain and does not confirm.
      wm.mirrorCommands = true;
      wm.isVisible = false;
      final cachedRes = await controller.hide();
      expect(cachedRes.status, RequestStatus.failed);
      expect(controller.state, StripState.collapsedShown);
      expect(controller.presentationState.lastWindowResult?.outcome,
          WindowOutcome.uncertain);

      // Retry succeeds when native probe becomes visible and verified.
      wm.isVisible = true;
      final retryRes = await controller.hide();
      expect(retryRes.status, RequestStatus.completed);
      expect(controller.state, StripState.hidden);
      expect(controller.presentationState.lastWindowResult?.outcome,
          WindowOutcome.applied);
    });
  });

  group('Surface identity, generation fencing & effect-key dedup', () {
    test('rejects replaced surfaceId or stale generation observation',
        () async {
      final clock = _FakeClock();
      final wm = _ProbeAdapter();
      final ds = await _makeDisplayService([_display()]);
      final svc = WindowService(
        windowManager: wm,
        displayService: ds,
        elapsed: clock.elapsed,
        sleep: clock.sleep,
      );
      addTearDown(svc.dispose);
      await svc.initialize();

      // Establish baseline surfaceId 'win-1'.
      final ok = await svc.reconcile(const WindowIntent(generation: 1));
      expect(ok.outcome, WindowOutcome.applied);

      // Native surface unexpectedly changes mid-reconcile.
      wm.surfaceId = 'win-2';
      final staleSurfaceRes = await svc.reconcile(
        const WindowIntent(
          generation: 2,
          stripState: StripState.hidden,
          surfaceId: 'win-1',
        ),
      );
      expect(staleSurfaceRes.outcome, WindowOutcome.failed);
      expect(staleSurfaceRes.geometry?.staleSurface, isTrue);
      expect(staleSurfaceRes.failureCategory, 'stale_surface');

      // Matching surfaceId but stale observation generation fails.
      wm.surfaceId = 'win-1';
      wm.forcedGeneration = 0;
      final staleGenRes = await svc.reconcile(
        const WindowIntent(
          generation: 3,
          stripState: StripState.hidden,
          surfaceId: 'win-1',
        ),
      );
      expect(staleGenRes.outcome, WindowOutcome.failed);
      expect(staleGenRes.geometry?.staleGeneration, isTrue);
      expect(staleGenRes.failureCategory, 'stale_generation');
    });

    test('deduplicates identical effects, respects force & dimension changes',
        () async {
      final clock = _FakeClock();
      final wm = _ProbeAdapter();
      final ds = await _makeDisplayService([_display()]);
      final svc = WindowService(
        windowManager: wm,
        displayService: ds,
        elapsed: clock.elapsed,
        sleep: clock.sleep,
      );
      addTearDown(svc.dispose);
      await svc.initialize();
      wm.setSizeCalls = 0;

      final first = await svc.reconcile(const WindowIntent(generation: 1));
      expect(first.outcome, WindowOutcome.applied);
      expect(first.deduplicated, isFalse);
      expect(wm.setSizeCalls, 1);

      final second = await svc.reconcile(const WindowIntent(generation: 2));
      expect(second.outcome, WindowOutcome.applied);
      expect(second.deduplicated, isTrue);
      expect(wm.setSizeCalls, 1);

      final forced = await svc.reconcile(
        const WindowIntent(generation: 3),
        force: true,
      );
      expect(forced.deduplicated, isFalse);
      expect(wm.setSizeCalls, 2);

      // Font size change invalidates effect key.
      final fontChanged = await svc.reconcile(
        const WindowIntent(generation: 4, fontSizePx: 18),
      );
      expect(fontChanged.deduplicated, isFalse);
      expect(wm.setSizeCalls, 3);

      // Re-trying after a failed attempt never deduplicates.
      wm.mirrorCommands = false;
      final failed = await svc.reconcile(
        const WindowIntent(
            generation: 5, fontSizePx: 18, stripState: StripState.hidden),
      );
      expect(failed.outcome, WindowOutcome.failed);
      final callsBeforeRetry = wm.setSizeCalls;
      wm.mirrorCommands = true;
      final retried = await svc.reconcile(
        const WindowIntent(
            generation: 6, fontSizePx: 18, stripState: StripState.hidden),
      );
      expect(retried.outcome, WindowOutcome.applied);
      expect(wm.setSizeCalls, greaterThan(callsBeforeRetry));
    });
  });

  group('Budgets, timeout quarantine & disposal', () {
    testWidgets(
        '5s command timeout quarantines lane, retains intent, rejects retries as unavailable, reads fresh baseline after drain',
        (tester) async {
      final wm = _ProbeAdapter();
      final ds = await _makeDisplayService([_display()]);
      final svc = WindowService(windowManager: wm, displayService: ds);
      addTearDown(svc.dispose);
      await svc.initialize();
      expect(
          await svc.reconcile(const WindowIntent(generation: 1)),
          isA<WindowResult>()
              .having((r) => r.outcome, 'outcome', WindowOutcome.applied));

      wm.setSizeCalls = 0;
      wm.observeCalls = 0;
      final hang = Completer<void>();
      wm.setSizeGate = hang;

      WindowResult? timedOutRes;
      unawaited(svc
          .reconcile(
              const WindowIntent(generation: 2, stripState: StripState.hidden))
          .then((r) => timedOutRes = r));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();

      expect(timedOutRes?.outcome, WindowOutcome.timedOut);
      expect(timedOutRes?.failureCategory, 'native_command_timeout');
      expect(svc.isQuarantined, isTrue);
      expect(wm.setSizeCalls, 1);

      // New request while quarantined settles immediately as unavailable without running raw work.
      final blocked = await svc.reconcile(const WindowIntent(
          generation: 3, stripState: StripState.expandedShown, fontSizePx: 20));
      expect(blocked.outcome, WindowOutcome.unavailable);
      expect(blocked.failureCategory, 'lane_quarantined');
      expect(wm.setSizeCalls, 1);
      expect(svc.currentIntent.stripState, StripState.expandedShown);
      expect(svc.currentIntent.fontSizePx, 20);

      // Drain the late raw future: no obsolete commit occurs; quarantine clears.
      wm.setSizeGate = null;
      hang.complete();
      await tester.pump();
      expect(svc.isQuarantined, isFalse);

      // Next request reads a fresh baseline before applying current intent.
      wm.observeCalls = 0;
      final recovered = await svc.reconcile(svc.currentIntent);
      expect(recovered.outcome, WindowOutcome.applied);
      expect(wm.observeCalls, greaterThanOrEqualTo(2));
      expect(wm.setSizeCalls, 2);
    });

    testWidgets(
        '15s whole execution budget settles cumulative slow commands cleanly',
        (tester) async {
      var now = Duration.zero;
      final wm = _ProbeAdapter();
      final ds = await _makeDisplayService([_display()]);
      final svc = WindowService(
        windowManager: wm,
        displayService: ds,
        elapsed: () => now,
        sleep: (d) async => now += d,
      );
      addTearDown(svc.dispose);
      await svc.initialize();

      // Cumulative slow commands: setPosition takes 16s (< 5s timer in FakeAsync,
      // simulated via elapsed clock) so next command hits remaining <= 0 of the
      // 15s execution budget with no permanently hung future.
      var slowTick = true;
      wm.setPositionGate = null;
      wm.onSetSize = (_) async {
        if (slowTick) now += const Duration(seconds: 16);
      };

      final execBudgetRes = await svc.reconcile(
          const WindowIntent(generation: 1, stripState: StripState.hidden));
      expect(execBudgetRes.outcome, WindowOutcome.timedOut);
      expect(execBudgetRes.failureCategory, 'execution_timeout');
      expect(svc.isQuarantined, isFalse,
          reason: 'no hung native future remains after cumulative timeout');

      // Now simulate a genuinely hung command exceeding the 15s budget:
      slowTick = false;
      final gate = Completer<void>();
      wm.setPositionGate = gate;

      WindowResult? res;
      unawaited(svc
          .reconcile(
              const WindowIntent(generation: 2, stripState: StripState.hidden))
          .then((r) => res = r));
      await tester.pump();
      now += const Duration(seconds: 15);
      await tester.pump(const Duration(seconds: 15));
      await tester.pump();

      expect(res?.outcome, WindowOutcome.timedOut);
      expect(svc.isQuarantined, isTrue);

      // Permanently hung lane keeps returning unavailable cleanly.
      final stillHung = await svc.reconcile(const WindowIntent(generation: 3));
      expect(stillHung.outcome, WindowOutcome.unavailable);

      // Disposal during quarantine settles cleanly without completing stuck gate.
      svc.dispose();
      final afterDispose =
          await svc.reconcile(const WindowIntent(generation: 4));
      expect(afterDispose.outcome, WindowOutcome.disposed);
    });
  });
}
