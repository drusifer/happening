// Root application widget and auth coordinator.
//
// TLDR:
// Overview: Manages high-level app state (Auth, Calendar) and root UI switching.
// Problem: Root widget was handling too many responsibilities (OAuth, file IO, polling).
// Solution: Refactored to delegate to AuthService and CalendarController.
// Breaking Changes: No.
//
// ---------------------------------------------------------------------------

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:googleapis/calendar/v3.dart' as gcal;
import 'package:googleapis_auth/auth_io.dart';
import 'package:logging/logging.dart';

import 'core/display/display_service.dart';
import 'core/settings/settings_service.dart';
import 'core/time/clock_service.dart';
import 'core/window/window_service.dart';
import 'features/auth/auth_service.dart';
import 'features/auth/token_store.dart';
import 'features/calendar/calendar_controller.dart';
import 'features/calendar/calendar_fetch_budget.dart';
import 'features/calendar/calendar_service.dart';
import 'features/calendar/schedule_snapshot.dart';
import 'features/timeline/timeline_strip.dart';

// ---------------------------------------------------------------------------
// Auth state
// ---------------------------------------------------------------------------

enum _AuthState { loading, unauthenticated, authenticated, fatalError }

const _kGoogleClientId =
    '732125393297-j5m383u2fdek7j24olmn2vnmjmf49cqn.apps.googleusercontent.com';
const _scopes = ['https://www.googleapis.com/auth/calendar.readonly'];

// ---------------------------------------------------------------------------
// Root app widget
// ---------------------------------------------------------------------------

class HappeningApp extends StatefulWidget {
  const HappeningApp({
    super.key,
    required this.settingsService,
    required this.windowService,
    required this.displayService,
    @visibleForTesting this.authServiceOverride,
    @visibleForTesting this.calendarControllerOverride,
    @visibleForTesting this.clockServiceOverride,
    @visibleForTesting this.enableAnimations = true,
  });

  final SettingsService settingsService;
  final WindowService windowService;
  final DisplayService displayService;

  /// Injected auth service, used only in tests.
  final AuthService? authServiceOverride;

  /// Injected calendar controller, used only in tests (avoids real API calls).
  final CalendarController? calendarControllerOverride;

  /// Injected clock service, used only in tests (avoids real periodic timers).
  final ClockService? clockServiceOverride;

  /// Disable repeating animations so tests can pumpAndSettle.
  final bool enableAnimations;

  @override
  State<HappeningApp> createState() => _HappeningAppState();
}

class _HappeningAppState extends State<HappeningApp> {
  static final _log = Logger('_HappeningAppState');
  late final ClockService _clock;
  late final AuthService _auth;
  CalendarController? _calendar;
  final _calendarFetchBudget = CalendarFetchBudget();
  Object _accountEpoch = Object();

  _AuthState _authState = _AuthState.loading;
  String? _fatalErrorMessage;
  bool _isSigningIn = false;

