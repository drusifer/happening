import 'package:happening/features/calendar/calendar_event.dart';
import 'package:happening/features/calendar/schedule_snapshot.dart';

final _fixtureAccountEpoch = Object();

ScheduleSnapshot scheduleFixture(List<CalendarEvent> events,
    {DateTime? now,
    bool pending = false,
    bool known = true,
    Object? accountEpoch,
    int revision = 0}) {
  final time = now ?? DateTime(2026, 3, 2, 10);
  final coverage = ScheduleCoverage.forTime(time);
  return ScheduleSnapshot(
    accountEpoch: accountEpoch ?? _fixtureAccountEpoch,
    generation: 0,
    revision: revision,
    coverage: coverage,
    sources: {
      'primary': CalendarSourceSnapshot(
        sourceId: 'primary',
        lastGoodEvents: known ? events : null,
        lastGoodCoverage: known ? coverage : null,
        lastSuccess: known ? time : null,
        pending: pending,
        outcome: known
            ? CalendarRefreshOutcome.success
            : CalendarRefreshOutcome.unknown,
      ),
    },
  );
}
