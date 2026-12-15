import 'package:flutter/foundation.dart';

import 'background.dart';
import 'database.dart';
import 'models.dart';
import 'notifications.dart';

class CalendarController extends ChangeNotifier {
  CalendarController._(this.db, this.notifications);
  final CalendarDatabase db;
  final NotificationService notifications;
  List<CalendarEntry> entries = [];
  AppSettings settings = const AppSettings();
  NotificationStatus? notificationStatus;
  bool busy = false;
  String? warning;
  bool _initialized = false;
  bool _backgroundReady = false;

  static Future<CalendarController> open() async {
    final db = await CalendarDatabase.open();
    try {
      final result = CalendarController._(db, NotificationService());
      result.entries = await db.entries();
      result.settings = await db.settings();
      return result;
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  Future<void> activate({bool prompt = true}) async {
    if (busy) return;
    busy = true;
    notifyListeners();
    try {
      if (!_initialized) {
        await notifications.initialize();
        _initialized = true;
      }
      if (!_backgroundReady) {
        await initializeBackgroundRefresh();
        _backgroundReady = true;
      }
      if (prompt && !settings.permissionPrompted) {
        await notifications.requestPermissions();
        settings = settings.copyWith(permissionPrompted: true);
        await db.saveSettings(settings);
      }
      await _schedule();
    } catch (error) {
      warning =
          'Не удалось настроить уведомления. Откройте настройки и повторите.';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _schedule() async {
    try {
      if (!_initialized) throw StateError('Notifications are not initialized');
      final synchronized = await notifications.synchronize(db);
      notificationStatus = await notifications.status();
      warning = synchronized
          ? null
          : 'Расписание занято фоновым обновлением. Повторите обновление.';
    } catch (error) {
      warning =
          'Записи сохранены. Уведомления требуют повторного обновления в настройках.';
    }
  }

  Future<void> _change(Future<void> Function() operation) async {
    if (busy) throw StateError('Дождитесь завершения предыдущего действия.');
    busy = true;
    notifyListeners();
    try {
      await operation();
      entries = await db.entries();
      settings = await db.settings();
      await _schedule();
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> saveEntry(CalendarEntry entry) =>
      _change(() => db.saveEntry(entry));
  Future<void> deleteEntry(int id) => _change(() => db.deleteEntry(id));
  Future<void> saveSettings(AppSettings value) =>
      _change(() => db.saveSettings(value));

  Future<void> refresh() => activate(prompt: false);

  Future<void> requestPermissions() async {
    if (busy) return;
    await activate(prompt: false);
    if (!_initialized || busy) return;
    busy = true;
    notifyListeners();
    try {
      await notifications.requestPermissions();
      settings = settings.copyWith(permissionPrompted: true);
      await db.saveSettings(settings);
      await _schedule();
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}
