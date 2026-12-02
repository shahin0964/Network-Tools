package com.network.tools.network

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.ScanResult
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import androidx.core.content.ContextCompat
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Inspects active Wi-Fi connection and nearby access points while strictly respecting
 * Android location/nearby permissions, FLAG_INCLUDE_LOCATION_INFO on API 31+, and OS scan throttling.
 */
class WifiInspector(private val context: Context) {

    private val wifiManager: WifiManager
        get() = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager

    private fun hasLocationOrNearbyPermission(): Boolean {
        val fine = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) == PackageManager.PERMISSION_GRANTED
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val nearby = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.NEARBY_WIFI_DEVICES,
            ) == PackageManager.PERMISSION_GRANTED
            return fine || nearby
        }
        return fine
    }

    private fun isLocationEnabled(): Boolean {
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            lm.isLocationEnabled
        } else {
            @Suppress("DEPRECATION")
            lm.isProviderEnabled(LocationManager.GPS_PROVIDER) || lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
    }

    @SuppressLint("MissingPermission")
    private fun fetchWifiInfoWithLocationFlag(): WifiInfo? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        var result: WifiInfo? = null
        val latch = CountDownLatch(1)
        val callback = object : ConnectivityManager.NetworkCallback(FLAG_INCLUDE_LOCATION_INFO) {
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                    result = caps.transportInfo as? WifiInfo
                    latch.countDown()
                }
            }
        }
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .build()
        try {
            cm.registerNetworkCallback(request, callback)
            latch.await(450, TimeUnit.MILLISECONDS)
        } catch (_: Exception) {
        } finally {
            try {
                cm.unregisterNetworkCallback(callback)
            } catch (_: Exception) {}
        }
        return result
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    fun getWifiConnectionInfo(): Map<String, Any?> {
        val wm = wifiManager
        val isWifiEnabled = wm.isWifiEnabled
        val hasPerm = hasLocationOrNearbyPermission()
        val locEnabled = isLocationEnabled()

        var info: WifiInfo? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            fetchWifiInfoWithLocationFlag()
        } else {
            null
        }

        if (info == null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val active = cm.activeNetwork
            val caps = if (active != null) cm.getNetworkCapabilities(active) else null
            if (caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true) {
                info = caps.transportInfo as? WifiInfo
            }
        }
        if (info == null) {
            info = wm.connectionInfo
        }

        val freq = info?.frequency ?: -1
        val rssi = info?.rssi ?: -127
        val linkSpeed = info?.linkSpeed ?: -1
        val isConnected = isWifiEnabled && (rssi > -127 || linkSpeed > 0 || freq > 0)

        val rawSsid = info?.ssid?.removePrefix("\"")?.removeSuffix("\"")
        val ssid = if (!hasPerm || rawSsid.isNullOrBlank() || rawSsid == "<unknown ssid>") null else rawSsid
        val rawBssid = info?.bssid
        val bssid = if (!hasPerm || rawBssid.isNullOrBlank() || rawBssid == "02:00:00:00:00:00") null else rawBssid

        val standard = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            when (info?.wifiStandard) {
                ScanResult.WIFI_STANDARD_11AC -> "Wi-Fi 5 (802.11ac)"
                ScanResult.WIFI_STANDARD_11AX -> "Wi-Fi 6 (802.11ax)"
                ScanResult.WIFI_STANDARD_11BE -> "Wi-Fi 7 (802.11be)"
                ScanResult.WIFI_STANDARD_11N -> "Wi-Fi 4 (802.11n)"
                ScanResult.WIFI_STANDARD_LEGACY -> "Legacy (802.11a/b/g)"
                else -> "Unknown"
            }
        } else {
            null
        }

        return mapOf(
            "isWifiEnabled" to isWifiEnabled,
            "isConnected" to isConnected,
            "hasLocationPermission" to hasPerm,
            "isLocationEnabled" to locEnabled,
            "ssid" to ssid,
            "bssid" to bssid,
            "rssiDbm" to if (rssi <= -127) null else rssi,
            "frequencyMhz" to if (freq <= 0) null else freq,
            "channel" to frequencyToChannel(freq),
            "linkSpeedMbps" to if (linkSpeed <= 0) null else linkSpeed,
            "wifiStandard" to standard,
            "macAddressNote" to "Restricted by Android OS (randomized/unavailable to apps)",
        )
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    fun scanNearbyNetworks(triggerNewScan: Boolean): Map<String, Any?> {
        if (!hasLocationOrNearbyPermission()) {
            throw SecurityException("Location or Nearby Wi-Fi permission is required to scan nearby APs.")
        }
        val wm = wifiManager
        val scanTriggered = if (triggerNewScan) wm.startScan() else false
        val results = wm.scanResults.orEmpty().map { sr ->
            val ssid = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                sr.wifiSsid?.toString()?.removePrefix("\"")?.removeSuffix("\"") ?: ""
            } else {
                sr.SSID ?: ""
            }
            mapOf(
                "ssid" to if (ssid.isBlank()) "<Hidden SSID>" else ssid,
                "bssid" to (sr.BSSID ?: ""),
                "rssiDbm" to sr.level,
                "frequencyMhz" to sr.frequency,
                "channel" to frequencyToChannel(sr.frequency),
                "channelWidthMhz" to channelWidthMhz(sr.channelWidth),
                "capabilities" to (sr.capabilities ?: ""),
            )
        }.sortedByDescending { (it["rssiDbm"] as? Int) ?: -127 }

        return mapOf(
            "scanTriggered" to scanTriggered,
            "throttled" to (triggerNewScan && !scanTriggered),
            "timestampMs" to System.currentTimeMillis(),
            "networks" to results,
        )
    }

    private fun frequencyToChannel(freqMhz: Int): Int? {
        return when {
            freqMhz == 2484 -> 14
            freqMhz in 2412..2472 -> (freqMhz - 2412) / 5 + 1
            freqMhz in 5180..5885 -> (freqMhz - 5180) / 5 + 36
            freqMhz in 5955..7115 -> (freqMhz - 5955) / 5 + 1
            else -> null
        }
    }

    private fun channelWidthMhz(width: Int): Int {
        return when (width) {
            ScanResult.CHANNEL_WIDTH_20MHZ -> 20
            ScanResult.CHANNEL_WIDTH_40MHZ -> 40
            ScanResult.CHANNEL_WIDTH_80MHZ -> 80
            ScanResult.CHANNEL_WIDTH_160MHZ -> 160
            ScanResult.CHANNEL_WIDTH_80MHZ_PLUS_MHZ -> 160
            else -> 20
        }
    }
}
