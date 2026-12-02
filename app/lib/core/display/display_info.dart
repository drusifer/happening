// Per-display geometry, scale, and user-facing label resolution.
//
// TLDR:
// Overview: Immutable view of one connected display with a labelFor() chain.
// Problem:  OS-reported display names are often empty/generic/duplicate; raw
//           Display.id is not user-meaningful.
// Solution: DisplayInfo carries geometry + scale; labelFor() resolves a
//           unique, human-readable label per F-30 stories (Smith Gate 1
//           Note 2): OS name when non-empty + non-generic + unique; else
//           "Display N — WxH". Primary always carries " — primary".
// Breaking Changes: No.
//
// ---------------------------------------------------------------------------

import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'display_id.dart';

const Set<String> _genericDisplayNames = {
  'Generic PnP Monitor',
  'Unknown Display',
  'Default Monitor',
  'Display',
  'Built-in Display',
  // nativeapi returns the literal "Unknown" when GDK has no monitor model.
  'Unknown',
};

final RegExp _connectorNameRegex = RegExp(
  r'^(eDP|DP|HDMI|VGA|DVI|LVDS|Virtual|Composite|S-Video|TV|DVI-[I|D|A]|XWAYLAND|Meta)(-[A-Z])?[0-9-]*$',
  caseSensitive: false,
);

/// Windows GDI device paths like `\\.\DISPLAY1` (optionally with a `\Monitor0`
/// adapter suffix). These are OS device slots, not friendly monitor names.
final RegExp _gdiDeviceNameRegex = RegExp(
  r'^\\\\[.?]\\DISPLAY',
  caseSensitive: false,
);

/// Whether the OS-reported name is a meaningful, human-readable monitor name
/// rather than an empty/generic/connector/device-path placeholder. Unusable
/// names are also unstable (connectors get renamed across replugs).
bool isUsableOsName(String trimmed) =>
    trimmed.isNotEmpty &&
    !_genericDisplayNames.contains(trimmed) &&
    !_connectorNameRegex.hasMatch(trimmed) &&
    !_gdiDeviceNameRegex.hasMatch(trimmed);

@immutable
class DisplayInfo {
  const DisplayInfo({
    required this.id,
    required this.osName,
    required this.size,
    required this.workAreaOrigin,
    required this.workAreaSize,
    required this.scaleFactor,
    required this.isPrimary,
    this.position,
  });

  final DisplayId id;
  final String? osName;
  final Size size;

  /// Clean top-left of the monitor in the virtual screen (never shrunk by
  /// panels/struts). Null when the source cannot report it.
  final Offset? position;
  final Offset workAreaOrigin;
  final Size workAreaSize;
  final double scaleFactor;
  final bool isPrimary;

  /// A copy whose work area starts at [origin] (same size).
  DisplayInfo withWorkAreaOrigin(Offset origin) => DisplayInfo(
        id: id,
        osName: osName,
        size: size,
        position: position,
        workAreaOrigin: origin,
        workAreaSize: workAreaSize,
        scaleFactor: scaleFactor,
        isPrimary: isPrimary,
      );

  /// Stable monitor origin: [position] when known, else [workAreaOrigin].
  /// Unlike [workAreaOrigin] this does not contain our own strut.
  Offset get monitorOrigin => position ?? workAreaOrigin;

  /// Whether [other] is the same monitor in the same configuration, ignoring
  /// the work area. Our own strut/AppBar shifts the work area, so it must not
  /// count as a display change (that was a feedback loop on Linux).
  bool isSameMonitorAs(DisplayInfo? other) =>
      other != null &&
      other.id == id &&
      other.osName == osName &&
      other.size == size &&
      other.scaleFactor == scaleFactor &&
      other.isPrimary == isPrimary &&
      other.monitorOrigin == monitorOrigin;

  /// Returns a stable, user-facing label for this display, choosing between
  /// the OS-reported name and a numeric fallback.
  ///
  /// Rules (Smith Gate 1 Note 2):
  ///  1. If [osName] is non-empty, not in [_genericDisplayNames], not matching
  ///     [_connectorNameRegex], and unique across [all] → use the OS name.
  ///  2. Otherwise → use "Display N — WxH" where N is the 1-based position of
  ///     this display in [all] sorted by (workAreaOrigin.dx, workAreaOrigin.dy).
  ///  3. The primary display always carries a " — primary" suffix in either
  ///     form.
  String labelFor(List<DisplayInfo> all) {
    final primarySuffix = isPrimary ? ' — primary' : '';

    final trimmed = osName?.trim() ?? '';
    final hasUsableOsName = isUsableOsName(trimmed);

    if (hasUsableOsName) {
      final duplicates =
          all.where((d) => (d.osName?.trim() ?? '') == trimmed).length;
      if (duplicates == 1) {
        return '$trimmed$primarySuffix';
      }
    }

    final sorted = [...all]..sort((a, b) {
        final dx = a.monitorOrigin.dx.compareTo(b.monitorOrigin.dx);
        if (dx != 0) return dx;
        return a.monitorOrigin.dy.compareTo(b.monitorOrigin.dy);
      });

    final fallbackDisplays = sorted.where((d) {
      final dTrimmed = d.osName?.trim() ?? '';
      final dHasUsable = isUsableOsName(dTrimmed);
      if (!dHasUsable) return true;
      final dDuplicates =
          all.where((x) => (x.osName?.trim() ?? '') == dTrimmed).length;
      return dDuplicates > 1;
    }).toList();

    final idx = fallbackDisplays.indexWhere((d) => d == this);
    final indexNumber = idx >= 0 ? idx + 1 : 1;

    final w = size.width.toInt();
    final h = size.height.toInt();
    return 'Display $indexNumber — $w×$h$primarySuffix';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DisplayInfo &&
          other.id == id &&
          other.osName == osName &&
          other.size == size &&
          other.workAreaOrigin == workAreaOrigin &&
          other.workAreaSize == workAreaSize &&
          other.scaleFactor == scaleFactor &&
          other.isPrimary == isPrimary);

  @override
  int get hashCode => Object.hash(
        id,
        osName,
        size,
        workAreaOrigin,
        workAreaSize,
        scaleFactor,
        isPrimary,
      );

  @override
  String toString() => 'DisplayInfo(id=$id, osName=$osName, size=$size, '
      'workArea=($workAreaOrigin, $workAreaSize), '
      'scale=$scaleFactor, primary=$isPrimary)';
}
