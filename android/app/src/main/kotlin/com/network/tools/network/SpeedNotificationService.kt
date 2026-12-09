package com.network.tools.network

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.TrafficStats
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.graphics.drawable.IconCompat
import com.network.tools.MainActivity
import java.util.Timer
import java.util.TimerTask

/**
 * Lightweight Foreground Service that displays real-time device Download/Upload speed
 * in the Android status bar and notification shade (no VPN, no root).
 */
class SpeedNotificationService : Service() {

    companion object {
        const val ACTION_START = "com.network.tools.SPEED_NOTIF_START"
        const val ACTION_STOP = "com.network.tools.SPEED_NOTIF_STOP"
        const val ACTION_UPDATE_UNIT = "com.network.tools.SPEED_NOTIF_UNIT"
        const val EXTRA_UNIT = "unit"

        private const val CHANNEL_ID = "network_tools_live_speed"
        private const val NOTIF_ID = 4202

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        var currentUnit: String = "auto_bytes"
            private set
    }

    private var timer: Timer? = null
    private var lastRx: Long = -1L
    private var lastTx: Long = -1L
    private var lastTsMs: Long = 0L
    private var sessionStartRx: Long = -1L
    private var sessionStartTx: Long = -1L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopTracking()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_UPDATE_UNIT -> {
                intent.getStringExtra(EXTRA_UNIT)?.let { currentUnit = it }
                if (isRunning) {
                    emitNotificationUpdate()
                }
                return START_STICKY
            }
            else -> {
                intent?.getStringExtra(EXTRA_UNIT)?.let { currentUnit = it }
                startTracking()
                return START_STICKY
            }
        }
    }

    override fun onDestroy() {
        stopTracking()
        super.onDestroy()
    }

    private fun startTracking() {
        createChannel()
        val initialNotif = buildNotification(
            title = "Starting live speed meter...",
            body = "Monitoring Wi-Fi & Mobile Data",
            topLine = "0",
            bottomLine = "KB/s",
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIF_ID, initialNotif, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, initialNotif)
        }

        isRunning = true
        val rxNow = TrafficStats.getTotalRxBytes()
        val txNow = TrafficStats.getTotalTxBytes()
        lastRx = rxNow
        lastTx = txNow
        sessionStartRx = rxNow
        sessionStartTx = txNow
        lastTsMs = System.currentTimeMillis()

        timer?.cancel()
        timer = Timer().apply {
            scheduleAtFixedRate(
                object : TimerTask() {
                    override fun run() {
                        emitNotificationUpdate()
                    }
                },
                1000L,
                1000L,
            )
        }
    }

    private fun stopTracking() {
        isRunning = false
        timer?.cancel()
        timer = null
        try {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } catch (_: Exception) {}
    }

    private fun emitNotificationUpdate() {
        if (!isRunning) return
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val active = cm.activeNetwork
        val caps = if (active != null) cm.getNetworkCapabilities(active) else null
        val transport = when {
            active == null || caps == null -> null
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "Mobile Data"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "Ethernet"
            else -> "Connected"
        }

        val rxNow = TrafficStats.getTotalRxBytes()
        val txNow = TrafficStats.getTotalTxBytes()
        val nowMs = System.currentTimeMillis()

        var rxPerSec = 0L
        var txPerSec = 0L
        if (rxNow >= 0L && txNow >= 0L && lastRx >= 0L && lastTx >= 0L && lastTsMs > 0L) {
            val dtMs = (nowMs - lastTsMs).coerceAtLeast(1L)
            rxPerSec = ((rxNow - lastRx).coerceAtLeast(0L) * 1000L) / dtMs
            txPerSec = ((txNow - lastTx).coerceAtLeast(0L) * 1000L) / dtMs
        }
        if (rxNow >= 0L && txNow >= 0L) {
            lastRx = rxNow
            lastTx = txNow
            lastTsMs = nowMs
        }

        val sessionRx = if (rxNow >= 0L && sessionStartRx >= 0L) (rxNow - sessionStartRx).coerceAtLeast(0L) else 0L
        val sessionTx = if (txNow >= 0L && sessionStartTx >= 0L) (txNow - sessionStartTx).coerceAtLeast(0L) else 0L

        val notif = if (transport == null) {
            buildNotification(
                title = "Offline • No Wi-Fi / Mobile Data",
                body = "Waiting for network connection...",
                topLine = "OFF",
                bottomLine = "NET",
            )
        } else {
            val totalPerSec = rxPerSec + txPerSec
            val iconPair = formatCompactIcon(totalPerSec, currentUnit)
            val dlStr = formatSpeed(rxPerSec, currentUnit)
            val ulStr = formatSpeed(txPerSec, currentUnit)
            buildNotification(
                title = "↓ $dlStr   ↑ $ulStr",
                body = "$transport • Session: ↓ ${formatBytes(sessionRx)}  ↑ ${formatBytes(sessionTx)}",
                topLine = iconPair.first,
                bottomLine = iconPair.second,
            )
        }

        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIF_ID, notif)
    }

    private fun buildNotification(
        title: String,
        body: String,
        topLine: String,
        bottomLine: String,
    ): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            10,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val stopIntent = Intent(this, SpeedNotificationService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            11,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(body)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(openPending)
            .addAction(0, "Stop", stopPending)

        try {
            val bmp = renderSpeedIconBitmap(topLine, bottomLine)
            builder.setSmallIcon(IconCompat.createWithBitmap(bmp))
        } catch (_: Exception) {
            builder.setSmallIcon(applicationInfo.icon)
        }

        return builder.build()
    }

    private fun renderSpeedIconBitmap(topLine: String, bottomLine: String): Bitmap {
        val size = 96
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)

        val topPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textAlign = Paint.Align.CENTER
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            textSize = if (topLine.length >= 4) 38f else 46f
        }
        val bottomPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textAlign = Paint.Align.CENTER
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            textSize = 28f
        }

        canvas.drawText(topLine, size / 2f, 48f, topPaint)
        canvas.drawText(bottomLine, size / 2f, 84f, bottomPaint)
        return bmp
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Live Internet Speed Meter",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Displays real-time Download & Upload speed in the status bar"
                setShowBadge(false)
            }
            nm.createNotificationChannel(channel)
        }
    }

    private fun formatSpeed(bytesPerSec: Long, unit: String): String {
        val b = bytesPerSec.toDouble()
        return when (unit) {
            "mb_s" -> String.format("%.2f MB/s", b / (1024.0 * 1024.0))
            "kb_s" -> String.format("%.1f KB/s", b / 1024.0)
            "mbps" -> String.format("%.2f Mbps", (b * 8.0) / 1_000_000.0)
            "kbps" -> String.format("%.0f Kbps", (b * 8.0) / 1000.0)
            "auto_bits" -> {
                val bits = b * 8.0
                when {
                    bits >= 1_000_000.0 -> String.format("%.2f Mbps", bits / 1_000_000.0)
                    bits >= 1000.0 -> String.format("%.0f Kbps", bits / 1000.0)
                    else -> "${bits.toLong()} bps"
                }
            }
            else -> {
                // auto_bytes
                when {
                    b >= 1024.0 * 1024.0 -> String.format("%.2f MB/s", b / (1024.0 * 1024.0))
                    b >= 1024.0 -> String.format("%.1f KB/s", b / 1024.0)
                    else -> "${bytesPerSec} B/s"
                }
            }
        }
    }

    private fun formatCompactIcon(bytesPerSec: Long, unit: String): Pair<String, String> {
        val b = bytesPerSec.toDouble()
        return when (unit) {
            "mb_s" -> Pair(String.format("%.1f", b / (1024.0 * 1024.0)), "MB/s")
            "kb_s" -> Pair("${(b / 1024.0).toLong()}", "KB/s")
            "mbps" -> Pair(String.format("%.1f", (b * 8.0) / 1_000_000.0), "Mbps")
            "kbps" -> Pair("${((b * 8.0) / 1000.0).toLong()}", "Kbps")
            "auto_bits" -> {
                val bits = b * 8.0
                if (bits >= 1_000_000.0) Pair(String.format("%.1f", bits / 1_000_000.0), "Mbps")
                else Pair("${(bits / 1000.0).toLong()}", "Kbps")
            }
            else -> {
                if (b >= 1024.0 * 1024.0) Pair(String.format("%.1f", b / (1024.0 * 1024.0)), "MB/s")
                else Pair("${(b / 1024.0).toLong()}", "KB/s")
            }
        }
    }

    private fun formatBytes(bytes: Long): String {
        return when {
            bytes < 1024L -> "$bytes B"
            bytes < 1024L * 1024L -> String.format("%.1f KB", bytes / 1024.0)
            bytes < 1024L * 1024L * 1024L -> String.format("%.1f MB", bytes / (1024.0 * 1024.0))
            else -> String.format("%.2f GB", bytes / (1024.0 * 1024.0 * 1024.0))
        }
    }
}
