import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/display/display_id.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/display/persisted_display_choice.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/window/interaction_strategy/window_interaction_strategy.dart';
import 'package:happening/core/window/linux_dock_window_manager.dart';
import 'package:happening/core/window/linux_window_service.dart';
import 'package:happening/core/window/strip_controller.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/window_adapter.dart';
import 'package:happening/core/window/window_service.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

@GenerateNiceMocks([MockSpec<WindowAdapter>()])
import 'window_service_test.mocks.dart';

DisplayInfo _display(String id, {bool primary = true, double width = 1920}) {
  return DisplayInfo(
    id: DisplayId(id),
    osName: 'M-$id',
    size: Size(width, 1080),
    workAreaOrigin: Offset.zero,
    workAreaSize: Size(width, 1080),
    scaleFactor: 1.0,
    isPrimary: primary,
  );
}

class _StubProbe implements DisplayProbe {
  _StubProbe(this._displays);
  List<DisplayInfo> _displays;

  void setDisplays(List<DisplayInfo> next) {
    _displays = next;
  }

  @override
  Future<List<DisplayInfo>> getAll() async => List.of(_displays);
}

class _StubEvents implements DisplayEvents {
  void Function()? _cb;

  void fire() => _cb?.call();

  @override
  void Function() subscribe(void Function() onChange) {
    _cb = onChange;
    return () => _cb = null;
  }
}

Future<void> _zeroSleep(Duration _) async {}

Future<DisplayService> _makeDisplayService({
  required _StubProbe probe,
  required _StubEvents events,
  DisplayChoiceResolver? choiceResolver,
}) async {
  final svc = DisplayService(
    probe: probe,
    events: events,
    choiceResolver: choiceResolver,
    sleep: _zeroSleep,
  );
  await svc.initialize();
  return svc;
}

class _FakeLinuxDockWindowManager extends LinuxDockWindowManager {
  final List<String> calls = [];
  int? lastDockHeight;

  @override
  Future<bool> isDockable() async => true;

  @override
  Future<void> dock({required int height}) async {
    calls.add('dock');
    lastDockHeight = height;
  }

  @override
  Future<void> undock() async {
    calls.add('undock');
  }
}

class _FakeInteractionStrategy extends WindowInteractionStrategy {
  WindowMode? initializedMode;

  @override
  WindowModeAvailability get availability =>
      const WindowModeAvailability(supportsReserved: true);

  @override
  Future<void> initialize(WindowMode effectiveMode) async {
    initializedMode = effectiveMode;
  }

  @override
  Future<void> sendToBack() async {}

  @override
  Future<void> restoreToFront() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WindowService', () {
    late MockWindowManager mockWM;
    late WindowService service;
    late _FakeInteractionStrategy fakeInteractionStrategy;
    late _FakeLinuxDockWindowManager fakeLinuxDock;
    late _StubProbe probe;
    late _StubEvents events;
    late DisplayService displayService;

    setUp(() async {
      mockWM = MockWindowManager();
      fakeInteractionStrategy = _FakeInteractionStrategy();
      fakeLinuxDock = _FakeLinuxDockWindowManager();

      probe = _StubProbe([_display('0')]);
      events = _StubEvents();
      displayService = await _makeDisplayService(probe: probe, events: events);

      service = WindowService(
        windowManager: mockWM,
        displayService: displayService,
        interactionStrategy: fakeInteractionStrategy,
      );
      addTearDown(StripController(windowService: service).dispose);

      // Mock WM methods to return Future.value()
      when(mockWM.getDevicePixelRatio()).thenReturn(1.0);
      when(mockWM.configureInitialWindow(
        size: anyNamed('size'),
        backgroundColor: anyNamed('backgroundColor'),
        alwaysOnTop: anyNamed('alwaysOnTop'),
        skipTaskbar: anyNamed('skipTaskbar'),
        hideTitleBar: anyNamed('hideTitleBar'),
      )).thenAnswer((_) => Future.value());
      when(mockWM.setResizable(any)).thenAnswer((_) => Future.value());
      when(mockWM.setMinimumSize(any)).thenAnswer((_) => Future.value());
      when(mockWM.setMaximumSize(any)).thenAnswer((_) => Future.value());
      when(mockWM.setSize(any, animate: anyNamed('animate')))
          .thenAnswer((_) => Future.value());
      when(mockWM.getSize()).thenAnswer((_) async => Size.zero);
      when(mockWM.getPosition()).thenAnswer((_) async => Offset.zero);
      when(mockWM.setPosition(any, animate: anyNamed('animate')))
          .thenAnswer((_) => Future.value());
      when(mockWM.setAlwaysOnTop(any)).thenAnswer((_) => Future.value());
      when(mockWM.setHasShadow(any)).thenAnswer((_) => Future.value());
      when(mockWM.setAsFrameless()).thenAnswer((_) => Future.value());
      when(mockWM.setBackgroundColor(any)).thenAnswer((_) => Future.value());
      when(mockWM.show(inactive: anyNamed('inactive')))
          .thenAnswer((_) => Future.value());
      when(mockWM.focus()).thenAnswer((_) => Future.value());
    });

