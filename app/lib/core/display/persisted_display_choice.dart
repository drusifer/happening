// User's persisted display preference as a composite fingerprint.
//
// TLDR:
// Overview: Survives the user's "I always want display X" choice across app
//           restarts even when screen_retriever's raw Display.id changes
//           between sessions.
// Problem:  Display.id stability is platform-dependent; persisting raw IDs
//           breaks every reboot on some hosts.
// Solution: Composite fingerprint (osName + size + position) with a 4-tier
//           match algorithm — exact / strong / geometry / weak — extending
//           the F-30 identity scheme with F-34 (DEC-012): connector names are
//           unstable on Linux, so an equal size can recover a renamed display.
// Breaking Changes: No.
//
// ---------------------------------------------------------------------------

import 'package:flutter/foundation.dart';

import 'display_info.dart';

/// Indicates how strongly a [PersistedDisplayChoice] matched a current
/// [DisplayInfo].
enum PersistedDisplayChoiceMatchStrength {
  /// Same osName, same size, same position. The user's display is back
  /// in the same spot.
  exact,

  /// Same osName, same size, position changed. Likely the user rearranged
  /// their multi-monitor layout but the same physical display is connected.
  strong,

  /// Different osName but the same size, and unique (or unique at the saved
  /// position). Connector names are unstable on Linux (DP-1 becomes DP-3 on
  /// replug), so an equal size is stronger evidence than a name-only match.
  geometry,

  /// Same osName only. May be a different monitor of the same model — the
  /// service logs a warning when this happens.
  weak,
}

class PersistedDisplayChoiceMatch {
  const PersistedDisplayChoiceMatch(this.display, this.strength);
  final DisplayInfo display;
  final PersistedDisplayChoiceMatchStrength strength;
}

@immutable
class PersistedDisplayChoice {
  const PersistedDisplayChoice({
    required this.osName,
    required this.widthLogical,
    required this.heightLogical,
    required this.xOffsetLogical,
    required this.yOffsetLogical,
    this.version = currentVersion,
  });

  /// Current fingerprint format. v2 stores the clean monitor origin; v1 (no
  /// `version` key) stored the work-area origin, whose y includes panels and
  /// our own strut and is therefore untrusted.
  static const int currentVersion = 2;

  /// Constructs a fingerprint from a currently-available display. Use this
  /// when the user picks a display in Settings.
  factory PersistedDisplayChoice.fromDisplay(DisplayInfo d) {
    return PersistedDisplayChoice(
      osName: d.osName ?? '',
      widthLogical: d.size.width,
      heightLogical: d.size.height,
      xOffsetLogical: d.monitorOrigin.dx,
      yOffsetLogical: d.monitorOrigin.dy,
    );
  }

  final String osName;
  final double widthLogical;
  final double heightLogical;
  final double xOffsetLogical;
  final double yOffsetLogical;
  final int version;

  /// Name equality: trimmed; empty, null and the literal `Unknown` (what
  /// nativeapi reports when GDK has no model) are all equal to each other.
  static String _normName(String? n) {
    final t = n?.trim() ?? '';
    return t == 'Unknown' ? '' : t;
  }

  bool _sameSize(DisplayInfo d) =>
      d.size.width == widthLogical && d.size.height == heightLogical;

  /// Position within 2 px. The y axis only counts for v2 fingerprints: a v1 y
  /// was derived from the work area and cannot be trusted.
  bool samePosition(DisplayInfo d) {
    final o = d.monitorOrigin;
    if ((o.dx - xOffsetLogical).abs() > 2) return false;
    return version < currentVersion || (o.dy - yOffsetLogical).abs() <= 2;
  }

