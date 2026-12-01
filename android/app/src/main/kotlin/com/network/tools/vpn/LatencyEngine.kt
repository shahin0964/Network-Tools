package com.network.tools.vpn

import com.network.tools.network.IcmpPingEngine
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.abs

class IpLatencyStats(
    val remoteIp: String,
    var currentMs: Double? = null,
    var minMs: Double? = null,
    var maxMs: Double? = null,
    var avgMs: Double? = null,
    var jitterMs: Double? = null,
    var lossPercent: Double = 0.0,
    var measurementType: String = "Pending",
    var status: String = "Probing",
    var lastMeasuredMs: Long = 0,
    var probesSent: Int = 0,
    var probesFailed: Int = 0,
    private val samples: MutableList<Double> = mutableListOf(),
) {
    fun recordSample(rttMs: Double?, type: String) {
        lastMeasuredMs = System.currentTimeMillis()
        measurementType = type
        probesSent++
        if (rttMs == null) {
            probesFailed++
            status = if (type == "UDP") "Not Measurable" else "Timeout"
        } else {
            status = "Measured"
            currentMs = rttMs
            samples.add(rttMs)
            if (samples.size > 20) samples.removeAt(0)
            minMs = samples.minOrNull()
            maxMs = samples.maxOrNull()
            avgMs = samples.average()
            if (samples.size >= 2) {
                var diffs = 0.0
                for (i in 1 until samples.size) {
                    diffs += abs(samples[i] - samples[i - 1])
                }
                jitterMs = diffs / (samples.size - 1)
            }
        }
        lossPercent = if (probesSent > 0) (probesFailed * 100.0) / probesSent else 0.0
    }

    fun toMap(): Map<String, Any?> = mapOf(
        "remoteIp" to remoteIp,
        "currentMs" to currentMs,
        "minMs" to minMs,
        "avgMs" to avgMs,
        "maxMs" to maxMs,
        "jitterMs" to jitterMs,
        "lossPercent" to lossPercent,
        "measurementType" to measurementType,
        "status" to status,
        "lastMeasuredMs" to lastMeasuredMs,
    )
}

/**
 * Rate-limited per-remote-IP latency tracker reusing IcmpPingEngine.
 * Distinguishes ICMP RTT, TCP Connect RTT, Passive TCP RTT, and Not Measurable UDP.
 */
class LatencyEngine(private val pingEngine: IcmpPingEngine = IcmpPingEngine()) {
    private val statsMap = ConcurrentHashMap<String, IpLatencyStats>()
    private val lastProbeMs = ConcurrentHashMap<String, Long>()

    companion object {
        private const val PROBE_INTERVAL_MS = 5000L
        private const val MAX_IPS_PER_TICK = 6
    }

    fun probeActiveIps(flows: List<TrackedFlow>) {
        val now = System.currentTimeMillis()
        val byIp = flows.groupBy { it.key.dstIp }
        var probedThisTick = 0

        for ((ip, ipFlows) in byIp) {
            if (ip.isBlank()) continue
            val stats = statsMap.computeIfAbsent(ip) { IpLatencyStats(ip) }

            // Use Passive TCP RTT if available and not yet actively measured
            val passive = ipFlows.mapNotNull { it.passiveTcpRttMs }.firstOrNull()
            if (passive != null && stats.probesSent == 0) {
                stats.recordSample(passive, "Passive TCP RTT (Est.)")
            }

            val last = lastProbeMs[ip] ?: 0L
            if (now - last < PROBE_INTERVAL_MS || probedThisTick >= MAX_IPS_PER_TICK) continue

            lastProbeMs[ip] = now
            probedThisTick++

            val res = pingEngine.pingOnce(ip, stats.probesSent + 1, timeoutMs = 1500)
            val method = (res["method"] as? String) ?: "UNKNOWN"
            val rtt = (res["rttMs"] as? Number)?.toDouble()
            val ok = (res["success"] as? Boolean) ?: false

            val label = when {
                method == "ICMP_DGRAM" -> "ICMP RTT"
                method.startsWith("TCP") -> "TCP Connect RTT"
                ipFlows.all { it.key.protocol == "UDP" } -> "UDP"
                else -> "ICMP / TCP"
            }
            stats.recordSample(if (ok) rtt else null, label)
        }
    }

    fun snapshot(): List<Map<String, Any?>> = statsMap.values.map { it.toMap() }

    fun clear() {
        statsMap.clear()
        lastProbeMs.clear()
    }
}
