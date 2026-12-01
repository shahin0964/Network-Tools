package com.network.tools.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import io.flutter.plugin.common.EventChannel
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.Timer
import java.util.TimerTask
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Local VpnService supporting:
 * - Mode A ("GAME"): per-app allowlisting via Builder.addAllowedApplication(pkg)
 * - Mode B ("ALL_APPS"): device-wide capture with ConnectivityManager UID attribution
 */
class NetworkVpnService : VpnService() {

    companion object {
        const val ACTION_START = "com.network.tools.vpn.START"
        const val ACTION_STOP = "com.network.tools.vpn.STOP"
        const val EXTRA_MODE = "mode" // "GAME" | "ALL_APPS"
        const val EXTRA_TARGET_PKG = "targetPackage"
        const val EXTRA_TARGET_LABEL = "targetLabel"

        private const val CHANNEL_ID = "network_tools_vpn_monitor"
        private const val NOTIFICATION_ID = 1042

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        var currentMode: String = "NONE"
            private set

        @Volatile
        var currentTargetPackage: String? = null
            private set

        private val mainHandler = Handler(Looper.getMainLooper())
        @Volatile
        private var eventSink: EventChannel.EventSink? = null

        val streamHandler = object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                eventSink = events
            }

            override fun onCancel(arguments: Any?) {
                eventSink = null
            }
        }

        fun emitEvent(payload: Map<String, Any?>) {
            mainHandler.post {
                eventSink?.success(payload)
            }
        }
    }

    private var tunInterface: ParcelFileDescriptor? = null
    private var forwarder: TrafficForwarder? = null
    private val active = AtomicBoolean(false)
    private var readerThread: Thread? = null
    private var aggregatorTimer: Timer? = null

    private val flowTracker = FlowTracker()
    private val latencyEngine = LatencyEngine()
    private lateinit var appAttribution: AppAttribution

    override fun onCreate() {
        super.onCreate()
        appAttribution = AppAttribution(applicationContext)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopVpn("STOPPED")
            return START_NOT_STICKY
        }

        val mode = intent?.getStringExtra(EXTRA_MODE) ?: "ALL_APPS"
        val targetPkg = intent?.getStringExtra(EXTRA_TARGET_PKG)
        val targetLabel = intent?.getStringExtra(EXTRA_TARGET_LABEL)

        startVpn(mode, targetPkg, targetLabel)
        return START_STICKY
    }

    private fun startVpn(mode: String, targetPkg: String?, targetLabel: String?) {
        if (active.get()) {
            stopVpn("RESTARTING")
        }

        val notif = buildNotification(mode, targetLabel ?: targetPkg)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notif)
        }

        val builder = Builder()
            .setSession("Network Tools Monitor")
            .setMtu(1500)
            .addAddress("10.10.10.2", 32)
            .addRoute("0.0.0.0", 0)
            .addDnsServer("1.1.1.1")
            .addDnsServer("8.8.8.8")

        if (mode == "GAME" && !targetPkg.isNullOrBlank()) {
            try {
                builder.addAllowedApplication(targetPkg)
            } catch (e: Exception) {
                emitEvent(mapOf("event" to "ERROR", "message" to "App not found: $targetPkg"))
                stopVpn("ERROR")
                return
            }
        } else {
            try {
                builder.addDisallowedApplication(packageName)
            } catch (_: Exception) {}
        }

        val pfd = try {
            builder.establish()
        } catch (e: Exception) {
            emitEvent(mapOf("event" to "ERROR", "message" to (e.message ?: "Failed to establish VPN")))
            stopVpn("ERROR")
            return
        }

        if (pfd == null) {
            emitEvent(mapOf("event" to "PERMISSION_DENIED", "message" to "VPN interface not established"))
            stopVpn("PERMISSION_DENIED")
            return
        }

        tunInterface = pfd
        currentMode = mode
        currentTargetPackage = targetPkg
        isRunning = true
        active.set(true)
        flowTracker.clear()
        latencyEngine.clear()

        val tunIn = FileInputStream(pfd.fileDescriptor)
        val tunOut = FileOutputStream(pfd.fileDescriptor)
        val fwd = TrafficForwarder(this, flowTracker, tunOut).also { it.start() }
        forwarder = fwd

        emitEvent(
            mapOf(
                "event" to "STATE_CHANGED",
                "running" to true,
                "mode" to mode,
                "targetPackage" to targetPkg,
            ),
        )

        readerThread = Thread({
            val buf = ByteArray(32768)
            while (active.get()) {
                try {
                    val len = tunIn.read(buf)
                    if (len <= 0) continue
                    val packet = PacketParser.parse(buf, len) ?: continue
                    val identity = if (mode == "GAME" && !targetPkg.isNullOrBlank()) {
                        AppIdentity(0, targetPkg, targetLabel ?: targetPkg)
                    } else {
                        appAttribution.resolveConnectionOwner(
                            protocol = packet.protocol,
                            localIp = packet.srcIp,
                            localPort = packet.srcPort,
                            remoteIp = packet.dstIp,
                            remotePort = packet.dstPort,
                        )
                    }
                    flowTracker.recordOutgoing(
                        packet = packet,
                        uid = identity.uid,
                        packageName = identity.packageName,
                        appLabel = identity.appLabel,
                    )
                    fwd.forwardOutgoing(packet, buf)
                } catch (_: Exception) {
                    if (!active.get()) break
                }
            }
        }, "NetTools-TunReader").apply { start() }

        aggregatorTimer = Timer().apply {
            scheduleAtFixedRate(
                object : TimerTask() {
                    override fun run() {
                        if (!active.get()) return
                        flowTracker.pruneOldClosed()
                        val flows = flowTracker.snapshotFlows()
                        latencyEngine.probeActiveIps(flows)
                        emitEvent(
                            mapOf(
                                "event" to "SNAPSHOT",
                                "running" to true,
                                "mode" to currentMode,
                                "targetPackage" to currentTargetPackage,
                                "flows" to flows.map { it.toMap() },
                                "latencies" to latencyEngine.snapshot(),
                                "timestampMs" to System.currentTimeMillis(),
                            ),
                        )
                    }
                },
                1000L,
                1500L,
            )
        }
    }

    override fun onRevoke() {
        stopVpn("REVOKED")
        super.onRevoke()
    }

    override fun onDestroy() {
        stopVpn("STOPPED")
        super.onDestroy()
    }

    private fun stopVpn(reason: String) {
        val wasRunning = active.getAndSet(false)
        isRunning = false
        currentMode = "NONE"
        currentTargetPackage = null

        aggregatorTimer?.cancel()
        aggregatorTimer = null
        forwarder?.stop()
        forwarder = null
        try {
            tunInterface?.close()
        } catch (_: Exception) {}
        tunInterface = null

        if (wasRunning) {
            emitEvent(
                mapOf(
                    "event" to if (reason == "REVOKED") "VPN_REVOKED" else "STATE_CHANGED",
                    "running" to false,
                    "reason" to reason,
                ),
            )
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun buildNotification(mode: String, target: String?): Notification {
        val mgr = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(
                CHANNEL_ID,
                "Network Monitor VPN",
                NotificationManager.IMPORTANCE_LOW,
            )
            mgr.createNotificationChannel(ch)
        }

        val stopIntent = Intent(this, NetworkVpnService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            0,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val text = if (mode == "GAME" && target != null) {
            "Game Monitor active: $target"
        } else {
            "All Apps Network Monitor active"
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        return builder
            .setContentTitle("Network Tools")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_sys_upload_done)
            .setOngoing(true)
            .addAction(
                Notification.Action.Builder(null, "Stop", stopPending).build(),
            )
            .build()
    }
}
