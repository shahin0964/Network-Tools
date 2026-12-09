package com.network.tools.platform

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.net.VpnService
import android.os.Build
import com.network.tools.network.AppUsageStatsInspector
import com.network.tools.network.CellularInspector
import com.network.tools.network.IcmpPingEngine
import com.network.tools.network.LinkInfoProvider
import com.network.tools.network.NetworkMonitorStream
import com.network.tools.network.SpeedNotificationService
import com.network.tools.network.WifiInspector
import com.network.tools.vpn.AppAttribution
import com.network.tools.vpn.NetworkVpnService
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Central platform-channel bridge between Flutter and Android native networking APIs.
 */
class NativeBridgeHandler(
    private val context: Context,
    private val messenger: BinaryMessenger,
    private val activityProvider: () -> Activity? = { null },
) : MethodChannel.MethodCallHandler {

    companion object {
        const val METHOD_CHANNEL = "com.network.tools/native"
        const val MONITOR_EVENT_CHANNEL = "com.network.tools/monitor"
        const val VPN_EVENT_CHANNEL = "com.network.tools/vpn_events"
        private const val REQ_VPN_PREPARE = 9001
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val linkInfoProvider = LinkInfoProvider(context)
    private val wifiInspector = WifiInspector(context)
    private val cellularInspector = CellularInspector(context)
    private val icmpPingEngine = IcmpPingEngine()
    private val monitorStream = NetworkMonitorStream(context)
    private val appAttribution = AppAttribution(context)
    private val appUsageStatsInspector = AppUsageStatsInspector(context)

    private var methodChannel: MethodChannel? = null
    private var monitorEventChannel: EventChannel? = null
    private var vpnEventChannel: EventChannel? = null

    private var pendingVpnStartArgs: Triple<String, String?, String?>? = null
    private var pendingVpnResult: MethodChannel.Result? = null

    fun register() {
        methodChannel = MethodChannel(messenger, METHOD_CHANNEL).apply {
            setMethodCallHandler(this@NativeBridgeHandler)
        }
        monitorEventChannel = EventChannel(messenger, MONITOR_EVENT_CHANNEL).apply {
            setStreamHandler(monitorStream)
        }
        vpnEventChannel = EventChannel(messenger, VPN_EVENT_CHANNEL).apply {
            setStreamHandler(NetworkVpnService.streamHandler)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        scope.launch {
            try {
                when (call.method) {
                    "getSdkInfo" -> {
                        val info = mapOf(
                            "sdkInt" to Build.VERSION.SDK_INT,
                            "release" to Build.VERSION.RELEASE,
                            "manufacturer" to Build.MANUFACTURER,
                            "model" to Build.MODEL,
                        )
                        launchMain { result.success(info) }
                    }
                    "getNetworkLinkInfo" -> {
                        val info = linkInfoProvider.getNetworkLinkInfo()
                        launchMain { result.success(info) }
                    }
                    "getWifiInfo" -> {
                        val info = wifiInspector.getWifiConnectionInfo()
                        launchMain { result.success(info) }
                    }
                    "scanWifiNetworks" -> {
                        val trigger = call.argument<Boolean>("triggerNewScan") ?: true
                        val scan = wifiInspector.scanNearbyNetworks(trigger)
                        launchMain { result.success(scan) }
                    }
                    "getCellularInfo" -> {
                        val info = cellularInspector.getCellularInfo()
                        launchMain { result.success(info) }
                    }
                    "pingOnce" -> {
                        val host = call.argument<String>("host") ?: ""
                        val seq = call.argument<Int>("seq") ?: 1
                        val timeoutMs = call.argument<Int>("timeoutMs") ?: 2000
                        val ttl = call.argument<Int>("ttl")
                        val res = icmpPingEngine.pingOnce(host, seq, timeoutMs, ttl)
                        launchMain { result.success(res) }
                    }
                    "getInstalledApps" -> {
                        val includeIcons = call.argument<Boolean>("includeIcons") ?: false
                        val apps = appAttribution.getInstalledApps(includeIcons)
                        launchMain { result.success(apps) }
                    }
                    "getVpnStatus" -> {
                        launchMain {
                            result.success(
                                mapOf(
                                    "running" to NetworkVpnService.isRunning,
                                    "mode" to NetworkVpnService.currentMode,
                                    "targetPackage" to NetworkVpnService.currentTargetPackage,
                                ),
                            )
                        }
                    }
                    "startVpnMonitor" -> {
                        val mode = call.argument<String>("mode") ?: "ALL_APPS"
                        val targetPkg = call.argument<String>("targetPackage")
                        val targetLabel = call.argument<String>("targetLabel")
                        launchMain {
                            handleStartVpn(mode, targetPkg, targetLabel, result)
                        }
                    }
                    "stopVpnMonitor" -> {
                        launchMain {
                            val stopIntent = Intent(context, NetworkVpnService::class.java).apply {
                                action = NetworkVpnService.ACTION_STOP
                            }
                            context.startService(stopIntent)
                            result.success(true)
                        }
                    }
                    "hasUsageAccess" -> {
                        val granted = appUsageStatsInspector.hasUsageAccess()
                        launchMain { result.success(mapOf("granted" to granted)) }
                    }
                    "openUsageAccessSettings" -> {
                        launchMain {
                            val opened = appUsageStatsInspector.openUsageAccessSettings()
                            result.success(mapOf("opened" to opened))
                        }
                    }
                    "getAppNetworkUsage" -> {
                        val hours = call.argument<Int>("windowHours") ?: 24
                        val data = appUsageStatsInspector.getPerAppNetworkUsage(hours)
                        launchMain { result.success(data) }
                    }
                    "startSpeedNotification" -> {
                        val unit = call.argument<String>("unit") ?: "auto_bytes"
                        launchMain {
                            val svcIntent = Intent(context, SpeedNotificationService::class.java).apply {
                                action = SpeedNotificationService.ACTION_START
                                putExtra(SpeedNotificationService.EXTRA_UNIT, unit)
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                context.startForegroundService(svcIntent)
                            } else {
                                context.startService(svcIntent)
                            }
                            result.success(mapOf("running" to true))
                        }
                    }
                    "stopSpeedNotification" -> {
                        launchMain {
                            val svcIntent = Intent(context, SpeedNotificationService::class.java).apply {
                                action = SpeedNotificationService.ACTION_STOP
                            }
                            context.startService(svcIntent)
                            result.success(mapOf("running" to false))
                        }
                    }
                    "updateSpeedNotificationUnit" -> {
                        val unit = call.argument<String>("unit") ?: "auto_bytes"
                        launchMain {
                            if (SpeedNotificationService.isRunning) {
                                val svcIntent = Intent(context, SpeedNotificationService::class.java).apply {
                                    action = SpeedNotificationService.ACTION_UPDATE_UNIT
                                    putExtra(SpeedNotificationService.EXTRA_UNIT, unit)
                                }
                                context.startService(svcIntent)
                            }
                            result.success(mapOf("unit" to unit))
                        }
                    }
                    "isSpeedNotificationRunning" -> {
                        launchMain {
                            result.success(
                                mapOf(
                                    "running" to SpeedNotificationService.isRunning,
                                    "unit" to SpeedNotificationService.currentUnit,
                                ),
                            )
                        }
                    }
                    "openExternalUrl" -> {
                        val url = call.argument<String>("url")?.trim() ?: ""
                        val allowed = url.startsWith("https://") || url.startsWith("http://") || url.startsWith("mailto:")
                        launchMain {
                            if (!allowed) {
                                result.success(mapOf("opened" to false))
                                return@launchMain
                            }
                            try {
                                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                context.startActivity(intent)
                                result.success(mapOf("opened" to true))
                            } catch (_: Exception) {
                                result.success(mapOf("opened" to false))
                            }
                        }
                    }
                    else -> launchMain { result.notImplemented() }
                }
            } catch (e: SecurityException) {
                launchMain {
                    result.error("PERMISSION_DENIED", e.message ?: "Android permission denied", null)
                }
            } catch (e: Exception) {
                launchMain {
                    result.error("NATIVE_ERROR", e.message ?: "Unexpected native error", null)
                }
            }
        }
    }

    private fun handleStartVpn(
        mode: String,
        targetPkg: String?,
        targetLabel: String?,
        result: MethodChannel.Result,
    ) {
        val prepareIntent = VpnService.prepare(context)
        if (prepareIntent != null) {
            val activity = activityProvider()
            if (activity == null) {
                result.error("PERMISSION_DENIED", "Activity unavailable to request VPN permission", null)
                return
            }
            pendingVpnStartArgs = Triple(mode, targetPkg, targetLabel)
            pendingVpnResult = result
            @Suppress("DEPRECATION")
            activity.startActivityForResult(prepareIntent, REQ_VPN_PREPARE)
        } else {
            launchVpnService(mode, targetPkg, targetLabel)
            result.success(true)
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQ_VPN_PREPARE) return false
        val res = pendingVpnResult
        val args = pendingVpnStartArgs
        pendingVpnResult = null
        pendingVpnStartArgs = null

        if (resultCode == Activity.RESULT_OK && args != null) {
            launchVpnService(args.first, args.second, args.third)
            res?.success(true)
        } else {
            res?.error("PERMISSION_DENIED", "VPN permission denied by user.", null)
        }
        return true
    }

    private fun launchVpnService(mode: String, targetPkg: String?, targetLabel: String?) {
        val intent = Intent(context, NetworkVpnService::class.java).apply {
            action = NetworkVpnService.ACTION_START
            putExtra(NetworkVpnService.EXTRA_MODE, mode)
            putExtra(NetworkVpnService.EXTRA_TARGET_PKG, targetPkg)
            putExtra(NetworkVpnService.EXTRA_TARGET_LABEL, targetLabel)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent)
        } else {
            context.startService(intent)
        }
    }

    private fun launchMain(block: () -> Unit) {
        android.os.Handler(android.os.Looper.getMainLooper()).post(block)
    }

    fun dispose() {
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        monitorEventChannel?.setStreamHandler(null)
        monitorEventChannel = null
        vpnEventChannel?.setStreamHandler(null)
        vpnEventChannel = null
        scope.cancel()
    }
}
