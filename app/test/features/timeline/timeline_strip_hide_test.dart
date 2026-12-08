import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/audio/countdown_audio_service.dart';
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
import 'package:happening/features/timeline/countdown_display.dart';
import 'package:happening/features/timeline/hover_detail_overlay.dart';
import 'package:happening/features/timeline/settings_panel.dart';
import 'package:happening/features/timeline/timeline_painter.dart';
import 'package:happening/features/timeline/timeline_strip.dart';
import 'package:mockito/mockito.dart';

import '../../support/schedule_fixtures.dart';

// ── Fakes ────────────────────────────────────────────────────────────────────

class _FakeWindowManager extends Mock implements WindowAdapter {
  @override
  double getDevicePixelRatio() => 1.0;
}

class _StubDisplayProbe implements DisplayProbe {
  @override
  Future<List<DisplayInfo>> getAll() async => const [];
}

class _StubDisplayEvents implements DisplayEvents {
  @override
  void Function() subscribe(void Function() onChange) => () {};
}

/// Extends the base to track applyState calls and swallow real geometry ops.
class _HideTrackingWindowService extends WindowService {
  _HideTrackingWindowService()
      : super(
          windowManager: _FakeWindowManager(),
          displayService: DisplayService(
            probe: _StubDisplayProbe(),
            events: _StubDisplayEvents(),
          ),
        );

  final List<StripState> appliedStates = [];
  StripState? failNextState;

  @override
  Future<void> applyState(StripState state) async {
    if (failNextState == state) {
      failNextState = null;
      throw StateError('window apply failed');
    }
    appliedStates.add(state);
  }

  @override
  Future<void> setWindowMode(WindowMode mode) async {}

  @override
  Future<void> focus() async {}
}

class _OrderedHideWindowService extends _HideTrackingWindowService {
  final List<String> order = [];
  int hideCalls = 0;
  int showCalls = 0;
  int sendToBackCalls = 0;
  int restoreToFrontCalls = 0;

  @override
  Future<void> applyState(StripState state) async {
    order.add('apply:${state.name}');
    await super.applyState(state);
  }

  @override
  Future<void> hideStrip() {
    order.add('hide');
    hideCalls++;
    return super.hideStrip();
  }

  @override
  Future<void> showStrip() {
    order.add('show');
    showCalls++;
    return super.showStrip();
  }

  @override
  Future<void> sendToBack() async {
    order.add('sendToBack');
    sendToBackCalls++;
  }

  @override
  Future<void> restoreToFront() async {
    order.add('restoreToFront');
    restoreToFrontCalls++;
  }

  @override
  Future<void> reassertAppBar() async {
    order.add('reassert');
  }
}

class _TrackingAudioService extends CountdownAudioService {
  _TrackingAudioService() : super(playerPool: const []);

  int stopCalls = 0;
  int? lastRemainingSeconds;
  bool? lastEnabled;
  final List<bool> enabledHistory = [];

  @override
  Future<void> playStartupSound({bool enabled = true}) async {}

  @override
  void updateRemainingSeconds(int seconds, {bool enabled = true}) {
    lastRemainingSeconds = seconds;
    lastEnabled = enabled;
    enabledHistory.add(enabled);
  }

  @override
  void stop() {
    stopCalls++;
  }
}

class _FakeClock extends ClockService {
  _FakeClock(this.fixedTime);
  final DateTime fixedTime;
  @override
  DateTime get now => fixedTime;
  @override
  Stream<DateTime> get tick1s => const Stream<DateTime>.empty();
  @override
  Stream<DateTime> get tick10s => const Stream<DateTime>.empty();
}

class _FakeSettingsService extends SettingsService {
  _FakeSettingsService([this._current = const AppSettings()])
      : super(directory: Directory.systemTemp);
  AppSettings _current;
  @override
  AppSettings get current => _current;
  @override
  Future<void> update(AppSettings s) async {
    _current = s;
    notifyListeners();
  }

