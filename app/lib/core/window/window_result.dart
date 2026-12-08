import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:happening/core/settings/settings_service.dart';
import 'package:happening/core/window/strip_state.dart';
import 'package:happening/core/window/window_adapter.dart';

// ── Phase 9: Window Result, Observation & Effect-Key Values ──────────────────
//
// TLDR:
// Overview: Immutable outcome, native geometry observation, presentation
//           evidence, and effect-key value types for WindowService.reconcile.
// Problem:  Setter return values and cached getters previously hid geometry
//           mismatches, surface changes, timeouts, and presentation stalls.
// Solution: Separate command settlement, provenance-tagged geometry readback,
//           and native presentation evidence with <= 1 physical-px tolerance.
// Breaking Changes: No.
//
// ---------------------------------------------------------------------------

/// Overall reconciliation outcome for a `WindowService` operation.
enum WindowOutcome {
  applied,
  uncertain,
  failed,
  timedOut,
  unavailable,
  superseded,
  disposed,
}

/// Native presentation verification state. Never transitions to [observed]
/// from Dart/Flutter `FrameTiming` progress alone.
enum PresentationEvidenceStatus {
  observed,
  unknown,
  degraded,
}

/// Compares actual native bounds against expected logical bounds using a
/// physical-pixel tolerance of at most 1.0 px across DPR scaling.
bool withinPhysicalPixelTolerance({
  required Size expectedSize,
  required Offset expectedOrigin,
  required Size actualSize,
  required Offset actualOrigin,
  required double dpr,
}) {
  final effectiveDpr = dpr > 0 ? dpr : 1.0;
  final maxLogicalDelta = math.max(
    math.max(
      (actualSize.width - expectedSize.width).abs(),
      (actualSize.height - expectedSize.height).abs(),
    ),
    math.max(
      (actualOrigin.dx - expectedOrigin.dx).abs(),
      (actualOrigin.dy - expectedOrigin.dy).abs(),
    ),
  );
  return maxLogicalDelta * effectiveDpr <= 1.0 + 1e-6;
}

/// Native geometry readback snapshot with explicit provenance, surface identity,
/// and generation metadata.
@immutable
class GeometryObservation {
  const GeometryObservation({
    required this.expectedSize,
    required this.expectedOrigin,
    required this.dpr,
    required this.source,
    required this.observedAt,
    required this.generation,
    this.actualSize,
    this.actualPosition,
    this.surfaceId,
    this.expectedSurfaceId,
    this.matched = false,
    this.mismatch = false,
    this.staleSurface = false,
    this.staleGeneration = false,
    this.diagnostic,
  });

  final Size expectedSize;
  final Offset expectedOrigin;
  final Size? actualSize;
  final Offset? actualPosition;
  final double dpr;
  final GeometryObservationSource source;
  final Duration observedAt;
  final int generation;
  final String? surfaceId;
  final String? expectedSurfaceId;
  final bool matched;
  final bool mismatch;
  final bool staleSurface;
  final bool staleGeneration;
  final String? diagnostic;

  bool get isNativeVerified =>
      source == GeometryObservationSource.nativeVerified &&
      matched &&
      !staleSurface &&
      !staleGeneration;
}

/// Native presentation progress evidence kept strictly separate from Dart
/// engine `FrameTiming` counters.
@immutable
class PresentationEvidence {
  const PresentationEvidence({
    this.status = PresentationEvidenceStatus.unknown,
    required this.generation,
    this.surfaceId,
    this.baselineFrameClock,
    this.observedFrameClock,
    this.dartFrameCount,
    this.note,
  });

  final PresentationEvidenceStatus status;
  final int generation;
  final String? surfaceId;
  final int? baselineFrameClock;
  final int? observedFrameClock;
  final int? dartFrameCount;
  final String? note;
}

/// Full immutable reconciliation effect key used to avoid redundant native
/// commands when every effective dimension matches the last cleanly applied
/// run and `force == false`.
@immutable
class WindowEffectKey {
  const WindowEffectKey({
    required this.stripState,
    required this.windowMode,
    required this.fontSizePx,
    required this.displayKey,
    required this.expectedOrigin,
    required this.expectedSize,
    required this.miniWidth,
    required this.sentToBack,
    required this.shadowEnabled,
  });

  final StripState stripState;
  final WindowMode windowMode;
  final double fontSizePx;
  final String displayKey;
  final Offset expectedOrigin;
  final Size expectedSize;
  final double miniWidth;
  final bool sentToBack;
  final bool shadowEnabled;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WindowEffectKey &&
        other.stripState == stripState &&
        other.windowMode == windowMode &&
        other.fontSizePx == fontSizePx &&
        other.displayKey == displayKey &&
        other.expectedOrigin == expectedOrigin &&
        other.expectedSize == expectedSize &&
        other.miniWidth == miniWidth &&
        other.sentToBack == sentToBack &&
        other.shadowEnabled == shadowEnabled;
  }

  @override
  int get hashCode => Object.hash(
        stripState,
        windowMode,
        fontSizePx,
        displayKey,
        expectedOrigin,
        expectedSize,
        miniWidth,
        sentToBack,
        shadowEnabled,
      );
}

