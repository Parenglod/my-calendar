enum EntryCategory {
  work('💼 Работа', 'Работа'),
  event('🎉 Событие', 'События'),
  task('📌 Задача', 'Задачи'),
  personal('🏠 Личное', 'Личное');

  const EntryCategory(this.label, this.heading);
  final String label;
  final String heading;
}

enum EntryTime { allDay, exact, interval }

String dateKey(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

DateTime dayOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);
DateTime nextDay(DateTime value) =>
    DateTime(value.year, value.month, value.day + 1);
String clockLabel(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(minutes % 60).toString().padLeft(2, '0')}';

class CalendarEntry {
  const CalendarEntry({
    this.id,
    required this.title,
    required this.day,
    required this.category,
    required this.timeType,
    this.startMinute,
    this.endMinute,
    this.important = false,
    this.completed = false,
  });

  final int? id;
  final String title;
  final DateTime day;
  final EntryCategory category;
  final EntryTime timeType;
  final int? startMinute;
  final int? endMinute;
  final bool important;
  final bool completed;

  String get timeLabel => switch (timeType) {
    EntryTime.allDay => 'Весь день',
    EntryTime.exact => clockLabel(startMinute!),
    EntryTime.interval =>
      'с ${clockLabel(startMinute!)} до ${clockLabel(endMinute!)}',
  };

  void validate() {
    if (title.trim().isEmpty || title.trim().length > 160) {
      throw ArgumentError('Введите название от 1 до 160 символов.');
    }
    if (timeType == EntryTime.allDay) {
      if (startMinute != null || endMinute != null) {
        throw ArgumentError('У записи на весь день время должно быть пустым.');
      }
      return;
    }
    if (startMinute == null || startMinute! < 0 || startMinute! >= 1440) {
      throw ArgumentError('Выберите время начала.');
    }
    if (timeType == EntryTime.exact && endMinute != null) {
      throw ArgumentError('Для точного времени окончание не требуется.');
    }
    if (timeType == EntryTime.interval &&
        (endMinute == null ||
            endMinute! <= startMinute! ||
            endMinute! >= 1440)) {
      throw ArgumentError(
        'Конец интервала должен быть позже начала в тот же день.',
      );
    }
  }

  CalendarEntry withCompleted(bool value) => CalendarEntry(
    id: id,
    title: title,
    day: day,
    category: category,
    timeType: timeType,
    startMinute: startMinute,
    endMinute: endMinute,
    important: important,
    completed: value,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'title': title.trim(),
    'day': dateKey(day),
    'category': category.name,
    'time_type': timeType.name,
    'start_minute': startMinute,
    'end_minute': endMinute,
    'important': important ? 1 : 0,
    'completed': completed ? 1 : 0,
  };

  factory CalendarEntry.fromMap(Map<String, Object?> map) => CalendarEntry(
    id: map['id'] as int,
    title: map['title'] as String,
    day: DateTime.parse(map['day'] as String),
    category: EntryCategory.values.byName(map['category'] as String),
    timeType: EntryTime.values.byName(map['time_type'] as String),
    startMinute: map['start_minute'] as int?,
    endMinute: map['end_minute'] as int?,
    important: map['important'] == 1,
    completed: map['completed'] == 1,
  );
}

class AppSettings {
  const AppSettings({
    this.morningEnabled = true,
    this.morningMinute = 8 * 60,
    this.eveningEnabled = true,
    this.eveningMinute = 21 * 60,
    this.showEmpty = false,
    this.permissionPrompted = false,
  });

  final bool morningEnabled;
  final int morningMinute;
  final bool eveningEnabled;
  final int eveningMinute;
  final bool showEmpty;
  final bool permissionPrompted;

  AppSettings copyWith({
    bool? morningEnabled,
    int? morningMinute,
    bool? eveningEnabled,
    int? eveningMinute,
    bool? showEmpty,
    bool? permissionPrompted,
  }) => AppSettings(
    morningEnabled: morningEnabled ?? this.morningEnabled,
    morningMinute: morningMinute ?? this.morningMinute,
    eveningEnabled: eveningEnabled ?? this.eveningEnabled,
    eveningMinute: eveningMinute ?? this.eveningMinute,
    showEmpty: showEmpty ?? this.showEmpty,
    permissionPrompted: permissionPrompted ?? this.permissionPrompted,
  );

  Map<String, Object?> toMap() => {
    'id': 1,
    'morning_enabled': morningEnabled ? 1 : 0,
    'morning_minute': morningMinute,
    'evening_enabled': eveningEnabled ? 1 : 0,
    'evening_minute': eveningMinute,
    'show_empty': showEmpty ? 1 : 0,
    'permission_prompted': permissionPrompted ? 1 : 0,
  };

  factory AppSettings.fromMap(Map<String, Object?> map) => AppSettings(
    morningEnabled: map['morning_enabled'] == 1,
    morningMinute: map['morning_minute'] as int,
    eveningEnabled: map['evening_enabled'] == 1,
    eveningMinute: map['evening_minute'] as int,
    showEmpty: map['show_empty'] == 1,
    permissionPrompted: map['permission_prompted'] == 1,
  );
}