  // ── Lifecycle ────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _clock = widget.clockServiceOverride ?? ClockService();
    unawaited(_initServices());
  }

  @override
  void dispose() {
    _accountEpoch = Object();
    _calendar?.dispose();
    super.dispose();
  }

  // ── Initialization ───────────────────────────────────────────────────────

  Future<void> _initServices() async {
    final epoch = _accountEpoch;
    _log.fine('HappeningApp._initServices starting...');
    try {
      if (widget.authServiceOverride != null) {
        _auth = widget.authServiceOverride!;
      } else {
        final tokenStore = FlutterSecureTokenStore();
        if (!await _verifySecureStorage(tokenStore)) return;
        if (!mounted || !identical(epoch, _accountEpoch)) return;
        _log.fine('Secure storage verified.');
        _auth = GoogleAuthService(
          clientId: ClientId(_kGoogleClientId, ''),
          scopes: _scopes,
          tokenStore: tokenStore,
        );
      }

      _log.fine('AuthService initialized. Attempting restore...');
      if (await _auth.tryRestore()) {
        if (!mounted || !identical(epoch, _accountEpoch)) return;
        _log.fine('Auth restored successfully.');
        await _startCalendar();
      } else {
        _log.fine('Auth restore failed. Moving to unauthenticated state.');
        if (mounted && identical(epoch, _accountEpoch)) {
          setState(() => _authState = _AuthState.unauthenticated);
        }
      }
    } catch (e) {
      _log.fine('Service initialization FAILED: $e');
      if (mounted && identical(epoch, _accountEpoch)) {
        setState(() => _authState = _AuthState.unauthenticated);
      }
    }
  }

  Future<bool> _verifySecureStorage(FlutterSecureTokenStore tokenStore) async {
    try {
      await tokenStore.write(key: '_health', value: '1');
      await tokenStore.delete(key: '_health');
      return true;
    } catch (e) {
      _log.severe('Secure storage unavailable: $e');
      if (mounted) {
        setState(() {
          _fatalErrorMessage = 'Secure storage is unavailable.\n'
              'On Linux, ensure the GNOME keyring or Secret Service is running.\n\n'
              'Error: $e';
          _log.severe(_fatalErrorMessage);
          _authState = _AuthState.fatalError;
        });
      }
      return false;
    }
  }

  // ── Actions ──────────────────────────────────────────────────────────────

  Future<void> _signIn() async {
    final epoch = _accountEpoch;
    if (mounted) setState(() => _isSigningIn = true);
    try {
      if (await _auth.signIn()) {
        if (!mounted || !identical(epoch, _accountEpoch)) return;
        await _startCalendar();
      }
    } catch (e) {
      _log.fine('Sign-in error: $e');
    } finally {
      if (mounted && identical(epoch, _accountEpoch)) {
        setState(() => _isSigningIn = false);
      }
    }
  }

  void _cancelSignIn() {
    _auth.cancelSignIn();
    // _isSigningIn is cleared in _signIn()'s finally block once server.first throws.
  }

  Future<void> _startCalendar() async {
    if (!mounted) return;
    _log.fine('HappeningApp._startCalendar called.');
    if (widget.calendarControllerOverride == null) {
      _calendar?.dispose();
      _calendar = CalendarController(
        GoogleCalendarService(gcal.CalendarApi(_auth.client!)),
        settingsService: widget.settingsService,
        fetchBudget: _calendarFetchBudget,
        accountEpoch: _accountEpoch,
      );
    } else {
      _calendar = widget.calendarControllerOverride;
    }
    unawaited(_calendar!.start());
    _log.fine('CalendarController started.');

    if (mounted) {
      setState(() {
        _authState = _AuthState.authenticated;
        _log.fine('AuthState changed to: authenticated');
      });
    }
  }

  Future<void> _signOut() async {
    // Retire publication and the visible account before transport cleanup awaits.
    _accountEpoch = Object();
    _calendar?.dispose();
    _calendar = null;
    if (mounted) {
      setState(() {
        _authState = _AuthState.unauthenticated;
        _isSigningIn = false;
      });
    }
    // Clear persisted calendar selections so they don't bleed into the next account.
    final s = widget.settingsService.current;
    widget.settingsService
        .update(s.copyWith(selectedCalendarIds: const <String>[]));
    await _auth.signOut();
  }

  // ── Build ────────────────────────────────────────────────────────────────

  ThemeData _resolveTheme(AppSettings settings) {
    final brightness = switch (settings.theme) {
      AppTheme.dark => Brightness.dark,
      AppTheme.light => Brightness.light,
      AppTheme.astronomical => Brightness.dark,
      AppTheme.system =>
        WidgetsBinding.instance.platformDispatcher.platformBrightness,
    };

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorSchemeSeed: Colors.blue,
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: Colors.transparent,
      cardColor: Colors.transparent,
      dialogTheme: const DialogThemeData(backgroundColor: Colors.transparent),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AppSettings>(
      stream: widget.settingsService.settings,
      initialData: widget.settingsService.current,
      builder: (context, settingsSnapshot) {
        final settings = settingsSnapshot.data!;
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: _resolveTheme(settings),
          builder: (context, child) => Material(
            type: MaterialType.transparency,
            child: child,
          ),
          home: Scaffold(
            backgroundColor: Colors.transparent,
            body: switch (_authState) {
              _AuthState.loading => SizedBox(
                  width: double.infinity,
                  height: settings.fontSizePx + 20,
                ),
              _AuthState.fatalError => _FatalErrorScreen(
                  message: _fatalErrorMessage ?? 'Secure storage unavailable.',
                  fontSize: settings.fontSizePx,
                ),
              _AuthState.unauthenticated => TimelineStrip(
                  clockService: _clock,
                  settingsService: widget.settingsService,
                  windowService: widget.windowService,
                  displayService: widget.displayService,
                  onSignOut: _signOut,
                  onSignIn: _isSigningIn ? null : _signIn,
                  onCancelSignIn: _isSigningIn ? _cancelSignIn : null,
                  enableAnimations: widget.enableAnimations,
                ),
              _AuthState.authenticated => StreamBuilder<ScheduleSnapshot>(
                  key: ValueKey(_calendar!.accountEpoch),
                  stream: _calendar!.snapshots,
                  initialData: _calendar!.snapshot,
                  builder: (context, eventSnapshot) {
                    // [DBG] Trace StreamBuilder state to diagnose stuck-Fetching.
                    _log.fine(
                        'app StreamBuilder: state=${eventSnapshot.connectionState} '
                        'hasData=${eventSnapshot.hasData} '
                        'revision=${eventSnapshot.data?.revision} '
                        'dataLen=${eventSnapshot.data?.events.length}');
                    return TimelineStrip(
                      snapshot: eventSnapshot.data!,
                      clockService: _clock,
                      calendarController: _calendar!,
                      settingsService: widget.settingsService,
                      windowService: widget.windowService,
                      displayService: widget.displayService,
                      onSignOut: _signOut,
                      enableAnimations: widget.enableAnimations,
                    );
                  },
                ),
            },
          ),
        );
      },
    );
  }
}

class _FatalErrorScreen extends StatelessWidget {
  const _FatalErrorScreen({required this.message, required this.fontSize});
  final String message;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF1A1A2E),
      padding: const EdgeInsets.all(16),
      child: Text(
        message,
        style: TextStyle(color: Colors.red, fontSize: fontSize * 0.8),
      ),
    );
  }
}
