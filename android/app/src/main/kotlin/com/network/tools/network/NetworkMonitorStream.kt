package com.network.tools.network

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.TrafficStats
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import java.util.Timer
import java.util.TimerTask

/**
 * Streams real-time ConnectivityManager network transitions and TrafficStats byte counters
 * over an EventChannel without background services or invasive permissions.
 */
class NetworkMonitorStream(private val context: Context) : EventChannel.StreamHandler {

    private var eventSink: EventChannel.EventSink? = null
    private var callback: ConnectivityManager.NetworkCallback? = null
    private var timer: Timer? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var lastTotalRx: Long? = null
    private var lastTotalTx: Long? = null
    private var lastSampleMs: Long? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                emitSnapshot(cm, "NETWORK_AVAILABLE")
            }

            override fun onLost(network: Network) {
                emitSnapshot(cm, "NETWORK_LOST")
            }

            override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
                emitSnapshot(cm, "CAPABILITIES_CHANGED")
            }
        }
        callback = cb
        cm.registerDefaultNetworkCallback(cb)

        timer = Timer().apply {
            scheduleAtFixedRate(
                object : TimerTask() {
                    override fun run() {
                        emitSnapshot(cm, "STATS_TICK")
                    }
                },
                0L,
                1000L,
            )
        }
    }

    override fun onCancel(arguments: Any?) {
        timer?.cancel()
        timer = null
        callback?.let {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            try {
                cm.unregisterNetworkCallback(it)
            } catch (_: Exception) {}
        }
        callback = null
        eventSink = null
    }

    private fun emitSnapshot(cm: ConnectivityManager, eventType: String) {
        val active = cm.activeNetwork
        val caps = if (active != null) cm.getNetworkCapabilities(active) else null
        val transport = when {
            active == null || caps == null -> "Disconnected"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "Cellular"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "Ethernet"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "VPN"
            else -> "Other"
        }

        val totalRx = TrafficStats.getTotalRxBytes()
        val totalTx = TrafficStats.getTotalTxBytes()
        val mobileRx = TrafficStats.getMobileRxBytes()
        val mobileTx = TrafficStats.getMobileTxBytes()
        val nowMs = System.currentTimeMillis()

        var rxPerSec = 0L
        var txPerSec = 0L
        val validTotalRx = totalRx != TrafficStats.UNSUPPORTED.toLong()
        val validTotalTx = totalTx != TrafficStats.UNSUPPORTED.toLong()
        val prevRx = lastTotalRx
        val prevTx = lastTotalTx
        val prevMs = lastSampleMs
        if (validTotalRx && validTotalTx && prevRx != null && prevTx != null && prevMs != null) {
            val dtMs = (nowMs - prevMs).coerceAtLeast(1L)
            val dRx = (totalRx - prevRx).coerceAtLeast(0L)
            val dTx = (totalTx - prevTx).coerceAtLeast(0L)
            rxPerSec = (dRx * 1000L) / dtMs
            txPerSec = (dTx * 1000L) / dtMs
        }
        if (validTotalRx && validTotalTx) {
            lastTotalRx = totalRx
            lastTotalTx = totalTx
            lastSampleMs = nowMs
        }

        val payload = mapOf(
            "eventType" to eventType,
            "networkType" to transport,
            "isConnected" to (active != null),
            "isValidated" to (caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) ?: false),
            "totalRxBytes" to if (!validTotalRx) null else totalRx,
            "totalTxBytes" to if (!validTotalTx) null else totalTx,
            "rxBytesPerSec" to rxPerSec,
            "txBytesPerSec" to txPerSec,
            "mobileRxBytes" to if (mobileRx == TrafficStats.UNSUPPORTED.toLong()) null else mobileRx,
            "mobileTxBytes" to if (mobileTx == TrafficStats.UNSUPPORTED.toLong()) null else mobileTx,
            "timestampMs" to nowMs,
        )

        mainHandler.post {
            eventSink?.success(payload)
        }
    }
}
