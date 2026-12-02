// Active display selection and hot-plug state machine.
//
// TLDR:
// Overview: ChangeNotifier that owns "which display the strip should be on
//           right now" — resolves the user's persisted choice against the
//           currently-connected displays, and tracks fallback/auto-return.
// Problem:  WindowService directly calls screen_retriever.getPrimaryDisplay,
//           with no way for the user to pick a non-primary display and no
//           recovery when a chosen display disconnects.
// Solution: DisplayService listens to screen_retriever events (debounced
//           250ms) and exposes activeDisplay, isInFallback, availableDisplays
//           to WindowService and SettingsPanel.
// Breaking Changes: No.
//
// ---------------------------------------------------------------------------

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'display_id.dart';
import 'display_info.dart';
import 'persisted_display_choice.dart';

/// Reads current displays from the host platform. In production this is backed
/// by screen_retriever; tests inject a fake.
abstract class DisplayProbe {
  Future<List<DisplayInfo>> getAll();
}

/// Subscribes to host-level display change events. The callback fires when any
/// display is added, removed, or has its metrics changed. Multiple events
/// within a debounce window are coalesced into a single callback.
abstract class DisplayEvents {
  /// Returns a function to cancel the subscription.
  void Function() subscribe(void Function() onChange);
}

/// Resolves a persisted user choice against the current set of displays.
abstract class DisplayChoiceResolver {
  /// True iff the user has expressed a preference. A `NullChoiceResolver`
  /// (no preference) returns false; a fingerprint resolver constructed with
  /// a null/empty choice also returns false. Used by [DisplayService] to
  /// decide whether an unresolved choice means "in fallback" (preference
  /// exists but display gone) versus "no preference, just primary."
  bool get hasPreference;

  DisplayInfo? resolve(List<DisplayInfo> available);
}

class _NullChoiceResolver implements DisplayChoiceResolver {
  const _NullChoiceResolver();

  @override
  bool get hasPreference => false;

  @override
  DisplayInfo? resolve(List<DisplayInfo> available) => null;
}

class DisplayService extends ChangeNotifier {
  DisplayService({
    required DisplayProbe probe,
    required DisplayEvents events,
    PersistedDisplayChoice? initialChoice,
    DisplayChoiceResolver? choiceResolver,
    Duration debounce = const Duration(milliseconds: 250),
    Future<void> Function(Duration) sleep = _realSleep,
    this.onWeakMatch,
    this.onChoiceHealed,
  })  : _probe = probe,
        _events = events,
        _choiceResolver = choiceResolver ??
            (initialChoice != null
                ? FingerprintChoiceResolver(initialChoice,
                    onWeakMatch: onWeakMatch, onHealed: onChoiceHealed)
                : const _NullChoiceResolver()),
        _debounce = debounce,
        _sleep = sleep;

  final DisplayProbe _probe;
  final DisplayEvents _events;
  DisplayChoiceResolver _choiceResolver;
  final Duration _debounce;
  final Future<void> Function(Duration) _sleep;
  final void Function(PersistedDisplayChoice choice, DisplayInfo display)?
      onWeakMatch;

  /// Called when a persisted choice matched by geometry/strong/legacy-exact
  /// and a fresher fingerprint of the matched display should be saved. The
  /// owner persists it (e.g. into settings).
  final void Function(PersistedDisplayChoice healed)? onChoiceHealed;

  void Function()? _cancelSubscription;
  bool _initialized = false;
  bool _disposed = false;
  bool _refreshPending = false;
  bool _refreshInProgress = false;

  List<DisplayInfo> _available = const [];
  DisplayInfo? _active;
  DisplayInfo? _persistedChoiceMatch;
  bool _isInFallback = false;
  bool _wasJustAutoReturned = false;

  /// Currently-connected displays (sorted by labelFor's stable order convention).
  List<DisplayInfo> get availableDisplays => List.unmodifiable(_available);

  /// The display the strip should be rendered on right now. Either the
  /// user's persisted choice (when connected) or the primary fallback.
  DisplayInfo? get activeDisplay => _active;

  /// True iff the user has a persisted choice but it is not currently
  /// available — i.e., the strip is showing on primary as a fallback.
  bool get isInFallback => _isInFallback;

  /// True for the brief window after auto-return completes (consumed by the
  /// fallback-indicator widget to drive the fade+slide animation).
  bool get wasJustAutoReturned => _wasJustAutoReturned;

  /// Resolves to the persisted choice's currently-available DisplayInfo, or
  /// null if not connected.
  DisplayInfo? get persistedChoiceMatch => _persistedChoiceMatch;

  /// Replaces the choice resolver and triggers a refresh. Used when
  /// AppSettings.chosenDisplay changes (user picked a different display).
  Future<void> setChoiceResolver(DisplayChoiceResolver resolver) async {
    _choiceResolver = resolver;
    await _refresh();
  }

  /// Sets a new persisted display choice and triggers a refresh, using the
  /// registered [onWeakMatch] callback.
  Future<void> setPersistedChoice(PersistedDisplayChoice? choice) async {
    await setChoiceResolver(
      FingerprintChoiceResolver(choice,
          onWeakMatch: onWeakMatch, onHealed: onChoiceHealed),
    );
  }

