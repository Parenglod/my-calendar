import 'package:timezone/timezone.dart' as tz;

import 'models.dart';

class PlannedNotification {
  const PlannedNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.at,
    required this.day,
    this.summary = false,
  });
  final int id;
  final String title;
  final String body;
  final tz.TZDateTime at;
  final DateTime day;
  final bool summary;
}

String summaryText(List<CalendarEntry> entries, {required bool tomorrow}) {
  if (entries.isEmpty) {
    return tomorrow ? 'На завтра планов нет' : 'На сегодня планов нет';
  }
  final sections = <String>[];
  var totalLines = 0;
  var truncated = false;
  for (final category in EntryCategory.values) {
    final group = entries.where((entry) => entry.category == category).toList()
      ..sort((a, b) => (a.startMinute ?? -1).compareTo(b.startMinute ?? -1));
    if (group.isEmpty) continue;
    final lines = group.map((entry) {
      final status = entry.completed ? '✅ ' : '';
      final important = entry.important ? '🔥 ' : '';
      final time = entry.timeType == EntryTime.allDay
          ? ''
          : '${entry.timeLabel} · ';
      const maxBodyLength = 3000;
      final line = '• $status$important$time${entry.title}'.replaceAll(
        '\n',
        ' ',
      );
      final reserve = 1000 + EntryCategory.values.length * 32;
      if (totalLines + line.length > maxBodyLength - reserve) {
        truncated = true;
        return null;
      }
      totalLines += line.length + 1;
      return line;
    });
    final included = lines.whereType<String>().toList();
    if (included.isNotEmpty) {
      sections.add('${category.heading}:\n${included.join('\n')}');
    }
  }
  if (sections.isEmpty) return 'На сегодня есть записи.';
  if (truncated) sections.add('… Остальные записи не показаны.');
  return sections.join('\n\n');
}

tz.TZDateTime localMoment(tz.Location zone, DateTime day, int minute) =>
    tz.TZDateTime(
      zone,
      day.year,
      day.month,
      day.day,
      minute ~/ 60,
      minute % 60,
    );

List<PlannedNotification> buildNotificationPlan({
  required List<CalendarEntry> entries,
  required AppSettings settings,
  required tz.Location zone,
  required tz.TZDateTime now,
  int summaryDays = 30,
}) {
  final plan = <PlannedNotification>[];
  final byDay = <String, List<CalendarEntry>>{};
  for (final entry in entries) {
    byDay.putIfAbsent(dateKey(entry.day), () => []).add(entry);
    if (entry.completed) continue;
    // All-day entries start at local midnight for the advance warning.
    final start = localMoment(zone, entry.day, entry.startMinute ?? 0);
    if (entry.timeType != EntryTime.allDay && start.isAfter(now)) {
      plan.add(
        PlannedNotification(
          id: entry.id! * 2,
          title: entry.important ? '🔥 ${entry.title}' : entry.title,
          body: '${entry.category.label} · ${entry.timeLabel}',
          at: start,
          day: entry.day,
        ),
      );
    }
    // Duration is an elapsed 24 hours, including on daylight-saving transitions.
    final early = start.subtract(const Duration(hours: 24));
    if (entry.important && early.isAfter(now)) {
      plan.add(
        PlannedNotification(
          id: entry.id! * 2 + 1,
          title: '⚠️ Важное событие через 24 часа: ${entry.title}',
          body:
              '${entry.category.label} · ${entry.timeLabel}\nДо начала ровно 24 часа.',
          at: early,
          day: entry.day,
        ),
      );
    }
  }

  for (var offset = 0; offset < summaryDays; offset++) {
    final day = DateTime(now.year, now.month, now.day + offset);
    final ordinal = DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(1970)).inDays;
    void addSummary({required bool evening}) {
      final enabled = evening
          ? settings.eveningEnabled
          : settings.morningEnabled;
      if (!enabled) return;
      final at = localMoment(
        zone,
        day,
        evening ? settings.eveningMinute : settings.morningMinute,
      );
      if (!at.isAfter(now)) return;
      final target = evening ? nextDay(day) : day;
      final daily = byDay[dateKey(target)] ?? [];
      if (daily.isEmpty && !settings.showEmpty) return;
      plan.add(
        PlannedNotification(
          id: 1000000000 + ordinal * 2 + (evening ? 1 : 0),
          title: evening ? 'Завтра' : 'Сегодня',
          body: summaryText(daily, tomorrow: evening),
          at: at,
          day: target,
          summary: true,
        ),
      );
    }

    addSummary(evening: false);
    addSummary(evening: true);
  }
  plan.sort((a, b) => a.at.compareTo(b.at));
  return plan;
}
