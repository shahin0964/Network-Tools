package com.network.tools.network

import android.system.Os
import android.system.OsConstants
import android.system.StructTimeval
import java.io.FileDescriptor
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.nio.ByteBuffer
import kotlin.math.roundToLong

/**
 * Unprivileged ICMP ping & traceroute engine using Android's Os.socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
 * with automatic TCP connect fallback when an OEM kernel restricts ICMP datagram sockets.
 */
class IcmpPingEngine {

    fun pingOnce(host: String, seq: Int, timeoutMs: Int, ttl: Int? = null): Map<String, Any?> {
        val resolved = InetAddress.getAllByName(host)
            .firstOrNull { it is Inet4Address }
            ?: InetAddress.getByName(host)
        val ip = resolved.hostAddress ?: host

        // Attempt 1: Unprivileged ICMP datagram socket
        if (resolved is Inet4Address) {
            val icmpResult = tryIcmpDatagramPing(resolved, ip, seq, timeoutMs, ttl)
            if (icmpResult != null) return icmpResult
        }

        // Attempt 2: TCP connect fallback (only if not doing TTL traceroute)
        if (ttl == null) {
            return tcpFallbackPing(ip, seq, timeoutMs)
        }

        return mapOf(
            "seq" to seq,
            "ip" to ip,
            "success" to false,
            "rttMs" to null,
            "method" to "ICMP_UNAVAILABLE",
            "error" to "ICMP datagram socket restricted by OS/OEM kernel; traceroute requires ICMP.",
        )
    }

    private fun tryIcmpDatagramPing(
        addr: Inet4Address,
        ip: String,
        seq: Int,
        timeoutMs: Int,
        ttl: Int?,
    ): Map<String, Any?>? {
        var fd: FileDescriptor? = null
        return try {
            fd = Os.socket(OsConstants.AF_INET, OsConstants.SOCK_DGRAM, OsConstants.IPPROTO_ICMP)
            val tv = StructTimeval.fromMillis(timeoutMs.toLong())
            Os.setsockoptTimeval(fd, OsConstants.SOL_SOCKET, OsConstants.SO_RCVTIMEO, tv)
            Os.setsockoptTimeval(fd, OsConstants.SOL_SOCKET, OsConstants.SO_SNDTIMEO, tv)
            if (ttl != null) {
                Os.setsockoptInt(fd, OsConstants.IPPROTO_IP, OsConstants.IP_TTL, ttl)
            }

            // Build 8-byte ICMP Echo Request + 24-byte payload
            val packet = ByteArray(32)
            packet[0] = 8 // Type = Echo Request
            packet[1] = 0 // Code = 0
            packet[4] = 0x12
            packet[5] = 0x34
            packet[6] = ((seq shr 8) and 0xFF).toByte()
            packet[7] = (seq and 0xFF).toByte()

            val startNs = System.nanoTime()
            Os.sendto(fd, packet, 0, packet.size, 0, addr, 0)

            val recvBuf = ByteBuffer.allocate(256)
            val srcAddr = InetSocketAddress(0)
            val read = Os.recvfrom(fd, recvBuf, 0, srcAddr)
            val rttMs = ((System.nanoTime() - startNs) / 1_000_000.0 * 100.0).roundToLong() / 100.0

            val responderIp = srcAddr.address?.hostAddress ?: ip
            val icmpType = if (read > 0) (recvBuf.get(0).toInt() and 0xFF) else -1

            mapOf(
                "seq" to seq,
                "ip" to responderIp,
                "success" to (icmpType == 0 || icmpType == 11),
                "icmpType" to icmpType,
                "rttMs" to rttMs,
                "method" to "ICMP_DGRAM",
            )
        } catch (e: android.system.ErrnoException) {
            if (e.errno == OsConstants.EACCES || e.errno == OsConstants.EPERM || e.errno == OsConstants.EPROTONOSUPPORT) {
                null // Kernel denied SOCK_DGRAM ICMP -> trigger TCP fallback
            } else {
                mapOf(
                    "seq" to seq,
                    "ip" to ip,
                    "success" to false,
                    "rttMs" to null,
                    "method" to "ICMP_DGRAM",
                    "error" to (e.message ?: "Timeout / unreachable"),
                )
            }
        } catch (e: Exception) {
            mapOf(
                "seq" to seq,
                "ip" to ip,
                "success" to false,
                "rttMs" to null,
                "method" to "ICMP_DGRAM",
                "error" to (e.message ?: "Timeout"),
            )
        } finally {
            if (fd != null) {
                try {
                    Os.close(fd)
                } catch (_: Exception) {}
            }
        }
    }

    private fun tcpFallbackPing(ip: String, seq: Int, timeoutMs: Int): Map<String, Any?> {
        for (port in listOf(443, 80)) {
            val socket = Socket()
            try {
                val startNs = System.nanoTime()
                socket.connect(InetSocketAddress(ip, port), timeoutMs)
                val rttMs = ((System.nanoTime() - startNs) / 1_000_000.0 * 100.0).roundToLong() / 100.0
                return mapOf(
                    "seq" to seq,
                    "ip" to ip,
                    "success" to true,
                    "rttMs" to rttMs,
                    "method" to "TCP_$port",
                )
            } catch (_: Exception) {
            } finally {
                try {
                    socket.close()
                } catch (_: Exception) {}
            }
        }
        return mapOf(
            "seq" to seq,
            "ip" to ip,
            "success" to false,
            "rttMs" to null,
            "method" to "TCP_FALLBACK",
            "error" to "Host unreachable or ports 80/443 closed",
        )
    }
}
