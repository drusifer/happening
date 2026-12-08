// Measured paint and hit-area proof for the mini (hidden) strip.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/features/timeline/countdown_display.dart';

import '../../support/schedule_fixtures.dart';
import '../../support/strip_harness.dart';

/// Requested (uncapped) urgency enlargement for [remaining].
double _urgency(Duration remaining) {
  final seconds = remaining.inSeconds;
  if (seconds <= 0 || seconds > 120) return 1;
  if (seconds <= 30) return 3;
  return 1.0 + (120 - seconds) / 90.0 * 2.0;
}

typedef _Fit = ({
  Rect surface,
  Rect show,
  Rect refresh,
  Rect envelope,
  double scale,
  String text,
});

_Fit _measure(WidgetTester tester, StripHarness harness) {
  final slot = tester.getRect(find.byKey(const ValueKey('countdown-shake')));
  final box = tester.renderObject<RenderBox>(find.byType(CountdownDisplay));
  final painted =
      MatrixUtils.transformRect(box.getTransformTo(null), box.paintBounds);
  final scale = painted.width / slot.width;
  // Centre-right anchored: undo the current shake to get the resting paint.
  final resting = painted.shift(Offset(slot.right - painted.right, 0));
  const shadow = CountdownDisplay.shadowOutsets;
  final envelope = Rect.fromLTRB(
    resting.left - shadow.left * scale - 2,
    resting.top - shadow.top * scale,
    resting.right + shadow.right * scale + 2,
    resting.bottom + shadow.bottom * scale,
  );
  final text = tester.widget<Text>(find.descendant(
      of: find.byType(CountdownDisplay), matching: find.byType(Text)));
  // A wrapped countdown would be narrower and taller than one line.
  expect(box.size.height, lessThan(box.size.width * 1.2), reason: text.data);
  return (
    surface: Rect.fromLTWH(0, 0, harness.miniWidth, harness.height),
    show: tester.getRect(find
        .ancestor(
            of: find.byIcon(Icons.arrow_right),
            matching: find.byType(Container))
        .first),
    refresh: tester.getRect(find.widgetWithIcon(IconButton, Icons.refresh)),
    envelope: envelope,
    scale: scale,
    text: text.data!,
  );
}

List<String> _violations(_Fit fit) {
  const slack = 0.01;
  final surface = fit.surface.inflate(slack);
  bool inside(Rect rect) =>
      surface.contains(rect.topLeft) && surface.contains(rect.bottomRight);
  bool overlap(Rect a, Rect b) => a.deflate(slack).overlaps(b.deflate(slack));
  final targets = {
    'show': fit.show,
    'refresh': fit.refresh,
  };
  return [
    if (!inside(fit.envelope)) 'countdown escapes surface',
    for (final target in targets.entries) ...[
      if (!inside(target.value)) '${target.key} escapes surface',
      if (target.value.width < 34 - slack || target.value.height < 34 - slack)
        '${target.key} hit area shrank',
      if (overlap(target.value, fit.envelope)) '${target.key} under countdown',
    ],
    if (overlap(fit.show, fit.refresh)) 'show overlaps refresh',
  ];
}

String _report(_Fit fit) => 'text="${fit.text}" '
    'scale=${fit.scale.toStringAsFixed(3)} surface=${fit.surface.size} '
    'show=${fit.show} refresh=${fit.refresh} '
    'envelope=${fit.envelope}';

