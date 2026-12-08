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
import 'package:happening/features/timeline/timeline_painter.dart';
import 'package:happening/features/timeline/timeline_strip.dart';
import 'package:mockito/mockito.dart';

import '../support/schedule_fixtures.dart';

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
  _FakeWindowService(DisplayService displayService)
      : super(
          windowManager: _FakeWindowManager(),
          displayService: displayService,
        );

  @override
  Future<void> applyState(StripState state) async {
    WidgetsBinding.instance.handleMetricsChanged();
  }
}

class _FakeClock extends ClockService {
  _FakeClock(this.fixedTime);
  final DateTime fixedTime;
  @override
  DateTime get now => fixedTime;
  @override
  Stream<DateTime> get tick1s => Stream.value(fixedTime).asBroadcastStream();
  @override
  Stream<DateTime> get tick10s => Stream.value(fixedTime).asBroadcastStream();
}

class _FakeSettings extends SettingsService {
  _FakeSettings() : super(directory: Directory.systemTemp);
  @override
  Future<void> load() async {}
  @override
  AppSettings get current => const AppSettings(
        fontSizePx: 15,
        theme: AppTheme.dark,
        timeWindowHours: 8,
        windowMode: WindowMode.reserved,
        idleTimelineOpacity: 1,
      );
  @override
  Stream<AppSettings> get settings => const Stream.empty();
}

class _MockCalendarService extends Mock implements CalendarService {
  @override
  Future<List<CalendarMeta>> fetchCalendarList() async => [];
  @override
  Future<List<CalendarEvent>> fetchEvents(String calendarId,
          {ScheduleCoverage? coverage}) async =>
      [];
}

class _FakeAudioService extends CountdownAudioService {
  _FakeAudioService() : super(playerPool: []);
  @override
  Future<void> playStartupSound({bool enabled = true}) async {}
  @override
  void updateRemainingSeconds(int seconds, {bool enabled = true}) {}
  @override
  void stop() {}
  @override
  void dispose() {}
}

Future<WindowService> _pumpStrip(
  WidgetTester tester, {
  required DateTime now,
  required List<CalendarEvent> events,
  required Size surfaceSize,
}) async {
  final clock = _FakeClock(now);
  final settings = _FakeSettings();
  final calendar =
      CalendarController(_MockCalendarService(), settingsService: settings);
  final display = DisplayService(
    probe: _StubDisplayProbe(),
    events: _StubDisplayEvents(),
  );
  final window = _FakeWindowService(display);
  final audio = _FakeAudioService();

  // Register before pumping so failed preconditions/goldens cannot leak fixtures.
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    calendar.dispose();
    window.dispose();
    display.dispose();
    settings.dispose();
    audio.dispose();
    tester.view.resetDevicePixelRatio();
    await tester.binding.setSurfaceSize(null);
  });
  tester.view.devicePixelRatio = 3;
  await tester.binding.setSurfaceSize(surfaceSize);
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en', 'US'),
    theme: ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      platform: TargetPlatform.android,
      // Keep Material's Android family; flutter test renders it with Ahem.
      fontFamily: 'Roboto',
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.noScaling,
        alwaysUse24HourFormat: false,
      ),
      child: child!,
    ),
    home: Scaffold(
      body: TimelineStrip(
        snapshot: scheduleFixture(events),
        clockService: clock,
        calendarController: calendar,
        settingsService: settings,
        windowService: window,
        audioService: audio,
        platformOverride: TargetPlatform.linux,
        onSignOut: () {},
        enableAnimations: false,
      ),
    ),
  ));
  return window;
}

void main() {
  group('TimelineStrip Goldens', () {
    testWidgets('S4-31: hover card aligns with event (BUG-13 regression)',
        (tester) async {
      final now = DateTime(2026, 2, 27, 10, 0);
      final events = [
        CalendarEvent(
          id: 'e1',
          title: 'Long Meeting',
          startTime: now.subtract(const Duration(hours: 2)),
          endTime: now.add(const Duration(hours: 2)),
          color: Colors.blue,
          calendarEventUrl: null,
          videoCallUrl: null,
        ),
      ];

      await _pumpStrip(tester,
          now: now, events: events, surfaceSize: const Size(800, 250));

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: Offset.zero);
      // The now line clears the measured toolbar.
      await tester.pump();
      final nowX = (tester
              .widget<CustomPaint>(find.byWidgetPredicate((widget) =>
                  widget is CustomPaint && widget.painter is TimelinePainter))
              .painter! as TimelinePainter)
          .nowIndicatorX;
      expect(nowX, 280);
      // Hover over the long event column (left of the now line)
      await gesture.moveTo(Offset(nowX - 140, 10));
      // Let the StripController's AsyncGate settle the expand so isExpanded flips
      // before the snapshot (the hover card only renders once expanded).
      await tester.pumpAndSettle();

      final card = find.byType(HoverDetailOverlay);
      expect(card, findsOneWidget);
      expect(
          tester.widget<HoverDetailOverlay>(card).event, same(events.single));
      expect(find.descendant(of: card, matching: find.text('Long Meeting')),
          findsOneWidget);
      final cardRect = tester.getRect(card);
      // Four hours occupy 400px in this 800px / eight-hour viewport.
      // The event starts 200px before the now line; the card
      // attaches to the event's bottom edge (collapsed height 55 minus 8).
      expect(cardRect.left, closeTo(nowX - 200, 0.1));
      expect(cardRect.top, 47);
      expect(cardRect.width, closeTo(400, 0.1));
      expect(cardRect.right, lessThanOrEqualTo(796));
      expect(cardRect.bottom, lessThanOrEqualTo(250));

      await expectLater(
        find.byType(TimelineStrip),
        matchesGoldenFile('goldens/hover_card_alignment.png'),
      );
    });

    testWidgets('F-31: timeline strip hidden mini widget (golden)',
        (tester) async {
      final now = DateTime(2026, 2, 27, 10, 0);
      final events = [
        CalendarEvent(
          id: 'e1',
          title: 'Next Transition',
          startTime: now.add(const Duration(minutes: 38)),
          endTime: now.add(const Duration(hours: 1, minutes: 38)),
          color: Colors.blue,
          calendarEventUrl: null,
          videoCallUrl: null,
        ),
      ];

      final window = await _pumpStrip(tester,
          now: now, events: events, surfaceSize: const Size(400, 100));
      // Measured footprint: wider than the font-only formula, inside 400px.
      expect(window.getMiniWidth(15), greaterThan(15 * 9 + 70));
      expect(window.getMiniWidth(15), lessThanOrEqualTo(400));

      // Click the arrow_left (hide) button to hide the strip and show the mini widget
      await tester.tap(find.byIcon(Icons.arrow_left));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.arrow_right), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
      expect(find.byIcon(Icons.arrow_left), findsNothing);
      expect(find.byType(HoverDetailOverlay), findsNothing);
      final countdown = find.byType(CountdownDisplay);
      expect(countdown, findsOneWidget);
      expect(tester.widget<CountdownDisplay>(countdown).remaining,
          const Duration(minutes: 38));
      expect(tester.widget<CountdownDisplay>(countdown).mode,
          CountdownMode.untilNext);
      expect(find.descendant(of: countdown, matching: find.text('38 min')),
          findsOneWidget);

      await expectLater(
        find.byType(TimelineStrip),
        matchesGoldenFile('goldens/timeline_strip_mini_widget.png'),
      );
    });
  });
}
