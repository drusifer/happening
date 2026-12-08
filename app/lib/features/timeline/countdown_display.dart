// Time-until-next-event countdown text.
//
// TLDR:
// Overview: Formats the duration remaining until the next event starts or current event ends.
// Problem: Need a glanceable "T-minus" timer that changes color based on urgency and mode.
// Solution: Displays duration with orange/red warnings or amber for active meetings.
// Breaking Changes: No.
//
// ---------------------------------------------------------------------------

import 'package:flutter/material.dart';

/// Countdown mode for [CountdownDisplay].
enum CountdownMode {
  /// Counting down to the start of the next event.
  untilNext,

  /// Counting down to the end of the current active event.
  untilEnd,
}

/// Shows time remaining until the next calendar event or end of current event.
///
/// Displays as "38 min", "1 h 12 min", or "now" when ≤ 0.
class CountdownDisplay extends StatelessWidget {
  const CountdownDisplay({
    super.key,
    required this.remaining,
    this.mode = CountdownMode.untilNext,
    this.color,
    this.fontSize = 13.0,
    this.backgroundColor,
  });

  final Duration remaining;
  final CountdownMode mode;
  final Color? color;
  final double fontSize;
  final Color? backgroundColor;

  /// Padding around the text, shared with painted-envelope measurement.
  static const padding = EdgeInsets.symmetric(horizontal: 6, vertical: 2);

  /// How far the box shadow paints beyond the padded box (blur 3, offset 1,1).
  static const shadowOutsets = EdgeInsets.fromLTRB(2, 2, 4, 4);

  /// The text metrics used for painting, without the colour.
  static TextStyle textStyle(double fontSize) => TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bgBase = backgroundColor ?? theme.scaffoldBackgroundColor;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bgBase.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 3,
            offset: const Offset(1, 1),
          ),
        ],
      ),
      child: Text(
        format(remaining),
        style: textStyle(fontSize)
            .copyWith(color: color ?? _color(remaining, mode, theme)),
      ),
    );
  }

  /// Whole hours the formatter shows for [d] (it rounds minutes up).
  static int displayHours(Duration d) =>
      d.inSeconds < 60 ? 0 : (d.inSeconds / 60.0).ceil() ~/ 60;

  static String format(Duration d) {
    if (d <= Duration.zero) return 'now';
    if (d.inSeconds < 60) return '${d.inSeconds}s';

    final totalMinutes = (d.inSeconds / 60.0).ceil();
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;

    if (hours > 0) {
      return minutes > 0 ? '$hours h $minutes min' : '$hours h';
    }
    return '$minutes min';
  }

  static Color _color(Duration d, CountdownMode mode, ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    if (mode == CountdownMode.untilEnd) {
      return isDark ? const Color(0xFFFFC107) : Colors.orange[800]!;
    }
    if (d <= Duration.zero) return Colors.redAccent;
    final totalMinutes = (d.inSeconds / 60.0).ceil();
    if (totalMinutes < 5) return isDark ? Colors.orange : Colors.orange[900]!;
    return theme.textTheme.bodyMedium?.color ??
        (isDark ? Colors.white70 : Colors.black87);
  }
}
