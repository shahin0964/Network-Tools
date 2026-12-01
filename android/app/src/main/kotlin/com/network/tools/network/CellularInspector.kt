package com.network.tools.network

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import androidx.core.content.ContextCompat

/**
 * Inspects cellular radio generation (2G/3G/4G/5G), operator, dual-SIM subscriptions,
 * data state, and signal strength while respecting READ_PHONE_STATE & location limits.
 */
class CellularInspector(private val context: Context) {

    @SuppressLint("MissingPermission")
    fun getCellularInfo(): Map<String, Any?> {
        val tm = context.getSystemService(Context.TELEPHONY_SERVICE) as TelephonyManager
        val hasPhonePerm = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.READ_PHONE_STATE,
        ) == PackageManager.PERMISSION_GRANTED

        val dataState = when (tm.dataState) {
            TelephonyManager.DATA_CONNECTED -> "Connected"
            TelephonyManager.DATA_CONNECTING -> "Connecting"
            TelephonyManager.DATA_SUSPENDED -> "Suspended"
            TelephonyManager.DATA_DISCONNECTED -> "Disconnected"
            else -> "Unknown"
        }

        val networkTypeInt = if (hasPhonePerm) {
            try {
                tm.dataNetworkType
            } catch (_: SecurityException) {
                TelephonyManager.NETWORK_TYPE_UNKNOWN
            }
        } else {
            TelephonyManager.NETWORK_TYPE_UNKNOWN
        }

        val (generation, techName) = mapNetworkType(networkTypeInt)

        var signalDbm: Int? = null
        var signalLevel: Int? = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val strength = tm.signalStrength
            if (strength != null) {
                signalLevel = strength.level
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    signalDbm = strength.cellSignalStrengths.firstOrNull()?.dbm
                }
            }
        }

        val sims = mutableListOf<Map<String, Any?>>()
        if (hasPhonePerm) {
            val subMgr = context.getSystemService(Context.TELEPHONY_SUBSCRIPTION_SERVICE) as SubscriptionManager
            try {
                subMgr.activeSubscriptionInfoList.orEmpty().forEach { sub ->
                    sims.add(
                        mapOf(
                            "slotIndex" to sub.simSlotIndex,
                            "displayName" to sub.displayName?.toString(),
                            "carrierName" to sub.carrierName?.toString(),
                            "countryIso" to sub.countryIso,
                            "isEmbedded" to if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) sub.isEmbedded else false,
                        ),
                    )
                }
            } catch (_: SecurityException) {}
        }

        return mapOf(
            "hasPhonePermission" to hasPhonePerm,
            "generation" to generation,
            "technology" to techName,
            "dataState" to dataState,
            "networkOperatorName" to tm.networkOperatorName.ifBlank { null },
            "simOperatorName" to tm.simOperatorName.ifBlank { null },
            "networkCountryIso" to tm.networkCountryIso.ifBlank { null },
            "isRoaming" to tm.isNetworkRoaming,
            "phoneCount" to tm.phoneCount,
            "signalDbm" to signalDbm,
            "signalLevel" to signalLevel,
            "sims" to sims,
        )
    }

    @Suppress("DEPRECATION")
    private fun mapNetworkType(type: Int): Pair<String, String> {
        return when (type) {
            TelephonyManager.NETWORK_TYPE_NR -> "5G" to "5G NR"
            TelephonyManager.NETWORK_TYPE_LTE -> "4G" to "LTE"
            TelephonyManager.NETWORK_TYPE_HSPAP -> "3G" to "HSPA+"
            TelephonyManager.NETWORK_TYPE_HSPA -> "3G" to "HSPA"
            TelephonyManager.NETWORK_TYPE_HSDPA -> "3G" to "HSDPA"
            TelephonyManager.NETWORK_TYPE_HSUPA -> "3G" to "HSUPA"
            TelephonyManager.NETWORK_TYPE_UMTS -> "3G" to "UMTS"
            TelephonyManager.NETWORK_TYPE_EVDO_0,
            TelephonyManager.NETWORK_TYPE_EVDO_A,
            TelephonyManager.NETWORK_TYPE_EVDO_B -> "3G" to "EVDO"
            TelephonyManager.NETWORK_TYPE_EDGE -> "2G" to "EDGE"
            TelephonyManager.NETWORK_TYPE_GPRS -> "2G" to "GPRS"
            TelephonyManager.NETWORK_TYPE_CDMA,
            TelephonyManager.NETWORK_TYPE_1xRTT -> "2G" to "CDMA"
            TelephonyManager.NETWORK_TYPE_GSM -> "2G" to "GSM"
            else -> "Unknown" to (if (type == 0) "Unknown / Permission Required" else "Type $type")
        }
    }
}
