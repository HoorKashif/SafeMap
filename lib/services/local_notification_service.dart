// lib/services/local_notification_service.dart
//
// Wraps flutter_local_notifications so that foreground FCM messages are
// displayed as real heads-up banners instead of being silently dropped.

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class LocalNotificationService {
  LocalNotificationService._();
  static final LocalNotificationService instance = LocalNotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  // ── Channel definitions ───────────────────────────────────────────────────
  static const _safeWalkChannel = AndroidNotificationChannel(
    'safe_walk',
    'Safe Walk Alerts',
    description: 'Notifications for safe walk events and emergencies',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  static const _communityVoteChannel = AndroidNotificationChannel(
    'community_vote',
    'Community Vote',
    description: 'Nearby incident verification requests',
    importance: Importance.high,
    playSound: true,
  );

  static const _defaultChannel = AndroidNotificationChannel(
    'default',
    'General Notifications',
    description: 'General SafeMap notifications',
    importance: Importance.high,
    playSound: true,
  );

  // ── Initialize ────────────────────────────────────────────────────────────
  Future<void> init() async {
    // Android initialisation — use the app launcher icon
    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    // iOS initialisation
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false, // already requested via firebase_messaging
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _plugin.initialize(initSettings);

    // Register Android notification channels (no-op on iOS)
    final androidPlugin =
        _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin != null) {
      await androidPlugin.createNotificationChannel(_safeWalkChannel);
      await androidPlugin.createNotificationChannel(_communityVoteChannel);
      await androidPlugin.createNotificationChannel(_defaultChannel);
      debugPrint('[LocalNotif] ✅ Android channels registered');
    }

    debugPrint('[LocalNotif] ✅ Initialized');
  }

  // ── Show a notification ───────────────────────────────────────────────────
  /// [channelId] must match one of the channel IDs defined above.
  /// Falls back to the default channel if unrecognised.
  Future<void> show({
    required String title,
    required String body,
    String channelId = 'default',
    int id = 0,
  }) async {
    // Pick the matching channel (for importance / sound settings)
    final channel = _channelForId(channelId);

    final androidDetails = AndroidNotificationDetails(
      channel.id,
      channel.name,
      channelDescription: channel.description,
      importance: channel.importance,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      // Show as heads-up banner on Android 8+ (Oreo+)
      fullScreenIntent: false,
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    try {
      await _plugin.show(id, title, body, details);
      debugPrint('[LocalNotif] ✅ Shown: "$title"');
    } catch (e) {
      debugPrint('[LocalNotif] ❌ show() failed: $e');
    }
  }

  // ── Helper ────────────────────────────────────────────────────────────────
  AndroidNotificationChannel _channelForId(String id) {
    switch (id) {
      case 'safe_walk':
        return _safeWalkChannel;
      case 'community_vote':
        return _communityVoteChannel;
      default:
        return _defaultChannel;
    }
  }
}
