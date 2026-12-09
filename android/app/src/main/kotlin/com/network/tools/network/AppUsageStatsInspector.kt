package com.network.tools.network

import android.app.AppOpsManager
import android.app.usage.NetworkStats
import android.app.usage.NetworkStatsManager
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.os.Build
import android.os.Process
import android.provider.Settings

/**
 * Reads per-app network usage (Wi-Fi + Cellular) via Android's NetworkStatsManager
 * without requiring VPN or root. Requires user-granted Usage Access (PACKAGE_USAGE_STATS).
 */
class AppUsageStatsInspector(private val context: Context) {

    private var prevUidTotals: Map<Int, Pair<Long, Long>> = emptyMap()
    private var prevSampleMs: Long = 0L

    fun hasUsageAccess(): Boolean {
        val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as? AppOpsManager ?: return false
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                context.packageName,
            )
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                context.packageName,
            )
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    fun openUsageAccessSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    fun getPerAppNetworkUsage(windowHours: Int = 24): Map<String, Any?> {
        if (!hasUsageAccess()) {
            return mapOf(
                "hasPermission" to false,
                "apps" to emptyList<Map<String, Any?>>(),
                "timestampMs" to System.currentTimeMillis(),
            )
        }

        val nsm = context.getSystemService(Context.NETWORK_STATS_SERVICE) as? NetworkStatsManager
            ?: return mapOf(
                "hasPermission" to true,
                "apps" to emptyList<Map<String, Any?>>(),
                "timestampMs" to System.currentTimeMillis(),
            )

        val nowMs = System.currentTimeMillis()
        val startMs = nowMs - (windowHours.coerceIn(1, 168).toLong() * 3600L * 1000L)

        val uidRx = HashMap<Int, Long>()
        val uidTx = HashMap<Int, Long>()

        @Suppress("DEPRECATION")
        val transports = intArrayOf(ConnectivityManager.TYPE_WIFI, ConnectivityManager.TYPE_MOBILE)

        for (transport in transports) {
            var stats: NetworkStats? = null
            try {
                stats = nsm.querySummary(transport, null, startMs, nowMs)
                val bucket = NetworkStats.Bucket()
                while (stats.hasNextBucket()) {
                    stats.getNextBucket(bucket)
                    val uid = bucket.uid
                    if (uid <= 0) continue
                    uidRx[uid] = (uidRx[uid] ?: 0L) + bucket.rxBytes.coerceAtLeast(0L)
                    uidTx[uid] = (uidTx[uid] ?: 0L) + bucket.txBytes.coerceAtLeast(0L)
                }
            } catch (_: Exception) {
                // Transport may be unavailable or restricted on some devices
            } finally {
                try {
                    stats?.close()
                } catch (_: Exception) {}
            }
        }

        val dtMs = if (prevSampleMs > 0L) (nowMs - prevSampleMs).coerceAtLeast(1L) else 0L
        val currentTotals = HashMap<Int, Pair<Long, Long>>()
        val pm = context.packageManager
        val rows = ArrayList<Map<String, Any?>>()

        val allUids = (uidRx.keys + uidTx.keys)
        for (uid in allUids) {
            val rx = uidRx[uid] ?: 0L
            val tx = uidTx[uid] ?: 0L
            if (rx + tx <= 0L) continue
            currentTotals[uid] = Pair(rx, tx)

            var rxPerSec = 0L
            var txPerSec = 0L
            val prev = prevUidTotals[uid]
            if (prev != null && dtMs >= 500L) {
                val dRx = (rx - prev.first).coerceAtLeast(0L)
                val dTx = (tx - prev.second).coerceAtLeast(0L)
                rxPerSec = (dRx * 1000L) / dtMs
                txPerSec = (dTx * 1000L) / dtMs
            }

            val pkgs = try {
                pm.getPackagesForUid(uid)
            } catch (_: Exception) {
                null
            }
            val pkg = pkgs?.firstOrNull() ?: "uid.$uid"
            val label = try {
                if (pkgs != null && pkgs.isNotEmpty()) {
                    val ai = pm.getApplicationInfo(pkg, 0)
                    pm.getApplicationLabel(ai).toString()
                } else {
                    "System / UID $uid"
                }
            } catch (_: Exception) {
                pkg
            }

            rows.add(
                mapOf(
                    "uid" to uid,
                    "packageName" to pkg,
                    "appLabel" to label,
                    "rxBytes" to rx,
                    "txBytes" to tx,
                    "rxBytesPerSec" to rxPerSec,
                    "txBytesPerSec" to txPerSec,
                ),
            )
        }

        if (dtMs == 0L || dtMs >= 900L) {
            prevUidTotals = currentTotals
            prevSampleMs = nowMs
        }

        rows.sortWith(
            compareByDescending<Map<String, Any?>> {
                ((it["rxBytesPerSec"] as? Long) ?: 0L) + ((it["txBytesPerSec"] as? Long) ?: 0L)
            }.thenByDescending {
                ((it["rxBytes"] as? Long) ?: 0L) + ((it["txBytes"] as? Long) ?: 0L)
            },
        )

        return mapOf(
            "hasPermission" to true,
            "apps" to rows.take(40),
            "timestampMs" to nowMs,
        )
    }
}
