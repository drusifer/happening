import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/display/display_id.dart';
import 'package:happening/core/display/display_info.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/time/clock_service.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/window_adapter.dart';
import 'package:happening/core/window/window_service.dart';
import 'package:happening/features/calendar/calendar_controller.dart';
import 'package:happening/features/calendar/calendar_event.dart';
import 'package:happening/features/calendar/calendar_service.dart';
import 'package:happening/features/calendar/schedule_snapshot.dart';
import 'package:happening/features/timeline/focus/timeline_focus_controller.dart';
import 'package:mockito/mockito.dart';

import '../../core/window/window_service_test.mocks.dart';

class _FakeWindowManager extends Mock implements WindowAdapter {}

class _StubDisplayProbe implements DisplayProbe {
  @override
  Future<List<DisplayInfo>> getAll() async => const [];
}

class _StubDisplayEvents implements DisplayEvents {
  @override
  void Function() subscribe(void Function() onChange) => () {};
}

class _FakeWindowService extends WindowService {
  _FakeWindowService()
      : super(
          windowManager: _FakeWindowManager(),
          displayService: DisplayService(
            probe: _StubDisplayProbe(),
            events: _StubDisplayEvents(),
          ),
        );

  final List<WindowMode> modeCalls = [];
  int sendToBackCalls = 0;
  int restoreToFrontCalls = 0;

  @override
  Future<void> setWindowMode(WindowMode mode) async {
    modeCalls.add(mode);
  }

  @override
  Future<void> sendToBack() async {
    sendToBackCalls++;
  }

