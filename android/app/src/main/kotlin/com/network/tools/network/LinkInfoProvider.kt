package com.network.tools.network

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.NetworkCapabilities
import java.net.Inet4Address
import java.net.Inet6Address

/**
 * Reads real OS network transport, gateway, DNS, and interface details
 * from Android ConnectivityManager & LinkProperties.
 */
class LinkInfoProvider(private val context: Context) {

    fun getNetworkLinkInfo(): Map<String, Any?> {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val activeNetwork = cm.activeNetwork
        if (activeNetwork == null) {
            return mapOf(
                "isConnected" to false,
                "networkType" to "Disconnected",
                "isMetered" to false,
                "isValidated" to false,
                "localIpv4" to null,
                "localIpv6" to null,
                "gateway" to null,
                "dnsServers" to emptyList<String>(),
                "interfaceName" to null,
                "mtu" to null,
            )
        }

        val caps = cm.getNetworkCapabilities(activeNetwork)
        val linkProps: LinkProperties? = cm.getLinkProperties(activeNetwork)

        val transport = when {
            caps == null -> "Unknown"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "Cellular"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "Ethernet"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "VPN"
            else -> "Other"
        }

        val isValidated = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) ?: false
        val isMetered = cm.isActiveNetworkMetered

        var localIpv4: String? = null
        var localIpv6: String? = null
        linkProps?.linkAddresses?.forEach { linkAddr ->
            val addr = linkAddr.address
            if (addr is Inet4Address && !addr.isLoopbackAddress && localIpv4 == null) {
                localIpv4 = addr.hostAddress
            } else if (addr is Inet6Address && !addr.isLoopbackAddress && !addr.isLinkLocalAddress && localIpv6 == null) {
                localIpv6 = addr.hostAddress?.substringBefore('%')
            }
        }

        val gateway = linkProps?.routes
            ?.firstOrNull { it.isDefaultRoute && it.gateway != null }
            ?.gateway
            ?.hostAddress

        val dnsServers = linkProps?.dnsServers
            ?.mapNotNull { it.hostAddress }
            ?: emptyList()

        return mapOf(
            "isConnected" to true,
            "networkType" to transport,
            "isMetered" to isMetered,
            "isValidated" to isValidated,
            "localIpv4" to localIpv4,
            "localIpv6" to localIpv6,
            "gateway" to gateway,
            "dnsServers" to dnsServers,
            "interfaceName" to linkProps?.interfaceName,
            "mtu" to if (android.os.Build.VERSION.SDK_INT >= 29) linkProps?.mtu else null,
        )
    }
}
