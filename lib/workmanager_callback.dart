import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';

final FlutterLocalNotificationsPlugin notifications =
    FlutterLocalNotificationsPlugin();

@pragma('vm:entry-point') // REQUIRED
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    // Init notifications (background isolate!)
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await notifications.initialize(initSettings);

    final title = inputData?['title'] ?? 'Reminder';
    final body = inputData?['body'] ?? 'Your reminder';

    await notifications.show(
      DateTime.now().millisecondsSinceEpoch.remainder(100000),
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'expiry_channel_id',
          'Expiry Reminders',
          importance: Importance.max,
          priority: Priority.high,
        ),
      ),
    );

    return Future.value(true);
  });
}