    test('initialize sets up the window with logical pixels', () async {
      await service.initialize(initialFontSizePx: kDefaultFontSizePx);

      verify(mockWM.getDevicePixelRatio()).called(1);
      verify(mockWM.configureInitialWindow(
        size: anyNamed('size'),
        backgroundColor: anyNamed('backgroundColor'),
        alwaysOnTop: anyNamed('alwaysOnTop'),
        skipTaskbar: anyNamed('skipTaskbar'),
        hideTitleBar: anyNamed('hideTitleBar'),
      )).called(1);
    });

    test('initialize positions window on the active display work area origin',
        () async {
      const customDisplay = DisplayInfo(
        id: DisplayId('secondary'),
        osName: 'Dell U2723QE',
        size: Size(1920, 1080),
        workAreaOrigin: Offset(1920, 0),
        workAreaSize: Size(1920, 1080),
        scaleFactor: 1.0,
        isPrimary: false,
      );
      probe.setDisplays([customDisplay]);
      await displayService.setChoiceResolver(
          const DisplayIdChoiceResolver(DisplayId('secondary')));

      await service.initialize(initialFontSizePx: kDefaultFontSizePx);

      verify(mockWM.setPosition(const Offset(1920, 0))).called(1);
    });

    test('initialize passes initial window mode to interaction strategy',
        () async {
      await service.initialize(
        initialFontSizePx: kDefaultFontSizePx,
        initialWindowMode: WindowMode.overlay,
      );

      expect(fakeInteractionStrategy.initializedMode, WindowMode.overlay);
      expect(service.windowMode, WindowMode.overlay);
    });

    test('setWindowMode updates stored mode and reinitializes interaction',
        () async {
      await service.setWindowMode(WindowMode.overlay);

      expect(service.windowMode, WindowMode.overlay);
      expect(fakeInteractionStrategy.initializedMode, WindowMode.overlay);
    });

    // _onDisplayChanged zero-width guard (DPMS/wake regression)
    // When the active display reports width=0 (transient during display
    // reinit), _screenWidth must NOT be updated and no resize must occur.
    test('_onDisplayChanged: ignores transient zero-width display event',
        () async {
      await service.initialize(initialFontSizePx: kDefaultFontSizePx);

      // Swap active display to width=0 (DPMS / wake transient)
      probe.setDisplays([_display('0', width: 0)]);
      // Force DPR change so the change-check can't skip early
      when(mockWM.getDevicePixelRatio()).thenReturn(2.0);

      clearInteractions(mockWM);
      events.fire();
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);

      service.didChangeMetrics();
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);

