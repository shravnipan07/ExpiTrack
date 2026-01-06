import 'dart:io' show Platform;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';

/// WorkManager callback must be a top-level or static function
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    final notifications = FlutterLocalNotificationsPlugin();

    // Initialize notifications in background isolate
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await notifications.initialize(initSettings);

    // Show notification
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
          channelDescription: 'Reminds you before products expire',
          importance: Importance.max,
          priority: Priority.high,
        ),
      ),
    );

    return Future.value(true);
  });
}

class NotificationService {
  static final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'expiry_channel_id', // Channel ID
    'Expiry Reminders', // Channel name
    description: 'Reminds you before products expire',
    importance: Importance.max,
  );

  /// Must be called in main.dart before runApp
  static Future<void> init() async {
    // Initialize FlutterLocalNotificationsPlugin
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const settings = InitializationSettings(android: androidInit, iOS: iosInit);

    await _notifications.initialize(settings);

    // Create Android notification channel
    await _notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(_channel);

    // Request permissions
    if (Platform.isAndroid) {
      await _notifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    }

    if (Platform.isIOS) {
      await _notifications
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    }

    // Initialize WorkManager
    await Workmanager().initialize(callbackDispatcher, isInDebugMode: true);

    print("✅ NotificationService initialized successfully!");
  }

  /// Schedule a single notification using WorkManager
  static Future<void> scheduleNotification({
    required String title,
    required String body,
    required Duration delay,
  }) async {
    await Workmanager().registerOneOffTask(
      DateTime.now().millisecondsSinceEpoch.toString(), // unique task name
      'expiryReminder',
      inputData: {'title': title, 'body': body},
      initialDelay: delay,
    );

    print("✅ Notification scheduled with delay: $delay ($title)");
  }

  /// Schedule multiple reminders for expiry automatically
  static Future<void> scheduleExpiryReminders({
    required String productName,
    required DateTime expiryDate,
  }) async {
    final reminders = <Duration>[
      const Duration(days: 30),
      const Duration(days: 14),
      const Duration(days: 7),
      const Duration(days: 3),
      const Duration(days: 1),
      Duration.zero,
    ];

    for (final duration in reminders) {
      final scheduledDate = expiryDate.subtract(duration);

      if (scheduledDate.isAfter(DateTime.now())) {
        final body = duration == Duration.zero
            ? "Your product '$productName' expires today! Use it soon."
            : "Your product '$productName' will expire in ${duration.inDays} days.";

        final delay = scheduledDate.difference(DateTime.now());

        await scheduleNotification(
          title: "Expiry Reminder",
          body: body,
          delay: delay,
        );
      }
    }

    print("🗓 All reminders scheduled for $productName (expiry: $expiryDate)");
  }
}