/// Explicit typed result produced by `WindowService.reconcile` and tracked via
/// `WindowService.lastResult`.
@immutable
class WindowResult {
  const WindowResult({
    required this.outcome,
    required this.generation,
    required this.commandApplied,
    required this.presentation,
    this.geometry,
    this.hasObservationProbe = false,
    this.deduplicated = false,
    this.failureCategory,
    this.diagnostic,
  });

  final WindowOutcome outcome;
  final int generation;
  final bool commandApplied;
  final GeometryObservation? geometry;
  final PresentationEvidence presentation;
  final bool hasObservationProbe;
  final bool deduplicated;
  final String? failureCategory;
  final String? diagnostic;

  bool get isApplied => outcome == WindowOutcome.applied;

  bool get isFailure =>
      outcome == WindowOutcome.failed ||
      outcome == WindowOutcome.timedOut ||
      outcome == WindowOutcome.unavailable;
}

/// Evaluates a single [NativeWindowObservation] against expected bounds,
/// surface identity, and transition generation.
GeometryObservation evaluateGeometryObservation({
  required NativeWindowObservation observation,
  required Rect expectedBounds,
  required double dpr,
  required Duration observedAt,
  required int generation,
  String? expectedSurfaceId,
}) {
  final expectedSize = expectedBounds.size;
  final expectedOrigin = expectedBounds.topLeft;
  final staleSurface = expectedSurfaceId != null &&
      observation.surfaceId != null &&
      observation.surfaceId != expectedSurfaceId;
  final staleGeneration =
      observation.generation != null && observation.generation != generation;
  final hasBounds = observation.size != null && observation.position != null;
  final withinTolerance = hasBounds &&
      withinPhysicalPixelTolerance(
        expectedSize: expectedSize,
        expectedOrigin: expectedOrigin,
        actualSize: observation.size!,
        actualOrigin: observation.position!,
        dpr: dpr,
      );
  final matched =
      observation.source == GeometryObservationSource.nativeVerified &&
          withinTolerance &&
          !staleSurface &&
          !staleGeneration;
  final mismatch =
      observation.source == GeometryObservationSource.nativeVerified &&
          !withinTolerance &&
          !staleSurface &&
          !staleGeneration;

  return GeometryObservation(
    expectedSize: expectedSize,
    expectedOrigin: expectedOrigin,
    actualSize: observation.size,
    actualPosition: observation.position,
    dpr: dpr,
    source: observation.source,
    observedAt: observedAt,
    generation: generation,
    surfaceId: observation.surfaceId,
    expectedSurfaceId: expectedSurfaceId,
    matched: matched,
    mismatch: mismatch,
    staleSurface: staleSurface,
    staleGeneration: staleGeneration,
    diagnostic: observation.diagnostic,
  );
}

/// Derives native presentation evidence from an observation while ensuring
/// Dart/Flutter `FrameTiming` counts can never produce [PresentationEvidenceStatus.observed].
PresentationEvidence buildPresentationEvidence({
  required NativeWindowObservation? observation,
  required int generation,
  int? baselineFrameClock,
  int? dartFrameCount,
  bool stale = false,
}) {
  if (observation == null || stale) {
    return PresentationEvidence(
      status: PresentationEvidenceStatus.unknown,
      generation: generation,
      surfaceId: observation?.surfaceId,
      baselineFrameClock: baselineFrameClock,
      observedFrameClock: observation?.frameClock,
      dartFrameCount: dartFrameCount,
      note: stale ? 'stale surface or generation' : 'no native probe',
    );
  }
  final clockProgressed = baselineFrameClock != null &&
      observation.frameClock != null &&
      observation.frameClock! > baselineFrameClock;
  final stalled = observation.nativePresentationStalled == true;
  final progressed = !stalled &&
      (observation.nativePresentationProgressed == true || clockProgressed);
  final status = stalled
      ? PresentationEvidenceStatus.degraded
      : progressed
          ? PresentationEvidenceStatus.observed
          : PresentationEvidenceStatus.unknown;
  return PresentationEvidence(
    status: status,
    generation: generation,
    surfaceId: observation.surfaceId,
    baselineFrameClock: baselineFrameClock,
    observedFrameClock: observation.frameClock,
    dartFrameCount: dartFrameCount,
    note: observation.diagnostic,
  );
}