      // No resize calls should have been made with width=0
      verifyNever(mockWM.setSize(
          argThat(predicate<Size>((s) => s.width == 0, 'zero-width size'))));
      verifyNever(mockWM.setMinimumSize(argThat(
          predicate<Size>((s) => s.width == 0, 'zero-width min size'))));
      verifyNever(mockWM.setMaximumSize(argThat(
          predicate<Size>((s) => s.width == 0, 'zero-width max size'))));
    });

    // Regression: macOS top-of-screen clicks blocked while hidden. A display
    // change re-applied collapsedShown, inflating the mini pill to full width.
    test('_onDisplayChanged while hidden keeps the mini-pill width', () async {
      await service.initialize(initialFontSizePx: kDefaultFontSizePx);
      final controller = StripController(windowService: service);
      addTearDown(controller.dispose);
      await controller.hide();
      final miniWidth = service.getMiniWidth(kDefaultFontSizePx);

      when(mockWM.getDevicePixelRatio()).thenReturn(2.0);
      clearInteractions(mockWM);
      events.fire();
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);
      service.didChangeMetrics();
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);

      final sizes =
          verify(mockWM.setSize(captureAny, animate: anyNamed('animate')))
              .captured
              .cast<Size>();
      expect(sizes, isNotEmpty);
      expect(sizes.every((s) => s.width == miniWidth), isTrue,
          reason: 'hidden window must stay mini-pill width, got $sizes');
    });

    // Concurrent _onDisplayChanged serialisation guard
    test('_onDisplayChanged: concurrent calls are serialised (no race)',
        () async {
      await service.initialize(initialFontSizePx: kDefaultFontSizePx);
      clearInteractions(mockWM);

      // Fire two back-to-back didChangeMetrics — only one should run the inner logic
      service.didChangeMetrics();
      service.didChangeMetrics();
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);

      // With serialisation the first call runs inner logic, the second is dropped.
      // The key invariant: _screenWidth is not overwritten by a racing call.
      // We verify no setSize with zero width occurred (regression guard).
      verifyNever(mockWM.setSize(
          argThat(predicate<Size>((s) => s.width == 0, 'zero-width size'))));
    });

    // THEORY-D: display change (external monitor disconnect) leaves window displaced.
    //
    // log: build/tmp line 113 — width=2944→3840 (external monitor connected).
    //      build/tmp line 2054 — width=3840→2944 (external monitor disconnected).
    // MacOsResizeStrategy.initialize() calls setPosition(Offset.zero) so the
    // strip is re-anchored to the primary display's top-left after each collapse.
    test('THEORY-D: Linux display change re-anchors position after collapse',
        () async {
      if (!Platform.isLinux) return;

      await service.initialize(initialFontSizePx: kDefaultFontSizePx);

      // Simulate external 3840px monitor connecting and becoming primary.
      probe.setDisplays([_display('0', width: 3840)]);
      when(mockWM.getDevicePixelRatio()).thenReturn(2.0);

      events.fire();
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);

      // Simulate external monitor disconnecting: primary reverts to 2944px.
      probe.setDisplays([_display('0', width: 2944)]);
      when(mockWM.getDevicePixelRatio()).thenReturn(1.0);

      clearInteractions(mockWM);
      events.fire();
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);
      await Future.delayed(Duration.zero);

      // After the display change the strip MUST resize to the new width.
      verify(mockWM.setSize(argThat(predicate<Size>(
        (s) => s.width == 2944,
        'new display width',
      )))).called(greaterThanOrEqualTo(1));
    });

    group('F-30 DisplayService wiring', () {
      const secondaryOrigin = Offset(1920, 0);
      DisplayInfo makeSecondary() => const DisplayInfo(
            id: DisplayId('1'),
            osName: 'M-1',
            size: Size(2560, 1440),
            workAreaOrigin: secondaryOrigin,
            workAreaSize: Size(2560, 1440),
            scaleFactor: 1.0,
            isPrimary: false,
          );

      test('initialize reads width from DisplayService.activeDisplay',
          () async {
        probe.setDisplays([_display('0', width: 3000)]);
        events.fire();
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        clearInteractions(mockWM);

        // Trigger a collapse — applyState uses the cached _screenWidth, which
        // must have been hydrated from DisplayService.activeDisplay.size.width.
        await service.applyState(StripState.collapsedShown);

        verify(mockWM.setSize(argThat(predicate<Size>(
          (s) => s.width == 3000,
          'width from displayService.activeDisplay',
        )))).called(greaterThanOrEqualTo(1));
      });

      test(
          'active display change with generic/duplicate IDs calls strategy.moveToDisplay',
          () async {
        final d1 = _display('0', width: 1920);
        const d2 = DisplayInfo(
          id: DisplayId('0'),
          osName: 'Secondary',
          size: Size(2560, 1440),
          workAreaOrigin: Offset(1920, 0),
          workAreaSize: Size(2560, 1440),
          scaleFactor: 1.0,
          isPrimary: false,
        );

        probe.setDisplays([d1, d2]);
        events.fire();
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        clearInteractions(mockWM);

        await displayService.setChoiceResolver(
          FingerprintChoiceResolver(PersistedDisplayChoice.fromDisplay(d2)),
        );
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        verify(mockWM.setPosition(
          argThat(equals(const Offset(1920, 0))),
          animate: anyNamed('animate'),
        )).called(greaterThanOrEqualTo(1));
      });

      test(
          'active display change calls strategy.moveToDisplay '
          '(wm.setPosition with new workAreaOrigin)', () async {
        final secondary = makeSecondary();
        probe.setDisplays([_display('0'), secondary]);
        events.fire();
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        clearInteractions(mockWM);

        await displayService.setChoiceResolver(
          const DisplayIdChoiceResolver(DisplayId('1')),
        );
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        verify(mockWM.setPosition(
          argThat(equals(secondaryOrigin)),
          animate: anyNamed('animate'),
        )).called(greaterThanOrEqualTo(1));
      });

      test('active display change resizes to new display width', () async {
        final secondary = makeSecondary();
        probe.setDisplays([_display('0'), secondary]);
        events.fire();
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        clearInteractions(mockWM);

        await displayService.setChoiceResolver(
          const DisplayIdChoiceResolver(DisplayId('1')),
        );
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        verify(mockWM.setSize(argThat(predicate<Size>(
          (s) => s.width == 2560,
          'secondary width',
        )))).called(greaterThanOrEqualTo(1));
      });

      test('DPR-only change does not call moveToDisplay (no active change)',
          () async {
        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        clearInteractions(mockWM);

        when(mockWM.getDevicePixelRatio()).thenReturn(2.0);
        service.didChangeMetrics();
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        // No setPosition with the secondary's origin should fire — only the
        // initial display's origin (Offset.zero) is in play.
        verifyNever(mockWM.setPosition(
          argThat(equals(secondaryOrigin)),
          animate: anyNamed('animate'),
        ));
      });

      test('dispose removes DisplayService listener', () async {
        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        service.dispose();
        clearInteractions(mockWM);

        // After dispose, a DisplayService change must not reach WindowService.
        final secondary = makeSecondary();
        probe.setDisplays([_display('0'), secondary]);
        await displayService.setChoiceResolver(
          const DisplayIdChoiceResolver(DisplayId('1')),
        );
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        verifyNever(mockWM.setPosition(
          argThat(equals(secondaryOrigin)),
          animate: anyNamed('animate'),
        ));
      });
    });

    group('F-31 hide/show API', () {
      test('getMiniWidth formula: fontSizePx * 9 + 70', () {
        expect(service.getMiniWidth(12), closeTo(12 * 9.0 + 70, 0.001));
        expect(service.getMiniWidth(14), closeTo(14 * 9.0 + 70, 0.001));
        expect(service.getMiniWidth(16), closeTo(16 * 9.0 + 70, 0.001));
      });
    });

    group('applyState (state machine)', () {
      // applyState routes geometry through WindowResizeStrategy.applySize, so
      // the platform-independent contract is: min == max == size, and the cap
      // is NEVER widened to infinity (L-005).
      void verifyPinnedTo(Size size) {
        verify(mockWM.setMinimumSize(Size.zero)).called(1);
        verify(mockWM.setMaximumSize(size)).called(1);
        verify(mockWM.setSize(size)).called(1);
        verify(mockWM.setMinimumSize(size)).called(1);
        verifyNever(mockWM.setMaximumSize(Size.infinite));
      }

      test('collapsedShown pins full-width × collapsed height', () async {
        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        clearInteractions(mockWM);

        await service.applyState(StripState.collapsedShown);

        verifyPinnedTo(Size(1920, service.getCollapsedHeight()));
      });

      test('expandedShown pins full-width × expanded height', () async {
        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        clearInteractions(mockWM);

        await service.applyState(StripState.expandedShown);

        verifyPinnedTo(Size(1920, service.getExpandedHeight()));
      });

      test('hidden pins mini-width × collapsed height', () async {
        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        clearInteractions(mockWM);

        await service.applyState(StripState.hidden);

        verifyPinnedTo(Size(service.getMiniWidth(kDefaultFontSizePx),
            service.getCollapsedHeight()));
      });

      test('positions at the active display work-area origin', () async {
        const customDisplay = DisplayInfo(
          id: DisplayId('secondary'),
          osName: 'Dell U2723QE',
          size: Size(1920, 1080),
          workAreaOrigin: Offset(1920, 0),
          workAreaSize: Size(1920, 1080),
          scaleFactor: 1.0,
          isPrimary: false,
        );
        probe.setDisplays([customDisplay]);
        await displayService.setChoiceResolver(
            const DisplayIdChoiceResolver(DisplayId('secondary')));
        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        clearInteractions(mockWM);

        await service.applyState(StripState.collapsedShown);

        verify(mockWM.setPosition(const Offset(1920, 0))).called(1);
      });

      test('is idempotent — re-applying the same state pins the same size',
          () async {
        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        clearInteractions(mockWM);

        await service.applyState(StripState.collapsedShown);
        await service.applyState(StripState.collapsedShown);

        final size = Size(1920, service.getCollapsedHeight());
        verify(mockWM.setSize(size)).called(2);
        verifyNever(mockWM.setMaximumSize(Size.infinite));
      });

      test('applyReservation is a no-op on base WindowService', () async {
        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        // No AppBar/strut machinery on the base service — just completes.
        await expectLater(service.applyState(StripState.hidden), completes);
      });

      test(
          'applyState toggles setHasShadow on Linux (collapsedShown=true, expanded/hidden=false)',
          () async {
        if (!Platform.isLinux) return;
        await service.initialize(initialFontSizePx: kDefaultFontSizePx);
        clearInteractions(mockWM);

        await service.applyState(StripState.collapsedShown);
        verify(mockWM.setHasShadow(true)).called(1);

        await service.applyState(StripState.expandedShown);
        verify(mockWM.setHasShadow(false)).called(1);

        await service.applyState(StripState.hidden);
        verify(mockWM.setHasShadow(false)).called(1);
      });
    });

    group('Linux strut (F-28)', () {
      LinuxWindowService linuxService() {
        final svc = LinuxWindowService(
          windowManager: mockWM,
          displayService: displayService,
          linuxDockWindowManager: fakeLinuxDock,
        );
        addTearDown(StripController(windowService: svc).dispose);
        return svc;
      }

      test('initialize reserved mode calls dock with physical pixel height',
          () async {
        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.reserved,
        );
        // DPR=1.0 (mock), collapsedHeight=55 → physical=55
        expect(fakeLinuxDock.calls, contains('dock'));
        expect(fakeLinuxDock.lastDockHeight, 55);
      });

      test('initialize overlay mode does NOT call dock', () async {
        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.overlay,
        );
        expect(fakeLinuxDock.calls, isNot(contains('dock')));
      });

      test('setWindowMode reserved→dock, other→undock', () async {
        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.overlay,
        );
        fakeLinuxDock.calls.clear();

        await svc.setWindowMode(WindowMode.reserved);
        expect(fakeLinuxDock.calls, contains('dock'));

        fakeLinuxDock.calls.clear();
        await svc.setWindowMode(WindowMode.overlay);
        expect(fakeLinuxDock.calls, contains('undock'));
      });

      test('dispose calls undock', () async {
        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.reserved,
        );
        fakeLinuxDock.calls.clear();

        svc.dispose();
        await Future.delayed(Duration.zero);
        expect(fakeLinuxDock.calls, contains('undock'));
      });

      test('display change re-docks with updated height', () async {
        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.reserved,
        );
        fakeLinuxDock.calls.clear();

        // Simulate DPR change so _onDisplayChangedInner fires.
        when(mockWM.getDevicePixelRatio()).thenReturn(2.0);

        svc.didChangeMetrics();
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);

        // Should re-dock with dpr=2.0: collapsedHeight=55 * 2 = 110
        expect(fakeLinuxDock.calls, contains('dock'));
        expect(fakeLinuxDock.lastDockHeight, 110);
      });

      DisplayInfo belowPanel(double workAreaTop) => DisplayInfo(
            id: const DisplayId('0'),
            osName: 'eDP-1',
            size: const Size(1728, 1080),
            workAreaOrigin: Offset(0, workAreaTop),
            workAreaSize: Size(1728, 1080 - workAreaTop),
            scaleFactor: 2.0,
            isPrimary: true,
          );

      test('strut reaches the strip bottom when a panel sits above it',
          () async {
        // GNOME top bar: work area starts at y=32, strip is 55 tall, dpr 2.
        probe.setDisplays([belowPanel(32)]);
        events.fire();
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);
        when(mockWM.getDevicePixelRatio()).thenReturn(2.0);

        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.reserved,
        );
        await svc.applyState(StripState.collapsedShown);

        // (32 + 55) * 2 — measured from the screen top, not the strip top.
        expect(fakeLinuxDock.lastDockHeight, 174);
        verify(mockWM.setPosition(const Offset(0, 32))).called(greaterThan(0));
      });

      test('own strut in a refreshed work area does not walk the strip down',
          () async {
        probe.setDisplays([belowPanel(32)]);
        events.fire();
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);
        when(mockWM.getDevicePixelRatio()).thenReturn(2.0);

        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.reserved,
        );
        await svc.applyState(StripState.collapsedShown);

        // The WM now reports the work area below our strut: 174px / 2 = 87.
        probe.setDisplays([belowPanel(87)]);
        events.fire();
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);
        await Future.delayed(Duration.zero);
        clearInteractions(mockWM);
        await svc.applyState(StripState.collapsedShown);

        expect(fakeLinuxDock.lastDockHeight, 174);
        verify(mockWM.setPosition(const Offset(0, 32))).called(greaterThan(0));
        verifyNever(mockWM.setPosition(const Offset(0, 87)));
      });

      test('reassertAppBar repositions window and re-docks', () async {
        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.reserved,
        );

        fakeLinuxDock.calls.clear();

        await svc.reassertAppBar();

        // strategy.initialize + readyToShow moveToDisplay + reassertAppBar's own
        // moveToDisplay + the applyState re-pin (reassert now reapplies current
        // state through the single applier, which positions at the origin).
        verify(mockWM.setPosition(const Offset(0, 0))).called(4);
        expect(fakeLinuxDock.calls, containsAllInOrder(['undock', 'dock']));
      });
    });

    group('F-31 Linux hide/show (converged onto applyState)', () {
      LinuxWindowService linuxService() {
        final svc = LinuxWindowService(
          windowManager: mockWM,
          displayService: displayService,
          linuxDockWindowManager: fakeLinuxDock,
        );
        addTearDown(StripController(windowService: svc).dispose);
        return svc;
      }

      test('hideStrip undocks the strut when mode is reserved', () async {
        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.reserved,
        );
        fakeLinuxDock.calls.clear();

        await svc.hideStrip();

        expect(fakeLinuxDock.calls, contains('undock'));
        expect(fakeLinuxDock.calls, isNot(contains('dock')));
      });

      test('showStrip re-docks the strut when mode is reserved', () async {
        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.reserved,
        );
        fakeLinuxDock.calls.clear();

        await svc.showStrip();

        expect(fakeLinuxDock.calls, contains('dock'));
        expect(fakeLinuxDock.calls, isNot(contains('undock')));
      });

      test('hideStrip leaves strut unchanged when mode is overlay', () async {
        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.overlay,
        );
        fakeLinuxDock.calls.clear();

        await svc.hideStrip();

        expect(fakeLinuxDock.calls, isEmpty);
      });

      test('showStrip leaves strut unchanged when mode is overlay', () async {
        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.overlay,
        );
        fakeLinuxDock.calls.clear();

        await svc.showStrip();

        expect(fakeLinuxDock.calls, isEmpty);
      });

      test('rapid hide/show toggle leaves strut consistent (AC-F31-4-4)',
          () async {
        final svc = linuxService();
        await svc.initialize(
          initialFontSizePx: kDefaultFontSizePx,
          initialWindowMode: WindowMode.reserved,
        );
        fakeLinuxDock.calls.clear();

        // Simulate 3 rapid hide/show cycles
        for (var i = 0; i < 3; i++) {
          await svc.hideStrip();
          await svc.showStrip();
        }

        // Must alternate undock/dock with no dangling state
        expect(
          fakeLinuxDock.calls,
          equals(['undock', 'dock', 'undock', 'dock', 'undock', 'dock']),
        );
      });
    });

    group('Phase 8 — sole native mutation lane, startup & disposal fences', () {
      test(
          'serializes visibility, refresh, display, font, mode and z-order through max 1 active mutator',
          () async {
        final blockingWM = MockWindowManager();
        var activeMutators = 0;
        var maxActiveMutators = 0;
        Completer<void>? gate;

        Future<T> track<T>(Future<T> Function() body) async {
          activeMutators++;
          maxActiveMutators = math.max(maxActiveMutators, activeMutators);
          try {
            return await body();
          } finally {
            activeMutators--;
          }
        }

        when(blockingWM.getDevicePixelRatio()).thenReturn(1.0);
        when(blockingWM.configureInitialWindow(
          size: anyNamed('size'),
          backgroundColor: anyNamed('backgroundColor'),
          alwaysOnTop: anyNamed('alwaysOnTop'),
          skipTaskbar: anyNamed('skipTaskbar'),
          hideTitleBar: anyNamed('hideTitleBar'),
        )).thenAnswer((_) => track(() async {}));
        when(blockingWM.setResizable(any))
            .thenAnswer((_) => track(() async {}));
        when(blockingWM.setMinimumSize(any))
            .thenAnswer((_) => track(() async {}));
        when(blockingWM.setMaximumSize(any))
            .thenAnswer((_) => track(() async {}));
        when(blockingWM.setSize(any, animate: anyNamed('animate')))
            .thenAnswer((_) => track(() async {
                  await gate?.future;
                }));
        when(blockingWM.getSize()).thenAnswer((_) async => Size.zero);
        when(blockingWM.getPosition()).thenAnswer((_) async => Offset.zero);
        when(blockingWM.setPosition(any, animate: anyNamed('animate')))
            .thenAnswer((_) => track(() async {}));
        when(blockingWM.setAlwaysOnTop(any))
            .thenAnswer((_) => track(() async {}));
        when(blockingWM.setAlwaysOnBottom(any))
            .thenAnswer((_) => track(() async {}));
        when(blockingWM.setHasShadow(any))
            .thenAnswer((_) => track(() async {}));
        when(blockingWM.setAsFrameless()).thenAnswer((_) => track(() async {}));
        when(blockingWM.setBackgroundColor(any))
            .thenAnswer((_) => track(() async {}));
        when(blockingWM.show(inactive: anyNamed('inactive')))
            .thenAnswer((_) => track(() async {}));
        when(blockingWM.focus()).thenAnswer((_) => track(() async {
              await gate?.future;
            }));

        final svc = WindowService(
          windowManager: blockingWM,
          displayService: displayService,
        );
        addTearDown(svc.dispose);
        await svc.initialize(initialFontSizePx: kDefaultFontSizePx);
        maxActiveMutators = 0;

        gate = Completer<void>();
        final fApply = svc.applyState(StripState.expandedShown);
        await Future<void>.delayed(Duration.zero);

        final fMode = svc.setWindowMode(WindowMode.overlay);
        final fFont = svc.updateHeights(18.0);
        final fBack = svc.sendToBack();
        final fFocus = svc.focus();
        final fReassert = svc.reassertAppBar();
        svc.didChangeMetrics();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(maxActiveMutators, 1,
            reason: 'all native mutations must serialize through one mutator');

        final release = gate;
        gate = null;
        release.complete();
        await Future.wait([fApply, fMode, fFont, fBack, fFocus, fReassert]);
        expect(maxActiveMutators, 1);
      });

      test(
          'startup initialize holds exclusive ownership before runtime submissions',
          () async {
        final initGate = Completer<void>();
        final eventsLog = <String>[];
        when(mockWM.configureInitialWindow(
          size: anyNamed('size'),
          backgroundColor: anyNamed('backgroundColor'),
          alwaysOnTop: anyNamed('alwaysOnTop'),
          skipTaskbar: anyNamed('skipTaskbar'),
          hideTitleBar: anyNamed('hideTitleBar'),
        )).thenAnswer((_) async {
          eventsLog.add('init:start');
          await initGate.future;
          eventsLog.add('init:done');
        });
        when(mockWM.setSize(any, animate: anyNamed('animate')))
            .thenAnswer((i) async {
          eventsLog.add('setSize:${(i.positionalArguments[0] as Size).height}');
        });
        when(mockWM.focus()).thenAnswer((_) async {
          eventsLog.add('focus');
        });

        final svc = WindowService(
          windowManager: mockWM,
          displayService: displayService,
          interactionStrategy: fakeInteractionStrategy,
        );
        addTearDown(svc.dispose);

        final initFuture = svc.initialize();
        await Future<void>.delayed(Duration.zero);
        expect(eventsLog, ['init:start']);

        final applyFuture = svc.applyState(StripState.expandedShown);
        final focusFuture = svc.focus();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(eventsLog, ['init:start'],
            reason: 'runtime submissions must wait until startup completes');

        initGate.complete();
        await Future.wait([initFuture, applyFuture, focusFuture]);
        expect(eventsLog.indexOf('init:done'),
            lessThan(eventsLog.lastIndexOf('focus')));
      });

      test('dispose fences queued and subsequent native mutations', () async {
        final setSizeGate = Completer<void>();
        var sendToBackRan = false;
        when(mockWM.setSize(any, animate: anyNamed('animate')))
            .thenAnswer((_) async {
          await setSizeGate.future;
        });
        when(mockWM.setAlwaysOnBottom(any)).thenAnswer((_) async {
          sendToBackRan = true;
        });

        final svc = WindowService(
          windowManager: mockWM,
          displayService: displayService,
        );
        setSizeGate.complete();
        await svc.initialize();

        final stuckGate = Completer<void>();
        when(mockWM.setSize(any, animate: anyNamed('animate')))
            .thenAnswer((_) => stuckGate.future);
        final inFlight = svc.applyState(StripState.expandedShown);
        await Future<void>.delayed(Duration.zero);

        final queuedBack = svc.sendToBack();
        svc.dispose();
        stuckGate.complete();
        await Future.wait([inFlight, queuedBack]);
        await svc.applyState(StripState.hidden);

        expect(sendToBackRan, isFalse,
            reason: 'queued native work must not run after dispose');
      });

      test(
          'standalone WindowService reapplies tracked StripState on reassert/display without reapplyHandler',
          () async {
        final svc = WindowService(
          windowManager: mockWM,
          displayService: displayService,
        );
        addTearDown(svc.dispose);
        await svc.initialize(initialFontSizePx: kDefaultFontSizePx);
        await svc.hideStrip();

        probe.setDisplays([_display('0', width: 1280)]);
        clearInteractions(mockWM);
        await svc.reassertAppBar();

        verify(mockWM.setSize(
          Size(svc.getMiniWidth(kDefaultFontSizePx), svc.getCollapsedHeight()),
          animate: anyNamed('animate'),
        )).called(1);
      });
    });
  });
}