  /// Resolves this persisted choice against the currently-available displays.
  ///
  /// Tiers, in order: exact (name+size+position), strong (name+size),
  /// geometry, weak (name only). Geometry applies only when BOTH the saved and
  /// the candidate name are unstable (connector/generic/empty/device path):
  /// real model names stay strict. With no weak candidate, exactly one
  /// same-size display (or exactly one at the saved position) matches; with a
  /// weak candidate present, only a position-corroborated unique one beats it.
  /// Ambiguity never picks the first candidate; it falls through, so the
  /// caller ends in fallback rather than guessing.
  PersistedDisplayChoiceMatch? matchIn(List<DisplayInfo> available) {
    final name = _normName(osName);
    final savedNameUnstable = !isUsableOsName(name);
    DisplayInfo? exact;
    DisplayInfo? strong;
    DisplayInfo? weak;
    final geometry = <DisplayInfo>[];

    for (final d in available) {
      final sameName = _normName(d.osName) == name;
      final sameSize = _sameSize(d);
      if (sameName) {
        weak ??= d;
        if (sameSize) {
          strong ??= d;
          if (samePosition(d)) {
            exact = d;
            break;
          }
        }
      } else if (sameSize &&
          savedNameUnstable &&
          !isUsableOsName(_normName(d.osName))) {
        // Only unstable names (connector/generic/empty/device path) can have
        // been renamed by the OS; a real model name is trusted as-is.
        geometry.add(d);
      }
    }

    if (exact != null) {
      return PersistedDisplayChoiceMatch(
        exact,
        PersistedDisplayChoiceMatchStrength.exact,
      );
    }
    if (strong != null) {
      return PersistedDisplayChoiceMatch(
        strong,
        PersistedDisplayChoiceMatchStrength.strong,
      );
    }
    // A same-name (weak) candidate is real evidence the display only changed
    // size, so a same-size stranger must be corroborated by position to beat
    // it. Without a weak candidate, a lone same-size display is accepted.
    final geo =
        weak != null ? _uniqueAtPosition(geometry) : _uniqueGeometry(geometry);
    if (geo != null) {
      return PersistedDisplayChoiceMatch(
        geo,
        PersistedDisplayChoiceMatchStrength.geometry,
      );
    }
    if (weak != null) {
      return PersistedDisplayChoiceMatch(
        weak,
        PersistedDisplayChoiceMatchStrength.weak,
      );
    }
    return null;
  }

  DisplayInfo? _uniqueGeometry(List<DisplayInfo> candidates) {
    if (candidates.length == 1) return candidates.single;
    return _uniqueAtPosition(candidates);
  }

  DisplayInfo? _uniqueAtPosition(List<DisplayInfo> candidates) {
    final atPosition = candidates.where(samePosition).toList();
    return atPosition.length == 1 ? atPosition.single : null;
  }

  Map<String, dynamic> toJson() => {
        'osName': osName,
        'widthLogical': widthLogical,
        'heightLogical': heightLogical,
        'xOffsetLogical': xOffsetLogical,
        'yOffsetLogical': yOffsetLogical,
        'version': version,
      };

  factory PersistedDisplayChoice.fromJson(Map<String, dynamic> json) {
    return PersistedDisplayChoice(
      osName: json['osName'] as String? ?? '',
      widthLogical: (json['widthLogical'] as num? ?? 0).toDouble(),
      heightLogical: (json['heightLogical'] as num? ?? 0).toDouble(),
      xOffsetLogical: (json['xOffsetLogical'] as num? ?? 0).toDouble(),
      yOffsetLogical: (json['yOffsetLogical'] as num? ?? 0).toDouble(),
      // A missing version is a legacy v1 fingerprint.
      version: (json['version'] as num? ?? 1).toInt(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PersistedDisplayChoice &&
          other.osName == osName &&
          other.widthLogical == widthLogical &&
          other.heightLogical == heightLogical &&
          other.xOffsetLogical == xOffsetLogical &&
          other.yOffsetLogical == yOffsetLogical &&
          other.version == version);

  @override
  int get hashCode => Object.hash(
        osName,
        widthLogical,
        heightLogical,
        xOffsetLogical,
        yOffsetLogical,
        version,
      );

  @override
  String toString() =>
      'PersistedDisplayChoice(osName=$osName, size=${widthLogical}x$heightLogical, '
      'offset=($xOffsetLogical,$yOffsetLogical), v$version)';
}
