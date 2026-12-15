import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'database.dart';
import 'models.dart';
import 'notification_plan.dart';

class NotificationStatus {
  const NotificationStatus({
    required this.allowed,
    required this.exact,
    required this.timezone,
    required this.pending,
  });
  final bool allowed;
  final bool exact;
  final String timezone;
  final int pending;
}

class NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();
  void Function(DateTime day)? onOpenDay;
  DateTime? launchDay;
  late tz.Location _zone;

  AndroidFlutterLocalNotificationsPlugin get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >()!;

  Future<void> initialize({bool background = false}) async {
    tz_data.initializeTimeZones();
    await _updateTimezone();
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
      ),
      onDidReceiveNotificationResponse: (response) {
        final day = DateTime.tryParse(response.payload ?? '');
        if (day != null) onOpenDay?.call(day);
      },
    );
    if (!background) {
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        launchDay = DateTime.tryParse(
          launch?.notificationResponse?.payload ?? '',
        );
      }
    }
  }

  Future<void> _updateTimezone() async {
    final name = await FlutterTimezone.getLocalTimezone();
    _zone = tz.getLocation(name);
    tz.setLocalLocation(_zone);
  }

  Future<void> requestPermissions() async {
    await _android.requestNotificationsPermission();
    await _android.requestExactAlarmsPermission();
  }

  Future<NotificationStatus> status() async => NotificationStatus(
    allowed: await _android.areNotificationsEnabled() ?? false,
    exact: await _android.canScheduleExactNotifications() ?? false,
    timezone: _zone.name,
    pending: (await _plugin.pendingNotificationRequests()).length,
  );

  Future<bool> synchronize(CalendarDatabase db) async {
    final owner =
        '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';
    var acquired = false;
    for (var attempt = 0; attempt < 50; attempt++) {
      acquired = await db.acquireScheduler(owner);
      if (acquired) break;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (!acquired) return false;
    try {
      await _updateTimezone();
      final settings = await db.settings();
      final entries = await db.entries();
      final plan = buildNotificationPlan(
        entries: entries,
        settings: settings,
        zone: _zone,
        now: tz.TZDateTime.now(_zone),
      );
      var exact = await _android.canScheduleExactNotifications() ?? false;
      // Upsert first, then remove obsolete IDs. A retry can safely repeat this.
      for (final item in plan) {
        try {
          await _schedule(item, exact: exact);
        } on PlatformException catch (error) {
          if (!exact || error.code != 'exact_alarms_not_permitted') rethrow;
          exact = false;
          await _schedule(item, exact: false);
        }
      }
      final plannedIds = plan.map((item) => item.id).toSet();
      for (final request in await _plugin.pendingNotificationRequests()) {
        if (!plannedIds.contains(request.id)) await _plugin.cancel(request.id);
      }
      return true;
    } finally {
      await db.releaseScheduler(owner);
    }
  }

  Future<void> _schedule(PlannedNotification item, {required bool exact}) =>
      _plugin.zonedSchedule(
        item.id,
        item.title,
        item.body,
        item.at,
        NotificationDetails(
          android: AndroidNotificationDetails(
            item.summary ? 'daily_summaries_v1' : 'calendar_reminders_v1',
            item.summary
                ? 'Утренние и вечерние сводки'
                : 'Напоминания календаря',
            channelDescription: item.summary
                ? 'Планы на сегодня и завтра'
                : 'Начало записей и важные события за 24 часа',
            importance: item.summary
                ? Importance.defaultImportance
                : Importance.high,
            priority: item.summary ? Priority.defaultPriority : Priority.high,
            styleInformation: BigTextStyleInformation(
              item.body,
              contentTitle: item.title,
              htmlFormatBigText: false,
              htmlFormatContentTitle: false,
            ),
            icon: 'ic_notification',
          ),
        ),
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        payload: dateKey(item.day),
      );
}

void logBackgroundError(Object error) {
  // No task titles or other personal data in system logs.
  debugPrint('Calendar background refresh failed: ${error.runtimeType}');
}
