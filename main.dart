import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:staysafe/view/screens/auth_checker_screen.dart';
import 'package:staysafe/view/screens/dashboard.dart';
import 'package:staysafe/view/screens/community_vote_screen.dart';
import 'Controller/chat_controller.dart';
import 'Controller/auth_provider.dart';
import 'Controller/map_controller.dart';
import 'Controller/theme_controller.dart';
import 'Controller/report_controller.dart';
import 'services/fcm_service.dart';
import 'services/local_notification_service.dart';

final RouteObserver<PageRoute> routeObserver = RouteObserver<PageRoute>();
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

void handleNotificationNavigation(RemoteMessage message) {
  final screen = message.data['screen'];

  if (screen == 'map') {
    final ctx = navigatorKey.currentContext;
    if (ctx != null) {
      final mapController = ctx.read<MapController>();
      // ✅ Refresh walk THEN center map on walker's purple pin
      mapController.refreshTrackedWalk().then((_) {
        if (mapController.walkerLatLng != null) {
          mapController.requestMapCenter(mapController.walkerLatLng!);
        }
      });
    }

    navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const DashBoardScreen()),
      (route) => false,
    );
    return;
  }

  if (screen == 'vote') {
    final reportId     = message.data['report_id']     as String?;
    final categoryName = message.data['category_name'] as String? ?? 'Incident';
    final description  = message.data['description']   as String? ?? '';

    if (reportId == null || reportId.isEmpty) return;

    navigatorKey.currentState?.push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CommunityVoteScreen(
          reportId:     reportId,
          categoryName: categoryName,
          description:  description,
        ),
      ),
    );
    return;
  }
}

/// Maps FCM data `type` to a human-readable title for foreground snackbar display.
String _typeToTitle(String type) {
  switch (type) {
    case 'community_vote':    return '🔍 Incident Near You';
    case 'safe_walk_started': return '🛡️ Safe Walk Started';
    case 'safe_walk_ended':   return '✅ Safe Walk Ended';
    case 'emergency':         return '🚨 Emergency Alert';
    case 'nearby_sos':        return '🚨 Nearby SOS Alert';
    default:                  return '📢 SafeMap Notification';
  }
}

/// Maps FCM data `type` to the correct Android notification channel ID.
String _typeToChannelId(String type) {
  switch (type) {
    case 'community_vote':    return 'community_vote';
    case 'safe_walk_started':
    case 'safe_walk_ended':
    case 'emergency':
    case 'nearby_sos':        return 'safe_walk';
    default:                  return 'default';
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  await dotenv.load(fileName: ".env");

  await Future.wait([
    Supabase.initialize(
      url: dotenv.env['SUPABASE_URL']!,
      anonKey: dotenv.env['SUPABASE_ANON_KEY']!,
    ),
    Firebase.initializeApp(),
  ]);

  // ✅ Init local notifications so foreground FCM messages show as real banners
  await LocalNotificationService.instance.init();

  // ✅ Init Firebase Analytics — required for Firebase console to track
  // Received / Impressions / Open count metrics (without this they stay at 0)
  FirebaseAnalytics.instance;
  await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(true);
  debugPrint('[Analytics] ✅ Firebase Analytics enabled');

  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  final results = await Future.wait([
    FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    ),
    FirebaseMessaging.instance.getInitialMessage(),
  ]);

  // ✅ FIXED — store instead of navigating immediately
  // Navigator is not ready yet at this point so we can't navigate.
  // auth_checker_screen will process this after login check.
  final initialMessage = results[1] as RemoteMessage?;
  if (initialMessage != null) {
    FCMService.pendingMessage = initialMessage;
  }

  // ✅ Background tap — navigator IS ready here so navigate directly
  FirebaseMessaging.onMessageOpenedApp.listen(handleNotificationNavigation);

  // ✅ Foreground message handler
  // 1. Always show a real heads-up banner via flutter_local_notifications
  //    (works even when navigatorKey.currentContext is null).
  // 2. Also show an in-app SnackBar when the context IS available so the
  //    user can tap "View" to navigate directly to the relevant screen.
  FirebaseMessaging.onMessage.listen((message) async {
    final type  = message.data['type']  as String? ?? '';
    final title = message.notification?.title ?? _typeToTitle(type);
    final body  = message.notification?.body  ?? '';
    // Derive channelId from the message type (data map never contains 'channel_id')
    final channelId = _typeToChannelId(type);

    // ── 1. Always show a real notification banner ──────────────────────────
    await LocalNotificationService.instance.show(
      title: title,
      body: body,
      channelId: channelId,
    );

    // ── 2. Also show SnackBar if app context is ready ─────────────────────
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;

    // ignore: use_build_context_synchronously
    ScaffoldMessenger.of(ctx).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 14)),
            if (body.isNotEmpty)
              Text(body,
                  style: const TextStyle(fontSize: 12),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
          ],
        ),
        action: SnackBarAction(
          label: 'View',
          onPressed: () => handleNotificationNavigation(message),
        ),
      ),
    );
  });

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => ReportController()),
        ChangeNotifierProvider(create: (_) => ChatController()..init()),
        ChangeNotifierProvider(create: (_) => ThemeController()),
        ChangeNotifierProvider(create: (_) => MapController()),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeController>(
      builder: (context, themeController, _) {
        const seedColor = Color(0xFF14B8A6);
        return MaterialApp(
          navigatorKey: navigatorKey,
          debugShowCheckedModeBanner: false,
          navigatorObservers: [routeObserver],
          themeMode: themeController.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: seedColor,
              brightness: Brightness.light,
            ),
            scaffoldBackgroundColor: const Color(0xFFF8FAFC),
            cardColor: Colors.white,
            appBarTheme: const AppBarTheme(
              centerTitle: false,
              elevation: 1,
            ),
            switchTheme: SwitchThemeData(
              thumbColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) return seedColor;
                return const Color(0xFF9CA3AF);
              }),
              trackColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return seedColor.withValues(alpha: 0.35);
                }
                return const Color(0xFFE5E7EB);
              }),
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: seedColor,
              brightness: Brightness.dark,
            ),
            scaffoldBackgroundColor: const Color(0xFF0B1220),
            cardColor: const Color(0xFF111827),
            appBarTheme: const AppBarTheme(
              centerTitle: false,
              elevation: 1,
            ),
            switchTheme: SwitchThemeData(
              thumbColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return const Color(0xFF2DD4BF);
                }
                return const Color(0xFF94A3B8);
              }),
              trackColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return const Color(0xFF2DD4BF).withValues(alpha: 0.35);
                }
                return const Color(0xFF334155);
              }),
            ),
          ),
          home: const AuthCheckerScreen(),
        );
      },
    );
  }
}