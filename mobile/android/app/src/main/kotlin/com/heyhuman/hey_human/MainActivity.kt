package com.heyhuman.hey_human

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Alerts should make a sound and pop up, which needs a high-importance
        // channel. Creating one that already exists does nothing.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "heyhuman_alerts", "Agent alerts", NotificationManager.IMPORTANCE_HIGH
            )
            channel.description = "Alerts your AI agents send through Hey Human"
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }
}
