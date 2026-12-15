import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:table_calendar/table_calendar.dart';

import 'controller.dart';
import 'models.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ru_RU');
  runApp(const BootstrapApp());
}

class BootstrapApp extends StatefulWidget {
  const BootstrapApp({super.key});

  @override
  State<BootstrapApp> createState() => _BootstrapAppState();
}

class _BootstrapAppState extends State<BootstrapApp> {
  late Future<CalendarController> _opening = CalendarController.open();

  @override
  Widget build(BuildContext context) => FutureBuilder<CalendarController>(
    future: _opening,
    builder: (context, snapshot) {
      if (snapshot.hasData) return CalendarApp(controller: snapshot.data!);
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true),
        darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: Scaffold(
          body: snapshot.hasError
              ? _ErrorView(
                      message: [
                        'Не удалось открыть локальную базу данных.',
                        '',
                        snapshot.error.toString(),
                      ].join('\n'),
                  onRetry: () => setState(() {
                    _opening = CalendarController.open();
                  }),
                )
              : const Center(child: CircularProgressIndicator()),
        ),
      );
    },
  );
}

class CalendarApp extends StatelessWidget {
  const CalendarApp({super.key, required this.controller});

  final CalendarController controller;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF23645A);
    final scheme = ColorScheme.fromSeed(seedColor: seed);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Мой календарь',
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: scheme.surface,
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
        cardTheme: const CardThemeData(margin: EdgeInsets.zero),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
        cardTheme: const CardThemeData(margin: EdgeInsets.zero),
      ),
      themeMode: ThemeMode.system,
      home: CalendarHomePage(controller: controller),
    );
  }
}

class CalendarHomePage extends StatefulWidget {
  const CalendarHomePage({super.key, required this.controller});

  final CalendarController controller;

  @override
  State<CalendarHomePage> createState() => _CalendarHomePageState();
}

