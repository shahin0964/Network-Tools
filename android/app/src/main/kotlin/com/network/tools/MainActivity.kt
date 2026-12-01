package com.network.tools

import android.content.Intent
import com.network.tools.platform.NativeBridgeHandler
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var bridgeHandler: NativeBridgeHandler? = null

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
