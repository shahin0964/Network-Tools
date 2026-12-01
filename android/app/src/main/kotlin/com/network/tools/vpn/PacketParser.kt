package com.network.tools.vpn

import java.net.InetAddress
import java.nio.ByteBuffer

data class ParsedPacket(
    val ipVersion: Int,
    val protocol: Int, // 6 = TCP, 17 = UDP
    val protocolName: String,
    val srcIp: InetAddress,
    val dstIp: InetAddress,
    val srcPort: Int,
    val dstPort: Int,
    val ipHeaderLen: Int,
    val transportHeaderLen: Int,
    val payloadOffset: Int,
    val payloadLength: Int,
    val tcpFlags: Int,
    val tcpSeq: Long,
    val tcpAck: Long,
)

/**
 * Defensive IPv4/IPv6 + TCP/UDP parser and packet builder for TUN frames.
 */
object PacketParser {
    const val PROTO_TCP = 6
    const val PROTO_UDP = 17

    const val TCP_FIN = 0x01
    const val TCP_SYN = 0x02
    const val TCP_RST = 0x04
    const val TCP_PSH = 0x08
    const val TCP_ACK = 0x10

    fun parse(buf: ByteArray, length: Int): ParsedPacket? {
        if (length < 20 || length > buf.size) return null
        val version = (buf[0].toInt() ushr 4) and 0x0F
        return when (version) {
            4 -> parseIpv4(buf, length)
            6 -> parseIpv6(buf, length)
            else -> null
        }
    }

    private fun parseIpv4(buf: ByteArray, length: Int): ParsedPacket? {
        val ihl = (buf[0].toInt() and 0x0F) * 4
        if (ihl < 20 || length < ihl) return null
        val totalLen = ((buf[2].toInt() and 0xFF) shl 8) or (buf[3].toInt() and 0xFF)
        val effectiveLen = minOf(length, totalLen)
        if (effectiveLen < ihl) return null

        val proto = buf[9].toInt() and 0xFF
        if (proto != PROTO_TCP && proto != PROTO_UDP) return null

        val srcBytes = buf.copyOfRange(12, 16)
        val dstBytes = buf.copyOfRange(16, 20)
        val srcIp = InetAddress.getByAddress(srcBytes)
        val dstIp = InetAddress.getByAddress(dstBytes)

        return parseTransport(buf, effectiveLen, 4, proto, srcIp, dstIp, ihl)
    }

    private fun parseIpv6(buf: ByteArray, length: Int): ParsedPacket? {
        if (length < 40) return null
        val nextHeader = buf[6].toInt() and 0xFF
        if (nextHeader != PROTO_TCP && nextHeader != PROTO_UDP) return null

        val srcIp = InetAddress.getByAddress(buf.copyOfRange(8, 24))
        val dstIp = InetAddress.getByAddress(buf.copyOfRange(24, 40))
        return parseTransport(buf, length, 6, nextHeader, srcIp, dstIp, 40)
    }

    private fun parseTransport(
        buf: ByteArray,
        totalLen: Int,
        ipVersion: Int,
        proto: Int,
        srcIp: InetAddress,
        dstIp: InetAddress,
        ipHeaderLen: Int,
    ): ParsedPacket? {
        if (proto == PROTO_UDP) {
            if (totalLen < ipHeaderLen + 8) return null
            val srcPort = readUint16(buf, ipHeaderLen)
            val dstPort = readUint16(buf, ipHeaderLen + 2)
            val payloadOffset = ipHeaderLen + 8
            val payloadLen = (totalLen - payloadOffset).coerceAtLeast(0)
            return ParsedPacket(
                ipVersion = ipVersion,
                protocol = PROTO_UDP,
                protocolName = "UDP",
                srcIp = srcIp,
                dstIp = dstIp,
                srcPort = srcPort,
                dstPort = dstPort,
                ipHeaderLen = ipHeaderLen,
                transportHeaderLen = 8,
                payloadOffset = payloadOffset,
                payloadLength = payloadLen,
                tcpFlags = 0,
                tcpSeq = 0,
                tcpAck = 0,
            )
        } else {
            if (totalLen < ipHeaderLen + 20) return null
            val srcPort = readUint16(buf, ipHeaderLen)
            val dstPort = readUint16(buf, ipHeaderLen + 2)
            val seq = readUint32(buf, ipHeaderLen + 4)
            val ack = readUint32(buf, ipHeaderLen + 8)
            val dataOffset = ((buf[ipHeaderLen + 12].toInt() ushr 4) and 0x0F) * 4
            if (dataOffset < 20 || totalLen < ipHeaderLen + dataOffset) return null
            val flags = buf[ipHeaderLen + 13].toInt() and 0x3F
            val payloadOffset = ipHeaderLen + dataOffset
            val payloadLen = (totalLen - payloadOffset).coerceAtLeast(0)
            return ParsedPacket(
                ipVersion = ipVersion,
                protocol = PROTO_TCP,
                protocolName = "TCP",
                srcIp = srcIp,
                dstIp = dstIp,
                srcPort = srcPort,
                dstPort = dstPort,
                ipHeaderLen = ipHeaderLen,
                transportHeaderLen = dataOffset,
                payloadOffset = payloadOffset,
                payloadLength = payloadLen,
                tcpFlags = flags,
                tcpSeq = seq,
                tcpAck = ack,
            )
        }
    }