class _CalendarHomePageState extends State<CalendarHomePage>
    with WidgetsBindingObserver {
  final _dateFormat = DateFormat('d MMMM', 'ru');
  late DateTime _selectedDay;
  late DateTime _focusedDay;
  CalendarController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    final today = dayOnly(DateTime.now());
    _selectedDay = today;
    _focusedDay = today;
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_updated);
    _controller.notifications.onOpenDay = (day) {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() {
        _selectedDay = dayOnly(day);
        _focusedDay = dayOnly(day);
      });
    };
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _controller.activate();
      final day = _controller.notifications.launchDay;
      if (mounted && day != null) {
        setState(() {
          _selectedDay = dayOnly(day);
          _focusedDay = dayOnly(day);
        });
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_updated);
    _controller.notifications.onOpenDay = null;
    super.dispose();
  }

  void _updated() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.refresh();
  }

  Future<void> _perform(Future<void> Function() operation) async {
    try {
      await operation();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не удалось сохранить изменение. Повторите.'),
        ),
      );
    }
  }

  List<CalendarEntry> _forDay(DateTime day) => _controller.entries
      .where((entry) => isSameDay(entry.day, day))
      .toList(growable: false);

  List<CalendarEntry> _forMonth(DateTime day) => _controller.entries
      .where(
        (entry) => entry.day.year == day.year && entry.day.month == day.month,
      )
      .toList(growable: false);

  Future<void> _afterDatabaseChange() async {
    await _controller.refresh();
  }

  Future<void> _toggle(CalendarEntry entry, bool value) async {
    await _perform(() => _controller.saveEntry(entry.withCompleted(value)));
  }

  Future<void> _delete(CalendarEntry entry) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить запись?'),
        content: Text(entry.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (shouldDelete != true) return;
    await _perform(() => _controller.deleteEntry(entry.id!));
  }

  Future<void> _openEditor({CalendarEntry? entry}) async {
    final result = await Navigator.of(context).push<CalendarEntry>(
      MaterialPageRoute(
        builder: (_) => EntryEditorPage(
          initialDay: _selectedDay,
          entry: entry,
          controller: _controller,
        ),
      ),
    );
    if (result == null) return;
    if (mounted)
      setState(() {
        _selectedDay = result.day;
        _focusedDay = result.day;
      });
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => SettingsPage(controller: _controller)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dayEntries = _forDay(_selectedDay);
    final monthEntries = _forMonth(_focusedDay);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Мой календарь'),
        actions: [
          IconButton(
            tooltip: 'Настройки',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _afterDatabaseChange,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          children: [
            if (_controller.warning != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: MaterialBanner(
                  content: Text(_controller.warning!),
                  actions: [
                    TextButton(
                      onPressed: _controller.busy ? null : _controller.refresh,
                      child: const Text('Повторить'),
                    ),
                  ],
                ),
              ),
            if (_controller.busy) const LinearProgressIndicator(),
            _CalendarCard(
              selectedDay: _selectedDay,
              focusedDay: _focusedDay,
              entries: monthEntries,
              onDaySelected: (selected, focused) => setState(() {
                _selectedDay = dayOnly(selected);
                _focusedDay = dayOnly(focused);
              }),
              onPageChanged: (focused) =>
                  setState(() => _focusedDay = dayOnly(focused)),
              onToday: () {
                final today = dayOnly(DateTime.now());
                setState(() {
                  _selectedDay = today;
                  _focusedDay = today;
                });
              },
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _dateFormat.format(_selectedDay),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                Text(
                  '${dayEntries.length} ${_recordWord(dayEntries.length)}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (dayEntries.isEmpty)
              const _EmptyDay()
            else
              ...dayEntries.map(
                (entry) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _EntryCard(
                    entry: entry,
                    enabled: !_controller.busy,
                    onChanged: (value) => _toggle(entry, value),
                    onDelete: () => _delete(entry),
                    onEdit: () => _openEditor(entry: entry),
                  ),
                ),
              ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _controller.busy ? null : () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('Добавить'),
      ),
    );
  }

  String _recordWord(int count) {
    if (count % 10 == 1 && count % 100 != 11) return 'запись';
    if (count % 10 >= 2 &&
        count % 10 <= 4 &&
        (count % 100 < 10 || count % 100 >= 20)) {
      return 'записи';
    }
    return 'записей';
  }
}

class _CalendarCard extends StatelessWidget {
  const _CalendarCard({
    required this.selectedDay,
    required this.focusedDay,
    required this.entries,
    required this.onDaySelected,
    required this.onPageChanged,
    required this.onToday,
  });
  final DateTime selectedDay;
  final DateTime focusedDay;
  final List<CalendarEntry> entries;
  final void Function(DateTime, DateTime) onDaySelected;
  final ValueChanged<DateTime> onPageChanged;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onToday,
                icon: const Icon(Icons.today, size: 18),
                label: const Text('Сегодня'),
              ),
            ),
            TableCalendar<CalendarEntry>(
              locale: 'ru_RU',
              firstDay: DateTime(2000),
              lastDay: DateTime(2100),
              focusedDay: focusedDay,
              selectedDayPredicate: (day) => isSameDay(day, selectedDay),
              eventLoader: (day) =>
                  entries.where((entry) => isSameDay(entry.day, day)).toList(),
              startingDayOfWeek: StartingDayOfWeek.monday,
              onDaySelected: onDaySelected,
              onPageChanged: onPageChanged,
              headerStyle: HeaderStyle(
                titleCentered: true,
                formatButtonVisible: false,
                leftChevronIcon: const Icon(Icons.chevron_left),
                rightChevronIcon: const Icon(Icons.chevron_right),
                titleTextFormatter: (date, locale) =>
                    DateFormat.yMMMM(locale).format(date),
              ),
              calendarStyle: const CalendarStyle(
                outsideDaysVisible: false,
                markersMaxCount: 1,
                todayDecoration: BoxDecoration(
                  color: Colors.transparent,
                  shape: BoxShape.circle,
                ),
              ),
              calendarBuilders: CalendarBuilders(
                markerBuilder: (context, day, events) =>
                    const SizedBox.shrink(),
                todayBuilder: (context, day, focused) => _DayCell(
                  day: day,
                  selected: isSameDay(day, selectedDay),
                  today: true,
                  entries: entries,
                ),
                selectedBuilder: (context, day, focused) => _DayCell(
                  day: day,
                  selected: true,
                  today: isSameDay(day, DateTime.now()),
                  entries: entries,
                ),
                defaultBuilder: (context, day, focused) => _DayCell(
                  day: day,
                  selected: false,
                  today: isSameDay(day, DateTime.now()),
                  entries: entries,
                ),
                outsideBuilder: (context, day, focused) =>
                    const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.selected,
    required this.today,
    required this.entries,
  });
  final DateTime day;
  final bool selected;
  final bool today;
  final List<CalendarEntry> entries;

  @override
  Widget build(BuildContext context) {
    final dayEntries = entries
        .where((entry) => isSameDay(entry.day, day))
        .toList();
    final important = dayEntries.any((entry) => entry.important);
    final colorScheme = Theme.of(context).colorScheme;
    final foreground = selected
        ? colorScheme.onPrimary
        : today
        ? colorScheme.primary
        : colorScheme.onSurface;
    return Container(
      margin: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: selected ? colorScheme.primary : Colors.transparent,
        border: today && !selected
            ? Border.all(color: colorScheme.primary, width: 1.5)
            : null,
        shape: BoxShape.circle,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('${day.day}', style: TextStyle(color: foreground)),
          const SizedBox(height: 2),
          if (dayEntries.isNotEmpty)
            Text(
              important ? '🔥' : '•',
              style: TextStyle(
                color: important ? Colors.deepOrange : colorScheme.primary,
                fontSize: 12,
                height: .8,
              ),
            )
          else
            const SizedBox(height: 10),
        ],
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.entry,
    required this.onChanged,
    required this.onDelete,
    required this.onEdit,
    required this.enabled,
  });
  final CalendarEntry entry;
  final ValueChanged<bool> onChanged;
  final VoidCallback onDelete;
  final VoidCallback onEdit;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        onTap: enabled ? onEdit : null,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              Checkbox(
                value: entry.completed,
                onChanged: enabled
                    ? (value) => onChanged(value ?? false)
                    : null,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${entry.important ? '🔥 ' : ''}${entry.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        decoration: entry.completed
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${entry.category.label} · ${entry.timeLabel}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Удалить',
                onPressed: enabled ? onDelete : null,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyDay extends StatelessWidget {
  const _EmptyDay();

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        children: [
          Icon(
            Icons.event_available_outlined,
            size: 42,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 12),
          const Text('На этот день записей нет'),
          const SizedBox(height: 4),
          Text(
            'Добавьте задачу, встречу или личное дело',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: onRetry,
            child: const Text('Повторить'),
          ),
        ],
      ),
    ),
  );
}

