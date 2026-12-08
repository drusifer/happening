// Immutable, account-scoped calendar knowledge and refresh facts.
// Requested coverage describes the query, not provider pagination completeness.

import 'calendar_event.dart';

class ScheduleCoverage {
  const ScheduleCoverage({required this.start, required this.end});

  /// Preserve the existing query: local midnight, then 48 elapsed hours in UTC.
  factory ScheduleCoverage.forTime(DateTime now) {
    final start = DateTime(now.year, now.month, now.day).toUtc();
    return ScheduleCoverage(
        start: start, end: start.add(const Duration(days: 2)));
  }

  final DateTime start;
  final DateTime end;

  bool covers(ScheduleCoverage other) =>
      !start.isAfter(other.start) && !end.isBefore(other.end);

  @override
  bool operator ==(Object other) =>
      other is ScheduleCoverage && start == other.start && end == other.end;

  @override
  int get hashCode => Object.hash(start, end);
}

enum CalendarRefreshOutcome { unknown, success, failed, deadline, unavailable }

class CalendarSourceSnapshot {
  CalendarSourceSnapshot({
    required this.sourceId,
    List<CalendarEvent>? lastGoodEvents,
    this.lastGoodCoverage,
    this.lastSuccess,
    this.latestAttempt = 0,
    this.pending = false,
    this.outcome = CalendarRefreshOutcome.unknown,
  }) : lastGoodEvents = lastGoodEvents == null
            ? null
            : List<CalendarEvent>.unmodifiable(lastGoodEvents);

  final String sourceId;
  final List<CalendarEvent>? lastGoodEvents;
  final ScheduleCoverage? lastGoodCoverage;
  final DateTime? lastSuccess;
  final int latestAttempt;
  final bool pending;
  final CalendarRefreshOutcome outcome;

  bool get hasKnowledge => lastGoodEvents != null;
  bool get failed => switch (outcome) {
        CalendarRefreshOutcome.failed ||
        CalendarRefreshOutcome.deadline ||
        CalendarRefreshOutcome.unavailable =>
          true,
        _ => false,
      };

  bool knowsCoverage(ScheduleCoverage coverage) =>
      hasKnowledge && (lastGoodCoverage?.covers(coverage) ?? false);

  CalendarSourceSnapshot attempting(int attempt) => CalendarSourceSnapshot(
        sourceId: sourceId,
        lastGoodEvents: lastGoodEvents,
        lastGoodCoverage: lastGoodCoverage,
        lastSuccess: lastSuccess,
        latestAttempt: attempt,
        pending: true,
        outcome: outcome,
      );

  CalendarSourceSnapshot settled(CalendarRefreshOutcome result) =>
      CalendarSourceSnapshot(
        sourceId: sourceId,
        lastGoodEvents: lastGoodEvents,
        lastGoodCoverage: lastGoodCoverage,
        lastSuccess: lastSuccess,
        latestAttempt: latestAttempt,
        outcome: result,
      );
}

class ScheduleSnapshot {
  ScheduleSnapshot({
    required this.accountEpoch,
    required this.generation,
    required this.revision,
    required this.coverage,
    required Map<String, CalendarSourceSnapshot> sources,
  })  : sources = Map<String, CalendarSourceSnapshot>.unmodifiable(sources),
        events = List<CalendarEvent>.unmodifiable(_flatten(sources));

  /// An opaque session identity; never an address, token or provider identifier.
  final Object accountEpoch;
  final int generation;
  final int revision;
  final ScheduleCoverage coverage;
  final Map<String, CalendarSourceSnapshot> sources;
  final List<CalendarEvent> events;

  bool get pending => sources.values.any((source) => source.pending);
  bool get hasKnowledge => sources.values.any((source) => source.hasKnowledge);
  bool get hasUnknownCoverage =>
      sources.values.any((source) => !source.knowsCoverage(coverage));
  bool get hasFailure => sources.values.any((source) => source.failed);
  bool get allFailed =>
      sources.isNotEmpty && sources.values.every((source) => source.failed);
  bool get partialFailure => hasFailure && !allFailed;
  bool get allSourcesSuccessful =>
      sources.isNotEmpty &&
      sources.values.every((source) =>
          source.outcome == CalendarRefreshOutcome.success &&
          source.knowsCoverage(coverage));
  bool get successfullyEmpty => allSourcesSuccessful && events.isEmpty;

  static Iterable<CalendarEvent> _flatten(
      Map<String, CalendarSourceSnapshot> sources) sync* {
    final seen = <String>{};
    for (final source in sources.values) {
      for (final event in source.lastGoodEvents ?? const <CalendarEvent>[]) {
        // Preserve primary/selection order and first bare-provider-ID wins.
        if (seen.add(event.id)) yield event;
      }
    }
  }
}
