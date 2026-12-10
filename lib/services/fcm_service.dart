// lib/services/fcm_service.dart

import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FCMService {
  FCMService._();
  static final FCMService instance = FCMService._();

  // ✅ Stores notification tapped from terminated state.
  // Processed by auth_checker_screen after login check.
  static RemoteMessage? pendingMessage;

  final _messaging = FirebaseMessaging.instance;
  final _supabase = Supabase.instance.client;

  // ✅ Keep a reference to the token-refresh subscription so we can cancel
  //    before re-subscribing — prevents duplicate saves across logins.
  StreamSubscription<String>? _tokenRefreshSub;

  // ── Call this after user logs in ──────────────────────────────────────────
  Future<void> saveTokenToSupabase() async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) {
        debugPrint('[FCM] saveTokenToSupabase: no authenticated user');
        return;
      }

      // ✅ Cancel any previous onTokenRefresh listener before setting a new one.
      //    Without this, every login/app-open adds another listener — causing
      //    duplicate Supabase writes and a memory leak.
      await _tokenRefreshSub?.cancel();
      _tokenRefreshSub = null;

      // ── Get FCM token with retry ───────────────────────────────────────────
      // On some devices (especially fresh installs or after clearing app data)
      // getToken() returns null on the first call. Retry once after a short
      // delay to handle transient failures.
      String? token = await _messaging.getToken();
      if (token == null) {
        debugPrint('[FCM] getToken() returned null — retrying in 3 s…');
        await Future.delayed(const Duration(seconds: 3));
        token = await _messaging.getToken();
      }

      if (token == null) {
        debugPrint('[FCM] ❌ Could not retrieve FCM token after retry');
        return;
      }

      // Assign to a final local so Dart flow analysis treats it as non-nullable.
      final resolvedToken = token;
      await _saveToken(uid, resolvedToken);

      // ✅ Subscribe to token refreshes — store the subscription so it can be
      //    cancelled on the next call, preventing multiple simultaneous listeners.
      _tokenRefreshSub = _messaging.onTokenRefresh.listen((newToken) async {
        final currentUid = _supabase.auth.currentUser?.id;
        if (currentUid == null) return;
        await _saveToken(currentUid, newToken);
      });

    } catch (e) {
      debugPrint('[FCM] ❌ saveTokenToSupabase error: $e');
    }
  }

  // ── Helper: write token to Supabase profiles table ────────────────────────
  Future<void> _saveToken(String uid, String token) async {
    try {
      await _supabase
          .from('profiles')
          .update({'fcm_token': token})
          .eq('id', uid);
      debugPrint('[FCM] ✅ Token saved for uid $uid: ${token.substring(0, 10)}…');
    } catch (e) {
      debugPrint('[FCM] ❌ _saveToken error: $e');
    }
  }

  // ── Call this when user logs out ──────────────────────────────────────────
  Future<void> clearTokenInSupabase() async {
    try {
      // Cancel the token-refresh listener on logout
      await _tokenRefreshSub?.cancel();
      _tokenRefreshSub = null;

      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) return;

      await _supabase
          .from('profiles')
          .update({'fcm_token': null})
          .eq('id', uid);

      debugPrint('[FCM] ✅ Token cleared for uid: $uid');
    } catch (e) {
      debugPrint('[FCM] ❌ clearTokenInSupabase error: $e');
    }
  }
}