package com.network.tools.vpn

import java.util.concurrent.ConcurrentHashMap

data class FlowKey(
    val protocol: String,
    val srcIp: String,
    val srcPort: Int,
    val dstIp: String,
    val dstPort: Int,
)

class TrackedFlow(
    val key: FlowKey,
    val uid: Int,
    val packageName: String,
    val appLabel: String,
    val firstSeenMs: Long,
    @Volatile var lastSeenMs: Long,
    @Volatile var bytesTx: Long = 0,
    @Volatile var bytesRx: Long = 0,
    @Volatile var state: String = "ACTIVE",
    @Volatile var passiveTcpRttMs: Double? = null,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "protocol" to key.protocol,
        "srcIp" to key.srcIp,
        "srcPort" to key.srcPort,
        "dstIp" to key.dstIp,
        "dstPort" to key.dstPort,
        "uid" to uid,
        "packageName" to packageName,
        "appLabel" to appLabel,
        "firstSeenMs" to firstSeenMs,
        "lastSeenMs" to lastSeenMs,
        "bytesTx" to bytesTx,
        "bytesRx" to bytesRx,
        "state" to state,
        "passiveTcpRttMs" to passiveTcpRttMs,
    )
}

/**
 * Thread-safe flow table tracking active and recently closed connections.
 */
class FlowTracker {
    private val flows = ConcurrentHashMap<FlowKey, TrackedFlow>()
    private val synTimestampsNs = ConcurrentHashMap<FlowKey, Long>()

    fun recordOutgoing(
        packet: ParsedPacket,
        uid: Int,
        packageName: String,
        appLabel: String,
    ): TrackedFlow {
        val now = System.currentTimeMillis()
        val key = FlowKey(
            protocol = packet.protocolName,
            srcIp = packet.srcIp.hostAddress ?: "",
            srcPort = packet.srcPort,
            dstIp = packet.dstIp.hostAddress ?: "",
            dstPort = packet.dstPort,
        )

        if (packet.protocol == PacketParser.PROTO_TCP && (packet.tcpFlags and PacketParser.TCP_SYN) != 0 && (packet.tcpFlags and PacketParser.TCP_ACK) == 0) {
            synTimestampsNs[key] = System.nanoTime()
        }

        val flow = flows.computeIfAbsent(key) {
            TrackedFlow(
                key = key,
                uid = uid,
                packageName = packageName,
                appLabel = appLabel,
                firstSeenMs = now,
                lastSeenMs = now,
            )
        }
        flow.lastSeenMs = now
        flow.bytesTx += packet.payloadLength
        if (packet.protocol == PacketParser.PROTO_TCP && (packet.tcpFlags and (PacketParser.TCP_FIN or PacketParser.TCP_RST)) != 0) {
            flow.state = "CLOSED"
        }
        return flow
    }

    fun recordIncoming(key: FlowKey, payloadBytes: Int, isSynAck: Boolean = false, isClosed: Boolean = false) {
        val flow = flows[key] ?: return
        flow.lastSeenMs = System.currentTimeMillis()
        flow.bytesRx += payloadBytes
        if (isSynAck) {
            val synNs = synTimestampsNs.remove(key)
            if (synNs != null) {
                flow.passiveTcpRttMs = (System.nanoTime() - synNs) / 1_000_000.0
            }
        }
        if (isClosed) {
            flow.state = "CLOSED"
        }
    }

    fun snapshotFlows(): List<TrackedFlow> = flows.values.toList()

    fun uniqueRemoteIps(): Set<String> = flows.values.map { it.key.dstIp }.toSet()

    fun pruneOldClosed(maxAgeMs: Long = 120_000L) {
        val cutoff = System.currentTimeMillis() - maxAgeMs
        flows.entries.removeIf { (_, f) -> f.state == "CLOSED" && f.lastSeenMs < cutoff }
    }

    fun clear() {
        flows.clear()
        synTimestampsNs.clear()
    }
}
