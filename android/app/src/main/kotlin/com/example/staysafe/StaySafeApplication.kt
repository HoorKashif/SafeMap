package com.example.staysafe

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build

/**
 * Custom Application class that registers FCM notification channels on startup.
 *
 * Android 8.0+ (API 26+) requires notification channels to be created before
 * any notification can be shown. Without channels, FCM notifications are silently
 * dropped on Android 8+.
 *
 * Two channels are registered:
 *   - "safe_walk"       : High importance — for SafeWalk start/end & emergency alerts
 *   - "community_vote"  : Default importance — for incident report community votes
 */
class StaySafeApplication : Application() {

    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            createNotificationChannels()
        }
    }

    private fun createNotificationChannels() {
        val notificationManager =
            getSystemService(NOTIFICATION_SERVICE) as NotificationManager

        // ── Safe Walk channel (high priority — shown as heads-up) ─────────────
        val safeWalkChannel = NotificationChannel(
            "safe_walk",
            "Safe Walk Alerts",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description =
                "Notifications for Safe Walk start, arrival, and emergency alerts"
            enableVibration(true)
            enableLights(true)
        }

        // ── Community Vote channel (default priority) ──────────────────────────
        val communityVoteChannel = NotificationChannel(
            "community_vote",
            "Community Incident Reports",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description =
                "Notifications asking nearby users to verify incident reports"
        }

        notificationManager.createNotificationChannel(safeWalkChannel)
        notificationManager.createNotificationChannel(communityVoteChannel)
    }
}