  @override
  Future<void> restoreToFront() async {
    restoreToFrontCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TimelineFocusController — send-to-back', () {
    test('starts not sent-to-back', () {
      final controller =
          TimelineFocusController(windowService: _FakeWindowService());
      addTearDown(controller.dispose);
      expect(controller.isSentToBack, isFalse);
    });

    test('sendToBack sets state and calls service', () async {
      final ws = _FakeWindowService();
      final controller = TimelineFocusController(windowService: ws);
      addTearDown(controller.dispose);

      await controller.sendToBack();

      expect(controller.isSentToBack, isTrue);
      expect(ws.sendToBackCalls, 1);
    });

    test('restoreToFront clears state and calls service', () async {
      final ws = _FakeWindowService();
      final controller = TimelineFocusController(windowService: ws);
      addTearDown(controller.dispose);

      await controller.sendToBack();
      await controller.restoreToFront();

      expect(controller.isSentToBack, isFalse);
      expect(ws.restoreToFrontCalls, 1);
    });

    test('auto-restores after restoreTimeout', () async {
      final ws = _FakeWindowService();
      final controller = TimelineFocusController(
        windowService: ws,
        restoreTimeout: const Duration(milliseconds: 50),
      );
      addTearDown(controller.dispose);

      await controller.sendToBack();
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(controller.isSentToBack, isFalse);
      expect(ws.restoreToFrontCalls, 1);
    });

    test('second sendToBack resets the restore timer', () async {
      final ws = _FakeWindowService();
      final controller = TimelineFocusController(
        windowService: ws,
        restoreTimeout: const Duration(milliseconds: 100),
      );
      addTearDown(controller.dispose);

      await controller.sendToBack();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await controller.sendToBack(); // reset timer
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(controller.isSentToBack, isTrue); // not yet restored

      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(controller.isSentToBack, isFalse); // now restored
    });

    test('isSentToBackNotifier mirrors isSentToBack', () async {
      final controller =
          TimelineFocusController(windowService: _FakeWindowService());
      addTearDown(controller.dispose);

      expect(controller.isSentToBackNotifier.value, isFalse);
      await controller.sendToBack();
      expect(controller.isSentToBackNotifier.value, isTrue);
      await controller.restoreToFront();
      expect(controller.isSentToBackNotifier.value, isFalse);
    });

    test('setWindowMode delegates to WindowService', () async {
      final ws = _FakeWindowService();
      final controller = TimelineFocusController(windowService: ws);
      addTearDown(controller.dispose);

      await controller.setWindowMode(WindowMode.overlay);

      expect(ws.modeCalls, [WindowMode.overlay]);
    });

    test('defaults restoreTimeout to 10s and dispose cancels auto-restore',
        () async {
      final ws = _FakeWindowService();
      final defaultController = TimelineFocusController(windowService: ws);
      expect(defaultController.restoreTimeout, const Duration(seconds: 10));
      defaultController.dispose();

      final shortController = TimelineFocusController(
        windowService: ws,
        restoreTimeout: const Duration(milliseconds: 30),
      );
      await shortController.sendToBack();
      shortController.dispose();

      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(ws.restoreToFrontCalls, 0);
    });
  });

  group('Phase 8 — sole lane routing & clock/calendar independence', () {
    test(
        'TimelineFocusController mode and z-order serialize behind active WindowService lane and fence dispose',
        () async {
      final mockWM = MockWindowManager();
      var activeMutators = 0;
      var maxActiveMutators = 0;
      final sizeGate = Completer<void>();

      Future<void> track(Future<void> Function() body) async {
        activeMutators++;
        maxActiveMutators = math.max(maxActiveMutators, activeMutators);
        try {
          await body();
        } finally {
          activeMutators--;
        }
      }

      when(mockWM.getDevicePixelRatio()).thenReturn(1.0);
      when(mockWM.configureInitialWindow(
        size: anyNamed('size'),
        backgroundColor: anyNamed('backgroundColor'),
        alwaysOnTop: anyNamed('alwaysOnTop'),
        skipTaskbar: anyNamed('skipTaskbar'),
        hideTitleBar: anyNamed('hideTitleBar'),
      )).thenAnswer((_) async {});
      when(mockWM.setResizable(any)).thenAnswer((_) async {});
      when(mockWM.setMinimumSize(any)).thenAnswer((_) async {});
      when(mockWM.setMaximumSize(any)).thenAnswer((_) async {});
      when(mockWM.setSize(any, animate: anyNamed('animate')))
          .thenAnswer((_) => track(() => sizeGate.future));
      when(mockWM.getSize()).thenAnswer((_) async => Size.zero);
      when(mockWM.getPosition()).thenAnswer((_) async => Offset.zero);
      when(mockWM.setPosition(any, animate: anyNamed('animate')))
          .thenAnswer((_) => track(() async {}));
      when(mockWM.setAlwaysOnTop(any)).thenAnswer((_) => track(() async {}));
      when(mockWM.setAlwaysOnBottom(any)).thenAnswer((_) => track(() async {}));
      when(mockWM.setHasShadow(any)).thenAnswer((_) async {});
      when(mockWM.setAsFrameless()).thenAnswer((_) async {});
      when(mockWM.setBackgroundColor(any)).thenAnswer((_) async {});
      when(mockWM.show(inactive: anyNamed('inactive')))
          .thenAnswer((_) async {});
      when(mockWM.focus()).thenAnswer((_) async {});

      final ds = DisplayService(
        probe: _SingleDisplayProbe(),
        events: _StubDisplayEvents(),
        sleep: (_) async {},
      );
      await ds.initialize();

      // Allow initialize's setSize calls to complete before gating applyState.
      var blockSize = false;
      when(mockWM.setSize(any, animate: anyNamed('animate')))
          .thenAnswer((_) => track(() async {
                if (blockSize) await sizeGate.future;
              }));
      final ws = WindowService(windowManager: mockWM, displayService: ds);
      addTearDown(ws.dispose);
      await ws.initialize(initialFontSizePx: kDefaultFontSizePx);
      maxActiveMutators = 0;

      final focus = TimelineFocusController(windowService: ws);
      addTearDown(focus.dispose);

      blockSize = true;
      final blockedApply = ws.applyState(StripState.expandedShown);
      await Future<void>.delayed(Duration.zero);

      final sent = focus.sendToBack();
      final mode = focus.setWindowMode(WindowMode.overlay);
      await Future<void>.delayed(Duration.zero);

      verifyNever(mockWM.setAlwaysOnBottom(any));
      verifyNever(mockWM.setAlwaysOnTop(false));
      expect(maxActiveMutators, 1);

      blockSize = false;
      sizeGate.complete();
      await Future.wait([blockedApply, sent, mode]);
      expect(maxActiveMutators, 1);
      verify(mockWM.setAlwaysOnBottom(true)).called(1);
      verify(mockWM.setAlwaysOnTop(false)).called(1);
      clearInteractions(mockWM);

      focus.dispose();
      await focus.sendToBack();
      await focus.restoreToFront();
      await focus.setWindowMode(WindowMode.reserved);
      verifyNever(mockWM.setAlwaysOnBottom(any));
      verifyNever(mockWM.setAlwaysOnTop(any));
    });

    test(
        'clock ticks and calendar refreshes advance while native WindowService lane is blocked',
        () async {
      final mockWM = MockWindowManager();
      final stuckLane = Completer<void>();
      var blockSize = false;
      when(mockWM.getDevicePixelRatio()).thenReturn(1.0);
      when(mockWM.configureInitialWindow(
        size: anyNamed('size'),
        backgroundColor: anyNamed('backgroundColor'),
        alwaysOnTop: anyNamed('alwaysOnTop'),
        skipTaskbar: anyNamed('skipTaskbar'),
        hideTitleBar: anyNamed('hideTitleBar'),
      )).thenAnswer((_) async {});
      when(mockWM.setResizable(any)).thenAnswer((_) async {});
      when(mockWM.setMinimumSize(any)).thenAnswer((_) async {});
      when(mockWM.setMaximumSize(any)).thenAnswer((_) async {});
      when(mockWM.setSize(any, animate: anyNamed('animate')))
          .thenAnswer((_) async {
        if (blockSize) await stuckLane.future;
      });
      when(mockWM.getSize()).thenAnswer((_) async => Size.zero);
      when(mockWM.getPosition()).thenAnswer((_) async => Offset.zero);
      when(mockWM.setPosition(any, animate: anyNamed('animate')))
          .thenAnswer((_) async {});
      when(mockWM.setAlwaysOnTop(any)).thenAnswer((_) async {});
      when(mockWM.setAlwaysOnBottom(any)).thenAnswer((_) async {});
      when(mockWM.setHasShadow(any)).thenAnswer((_) async {});
      when(mockWM.setAsFrameless()).thenAnswer((_) async {});
      when(mockWM.setBackgroundColor(any)).thenAnswer((_) async {});
      when(mockWM.show(inactive: anyNamed('inactive')))
          .thenAnswer((_) async {});
      when(mockWM.focus()).thenAnswer((_) async {});

      final ds = DisplayService(
        probe: _SingleDisplayProbe(),
        events: _StubDisplayEvents(),
        sleep: (_) async {},
      );
      await ds.initialize();
      final ws = WindowService(windowManager: mockWM, displayService: ds);
      await ws.initialize(initialFontSizePx: kDefaultFontSizePx);

      blockSize = true;
      final stuckFuture = ws.applyState(StripState.expandedShown);
      await Future<void>.delayed(Duration.zero);

      final clock = ClockService();
      final tickFuture = clock.tick1s.first.timeout(const Duration(seconds: 2));

      final calendarService = _StubCalendarService();
      final calendar = CalendarController(calendarService);
      addTearDown(calendar.dispose);
      await calendar.start().timeout(const Duration(seconds: 1));
      final tick = await tickFuture;

      expect(tick, isA<DateTime>());
      expect(calendar.snapshot.hasKnowledge, isTrue);

      stuckLane.complete();
      await stuckFuture;
      ws.dispose();
    });
  });
}

class _SingleDisplayProbe implements DisplayProbe {
  @override
  Future<List<DisplayInfo>> getAll() async => [
        const DisplayInfo(
          id: DisplayId('1'),
          osName: 'Main',
          size: Size(1920, 1080),
          workAreaOrigin: Offset.zero,
          workAreaSize: Size(1920, 1080),
          scaleFactor: 1.0,
          isPrimary: true,
        ),
      ];
}

class _StubCalendarService implements CalendarService {
  @override
  Future<List<CalendarMeta>> fetchCalendarList() async => const [
        CalendarMeta(
          id: 'primary',
          summary: 'Primary',
          colorHex: '#4285F4',
          isPrimary: true,
        ),
      ];

  @override
  Future<List<CalendarEvent>> fetchEvents(String calendarId,
          {ScheduleCoverage? coverage}) async =>
      const [];

  @override
  Future<List<CalendarEvent>> fetchTodayEvents() async => const [];
}
