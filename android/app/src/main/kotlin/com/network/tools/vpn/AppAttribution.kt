package com.network.tools.vpn

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.net.ConnectivityManager
import android.os.Build
import android.os.Process
import android.system.OsConstants
import android.util.Base64
import java.io.ByteArrayOutputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.util.concurrent.ConcurrentHashMap

data class AppIdentity(
    val uid: Int,
    val packageName: String,
    val appLabel: String,
)

/**
 * Attributes VPN connections to Android apps using ConnectivityManager.getConnectionOwnerUid() (API 29+)
 * and lists installed user-launchable apps/games without requiring QUERY_ALL_PACKAGES.
 */
class AppAttribution(private val context: Context) {

    private val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val pm: PackageManager = context.packageManager
    private val uidCache = ConcurrentHashMap<Int, AppIdentity>()

    fun resolveConnectionOwner(
        protocol: Int,
        localIp: InetAddress,
        localPort: Int,
        remoteIp: InetAddress,
        remotePort: Int,
    ): AppIdentity {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return AppIdentity(Process.INVALID_UID, "unknown", "Unknown App")
        }

        val osProto = if (protocol == PacketParser.PROTO_TCP) OsConstants.IPPROTO_TCP else OsConstants.IPPROTO_UDP
        val uid = try {
            cm.getConnectionOwnerUid(
                osProto,
                InetSocketAddress(localIp, localPort),
                InetSocketAddress(remoteIp, remotePort),
            )
        } catch (_: Exception) {
            Process.INVALID_UID
        }

        if (uid == Process.INVALID_UID || uid < 0) {
            return AppIdentity(Process.INVALID_UID, "unknown", "Unknown App")
        }

        return uidCache.getOrPut(uid) {
            val pkgs = try {
                pm.getPackagesForUid(uid)
            } catch (_: Exception) {
                null
            }
            val pkg = pkgs?.firstOrNull()
            if (pkg == null) {
                AppIdentity(uid, "uid.$uid", "Unknown App (UID $uid)")
            } else {
                val label = try {
                    val info = pm.getApplicationInfo(pkg, 0)
                    pm.getApplicationLabel(info).toString()
                } catch (_: Exception) {
                    pkg
                }
                AppIdentity(uid, pkg, label)
            }
        }
    }

    fun getInstalledApps(includeIcons: Boolean = false): List<Map<String, Any?>> {
        val launcherIntent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }
        val resolved = pm.queryIntentActivities(launcherIntent, 0)
        val seen = HashSet<String>()
        val result = mutableListOf<Map<String, Any?>>()

        for (ri in resolved) {
            val pkg = ri.activityInfo?.packageName ?: continue
            if (pkg == context.packageName || !seen.add(pkg)) continue
            val appInfo = ri.activityInfo?.applicationInfo
            val label = ri.loadLabel(pm).toString()
            val isGame = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && appInfo != null) {
                appInfo.category == ApplicationInfo.CATEGORY_GAME
            } else {
                false
            }

            var iconBase64: String? = null
            if (includeIcons) {
                iconBase64 = try {
                    drawableToBase64(ri.loadIcon(pm))
                } catch (_: Exception) {
                    null
                }
            }

            result.add(
                mapOf(
                    "packageName" to pkg,
                    "appLabel" to label,
                    "isGame" to isGame,
                    "uid" to (appInfo?.uid ?: -1),
                    "iconBase64" to iconBase64,
                ),
            )
        }

        return result.sortedWith(
            compareByDescending<Map<String, Any?>> { it["isGame"] as Boolean }
                .thenBy { (it["appLabel"] as String).lowercase() },
        )
    }

    private fun drawableToBase64(drawable: Drawable): String {
        val size = 64
        val bitmap = if (drawable is BitmapDrawable && drawable.bitmap != null) {
            Bitmap.createScaledBitmap(drawable.bitmap, size, size, true)
        } else {
            val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            drawable.setBounds(0, 0, canvas.width, canvas.height)
            drawable.draw(canvas)
            bmp
        }
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 85, out)
        return Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
    }
}
