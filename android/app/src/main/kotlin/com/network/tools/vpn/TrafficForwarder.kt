package com.network.tools.vpn

import android.net.VpnService
import java.io.FileOutputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.nio.ByteBuffer
import java.nio.channels.DatagramChannel
import java.nio.channels.SelectionKey
import java.nio.channels.Selector
import java.nio.channels.SocketChannel
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Clean-room NIO packet forwarder bridging TUN frames to protected UDP DatagramChannels
 * and TCP SocketChannels so internet connectivity & DNS continue working normally.
 */
class TrafficForwarder(
    private val vpnService: VpnService,
    private val flowTracker: FlowTracker,
    private val tunOut: FileOutputStream,
) {
    private val selector: Selector = Selector.open()
    private val running = AtomicBoolean(true)

    private val udpSessions = ConcurrentHashMap<FlowKey, UdpSession>()
    private val tcpSessions = ConcurrentHashMap<FlowKey, TcpSession>()

    private data class UdpSession(
        val key: FlowKey,
        val channel: DatagramChannel,
        val srcIp: InetAddress,
        val dstIp: InetAddress,
        @Volatile var lastActiveMs: Long = System.currentTimeMillis(),
    )

    private class TcpSession(
        val key: FlowKey,
        val channel: SocketChannel,
        val srcIp: InetAddress,
        val dstIp: InetAddress,
        var mySeq: Long,
        var clientAck: Long,
        var connected: Boolean = false,
        var closed: Boolean = false,
        @Volatile var lastActiveMs: Long = System.currentTimeMillis(),
    )

    private var selectorThread: Thread? = null

    fun start() {
        selectorThread = Thread({
            val buf = ByteBuffer.allocate(32768)
            while (running.get()) {
                try {
                    val ready = selector.select(200)
                    if (ready > 0) {
                        val iter = selector.selectedKeys().iterator()
                        while (iter.hasNext()) {
                            val selKey = iter.next()
                            iter.remove()
                            if (!selKey.isValid) continue
                            when (val att = selKey.attachment()) {
                                is UdpSession -> handleUdpRead(att, buf)
                                is TcpSession -> handleTcpEvent(selKey, att, buf)
                            }
                        }
                    }
                    cleanupIdleSessions()
                } catch (_: Exception) {
                    if (!running.get()) break
                }
            }
        }, "NetTools-Selector").apply { start() }
    }

    fun forwardOutgoing(packet: ParsedPacket, rawFrame: ByteArray) {
        if (packet.ipVersion != 4) {
            // IPv6 metadata is tracked in FlowTracker; IPv4 TUN forwarding handles v4 traffic.
            return
        }
        val key = FlowKey(
            protocol = packet.protocolName,
            srcIp = packet.srcIp.hostAddress ?: "",
            srcPort = packet.srcPort,
            dstIp = packet.dstIp.hostAddress ?: "",
            dstPort = packet.dstPort,
        )

        if (packet.protocol == PacketParser.PROTO_UDP) {
            forwardUdp(key, packet, rawFrame)
        } else if (packet.protocol == PacketParser.PROTO_TCP) {
            forwardTcp(key, packet, rawFrame)
        }
    }

    private fun forwardUdp(key: FlowKey, packet: ParsedPacket, rawFrame: ByteArray) {
        val session = udpSessions.computeIfAbsent(key) {
            val ch = DatagramChannel.open()
            vpnService.protect(ch.socket())
            ch.configureBlocking(false)
            ch.connect(InetSocketAddress(packet.dstIp, packet.dstPort))
            val s = UdpSession(key, ch, packet.srcIp, packet.dstIp)
            selector.wakeup()
            ch.register(selector, SelectionKey.OP_READ, s)
            s
        }
        session.lastActiveMs = System.currentTimeMillis()
        if (packet.payloadLength > 0) {
            val bb = ByteBuffer.wrap(rawFrame, packet.payloadOffset, packet.payloadLength)
            try {
                session.channel.write(bb)
            } catch (_: Exception) {}
        }
    }

    private fun handleUdpRead(session: UdpSession, buf: ByteBuffer) {
        buf.clear()
        val read = try {
            session.channel.read(buf)
        } catch (_: Exception) {
            -1
        }
        if (read <= 0) return
        session.lastActiveMs = System.currentTimeMillis()
        val payload = ByteArray(read)
        buf.flip()
        buf.get(payload)

        flowTracker.recordIncoming(session.key, read)
        val reply = PacketParser.buildIpv4UdpPacket(
            srcIp = session.dstIp,
            srcPort = session.key.dstPort,
            dstIp = session.srcIp,
            dstPort = session.key.srcPort,
            payload = payload,
            payloadLen = read,
        )
        writeTun(reply)
    }

    private fun forwardTcp(key: FlowKey, packet: ParsedPacket, rawFrame: ByteArray) {
        val flags = packet.tcpFlags
        val isSyn = (flags and PacketParser.TCP_SYN) != 0 && (flags and PacketParser.TCP_ACK) == 0

        if (isSyn && !tcpSessions.containsKey(key)) {
            try {
                val ch = SocketChannel.open()
                vpnService.protect(ch.socket())
                ch.configureBlocking(false)
                val session = TcpSession(
                    key = key,
                    channel = ch,
                    srcIp = packet.srcIp,
                    dstIp = packet.dstIp,
                    mySeq = 1000L,
                    clientAck = packet.tcpSeq + 1,
                )
                tcpSessions[key] = session
                val immediate = ch.connect(InetSocketAddress(packet.dstIp, packet.dstPort))
                selector.wakeup()
                if (immediate) {
                    session.connected = true
                    sendTcpSynAck(session)
                    ch.register(selector, SelectionKey.OP_READ, session)
                } else {
                    ch.register(selector, SelectionKey.OP_CONNECT, session)
                }
            } catch (_: Exception) {
                tcpSessions.remove(key)
            }
            return
        }

        val session = tcpSessions[key] ?: return
        session.lastActiveMs = System.currentTimeMillis()

        if ((flags and (PacketParser.TCP_RST or PacketParser.TCP_FIN)) != 0) {
            if ((flags and PacketParser.TCP_FIN) != 0 && !session.closed) {
                session.clientAck = packet.tcpSeq + 1
                val finAck = PacketParser.buildIpv4TcpPacket(
                    srcIp = session.dstIp,
                    srcPort = key.dstPort,
                    dstIp = session.srcIp,
                    dstPort = key.srcPort,
                    seq = session.mySeq,
                    ack = session.clientAck,
                    flags = PacketParser.TCP_FIN or PacketParser.TCP_ACK,
                )
                writeTun(finAck)
            }
            closeTcpSession(session)
            return
        }

        if (packet.payloadLength > 0 && session.connected) {
            session.clientAck = packet.tcpSeq + packet.payloadLength
            val bb = ByteBuffer.wrap(rawFrame, packet.payloadOffset, packet.payloadLength)
            try {
                while (bb.hasRemaining()) {
                    session.channel.write(bb)
                }
                val ackPkt = PacketParser.buildIpv4TcpPacket(
                    srcIp = session.dstIp,
                    srcPort = key.dstPort,
                    dstIp = session.srcIp,
                    dstPort = key.srcPort,
                    seq = session.mySeq,
                    ack = session.clientAck,
                    flags = PacketParser.TCP_ACK,
                )
                writeTun(ackPkt)
            } catch (_: Exception) {
                closeTcpSession(session)
            }
        }
    }

    private fun handleTcpEvent(selKey: SelectionKey, session: TcpSession, buf: ByteBuffer) {
        if (selKey.isConnectable) {
            try {
                if (session.channel.finishConnect()) {
                    session.connected = true
                    selKey.interestOps(SelectionKey.OP_READ)
                    sendTcpSynAck(session)
                }
            } catch (_: Exception) {
                val rst = PacketParser.buildIpv4TcpPacket(
                    srcIp = session.dstIp,
                    srcPort = session.key.dstPort,
                    dstIp = session.srcIp,
                    dstPort = session.key.srcPort,
                    seq = session.mySeq,
                    ack = session.clientAck,
                    flags = PacketParser.TCP_RST or PacketParser.TCP_ACK,
                )
                writeTun(rst)
                closeTcpSession(session)
            }
            return
        }

        if (selKey.isReadable) {
            buf.clear()
            val read = try {
                session.channel.read(buf)
            } catch (_: Exception) {
                -1
            }
            if (read < 0) {
                val fin = PacketParser.buildIpv4TcpPacket(
                    srcIp = session.dstIp,
                    srcPort = session.key.dstPort,
                    dstIp = session.srcIp,
                    dstPort = session.key.srcPort,
                    seq = session.mySeq,
                    ack = session.clientAck,
                    flags = PacketParser.TCP_FIN or PacketParser.TCP_ACK,
                )
                writeTun(fin)
                flowTracker.recordIncoming(session.key, 0, isClosed = true)
                closeTcpSession(session)
                return
            }
            if (read > 0) {
                session.lastActiveMs = System.currentTimeMillis()
                val data = ByteArray(read)
                buf.flip()
                buf.get(data)
                flowTracker.recordIncoming(session.key, read)

                // Segment into <= 1400 byte chunks for TUN MTU 1500
                var offset = 0
                while (offset < read) {
                    val chunkLen = minOf(1400, read - offset)
                    val chunk = data.copyOfRange(offset, offset + chunkLen)
                    val pkt = PacketParser.buildIpv4TcpPacket(
                        srcIp = session.dstIp,
                        srcPort = session.key.dstPort,
                        dstIp = session.srcIp,
                        dstPort = session.key.srcPort,
                        seq = session.mySeq,
                        ack = session.clientAck,
                        flags = PacketParser.TCP_PSH or PacketParser.TCP_ACK,
                        payload = chunk,
                        payloadLen = chunkLen,
                    )
                    session.mySeq += chunkLen
                    writeTun(pkt)
                    offset += chunkLen
                }
            }
        }
    }

    private fun sendTcpSynAck(session: TcpSession) {
        flowTracker.recordIncoming(session.key, 0, isSynAck = true)
        val synAck = PacketParser.buildIpv4TcpPacket(
            srcIp = session.dstIp,
            srcPort = session.key.dstPort,
            dstIp = session.srcIp,
            dstPort = session.key.srcPort,
            seq = session.mySeq,
            ack = session.clientAck,
            flags = PacketParser.TCP_SYN or PacketParser.TCP_ACK,
        )
        session.mySeq += 1
        writeTun(synAck)
    }

    private fun writeTun(packet: ByteArray) {
        synchronized(tunOut) {
            try {
                tunOut.write(packet)
            } catch (_: Exception) {}
        }
    }

    private fun closeTcpSession(session: TcpSession) {
        session.closed = true
        tcpSessions.remove(session.key)
        try {
            session.channel.close()
        } catch (_: Exception) {}
    }

    private fun cleanupIdleSessions() {
        val now = System.currentTimeMillis()
        udpSessions.entries.removeIf { (_, s) ->
            if (now - s.lastActiveMs > 45_000L) {
                try {
                    s.channel.close()
                } catch (_: Exception) {}
                true
            } else {
                false
            }
        }
        tcpSessions.entries.removeIf { (_, s) ->
            if (now - s.lastActiveMs > 120_000L) {
                try {
                    s.channel.close()
                } catch (_: Exception) {}
                true
            } else {
                false
            }
        }
    }

    fun stop() {
        running.set(false)
        selector.wakeup()
        udpSessions.values.forEach { try { it.channel.close() } catch (_: Exception) {} }
        tcpSessions.values.forEach { try { it.channel.close() } catch (_: Exception) {} }
        udpSessions.clear()
        tcpSessions.clear()
        try {
            selector.close()
        } catch (_: Exception) {}
    }
}
