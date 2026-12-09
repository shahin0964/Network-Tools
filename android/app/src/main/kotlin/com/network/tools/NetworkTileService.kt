package com.network.tools

import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import com.network.tools.network.LinkInfoProvider
import com.network.tools.vpn.NetworkVpnService

/**
 * Android Quick Settings Tile showing active transport / VPN monitor status
 * and launching Network Tools on tap.
 */
class NetworkTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        val tile = qsTile ?: return
        val info = LinkInfoProvider(applicationContext).getNetworkLinkInfo()
        val connected = info["isConnected"] as? Boolean ?: false
        val type = info["networkType"] as? String ?: "Offline"
        val vpnOn = NetworkVpnService.isRunning

        tile.state = if (vpnOn || connected) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = if (vpnOn) "NetTools (VPN)" else "NetTools"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = if (vpnOn) "Monitoring" else type
        }
        tile.updateTile()
    }

    override fun onClick() {
        super.onClick()
        val intent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val pi = PendingIntent.getActivity(
                this,
                0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            startActivityAndCollapse(pi)
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }
}
