package com.network.tools

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import com.network.tools.platform.NativeBridgeHandler
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private var bridgeHandler: NativeBridgeHandler? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!verifyReleaseSignature()) {
            finishAffinity()
            return
        }
    }

    /**
     * Anti-tamper check for release builds: verifies the installed APK is signed
     * with the official Nox Studios Ltd. release certificate (SHA-256).
     */
    private fun verifyReleaseSignature(): Boolean {
        val isDebuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (isDebuggable) return true

        val expectedSha256 = "2FAC2BD9E7BED06DE3066A1B8919C91972E36730724703E8497307B6D62D7B0B"
        return try {
            val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val info = packageManager.getPackageInfo(
                    packageName,
                    PackageManager.GET_SIGNING_CERTIFICATES,
                )
                val signingInfo = info.signingInfo
                if (signingInfo == null) {
                    emptyArray()
                } else if (signingInfo.hasMultipleSigners()) {
                    signingInfo.apkContentsSigners
                } else {
                    signingInfo.signingCertificateHistory
                }
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES).signatures
                    ?: emptyArray()
            }

            val digest = MessageDigest.getInstance("SHA-256")
            signatures.any { sig ->
                val hash = digest.digest(sig.toByteArray())
                val hex = hash.joinToString("") { "%02X".format(it) }
                hex.equals(expectedSha256, ignoreCase = true)
            }
        } catch (_: Exception) {
            false
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bridgeHandler = NativeBridgeHandler(
            context = applicationContext,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
            activityProvider = { this },
        ).also { it.register() }
    }

    @Suppress("OVERRIDE_DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (bridgeHandler?.handleActivityResult(requestCode, resultCode) == true) {
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        bridgeHandler?.dispose()
        bridgeHandler = null
        super.onDestroy()
    }
}
