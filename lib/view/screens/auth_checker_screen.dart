// lib/view/screens/auth_checker_screen.dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:staysafe/main.dart'; // ✅ NEW - for handleNotificationNavigation
import '../screens/registration_screens/login_screen.dart';
import '../screens/dashboard.dart';
import '../../services/fcm_service.dart';
import '../../services/community_vote_service.dart';
import '../../Controller/map_controller.dart';

class AuthCheckerScreen extends StatefulWidget {
  const AuthCheckerScreen({super.key});

  @override
  State<AuthCheckerScreen> createState() => _AuthCheckerScreenState();
}

class _AuthCheckerScreenState extends State<AuthCheckerScreen> {
  @override
  void initState() {
    super.initState();
    _checkAuthStatus();
  }

  Future<void> _checkAuthStatus() async {
    await Future.delayed(const Duration(seconds: 2));
    if (!mounted) return;

    final session = Supabase.instance.client.auth.currentSession;

    if (session != null) {
      // User is logged in — save FCM token and resume any pending report finalizations
      await FCMService.instance.saveTokenToSupabase();
      // Fire-and-forget: re-schedule or immediately finalize any pending_review reports
      // that were created while the app was previously open. This handles the case
      // where the user submitted a report and then closed the app before the 30-min
      // in-memory timer fired.
      CommunityVoteService.instance.resumePendingFinalizations().catchError((e) {
        debugPrint('[AuthChecker] resumePendingFinalizations error (non-fatal): $e');
      });
      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const DashBoardScreen()),
        (route) => false,
      );

      // Wait for MapController.init() to finish
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return;

      // ✅ FIX 3 — Check if app was opened by tapping a notification
      final pending = FCMService.pendingMessage;
      if (pending != null) {
        FCMService.pendingMessage = null; // clear so it's not processed twice
        handleNotificationNavigation(pending); // navigate to map + center on walker
      } else {
        // Normal flow — just refresh tracked walk
        context.read<MapController>().refreshTrackedWalk();
      }

    } else {
      // User is not logged in
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image.asset('assets/logo.png', height: 120, width: 120),
              const SizedBox(height: 20),
              CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(
                  Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'SafeWalk',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Checking authentication...',
                style: TextStyle(
                  fontSize: 16,
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}