void main() {
  setUpAll(loadReviewFonts);

  const durations = {
    'now': Duration.zero,
    '1s': Duration(seconds: 1),
    '30s': Duration(seconds: 30),
    '60s': Duration(seconds: 60),
    '120s': Duration(seconds: 120),
    '38min': Duration(minutes: 38),
    '1h12': Duration(hours: 1, minutes: 12),
    '99h59': Duration(hours: 99, minutes: 59),
    '1000h59': Duration(hours: 1000, minutes: 59),
  };

  for (final family in [null, realFont]) {
    for (final scale in [1.0, 1.25]) {
      testWidgets(
          'paint and hit bounds fit at 11/15/22, both modes '
          '(font=${family ?? 'test'}, textScale=$scale)', (tester) async {
        final failures = <String>[];
        for (final font in [11.0, 15.0, 22.0]) {
          for (final untilEnd in [false, true]) {
            for (final duration in durations.entries) {
              final harness = StripHarness(
                  font: font,
                  fontFamily: family,
                  textScale: scale,
                  animations: true);
              final remaining = duration.value;
              final events = [
                if (remaining > Duration.zero)
                  untilEnd
                      ? harness.event(
                          'a', const Duration(minutes: -10), remaining)
                      : harness.event('a', remaining,
                          remaining + const Duration(minutes: 30)),
              ];
              await harness.pump(tester, scheduleFixture(events));
              await harness.hide(tester);

              // Sample several shake phases.
              for (var phase = 0; phase < 4; phase++) {
                final fit = _measure(tester, harness);
                final label = 'font=$font mode=${untilEnd ? 'end' : 'next'} '
                    'case=${duration.key} ${_report(fit)}';
                final problems = _violations(fit);
                if (problems.isNotEmpty) {
                  failures.add('$problems $label');
                }
                expect(fit.scale, greaterThanOrEqualTo(1 - 1e-6));
                expect(
                    fit.scale, lessThanOrEqualTo(_urgency(remaining) + 1e-6));
                if (phase == 0 &&
                    scale == 1 &&
                    !untilEnd &&
                    family == realFont) {
                  // ignore: avoid_print
                  print(label);
                  await harness.capture(
                      tester, 'mini-f${font.toInt()}-${duration.key}');
                }
                await tester.pump(const Duration(milliseconds: 200));
              }
              await harness.close(tester);
            }
          }
        }
        expect(failures, isEmpty);
      });
    }
  }

  testWidgets('urgency uses the whole available envelope, not a fixed 1x',
      (tester) async {
    for (final font in [11.0, 15.0, 22.0]) {
      final harness = StripHarness(font: font, animations: true);
      await harness.pump(
          tester,
          scheduleFixture([
            harness.event(
                'a', const Duration(seconds: 30), const Duration(minutes: 30))
          ]));
      await harness.hide(tester);
      final fit = _measure(tester, harness);
      // Height binds: the shadowed envelope reaches the bottom edge.
      expect(
          fit.scale == 3 ||
              (fit.surface.bottom - fit.envelope.bottom).abs() < 0.5,
          isTrue,
          reason: _report(fit));
      expect(fit.scale, greaterThan(1.1), reason: _report(fit));
      await harness.close(tester);
    }
  });

  testWidgets('light theme at minimum idle opacity keeps the same bounds',
      (tester) async {
    final harness = StripHarness(
        brightness: Brightness.light, fontFamily: realFont, idleOpacity: 0.1);
    await harness.pump(
        tester,
        scheduleFixture([
          harness.event(
              'a', const Duration(minutes: 38), const Duration(minutes: 68))
        ]));
    await harness.hide(tester);
    expect(_violations(_measure(tester, harness)), isEmpty);
    await harness.capture(tester, 'mini-light-f15-38min');
    await harness.close(tester);
  });

  testWidgets('footprint follows the approved formula and only grows',
      (tester) async {
    final harness = StripHarness();
    final base = 15.0 * 9 + 70;
    final long = scheduleFixture([
      harness.event('a', const Duration(hours: 40), const Duration(hours: 41))
    ], revision: 1);
    await harness.pump(tester, scheduleFixture(const []));
    final empty = harness.miniWidth;
    expect(empty, greaterThanOrEqualTo(base));

    await harness.pump(tester, long);
    final grown = harness.miniWidth;
    expect(grown, greaterThan(empty));
    expect(grown, grown.ceilToDouble(), reason: 'whole device pixels at 1x');
    expect(harness.height, 15 * 2.5 + 17.5);

    await harness.pump(tester, scheduleFixture(const [], revision: 2));
    expect(harness.miniWidth, grown, reason: 'high-water within a session');

    await harness.pump(
        tester, scheduleFixture(const [], accountEpoch: Object()));
    expect(harness.miniWidth, empty, reason: 'new account session resets');
    await harness.close(tester);
  });

  testWidgets('ordinary ticks and urgency never request geometry',
      (tester) async {
    final harness = StripHarness(animations: true);
    await harness.pump(
        tester,
        scheduleFixture([
          harness.event(
              'a', const Duration(seconds: 45), const Duration(minutes: 30))
        ]));
    await harness.hide(tester);
    final applications = harness.window.applied.length;
    final width = harness.miniWidth;
    for (var i = 0; i < 10; i++) {
      harness.clock.time = harness.clock.time.add(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(harness.window.applied.length, applications);
    expect(harness.miniWidth, width);
    await harness.close(tester);
  });

  testWidgets('a longer snapshot while hidden reapplies the hidden geometry',
      (tester) async {
    final harness = StripHarness();
    await harness.pump(tester, scheduleFixture(const []));
    await harness.hide(tester);
    final before = harness.miniWidth;
    harness.window.applied.clear();
    await harness.pump(
        tester,
        scheduleFixture([
          harness.event(
              'a', const Duration(hours: 40), const Duration(hours: 41))
        ], revision: 1));
    await tester.pump();
    expect(harness.miniWidth, math.max(before, harness.miniWidth));
    expect(harness.miniWidth, greaterThan(before));
    expect(harness.window.applied, [StripState.hidden]);
    await harness.close(tester);
  });

  testWidgets('a font change while shown stores the matching width first',
      (tester) async {
    final harness = StripHarness();
    await harness.pump(tester, scheduleFixture(const []));
    await harness.settings
        .update(harness.settings.current.copyWith(fontSizePx: 22));
    await tester.pump();
    final stored = harness.miniWidth;
    expect(stored, greaterThanOrEqualTo(harness.font * 9 + 70));
    expect(stored, greaterThan(102), reason: 'measured, not left stale');
    await harness.close(tester);
  });
}
