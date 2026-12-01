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
                2000L,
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

        val payload = mapOf(
            "eventType" to eventType,
            "networkType" to transport,
            "isConnected" to (active != null),
            "isValidated" to (caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) ?: false),
            "totalRxBytes" to if (totalRx == TrafficStats.UNSUPPORTED.toLong()) null else totalRx,
            "totalTxBytes" to if (totalTx == TrafficStats.UNSUPPORTED.toLong()) null else totalTx,
            "mobileRxBytes" to if (mobileRx == TrafficStats.UNSUPPORTED.toLong()) null else mobileRx,
            "mobileTxBytes" to if (mobileTx == TrafficStats.UNSUPPORTED.toLong()) null else mobileTx,
            "timestampMs" to System.currentTimeMillis(),
        )

        mainHandler.post {
            eventSink?.success(payload)
        }
    }
}
