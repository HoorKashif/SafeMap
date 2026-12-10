// lib/services/notification_service.dart

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final _supabase = Supabase.instance.client;

  // ── OAuth2 token cache ────────────────────────────────
  // Re-using the access token for 55 minutes avoids making a new network
  // request to Google's token endpoint for every single notification.
  // (Google tokens are valid for 60 minutes; we refresh 5 min early.)
  String? _cachedToken;
  DateTime? _tokenExpiry;

  // ── Service account cache ─────────────────────────────
  // Parsed once from assets/service_account.json to avoid repeated I/O.
  Map<String, dynamic>? _serviceAccountJson;
  String? _projectId;

  // ── Load & cache service account ─────────────────────
  Future<Map<String, dynamic>> _loadServiceAccount() async {
    if (_serviceAccountJson != null) return _serviceAccountJson!;
    final jsonString = await rootBundle.loadString('assets/service_account.json');
    _serviceAccountJson = json.decode(jsonString) as Map<String, dynamic>;
    _projectId = _serviceAccountJson!['project_id'] as String;
    debugPrint('[FCM] Service account loaded for project: $_projectId');
    return _serviceAccountJson!;
  }

  // ── Get OAuth2 access token (cached) ─────────────────
  Future<String?> _getAccessToken() async {
    // Return cached token if still valid
    if (_cachedToken != null &&
        _tokenExpiry != null &&
        DateTime.now().isBefore(_tokenExpiry!)) {
      debugPrint('[FCM] Using cached access token (expires: $_tokenExpiry)');
      return _cachedToken;
    }

    try {
      final jsonMap = await _loadServiceAccount();
      final credentials = ServiceAccountCredentials.fromJson(jsonMap);
      final scopes = ['https://www.googleapis.com/auth/firebase.messaging'];

      debugPrint('[FCM] Fetching new OAuth2 access token…');
      final client = await clientViaServiceAccount(credentials, scopes);
      final token = client.credentials.accessToken.data;
      client.close();

      // Cache for 55 minutes
      _cachedToken = token;
      _tokenExpiry = DateTime.now().add(const Duration(minutes: 55));
      debugPrint('[FCM] New access token obtained, cached until $_tokenExpiry');
      return token;
    } catch (e, st) {
      debugPrint('[FCM] ❌ _getAccessToken failed: $e\n$st');
      // Clear stale cache on error
      _cachedToken = null;
      _tokenExpiry = null;
      return null;
    }
  }

  // ── Send notification to a single FCM token ───────────────────────────────
  Future<bool> _sendToToken({
    required String fcmToken,
    required String title,
    required String body,
    required Map<String, String> data,
    required String channelId,
  }) async {
    try {
      final accessToken = await _getAccessToken();
      if (accessToken == null) {
        debugPrint('[FCM] ❌ Cannot send — no access token available');
        return false;
      }

      await _loadServiceAccount(); // ensure _projectId is set
      final url = Uri.parse(
        'https://fcm.googleapis.com/v1/projects/$_projectId/messages:send',
      );

      final payload = {
        'message': {
          'token': fcmToken,
          'notification': {
            'title': title,
            'body': body,
          },
          'data': data,
          'android': {
            'priority': 'high',
            'notification': {
              'sound': 'default',
              'click_action': 'FLUTTER_NOTIFICATION_CLICK',
              'channel_id': channelId,
              // Force heads-up notification on Android 8+
              'notification_priority': 'PRIORITY_HIGH',
              'visibility': 'PUBLIC',
            },
          },
          'apns': {
            'headers': {
              'apns-priority': '10',
            },
            'payload': {
              'aps': {
                'sound': 'default',
                'badge': 1,
              },
            },
          },
        },
      };

      final response = await http.post(
        url,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: json.encode(payload),
      );

      if (response.statusCode == 200) {
        debugPrint('[FCM] ✅ Notification sent to token: ${fcmToken.substring(0, 10)}…');
        return true;
      } else {
        debugPrint(
          '[FCM] ❌ Send failed [${response.statusCode}]: ${response.body}',
        );
        // If the token is invalid/unregistered, invalidate cached access token so
        // next call fetches a fresh one (avoids stale token masking real errors).
        if (response.statusCode == 401) {
          _cachedToken = null;
          _tokenExpiry = null;
          debugPrint('[FCM] Access token invalidated — will refresh on next call');
        }
        return false;
      }
    } catch (e, st) {
      debugPrint('[FCM] ❌ _sendToToken exception: $e\n$st');
      return false;
    }
  }

  // ── Fetch guardian FCM tokens from Supabase ───────────────────────────────
  Future<List<String>> _fetchGuardianTokens(List<String> profileIds) async {
    if (profileIds.isEmpty) return [];
    try {
      final rows = await _supabase
          .from('profiles')
          .select('fcm_token')
          .inFilter('id', profileIds);

      final tokens = rows
          .map((r) => r['fcm_token'] as String?)
          .where((t) => t != null && t.isNotEmpty)
          .cast<String>()
          .toList();

      debugPrint(
        '[FCM] Found ${tokens.length}/${profileIds.length} guardian tokens',
      );
      return tokens;
    } catch (e) {
      debugPrint('[FCM] ❌ _fetchGuardianTokens error: $e');
      return [];
    }
  }

  // ── Send Safe Walk STARTED notification to all guardians ──────────────────
  Future<void> notifyGuardiansSafeWalkStarted({
    required String walkId,
    required String walkerName,
    required String destination,
    required List<String> guardianProfileIds,
  }) async {
    if (guardianProfileIds.isEmpty) return;
    debugPrint('[FCM] notifyGuardiansSafeWalkStarted → $guardianProfileIds');

    final tokens = await _fetchGuardianTokens(guardianProfileIds);
    if (tokens.isEmpty) {
      debugPrint('[FCM] ⚠️ No guardian tokens found — notification not sent');
      return;
    }

    int sent = 0;
    for (final token in tokens) {
      final ok = await _sendToToken(
        fcmToken: token,
        title: '🛡️ Safe Walk Started',
        body: '$walkerName started a Safe Walk to $destination. Tap to track.',
        channelId: 'safe_walk',
        data: {
          'type': 'safe_walk_started',
          'walk_id': walkId,
          'screen': 'map',
        },
      );
      if (ok) sent++;
    }
    debugPrint('[FCM] Safe Walk Started: $sent/${tokens.length} notifications sent');
  }

  // ── Send Safe Walk ENDED notification ─────────────────────────────────────
  Future<void> notifyGuardiansSafeWalkEnded({
    required String walkerName,
    required List<String> guardianProfileIds,
  }) async {
    if (guardianProfileIds.isEmpty) return;
    debugPrint('[FCM] notifyGuardiansSafeWalkEnded → $guardianProfileIds');

    final tokens = await _fetchGuardianTokens(guardianProfileIds);
    if (tokens.isEmpty) {
      debugPrint('[FCM] ⚠️ No guardian tokens found — notification not sent');
      return;
    }

    int sent = 0;
    for (final token in tokens) {
      final ok = await _sendToToken(
        fcmToken: token,
        title: '✅ Safe Walk Ended',
        body: '$walkerName has arrived safely!',
        channelId: 'safe_walk',
        data: {
          'type': 'safe_walk_ended',
          'screen': 'map',
        },
      );
      if (ok) sent++;
    }
    debugPrint('[FCM] Safe Walk Ended: $sent/${tokens.length} notifications sent');
  }

  // ── Send Emergency notification ────────────────────────────────────────────
  Future<void> notifyGuardiansEmergency({
    required String walkerName,
    required double lat,
    required double lng,
    required List<String> guardianProfileIds,
  }) async {
    if (guardianProfileIds.isEmpty) return;
    debugPrint('[FCM] notifyGuardiansEmergency → $guardianProfileIds');

    final tokens = await _fetchGuardianTokens(guardianProfileIds);
    if (tokens.isEmpty) {
      debugPrint('[FCM] ⚠️ No guardian tokens found — notification not sent');
      return;
    }

    int sent = 0;
    for (final token in tokens) {
      final ok = await _sendToToken(
        fcmToken: token,
        title: '🚨 EMERGENCY ALERT',
        body: '$walkerName needs immediate help! Tap to see location.',
        channelId: 'safe_walk',
        data: {
          'type': 'emergency',
          'lat': lat.toString(),
          'lng': lng.toString(),
          'screen': 'map',
        },
      );
      if (ok) sent++;
    }
    debugPrint('[FCM] Emergency: $sent/${tokens.length} notifications sent');
  }

  // ── Send Nearby SOS notification ──────────────────────────────────────────
  Future<void> notifyNearbyUsersSOS({
    required double lat,
    required double lng,
    required List<String> fcmTokens,
  }) async {
    if (fcmTokens.isEmpty) return;
    debugPrint('[FCM] notifyNearbyUsersSOS → ${fcmTokens.length} users');

    int sent = 0;
    for (final token in fcmTokens) {
      final ok = await _sendToToken(
        fcmToken: token,
        title: '🚨 NEARBY SOS ALERT',
        body: 'A nearby SafeMap user has triggered an SOS alert! Tap to open map.',
        channelId: 'safe_walk',
        data: {
          'type': 'nearby_sos',
          'lat': lat.toString(),
          'lng': lng.toString(),
          'screen': 'map',
        },
      );
      if (ok) sent++;
    }
    debugPrint('[FCM] Nearby SOS: $sent/${fcmTokens.length} notifications sent');
  }

  // ── Send Community Vote notification ──────────────────────────────────────
  /// Sends "Did you witness this?" notifications to nearby users so they
  /// can confirm or deny a newly submitted incident report.
  ///
  /// Called exclusively by [CommunityVoteService.notifyNearbyUsers].
  Future<void> notifyNearbyUsersCommunityVote({
    required String reportId,
    required String categoryName,
    required String description,
    required List<String> fcmTokens,
  }) async {
    if (fcmTokens.isEmpty) return;
    debugPrint(
      '[FCM] notifyNearbyUsersCommunityVote → ${fcmTokens.length} users '
      'for report $reportId',
    );

    int sent = 0;
    for (final token in fcmTokens) {
      final ok = await _sendToToken(
        fcmToken: token,
        title: '🔍 Incident Near You — Did You See This?',
        body: '${_capitalize(categoryName)}: $description',
        channelId: 'community_vote',
        data: {
          'type': 'community_vote',
          'report_id': reportId,
          'category_name': categoryName,
          'description': description,
          'screen': 'vote',
        },
      );
      if (ok) sent++;
    }
    debugPrint(
      '[FCM] Community Vote: $sent/${fcmTokens.length} notifications sent',
    );
  }

  // ── Helper ────────────────────────────────────────────────────────────────
  String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}