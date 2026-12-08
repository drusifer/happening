import 'dart:async';
import 'dart:ui' show FrameTiming;

import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';

/// Low-volume release diagnostics for freezes, including suspend/resume.
/// Observes activity without requesting frames or making native window calls.
class AppDiagnostics with WidgetsBindingObserver {
  static final _log = Logger('AppDiagnostics');
  final _binding = WidgetsBinding.instance;
  final _uptime = Stopwatch();
  Timer? _timer;
  DateTime? _lastHeartbeat;
  DateTime? _lastFrame;
  DateTime? _lastPointer;
  int _frames = 0;
  int _pointerDowns = 0;
  int _metrics = 0;

  void start() {
    if (_timer != null) return;
    _uptime.start();
    _lastHeartbeat = DateTime.now();
    _binding.addObserver(this);
    _binding.addTimingsCallback(_onTimings);
    _binding.pointerRouter.addGlobalRoute(_onPointer);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _heartbeat());
    _log.info('started; heartbeat=30s ${_snapshot()}');
  }

  void dispose() {
    if (_timer == null) return;
    _timer?.cancel();
    _timer = null;
    _binding.removeObserver(this);
    _binding.removeTimingsCallback(_onTimings);
    _binding.pointerRouter.removeGlobalRoute(_onPointer);
    _uptime.stop();
  }

  void _onTimings(List<FrameTiming> timings) {
    _frames += timings.length;
    _lastFrame = DateTime.now();
  }

  void _onPointer(PointerEvent event) {
    _lastPointer = DateTime.now();
    if (event is PointerDownEvent) {
      _pointerDowns++;
      _log.info('pointer-down count=$_pointerDowns ${_snapshot()}');
    }
  }

  String _age(DateTime? time) =>
      time == null ? 'none' : '${DateTime.now().difference(time).inSeconds}s';

  String _snapshot() => 'uptimeMs=${_uptime.elapsedMilliseconds} '
      'lifecycle=${_binding.lifecycleState} '
      'framesEnabled=${_binding.framesEnabled} '
      'scheduled=${_binding.hasScheduledFrame} '
      'phase=${_binding.schedulerPhase} frames=$_frames '
      'lastFrameAge=${_age(_lastFrame)} pointerDowns=$_pointerDowns '
      'lastPointerAge=${_age(_lastPointer)} metrics=$_metrics';

  void _heartbeat() {
    final now = DateTime.now();
    final gap = now.difference(_lastHeartbeat!).inMilliseconds;
    _lastHeartbeat = now;
    _log.info('heartbeat wallGapMs=$gap ${_snapshot()}');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _log.info('lifecycle-change=$state ${_snapshot()}');
  }

  @override
  void didChangeMetrics() {
    _metrics++;
    _log.info('metrics-change ${_snapshot()}');
  }
}