    fun buildIpv4UdpPacket(
        srcIp: InetAddress,
        srcPort: Int,
        dstIp: InetAddress,
        dstPort: Int,
        payload: ByteArray,
        payloadLen: Int,
    ): ByteArray {
        val totalLen = 20 + 8 + payloadLen
        val out = ByteArray(totalLen)
        val bb = ByteBuffer.wrap(out)

        // IPv4 header
        bb.put(0x45.toByte()) // Version 4, IHL 5
        bb.put(0)
        bb.putShort(totalLen.toShort())
        bb.putShort(0) // ID
        bb.putShort(0x4000.toShort()) // DF
        bb.put(64.toByte()) // TTL
        bb.put(PROTO_UDP.toByte())
        bb.putShort(0) // Checksum placeholder
        bb.put(srcIp.address, 0, 4)
        bb.put(dstIp.address, 0, 4)

        // UDP header
        bb.putShort(srcPort.toShort())
        bb.putShort(dstPort.toShort())
        bb.putShort((8 + payloadLen).toShort())
        bb.putShort(0) // Checksum placeholder
        bb.put(payload, 0, payloadLen)

        val ipSum = checksum(out, 0, 20)
        out[10] = ((ipSum ushr 8) and 0xFF).toByte()
        out[11] = (ipSum and 0xFF).toByte()

        val udpSum = transportChecksumIpv4(srcIp.address, dstIp.address, PROTO_UDP, out, 20, 8 + payloadLen)
        out[26] = ((udpSum ushr 8) and 0xFF).toByte()
        out[27] = (udpSum and 0xFF).toByte()
        return out
    }

    fun buildIpv4TcpPacket(
        srcIp: InetAddress,
        srcPort: Int,
        dstIp: InetAddress,
        dstPort: Int,
        seq: Long,
        ack: Long,
        flags: Int,
        window: Int = 65535,
        payload: ByteArray? = null,
        payloadLen: Int = 0,
    ): ByteArray {
        val totalLen = 20 + 20 + payloadLen
        val out = ByteArray(totalLen)
        val bb = ByteBuffer.wrap(out)

        // IPv4 header
        bb.put(0x45.toByte())
        bb.put(0)
        bb.putShort(totalLen.toShort())
        bb.putShort(0)
        bb.putShort(0x4000.toShort())
        bb.put(64.toByte())
        bb.put(PROTO_TCP.toByte())
        bb.putShort(0)
        bb.put(srcIp.address, 0, 4)
        bb.put(dstIp.address, 0, 4)

        // TCP header
        bb.putShort(srcPort.toShort())
        bb.putShort(dstPort.toShort())
        bb.putInt(seq.toInt())
        bb.putInt(ack.toInt())
        bb.put(0x50.toByte()) // Data offset = 5 (20 bytes)
        bb.put((flags and 0x3F).toByte())
        bb.putShort(window.toShort())
        bb.putShort(0) // Checksum placeholder
        bb.putShort(0) // Urgent pointer

        if (payload != null && payloadLen > 0) {
            bb.put(payload, 0, payloadLen)
        }

        val ipSum = checksum(out, 0, 20)
        out[10] = ((ipSum ushr 8) and 0xFF).toByte()
        out[11] = (ipSum and 0xFF).toByte()

        val tcpSum = transportChecksumIpv4(srcIp.address, dstIp.address, PROTO_TCP, out, 20, 20 + payloadLen)
        out[36] = ((tcpSum ushr 8) and 0xFF).toByte()
        out[37] = (tcpSum and 0xFF).toByte()
        return out
    }

    private fun readUint16(buf: ByteArray, offset: Int): Int {
        return ((buf[offset].toInt() and 0xFF) shl 8) or (buf[offset + 1].toInt() and 0xFF)
    }

    private fun readUint32(buf: ByteArray, offset: Int): Long {
        return ((buf[offset].toLong() and 0xFF) shl 24) or
            ((buf[offset + 1].toLong() and 0xFF) shl 16) or
            ((buf[offset + 2].toLong() and 0xFF) shl 8) or
            (buf[offset + 3].toLong() and 0xFF)
    }

    private fun checksum(buf: ByteArray, offset: Int, len: Int): Int {
        var sum = 0L
        var i = offset
        val end = offset + len
        while (i + 1 < end) {
            sum += ((buf[i].toInt() and 0xFF) shl 8) or (buf[i + 1].toInt() and 0xFF)
            i += 2
        }
        if (i < end) {
            sum += (buf[i].toInt() and 0xFF) shl 8
        }
        while ((sum ushr 16) != 0L) {
            sum = (sum and 0xFFFF) + (sum ushr 16)
        }
        return (sum.inv() and 0xFFFF).toInt()
    }

    private fun transportChecksumIpv4(
        src: ByteArray,
        dst: ByteArray,
        proto: Int,
        buf: ByteArray,
        offset: Int,
        len: Int,
    ): Int {
        var sum = 0L
        for (i in 0 until 4 step 2) {
            sum += ((src[i].toInt() and 0xFF) shl 8) or (src[i + 1].toInt() and 0xFF)
            sum += ((dst[i].toInt() and 0xFF) shl 8) or (dst[i + 1].toInt() and 0xFF)
        }
        sum += proto.toLong()
        sum += len.toLong()

        var i = offset
        val end = offset + len
        while (i + 1 < end) {
            sum += ((buf[i].toInt() and 0xFF) shl 8) or (buf[i + 1].toInt() and 0xFF)
            i += 2
        }
        if (i < end) {
            sum += (buf[i].toInt() and 0xFF) shl 8
        }
        while ((sum ushr 16) != 0L) {
            sum = (sum and 0xFFFF) + (sum ushr 16)
        }
        val res = (sum.inv() and 0xFFFF).toInt()
        return if (proto == PROTO_UDP && res == 0) 0xFFFF else res
    }
}