  @override
  Stream<AppSettings> get settings => const Stream.empty();
}

class _MockCalendarService implements CalendarService {
  @override
  Future<List<CalendarEvent>> fetchEvents(String id,
          {ScheduleCoverage? coverage}) async =>
      [];
  @override
  Future<List<CalendarMeta>> fetchCalendarList() async => [];
  @override
  Future<List<CalendarEvent>> fetchTodayEvents() async => [];
}

class _FakeCalendarController extends CalendarController {
  _FakeCalendarController(super.service, {required super.settingsService});
  @override
  Future<void> refresh() async {}
}

// ── Tests ────────────────────────────────────────────────────────────────────

void main() {
  final now = DateTime(2026, 6, 11, 10, 0);

  late _FakeClock clock;
  late _FakeSettingsService settings;
  late _FakeCalendarController calendar;

  setUp(() {
    clock = _FakeClock(now);
    settings = _FakeSettingsService();
    calendar = _FakeCalendarController(
      _MockCalendarService(),
      settingsService: settings,
    );
  });

  Widget wrap(Widget child) => MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Scaffold(body: child),
      );

  TimelineStrip makeStrip({
    required _HideTrackingWindowService ws,
    List<CalendarEvent> events = const [],
  }) =>
      TimelineStrip(
        snapshot: scheduleFixture(events),
        clockService: clock,
        calendarController: calendar,
        settingsService: settings,
        windowService: ws,
        onSignOut: () {},
        enableAnimations: false,
      );

  group('F-31 hide/show — state machine', () {
    testWidgets('failed collapse stops hide continuation and retry works',
        (tester) async {
      final ws = _HideTrackingWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);
      ws.failNextState = StripState.collapsedShown;
      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();
      expect(ws.appliedStates, isNot(contains(StripState.hidden)));
      expect(find.byIcon(Icons.arrow_left), findsOneWidget);
      expect(find.byIcon(Icons.arrow_right), findsNothing);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();
      expect(ws.appliedStates, contains(StripState.hidden));
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);
    });

    testWidgets('failed show stops the animation and an identical retry works',
        (tester) async {
      final ws = _HideTrackingWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);
      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();
      ws.failNextState = StripState.collapsedShown;

      await tester.tap(find.byIcon(Icons.arrow_right));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_right), findsOneWidget,
          reason: 'failed native settlement must not advance the show fade');
      expect(find.byIcon(Icons.arrow_left), findsNothing);

      await tester.tap(find.byIcon(Icons.arrow_right));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_left), findsOneWidget);
      expect(find.byIcon(Icons.arrow_right), findsNothing);
    });

    testWidgets('hide button present when strip is visible', (tester) async {
      final ws = _HideTrackingWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      expect(find.byIcon(Icons.arrow_left), findsOneWidget);
    });

    testWidgets('tapping hide button applies hidden state', (tester) async {
      final ws = _HideTrackingWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();

      expect(ws.appliedStates, contains(StripState.hidden));
    });

    testWidgets('after hide, mini widget shows show-button (arrow_right)',
        (tester) async {
      final ws = _HideTrackingWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.arrow_right), findsOneWidget);
      expect(find.byIcon(Icons.arrow_left), findsNothing);
    });

    testWidgets('tapping show button restores full strip', (tester) async {
      final ws = _HideTrackingWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.arrow_right));
      await tester.pumpAndSettle();

      expect(ws.appliedStates, contains(StripState.collapsedShown));
      expect(find.byIcon(Icons.arrow_left), findsOneWidget);
      expect(find.byIcon(Icons.arrow_right), findsNothing);
    });

    testWidgets('countdown visible while strip is hidden', (tester) async {
      final events = [
        CalendarEvent(
          id: 'e1',
          title: 'Future',
          startTime: now.add(const Duration(hours: 1)),
          endTime: now.add(const Duration(hours: 2)),
          color: Colors.blue,
          calendarEventUrl: null,
          videoCallUrl: null,
        ),
      ];
      final ws = _HideTrackingWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws, events: events)));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();

      expect(find.byType(CountdownDisplay), findsOneWidget);
    });

    testWidgets('hide/show cycle repeatable 3 times (AC-F31-3-5)',
        (tester) async {
      final ws = _HideTrackingWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byIcon(Icons.arrow_left));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.arrow_right), findsOneWidget,
            reason: 'cycle $i: should be hidden');

        await tester.tap(find.byIcon(Icons.arrow_right));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.arrow_left), findsOneWidget,
            reason: 'cycle $i: should be visible');
      }
    });

    testWidgets('hide button touch target meets 24×24 minimum (AC-F31-1-5)',
        (tester) async {
      final ws = _HideTrackingWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      final size = tester.getSize(
        find
            .ancestor(
              of: find.byIcon(Icons.arrow_left),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(size.width, greaterThanOrEqualTo(24));
      expect(size.height, greaterThanOrEqualTo(24));
    });

    testWidgets('show button touch target meets 24×24 minimum', (tester) async {
      final ws = _HideTrackingWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();

      final size = tester.getSize(
        find
            .ancestor(
              of: find.byIcon(Icons.arrow_right),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(size.width, greaterThanOrEqualTo(24));
      expect(size.height, greaterThanOrEqualTo(24));
    });

    // AC-F31-3-2: tapping countdown area also restores strip
    testWidgets(
        'tapping countdown area while hidden triggers show (AC-F31-3-2)',
        (tester) async {
      final events = [
        CalendarEvent(
          id: 'e1',
          title: 'Meeting',
          startTime: now.add(const Duration(hours: 1)),
          endTime: now.add(const Duration(hours: 2)),
          color: Colors.blue,
          calendarEventUrl: null,
          videoCallUrl: null,
        ),
      ];
      final ws = _HideTrackingWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws, events: events)));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();

      // Tap the CountdownDisplay — outer GestureDetector receives it
      await tester.tap(find.byType(CountdownDisplay), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(ws.appliedStates, contains(StripState.collapsedShown));
      expect(find.byIcon(Icons.arrow_left), findsOneWidget);
    });

    // AC-F31-3-4 / arch D3: settings closed on hide
    testWidgets('settings panel closed on hide if open', (tester) async {
      final ws = _HideTrackingWindowService();
      final events = [
        CalendarEvent(
          id: 'e1',
          title: 'Meeting',
          startTime: now.add(const Duration(hours: 1)),
          endTime: now.add(const Duration(hours: 2)),
          color: Colors.blue,
          calendarEventUrl: null,
          videoCallUrl: null,
        ),
      ];
      await tester.pumpWidget(wrap(makeStrip(ws: ws, events: events)));
      await tester.pump(Duration.zero);

      // Open settings
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPanel), findsOneWidget);

      // Hide strip — settings should close
      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();

      // In mini mode, no settings panel
      expect(find.byType(SettingsPanel), findsNothing);
    });
  });

  group('Phase 5 characterization — ordering, 300ms fade, hidden focus & mute',
      () {
    testWidgets(
        'hide runs restoreToFront -> collapse -> 300ms fade (mini visible) -> '
        'hideStrip; show runs showStrip -> 300ms fade (mini stays painted) -> '
        'sendToBack', (tester) async {
      final ws = _OrderedHideWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      // Put strip in sent-to-back and open settings (expanded) so collapse runs
      await tester.tap(find.byIcon(Icons.flip_to_back));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.settings));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPanel), findsOneWidget);

      ws.order.clear();
      ws.hideCalls = 0;
      ws.showCalls = 0;
      ws.sendToBackCalls = 0;
      ws.restoreToFrontCalls = 0;

      // ── Hide sequence ──
      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pump(Duration.zero);

      // restoreToFront + collapse + settings close happen BEFORE the 300ms fade.
      // Mini widget renders immediately during reverse fade; hideStrip waits.
      expect(ws.restoreToFrontCalls, 1);
      expect(ws.hideCalls, 0,
          reason: 'native hideStrip must wait until 300ms reverse fade ends');
      expect(ws.order, ['restoreToFront', 'apply:collapsedShown']);
      expect(find.byType(SettingsPanel), findsNothing);
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);

      // Anchor the animation Ticker's first frame (elapsed = 0ms).
      await tester.pump();
      expect(ws.hideCalls, 0);

      await tester.pump(const Duration(milliseconds: 150));
      expect(ws.hideCalls, 0);

      await tester.pump(const Duration(milliseconds: 149));
      expect(ws.hideCalls, 0, reason: 'still fading at 299ms');

      await tester.pump(const Duration(milliseconds: 2));
      await tester.idle();
      expect(ws.hideCalls, 1,
          reason: 'native hideStrip runs after 300ms fade completes');
      expect(ws.order, [
        'restoreToFront',
        'apply:collapsedShown',
        'hide',
        'apply:hidden',
      ]);

      // ── Show sequence ──
      ws.order.clear();
      await tester.tap(find.byIcon(Icons.arrow_right));
      await tester.pump(Duration.zero);

      // showStrip runs BEFORE the 300ms forward fade; mini stays painted
      // until _hideAnim reaches 1.0, and sendToBack runs LAST.
      expect(ws.showCalls, 1);
      expect(ws.sendToBackCalls, 0,
          reason: 'sendToBack must wait until 300ms forward fade finishes');
      expect(find.byIcon(Icons.arrow_right), findsOneWidget,
          reason: 'mini remains painted while _hideAnim.value < 1.0');
      expect(find.byIcon(Icons.arrow_left), findsNothing);

      // Anchor the animation Ticker's first frame (elapsed = 0ms).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 299));
      expect(ws.sendToBackCalls, 0, reason: 'still fading forward at 299ms');
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 2));
      await tester.idle();
      await tester.pump(Duration.zero);
      expect(find.byIcon(Icons.arrow_left), findsOneWidget);
      expect(find.byIcon(Icons.arrow_right), findsNothing);
      expect(ws.sendToBackCalls, 1,
          reason: 'sendToBack runs after 300ms fade completes');
      expect(ws.order, ['show', 'apply:collapsedShown', 'sendToBack']);
    });

    testWidgets(
        'failed show preserves pre-hide sent-to-back state until retry succeeds',
        (tester) async {
      final ws = _OrderedHideWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.flip_to_back));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();

      ws.order.clear();
      ws.sendToBackCalls = 0;
      ws.failNextState = StripState.collapsedShown;

      await tester.tap(find.byIcon(Icons.arrow_right));
      await tester.pumpAndSettle();

      expect(ws.sendToBackCalls, 0);
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);

      ws.order.clear();
      await tester.tap(find.byIcon(Icons.arrow_right));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.arrow_left), findsOneWidget);
      expect(ws.sendToBackCalls, 1);
      expect(ws.order, ['show', 'apply:collapsedShown', 'sendToBack']);
    });

    testWidgets(
        'hover and app lifecycle loss while hidden do not inflate mini strip',
        (tester) async {
      final ws = _OrderedHideWindowService();
      final events = [
        CalendarEvent(
          id: 'e1',
          title: 'Future',
          startTime: now.add(const Duration(minutes: 30)),
          endTime: now.add(const Duration(minutes: 60)),
          color: Colors.blue,
          calendarEventUrl: null,
          videoCallUrl: null,
        ),
      ];
      await tester.pumpWidget(wrap(makeStrip(ws: ws, events: events)));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);

      ws.order.clear();
      ws.appliedStates.clear();

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      await gesture.moveTo(const Offset(40, 10));
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.moveTo(const Offset(400, 10));
      await tester.pump(const Duration(milliseconds: 300));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      expect(ws.appliedStates, isEmpty);
      expect(ws.order, isEmpty);
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);
      expect(find.byIcon(Icons.arrow_left), findsNothing);
      expect(find.byType(HoverDetailOverlay), findsNothing);

      await gesture.removePointer();
    });

    testWidgets(
        'tapping mini countdown mutes current meeting audio, calls stop, shows '
        'strip, and keeps mute active on full strip', (tester) async {
      final ws = _OrderedHideWindowService();
      final audio = _TrackingAudioService();
      final events = [
        CalendarEvent(
          id: 'e1',
          title: 'Imminent Meeting',
          startTime: now.add(const Duration(seconds: 45)),
          endTime: now.add(const Duration(minutes: 30)),
          color: Colors.blue,
          calendarEventUrl: null,
          videoCallUrl: null,
        ),
      ];
      await tester.pumpWidget(wrap(TimelineStrip(
        snapshot: scheduleFixture(events),
        clockService: clock,
        calendarController: calendar,
        settingsService: settings,
        audioService: audio,
        windowService: ws,
        onSignOut: () {},
        enableAnimations: false,
      )));
      await tester.pump(Duration.zero);
      expect(audio.lastEnabled, isTrue);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);
      expect(audio.lastEnabled, isTrue);

      audio.enabledHistory.clear();
      ws.order.clear();

      await tester.tap(find.byType(CountdownDisplay), warnIfMissed: false);
      await tester.pump(Duration.zero);

      expect(audio.stopCalls, 1);
      expect(ws.showCalls, 1);
      expect(audio.lastEnabled, isFalse);

      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.arrow_left), findsOneWidget);
      expect(find.byIcon(Icons.arrow_right), findsNothing);
      expect(audio.lastEnabled, isFalse);
      expect(audio.enabledHistory, isNot(contains(true)));
      // Keep TimelinePainter import clean for future layout assertions if needed.
      expect(
          find.byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is TimelinePainter),
          findsWidgets);
    });
  });

  group('Phase 6 — widget visibility cancellation, failure & disposal', () {
    testWidgets(
        'tapping show mid-hide-fade cancels native hide and leaves full strip',
        (tester) async {
      final ws = _OrderedHideWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pump(Duration.zero);
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);
      expect(ws.hideCalls, 0);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(ws.hideCalls, 0);

      await tester.tap(find.byIcon(Icons.arrow_right));
      await tester.pumpAndSettle();

      expect(ws.hideCalls, 0,
          reason: 'cancelled hide must never issue native hideStrip');
      expect(find.byIcon(Icons.arrow_left), findsOneWidget);
      expect(find.byIcon(Icons.arrow_right), findsNothing);
    });

    testWidgets(
        'failed native hide restores full strip instead of leaving mini rendered',
        (tester) async {
      final ws = _OrderedHideWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      ws.failNextState = StripState.hidden;
      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.arrow_left), findsOneWidget,
          reason: 'failed native hide must revert view to full strip');
      expect(find.byIcon(Icons.arrow_right), findsNothing);
    });

    testWidgets(
        'hide -> show -> hide mid-fade settles cleanly to mini and calls hide once',
        (tester) async {
      final ws = _OrderedHideWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pump(Duration.zero);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      await tester.tap(find.byIcon(Icons.arrow_right));
      await tester.pump(Duration.zero);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_right));
      await tester.pumpAndSettle();
      // Full strip rendered once forward fade finishes; tap hide again to verify 3rd step.
      expect(find.byIcon(Icons.arrow_left), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();

      expect(ws.hideCalls, 1);
      expect(find.byIcon(Icons.arrow_right), findsOneWidget);
      expect(find.byIcon(Icons.arrow_left), findsNothing);
    });

    testWidgets(
        'unmounting strip mid-hide-fade triggers zero late hide or rebuild errors',
        (tester) async {
      final ws = _OrderedHideWindowService();
      await tester.pumpWidget(wrap(makeStrip(ws: ws)));
      await tester.pump(Duration.zero);

      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pump(Duration.zero);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(ws.hideCalls, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 400));

      expect(ws.hideCalls, 0);
      expect(tester.takeException(), isNull);
    });
  });
}