  /// Loads the initial set of displays and subscribes to change events.
  /// Idempotent — safe to call once at app start.
  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _initialized = true;
    _cancelSubscription = _events.subscribe(_onEvent);
    await _refresh();
  }

  /// Asks for a (debounced, coalesced) re-read of the host displays. For
  /// platforms whose [DisplayEvents] never fire (Linux nativeapi has no display
  /// events), callers drive refreshes themselves from other signals such as
  /// `didChangeMetrics` and a safety poll.
  void requestRefresh() => _onEvent();

  /// Re-reads the host displays right now (no debounce) and returns the active
  /// display from that read. For callers that need a fresh work area rather
  /// than the cached one.
  Future<DisplayInfo?> refreshNow() async {
    await _refresh();
    return _active;
  }

  void _onEvent() {
    if (_disposed) return;
    _refreshPending = true;
    if (_refreshInProgress) return;
    unawaited(_debouncedRefresh());
  }

  Future<void> _debouncedRefresh() async {
    _refreshInProgress = true;
    try {
      while (_refreshPending) {
        _refreshPending = false;
        await _sleep(_debounce);
        if (_disposed) return;
        await _refresh();
      }
    } finally {
      _refreshInProgress = false;
    }
  }

  Future<void> _refresh() async {
    if (_disposed) return;

    final next = await _probe.getAll();
    if (_disposed) return;

    final nextMatch = _choiceResolver.resolve(next);
    final nextActive = nextMatch ??
        (next.isEmpty
            ? null
            : next.firstWhere(
                (d) => d.isPrimary,
                orElse: () => next.first,
              ));
    final nextInFallback = nextMatch == null && _hasPersistedPreference();

    final autoReturned = _isInFallback && !nextInFallback && nextMatch != null;

    // Identity, not equality: our own strut/AppBar shifts the work area, and
    // that must never read as a display change (it fed back into itself).
    final changed = !_sameMonitors(next, _available) ||
        !_sameMonitor(_active, nextActive) ||
        _isInFallback != nextInFallback ||
        !_sameMonitor(_persistedChoiceMatch, nextMatch);

    _available = next;
    _active = nextActive;
    _persistedChoiceMatch = nextMatch;
    _isInFallback = nextInFallback;
    _wasJustAutoReturned = autoReturned;

    if (changed) {
      notifyListeners();
    }
    if (autoReturned) {
      _wasJustAutoReturned = false;
    }
  }

  bool _hasPersistedPreference() => _choiceResolver.hasPreference;

  bool _sameMonitor(DisplayInfo? a, DisplayInfo? b) =>
      a == null ? b == null : a.isSameMonitorAs(b);

  bool _sameMonitors(List<DisplayInfo> a, List<DisplayInfo> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!a[i].isSameMonitorAs(b[i])) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelSubscription?.call();
    _cancelSubscription = null;
    super.dispose();
  }
}

/// Matches a single persisted [DisplayId] by equality. Useful for tests and
/// as a simple in-session fallback. Real persistence across reboots uses
/// [FingerprintChoiceResolver].
class DisplayIdChoiceResolver implements DisplayChoiceResolver {
  const DisplayIdChoiceResolver(this.chosenId);
  final DisplayId chosenId;

  @override
  bool get hasPreference => true;

  @override
  DisplayInfo? resolve(List<DisplayInfo> available) {
    for (final d in available) {
      if (d.id == chosenId) return d;
    }
    return null;
  }
}

/// Resolves a [PersistedDisplayChoice] against the available displays using
/// the 4-tier match algorithm (exact → strong → geometry → weak). Used in
/// production to recover the user's persisted choice across app restarts where
/// the raw `Display.id` and connector name may not be stable.
///
/// Emits a warning to [onWeakMatch] when the fingerprint matches by name
/// only (different size) — useful for UI telemetry that wants to inform the
/// user "we picked your monitor but couldn't be sure."
///
/// Self-heals: on a position-corroborated geometry, strong, or legacy (v1)
/// exact match it builds a
/// fresh fingerprint of the matched display, adopts it, and reports it via
/// [onHealed] so the owner can persist it. The next resolve is then an exact
/// v2 match, so there is no write loop. A weak match never heals.
class FingerprintChoiceResolver implements DisplayChoiceResolver {
  FingerprintChoiceResolver(
    PersistedDisplayChoice? choice, {
    this.onWeakMatch,
    this.onHealed,
  }) : _choice = choice;

  PersistedDisplayChoice? _choice;
  PersistedDisplayChoice? get choice => _choice;

  final void Function(PersistedDisplayChoice choice, DisplayInfo display)?
      onWeakMatch;
  final void Function(PersistedDisplayChoice healed)? onHealed;

  @override
  bool get hasPreference => _choice != null;

  @override
  DisplayInfo? resolve(List<DisplayInfo> available) {
    final c = _choice;
    if (c == null) return null;
    final match = c.matchIn(available);
    if (match == null) return null;
    switch (match.strength) {
      case PersistedDisplayChoiceMatchStrength.weak:
        onWeakMatch?.call(c, match.display);
      case PersistedDisplayChoiceMatchStrength.geometry:
        // An uncorroborated geometry match still places the strip, but a
        // different same-size monitor must not overwrite the saved choice.
        if (c.samePosition(match.display)) _heal(match.display);
      case PersistedDisplayChoiceMatchStrength.strong:
        _heal(match.display);
      case PersistedDisplayChoiceMatchStrength.exact:
        if (c.version < PersistedDisplayChoice.currentVersion) {
          _heal(match.display);
        }
    }
    return match.display;
  }

  void _heal(DisplayInfo display) {
    final fresh = PersistedDisplayChoice.fromDisplay(display);
    if (fresh == _choice) return;
    _choice = fresh;
    onHealed?.call(fresh);
  }
}

Future<void> _realSleep(Duration d) => Future<void>.delayed(d);
