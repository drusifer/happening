import 'package:flutter/foundation.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/window/strip_state.dart';

/// Immutable desired native reconciliation state merged onto the sole
/// `WindowService` executor lane.
@immutable
class WindowIntent {
  const WindowIntent({
    required this.generation,
    this.stripState = StripState.collapsedShown,
    this.windowMode = WindowMode.reserved,
    this.fontSizePx = kDefaultFontSizePx,
    this.sentToBack = false,
    this.reassertRequested = false,
    this.displayDirty = false,
    this.surfaceId,
  });

  final int generation;
  final StripState stripState;
  final WindowMode windowMode;
  final double fontSizePx;
  final bool sentToBack;
  final bool reassertRequested;
  final bool displayDirty;
  final String? surfaceId;

  static const _unset = Object();

  WindowIntent copyWith({
    int? generation,
    StripState? stripState,
    WindowMode? windowMode,
    double? fontSizePx,
    bool? sentToBack,
    bool? reassertRequested,
    bool? displayDirty,
    Object? surfaceId = _unset,
  }) {
    return WindowIntent(
      generation: generation ?? this.generation,
      stripState: stripState ?? this.stripState,
      windowMode: windowMode ?? this.windowMode,
      fontSizePx: fontSizePx ?? this.fontSizePx,
      sentToBack: sentToBack ?? this.sentToBack,
      reassertRequested: reassertRequested ?? this.reassertRequested,
      displayDirty: displayDirty ?? this.displayDirty,
      surfaceId:
          identical(surfaceId, _unset) ? this.surfaceId : surfaceId as String?,
    );
  }
}
