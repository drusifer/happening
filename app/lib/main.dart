// App entry point.
//
// TLDR:
// Overview: Bootstraps the Flutter application.
// Problem: Need a clean entry point to initialize services and launch the UI.
// Solution: Initializes WindowService and runs HappeningApp.
// Breaking Changes: No.
//
// ---------------------------------------------------------------------------

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:happening/app.dart';
import 'package:happening/core/app_metadata.dart';
import 'package:happening/core/display/display_service.dart';
import 'package:happening/core/display/screen_retriever_adapter.dart';
import 'package:happening/core/logging/app_diagnostics.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/window/linux_window_service.dart';
import 'package:happening/core/window/macos_window_service.dart';
import 'package:happening/core/window/window_adapter.dart';
import 'package:happening/core/window/window_service.dart';
import 'package:happening/core/window/windows_window_service.dart';
import 'package:logging/logging.dart';
import 'package:screen_retriever/screen_retriever.dart';

final _log = Logger('main');

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 1. Initialize Logger.
  final home = Platform.environment['HOME'] ?? '';
  final dir = Directory('$home/.config/happening');
  _setupLogging(dir);
  AppDiagnostics().start();
  final previousFlutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    _log.severe('Flutter error', details.exception, details.stack);
    previousFlutterError?.call(details);
  };
  final dispatcher = WidgetsBinding.instance.platformDispatcher;
  final previousPlatformError = dispatcher.onError;
  dispatcher.onError = (error, stack) {
    _log.severe('Uncaught platform error', error, stack);
    return previousPlatformError?.call(error, stack) ?? false;
  };
  _log.fine('Main entry point: WidgetsFlutterBinding initialized.');

  // 2. Load settings once at the root to determine initial UI state/size.
  final settingsSvc = SettingsService(directory: dir);
  await settingsSvc.load();
  _log.fine('Settings loaded.');

  // 3. Initialize DisplayService (resolves which display the strip lives on).
  final displayManager = DisplayManager.instance;
  final displayService = DisplayService(
    probe: ScreenRetrieverDisplayProbe(displayManager),
    events: ScreenRetrieverDisplayEvents(displayManager),
    initialChoice: settingsSvc.current.chosenDisplay,
    onWeakMatch: (choice, display) {
      _log.warning(
          'DisplayService: weak fingerprint match — persisted=${choice.osName} '
          'matched ${display.id} (${display.osName}). User can re-pick in Settings.');
    },
    // Connector names drift on Linux (DP-1 -> DP-3); when the choice was
    // recovered by geometry, persist the fresh fingerprint (F-34, DEC-012).
    onChoiceHealed: (healed) {
      _log.info('DisplayService: healed persisted display choice -> $healed');
      unawaited(settingsSvc
          .update(settingsSvc.current.copyWith(chosenDisplay: healed)));
    },
  );
  await displayService.initialize();
  _log.fine(
      'DisplayService initialized: active=${displayService.activeDisplay}');

  // 4. Initialize window management.
  final windowAdapter = NativeWindowAdapter();
  final WindowService windowService;
  if (Platform.isMacOS) {
    windowService = MacOSWindowService(
      windowManager: windowAdapter,
      displayService: displayService,
    );
  } else if (Platform.isWindows) {
    windowService = WindowsWindowService(
      windowManager: windowAdapter,
      displayService: displayService,
    );
  } else {
    windowService = LinuxWindowService(
      windowManager: windowAdapter,
      displayService: displayService,
    );
  }
  _log.info('WindowService.initialize() start');
  await windowService.initialize(
    initialFontSizePx: settingsSvc.current.fontSizePx,
    initialWindowMode: settingsSvc.current.effectiveWindowMode,
  );
  _log.info('WindowService.initialize() done — calling runApp()');

  // 5. Launch app with pre-loaded settings and window service.
  runApp(HappeningApp(
    settingsService: settingsSvc,
    windowService: windowService,
    displayService: displayService,
  ));
  _log.info('runApp() returned');
}

void _setupLogging(Directory dir) {
  Logger.root.level = kDebugMode ? Level.FINE : Level.INFO;

  File? logFile;
  if (!dir.existsSync()) dir.createSync(recursive: true);
  logFile = File('${dir.path}/debug.log');

  Logger.root.onRecord.listen((r) {
    final tag = r.level >= Level.SEVERE
        ? 'ERR'
        : r.level >= Level.WARNING
            ? 'WRN'
            : r.level >= Level.INFO
                ? 'INF'
                : 'DBG';
    final line = '[${r.time.toIso8601String()}] [$tag] [${r.loggerName}] '
        '${r.message}'
        '${r.error == null ? '' : '\n${r.error}'}'
        '${r.stackTrace == null ? '' : '\n${r.stackTrace}'}';
    debugPrint(line);
    if (kDebugMode || r.level >= Level.INFO) {
      logFile?.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    }
  });
  _log.info('--- APP STARTUP version=$appVersion pid=$pid '
      'release=$kReleaseMode ---');
}
