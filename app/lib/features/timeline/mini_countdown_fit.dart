// Measured sizing for the mini (hidden) countdown.
//
// TLDR:
// Overview: Width allocation and urgency-scale limit for the mini countdown.
// Problem: Two controls plus the countdown did not fit the font-only width,
//          and urgency enlargement painted outside the mini window.
// Solution: Measure the countdown text; size the window around it and cap only
//           the extra urgency enlargement to the painted envelope.
// Breaking Changes: No.
//
// ---------------------------------------------------------------------------

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'countdown_display.dart';

/// Left inset 8 + two 34px targets + 8px control gap + 4px clearance +
/// right inset 14 (2px shake and 12px margin).
const double kMiniFixedAllocation = 102;
const double kMiniLeadingInset = 8;
const double kMiniControlGap = 8;
const double kMiniControlExtent = 34;

/// Shake travel (2) plus the shadow's left outset (2), clear of Refresh.
const double kMiniCountdownLeadingGap = 4;
const double kMiniCountdownTrailingGap = 14;
const double kMiniShake = 2;

/// Resolves the countdown's text metrics exactly as it paints in a context.
class CountdownMetrics {
  CountdownMetrics.of(BuildContext context, double fontSize)
      : _style = _resolve(context, fontSize),
        _scaler = MediaQuery.textScalerOf(context),
        _direction = Directionality.of(context),
        _locale = Localizations.maybeLocaleOf(context),
        devicePixelRatio = MediaQuery.devicePixelRatioOf(context);

  static TextStyle _resolve(BuildContext context, double fontSize) {
    final style = DefaultTextStyle.of(context)
        .style
        .merge(CountdownDisplay.textStyle(fontSize));
    return MediaQuery.boldTextOf(context)
        ? style.merge(const TextStyle(fontWeight: FontWeight.bold))
        : style;
  }

  final TextStyle _style;
  final TextScaler _scaler;
  final TextDirection _direction;
  final Locale? _locale;
  final double devicePixelRatio;

  /// Changes whenever a previously measured envelope stops being valid.
  Object get key => (_style, _scaler, _direction, _locale, devicePixelRatio);

  /// Unscaled size of the padded countdown box showing [text].
  Size boxSize(String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: _style),
      textScaler: _scaler,
      textDirection: _direction,
      locale: _locale,
      maxLines: 1,
    )..layout();
    final size = CountdownDisplay.padding.inflateSize(painter.size);
    painter.dispose();
    return size;
  }

  /// Widest box over every string the formatter can produce with at most
  /// [hourDigits] digits of hours, using the widest digit for the hours.
  double envelopeWidth(int hourDigits) {
    var widest = '0';
    var widestWidth = 0.0;
    for (var digit = 0; digit < 10; digit++) {
      final width = boxSize('$digit' * 4).width;
      if (width > widestWidth) {
        widest = '$digit';
        widestWidth = width;
      }
    }
    var result = boxSize('now').width;
    void include(String text) => result = math.max(result, boxSize(text).width);
    for (var value = 1; value < 60; value++) {
      include('${value}s');
      include('$value min');
    }
    if (hourDigits > 0) {
      final hours = widest * hourDigits;
      include('$hours h');
      for (var minute = 1; minute < 60; minute++) {
        include('$hours h $minute min');
      }
    }
    return result;
  }

  /// Required mini window width, rounded up to a device pixel. The window
  /// service applies the original font-only formula as the floor.
  double miniWidth(double envelopeWidth) =>
      ((kMiniFixedAllocation + envelopeWidth) * devicePixelRatio)
          .ceilToDouble() /
      devicePixelRatio;
}

/// Digits needed for the hour figure of [remaining]; 0 when it shows none.
int hourDigitsOf(Duration remaining) {
  final hours = CountdownDisplay.displayHours(remaining);
  return hours == 0 ? 0 : '$hours'.length;
}

/// Largest enlargement of an unscaled countdown [box] (anchored centre-right)
/// that keeps its shadow and shake inside a mini window of [width]×[height]
/// without reaching the controls. Never below 1: base text is not shrunk.
double miniCountdownMaxScale({
  required Size box,
  required double width,
  required double height,
}) {
  const shadow = CountdownDisplay.shadowOutsets;
  // Slot right edge down to the last control's edge, less the leftward shake.
  final leftRoom = width -
      kMiniCountdownTrailingGap -
      (kMiniLeadingInset + 2 * kMiniControlExtent + kMiniControlGap) -
      kMiniShake;
  final horizontal = math.min(
    leftRoom / (box.width + shadow.left),
    (kMiniCountdownTrailingGap - kMiniShake) / shadow.right,
  );
  // Scaling is about the vertical centre; the shadow is heavier below.
  final vertical =
      (height / 2) / (box.height / 2 + math.max(shadow.top, shadow.bottom));
  return math.max(1.0, math.min(horizontal, vertical));
}
