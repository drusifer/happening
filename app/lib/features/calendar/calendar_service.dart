// Google Calendar API service.
//
// TLDR:
// Overview: Fetches and parses today's events from the Google Calendar API.
// Problem: Need to retrieve data from Google's servers and convert to internal models.
// Solution: Implements GoogleCalendarService using the googleapis package.
// Breaking Changes: No.
//
// ---------------------------------------------------------------------------

import 'package:flutter/material.dart';
import 'package:googleapis/calendar/v3.dart' as gcal;
import 'package:logging/logging.dart';

import 'calendar_event.dart';
import 'schedule_snapshot.dart';
import 'video_link_extractor.dart';

/// Metadata for a single Google Calendar.
class CalendarMeta {
  const CalendarMeta({
    required this.id,
    required this.summary,
    required this.colorHex,
    this.isPrimary = false,
  });

  final String id;
  final String summary;
  final String? colorHex;
  final bool isPrimary;

  Color get color => colorHex != null
      ? Color(int.parse(colorHex!.replaceFirst('#', '0xFF')))
      : Colors.blue;
}

abstract class CalendarService {
  Future<List<CalendarMeta>> fetchCalendarList();
  Future<List<CalendarEvent>> fetchEvents(String calendarId,
      {ScheduleCoverage? coverage});
  Future<List<CalendarEvent>> fetchTodayEvents();
}

class GoogleCalendarService implements CalendarService {
  static final _log = Logger('GoogleCalendarService');
  GoogleCalendarService(this._api);
  final gcal.CalendarApi _api;

  @override
  Future<List<CalendarMeta>> fetchCalendarList() async {
    final list = await _api.calendarList.list();
    return (list.items ?? [])
        .map((e) => CalendarMeta(
              id: e.id ?? '',
              summary: e.summary ?? '(No title)',
              colorHex: e.backgroundColor,
              isPrimary: e.primary == true,
            ))
        .toList();
  }

  @override
  Future<List<CalendarEvent>> fetchTodayEvents() => fetchEvents('primary');

  @override
  Future<List<CalendarEvent>> fetchEvents(String calendarId,
      {ScheduleCoverage? coverage}) async {
    final requested = coverage ?? ScheduleCoverage.forTime(DateTime.now());

    final response = await _api.events.list(
      calendarId,
      timeMin: requested.start,
      timeMax: requested.end,
      singleEvents: true,
      orderBy: 'startTime',
      eventTypes: ['default', 'focusTime', 'outOfOffice'],
    );

    // Fetch calendar metadata to get the name and default color.
    String? calendarName;
    Color? calendarColor;
    try {
      final meta = await _api.calendarList.get(calendarId);
      calendarName = meta.summary;
      if (meta.backgroundColor != null) {
        calendarColor =
            Color(int.parse(meta.backgroundColor!.replaceFirst('#', '0xFF')));
      }
    } catch (_) {}

    final rawItems = response.items ?? const <gcal.Event>[];
    final timedItems = rawItems.where(_isIncludedTimedEvent).toList();
    _log.fine(
      '[CalendarFetch] fetched ${rawItems.length} raw items, '
      '${timedItems.length} timed items',
    );

    return timedItems
        .map((e) => fromApiEvent(
              e,
              calendarId: calendarId,
              calendarName: calendarName ?? 'Calendar',
              calendarColor: calendarColor,
            ))
        .toList();
  }

  static bool _isIncludedTimedEvent(gcal.Event e) {
    final start = e.start?.dateTime?.toLocal();
    if (start == null) return false;
    if (e.eventType == 'outOfOffice') return false;
    final end = e.end?.dateTime?.toLocal();
    if (end != null &&
        end.isAfter(start) &&
        _isLocalMidnight(start) &&
        _isLocalMidnight(end)) {
      return false;
    }
    return true;
  }

  static bool _isLocalMidnight(DateTime t) =>
      t.hour == 0 &&
      t.minute == 0 &&
      t.second == 0 &&
      t.millisecond == 0 &&
      t.microsecond == 0;

  /// Google Calendar event colorId → Flutter Color.
  /// Source: Google Calendar API v3 colors.get — "classic" palette.
  /// https://google-calendar-simple-api.readthedocs.io/en/latest/colors.html
  /// Verified against live API data (Drew 2026-02-28):
  ///   colorId 2=Sage, colorId 10=Basil, colorId 11=Tomato.
  static const _kEventColors = <String, Color>{
    '1': Color(0xFFA4BDFC), // Lavender
    '2': Color(0xFF7AE7BF), // Sage
    '3': Color(0xFFDBADFF), // Grape
    '4': Color(0xFFFF887C), // Flamingo
    '5': Color(0xFFFBD75B), // Banana
    '6': Color(0xFFFFB878), // Tangerine
    '7': Color(0xFF46D6DB), // Peacock
    '8': Color(0xFFE1E1E1), // Graphite
    '9': Color(0xFF5484ED), // Blueberry
    '10': Color(0xFF51B749), // Basil
    '11': Color(0xFFDC2127), // Tomato
  };

  /// Converts a Google Calendar API `Event` to a `CalendarEvent`.
  static CalendarEvent fromApiEvent(
    gcal.Event e, {
    bool isTask = false,
    String calendarId = 'primary',
    String calendarName = 'Primary',
    Color? calendarColor,
  }) {
    // Log raw API payload — copy from debug console to build test fixtures.
    // _log.fine('[CalendarAPI] ${jsonEncode(e.toJson())}');
    // Tasks synced from Google Tasks appear in the primary calendar feed
    // with eventType=="focusTime" rather than from a separate @tasks feed.
    if (e.eventType == 'focusTime') isTask = true;

    final entryPoints = e.conferenceData?.entryPoints
        ?.where((ep) => ep.entryPointType == 'video')
        .map((ep) => ep.uri)
        .whereType<String>()
        .toList();

    final startTime = e.start!.dateTime!.toLocal();
    final endTime = e.end?.dateTime?.toLocal() ?? startTime;

    return CalendarEvent(
      id: e.id ?? '',
      title: (e.summary?.isNotEmpty ?? false) ? e.summary! : '(No title)',
      startTime: startTime,
      endTime: endTime,
      color: _kEventColors[e.colorId] ?? calendarColor ?? Colors.blue, // S4-18
      calendarEventUrl: e.htmlLink,
      videoCallUrl: VideoLinkExtractor.extract(
        hangoutLink: e.hangoutLink,
        conferenceEntryPoints: entryPoints,
        location: e.location,
        description: e.description,
      ),
      isTask: isTask,
      calendarId: calendarId,
      calendarName: calendarName,
      description: e.description,
      isCompleted: e.status == 'completed',
      isFree: e.transparency == 'transparent',
    );
  }
}