class EntryEditorPage extends StatefulWidget {
  const EntryEditorPage({
    super.key,
    required this.initialDay,
    required this.controller,
    this.entry,
  });
  final DateTime initialDay;
  final CalendarEntry? entry;
  final CalendarController controller;

  @override
  State<EntryEditorPage> createState() => _EntryEditorPageState();
}

class _EntryEditorPageState extends State<EntryEditorPage> {
  late final TextEditingController _title;
  late DateTime _day;
  late EntryCategory _category;
  late EntryTime _timeType;
  int? _startMinute;
  int? _endMinute;
  bool _important = false;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _title = TextEditingController(text: entry?.title ?? '');
    _day = entry?.day ?? dayOnly(widget.initialDay);
    _category = entry?.category ?? EntryCategory.task;
    _timeType = entry?.timeType ?? EntryTime.allDay;
    _startMinute = entry?.startMinute;
    _endMinute = entry?.endMinute;
    _important = entry?.important ?? false;
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _chooseDay() async {
    final selected = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDate: _day,
      locale: const Locale('ru'),
    );
    if (mounted && selected != null) setState(() => _day = dayOnly(selected));
  }

  Future<int?> _chooseTime(int? initial) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: (initial ?? 9 * 60) ~/ 60,
        minute: (initial ?? 9 * 60) % 60,
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    return picked == null ? null : picked.hour * 60 + picked.minute;
  }

  Future<void> _save() async {
    if (_saving) return;
    final value = CalendarEntry(
      id: widget.entry?.id,
      title: _title.text,
      day: _day,
      category: _category,
      timeType: _timeType,
      startMinute: _timeType == EntryTime.allDay ? null : _startMinute,
      endMinute: _timeType == EntryTime.interval ? _endMinute : null,
      important: _important,
      completed: widget.entry?.completed ?? false,
    );
    try {
      value.validate();
    } on ArgumentError catch (error) {
      setState(() => _error = error.message.toString());
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.controller.saveEntry(value);
      if (mounted) Navigator.of(context).pop(value);
    } catch (error) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'Не удалось сохранить запись. Попробуйте ещё раз.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.entry != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Изменить запись' : 'Новая запись'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Сохранение…' : 'Сохранить'),
          ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _saving,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            TextField(
              controller: _title,
              autofocus: !editing,
              maxLength: 160,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Название',
                hintText: 'Например, забрать посылку',
                prefixIcon: Icon(Icons.edit_note),
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.today_outlined),
              title: const Text('Дата'),
              subtitle: Text(DateFormat.yMMMMEEEEd('ru').format(_day)),
              trailing: TextButton(
                onPressed: _chooseDay,
                child: const Text('Изменить'),
              ),
            ),
            const SizedBox(height: 12),
            Text('Категория', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: EntryCategory.values
                  .map(
                    (category) => ChoiceChip(
                      label: Text(category.label),
                      selected: _category == category,
                      onSelected: (_) => setState(() => _category = category),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 24),
            Text('Время', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<EntryTime>(
              segments: const [
                ButtonSegment(
                  value: EntryTime.allDay,
                  label: Text('Весь день'),
                  icon: Icon(Icons.wb_sunny_outlined),
                ),
                ButtonSegment(
                  value: EntryTime.exact,
                  label: Text('Точное'),
                  icon: Icon(Icons.alarm_outlined),
                ),
                ButtonSegment(
                  value: EntryTime.interval,
                  label: Text('Интервал'),
                  icon: Icon(Icons.schedule),
                ),
              ],
              selected: {_timeType},
              multiSelectionEnabled: false,
              onSelectionChanged: (value) => setState(() {
                _timeType = value.first;
                if (_timeType == EntryTime.allDay) {
                  _startMinute = null;
                  _endMinute = null;
                }
              }),
            ),
            if (_timeType != EntryTime.allDay) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final selected = await _chooseTime(_startMinute);
                  if (mounted && selected != null)
                    setState(() => _startMinute = selected);
                },
                icon: const Icon(Icons.play_arrow_outlined),
                label: Text(
                  _startMinute == null
                      ? 'Выбрать начало'
                      : 'Начало · ${clockLabel(_startMinute!)}',
                ),
              ),
            ],
            if (_timeType == EntryTime.interval) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final selected = await _chooseTime(
                    _endMinute ?? _startMinute,
                  );
                  if (mounted && selected != null)
                    setState(() => _endMinute = selected);
                },
                icon: const Icon(Icons.stop_outlined),
                label: Text(
                  _endMinute == null
                      ? 'Выбрать окончание'
                      : 'Окончание · ${clockLabel(_endMinute!)}',
                ),
              ),
            ],
            const SizedBox(height: 12),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: _important,
              onChanged: (value) => setState(() => _important = value),
              title: const Text('🔥 Очень важное событие'),
              subtitle: const Text(
                'Дополнительное напоминание ровно за 24 часа',
              ),
            ),
            if (_important && _timeType == EntryTime.allDay)
              const Text(
                'Для записи на весь день начало считается в 00:00. Предупреждение придёт за 24 часа до него.',
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});
  final CalendarController controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  AppSettings get _settings => widget.controller.settings;
  bool get _busy => widget.controller.busy;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_updated);
  }

  void _updated() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_updated);
    super.dispose();
  }

  Future<void> _save(AppSettings settings) async {
    try {
      await widget.controller.saveSettings(settings);
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось сохранить настройки. Повторите.'),
          ),
        );
    }
  }

  Future<void> _chooseSummaryTime({required bool morning}) async {
    final current = morning ? _settings.morningMinute : _settings.eveningMinute;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (!mounted || picked == null) return;
    final minute = picked.hour * 60 + picked.minute;
    await _save(
      morning
          ? _settings.copyWith(morningMinute: minute)
          : _settings.copyWith(eveningMinute: minute),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.controller.notificationStatus;
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (widget.controller.warning != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                widget.controller.warning!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          Card(
            child: Column(
              children: [
                SwitchListTile.adaptive(
                  value: _settings.eveningEnabled,
                  onChanged: _busy
                      ? null
                      : (value) =>
                            _save(_settings.copyWith(eveningEnabled: value)),
                  title: const Text('Вечерняя сводка на завтра'),
                  subtitle: Text(
                    'Каждый день в ${clockLabel(_settings.eveningMinute)}',
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.nights_stay_outlined),
                  title: const Text('Время вечерней сводки'),
                  trailing: TextButton(
                    onPressed: _busy
                        ? null
                        : () => _chooseSummaryTime(morning: false),
                    child: Text(clockLabel(_settings.eveningMinute)),
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile.adaptive(
                  value: _settings.morningEnabled,
                  onChanged: _busy
                      ? null
                      : (value) =>
                            _save(_settings.copyWith(morningEnabled: value)),
                  title: const Text('Утренняя сводка на сегодня'),
                  subtitle: Text(
                    'Каждый день в ${clockLabel(_settings.morningMinute)}',
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.wb_sunny_outlined),
                  title: const Text('Время утренней сводки'),
                  trailing: TextButton(
                    onPressed: _busy
                        ? null
                        : () => _chooseSummaryTime(morning: true),
                    child: Text(clockLabel(_settings.morningMinute)),
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile.adaptive(
                  value: _settings.showEmpty,
                  onChanged: _busy
                      ? null
                      : (value) => _save(_settings.copyWith(showEmpty: value)),
                  title: const Text('Показывать пустые сводки'),
                  subtitle: const Text(
                    'Иначе уведомление без записей не создаётся',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: const Text('Разрешения уведомлений'),
                  subtitle: Text(
                    status == null
                        ? 'Проверка…'
                        : status.allowed
                        ? 'Уведомления разрешены'
                        : 'Уведомления отключены в системе',
                  ),
                  trailing: Icon(
                    status?.allowed == true
                        ? Icons.check_circle
                        : Icons.info_outline,
                    color: status?.allowed == true
                        ? Colors.green
                        : Theme.of(context).colorScheme.error,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.alarm_on_outlined),
                  title: const Text('Точные будильники'),
                  subtitle: Text(
                    status == null
                        ? 'Проверка…'
                        : status.exact
                        ? 'Разрешены'
                        : 'Нет доступа — Android может использовать неточное время',
                  ),
                ),
                if (status != null)
                  ListTile(
                    leading: const Icon(Icons.public),
                    title: const Text('Часовой пояс устройства'),
                    subtitle: Text(
                      '${status.timezone} · запланировано уведомлений: ${status.pending}',
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: FilledButton.tonalIcon(
                    onPressed: _busy
                        ? null
                        : () async {
                            try {
                              await widget.controller.requestPermissions();
                            } catch (error) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Откройте разрешения приложения в настройках Android.',
                                  ),
                                ),
                              );
                            }
                          },
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: const Text('Запросить разрешения'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
