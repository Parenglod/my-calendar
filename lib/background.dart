import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import 'database.dart';
import 'notifications.dart';

const refreshTask = 'calendar.refreshSummaries';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    WidgetsFlutterBinding.ensureInitialized();
    CalendarDatabase? db;
    try {
      db = await CalendarDatabase.open();
      final service = NotificationService();
      await service.initialize(background: true);
      return await service.synchronize(db);
    } catch (error) {
      logBackgroundError(error);
      return false;
    } finally {
      await db?.close();
    }
  });
}

Future<void> initializeBackgroundRefresh() async {
  await Workmanager().initialize(callbackDispatcher);
  await Workmanager().registerPeriodicTask(
    refreshTask,
    refreshTask,
    frequency: const Duration(hours: 6),
    existingWorkPolicy: ExistingWorkPolicy.keep,
  );
}
