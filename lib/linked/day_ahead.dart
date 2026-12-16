import 'package:zt_suite_items/zt_suite_items.dart'
    show SuiteEvent, SuiteEvents, SuiteTask;

/// What Clock reads from the other Zero-Trust apps for the day ahead: the
/// first ZT Calendar event of each day (for alarms linked to the
/// calendar) and the morning screen's events, tasks and quests.
///
/// Everything here is plain data and pure functions, so it is tested
/// without a phone or an account. The items come from the account,
/// opened with each app's own key (see `linked_apps.dart`), and are read
/// with the core's readers ([SuiteEvent], [SuiteTask]), which expand a
/// repeating event as ZT Calendar shows it; only what is worked out here
/// goes to the engine.

/// How many days ahead Clock reads (from today). An alarm further ahead
/// than this rings at its own time until the app is opened again.
const dayAheadDays = 14;

String _key(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime _midnight(DateTime d) => DateTime(d.year, d.month, d.day);

/// One timed event on a day: its start and title.
typedef DayEvent = ({DateTime start, String title});

/// Every timed event starting in the [days] days from [today], by day
/// (yyyy-MM-dd), each day's sorted by start. All-day events don't count:
/// nobody is woken for a holiday or a birthday. A changed occurrence of a
/// repeating event takes the place of the series' own.
Map<String, List<DayEvent>> timedEventsByDay(
  Iterable<SuiteEvent> events, {
  required DateTime today,
  int days = dayAheadDays,
  Set<String> hiddenCalendars = const {},
}) {
  final from = _midnight(today);
  final to = DateTime(from.year, from.month, from.day + days);
  final out = <String, List<DayEvent>>{};
  final shown = [
    for (final e in events)
      if (!hiddenCalendars.contains(e.calendarId)) e,
  ];
  for (final o in SuiteEvents.between(shown, from, to)) {
    final e = o.event;
    if (e.allDay) continue;
    // A timed event of a day or longer ("Conference") is not a morning
    // appointment.
    if (e.duration >= const Duration(hours: 20)) continue;
    // Still going from before the first day: it doesn't start on one.
    if (o.start.isBefore(from)) continue;
    (out[_key(o.start)] ??= []).add((start: o.start, title: e.title));
  }
  for (final list in out.values) {
    list.sort((a, b) => a.start.compareTo(b.start));
  }
  return out;
}

/// The plan an alarm linked to ZT Calendar is given: each day's first
/// event that starts at or after [earliest] (minutes after midnight), in
/// minutes after midnight.
Map<String, int> firstEventPlan(
  Map<String, List<DayEvent>> byDay, {
  required int earliest,
}) => {
  for (final MapEntry(:key, :value) in byDay.entries)
    if (value
            .map((e) => e.start.hour * 60 + e.start.minute)
            .where((m) => m >= earliest)
            .firstOrNull
        case final int first)
      key: first,
};

/// An active ZT Quests goal: each one makes a daily quest every day.
class LinkedGoal {
  const LinkedGoal(this.name, this.category);
  final String name;
  final String category;

  static LinkedGoal? fromJson(Map<String, Object?>? j) {
    if (j == null || j['kind'] != 'goal' || j['archived'] == true) return null;
    return LinkedGoal(
      ((j['name'] as String?) ?? '').trim(),
      (j['category'] as String?) ?? 'custom',
    );
  }
}

/// The morning screen's data for the next [days] days, as the engine
/// keeps it (`MorningDay` in the engine). Days with nothing are left out.
/// [goalName] names a goal without a name of its own (by its category).
Map<String, Object?> morningBrief({
  required DateTime today,
  required Map<String, List<DayEvent>> events,
  required List<SuiteTask> tasks,
  required List<LinkedGoal> goals,
  required String Function(LinkedGoal) goalName,
  int days = dayAheadDays,
  int listMax = 4,
}) {
  final first = _midnight(today);
  // Open tasks with a due date; archived and deleted ones don't count.
  final open = [
    for (final t in tasks)
      if (t.isLive && !t.completed && t.due != null) t,
  ]..sort((a, b) => a.due!.compareTo(b.due!));
  final out = <String, Object?>{};
  for (var i = 0; i < days; i++) {
    final day = DateTime(first.year, first.month, first.day + i);
    final key = _key(day);
    final dayEvents = events[key] ?? const <DayEvent>[];
    final due = [
      for (final t in open)
        if (_midnight(t.due!) == day) t,
    ];
    final overdue = [
      for (final t in open)
        if (_midnight(t.due!).isBefore(day)) t,
    ];
    if (dayEvents.isEmpty && due.isEmpty && overdue.isEmpty && goals.isEmpty) {
      continue;
    }
    int minutes(DateTime t) => t.hour * 60 + t.minute;
    out[key] = {
      'events': dayEvents.length,
      if (dayEvents.isNotEmpty) 'first': minutes(dayEvents.first.start),
      'eventList': [
        for (final e in dayEvents.take(listMax))
          {'t': minutes(e.start), 'title': e.title},
      ],
      'tasks': due.length,
      'overdue': overdue.length,
      'taskList': [
        for (final t in [...due, ...overdue].take(listMax)) t.title,
      ],
      'quests': goals.length,
      'questList': [for (final g in goals.take(listMax)) goalName(g)],
    };
  }
  final last = DateTime(first.year, first.month, first.day + days - 1);
  return {'through': _key(last), 'days': out};
}
