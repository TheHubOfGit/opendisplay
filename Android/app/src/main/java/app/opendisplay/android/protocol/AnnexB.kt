package app.opendisplay.android.protocol

import org.json.JSONObject

enum class Codec(val wire: String, val mime: String) {
    H264("h264", "video/avc"),
    HEVC("hevc", "video/hevc");

    companion object {
        fun fromWire(token: String?): Codec? =
            entries.firstOrNull { it.wire == token?.lowercase() }
    }
}

/**
 * One wire video frame (PROTOCOL.md 5.1) split into its parts without copying
 * the NALU payloads out of [frame]. [naluRanges] holds interleaved
 * `[start0, end0, start1, end1, ...]` byte offsets into [frame].
 */
class AccessUnit(
    val captureMs: Double?,
    val sendMs: Double?,
    val frame: ByteArray,
    val naluRanges: IntArray,
    val naluCount: Int = naluRanges.size / 2,
) {
    /** Materializes copied NALU byte arrays (used by tests and cold paths). */
    val nalus: List<ByteArray>
        get() = List(naluCount) { i ->
            frame.copyOfRange(naluRanges[i * 2], naluRanges[i * 2 + 1])
        }

    fun naluStart(index: Int): Int = naluRanges[index * 2]
    fun naluEnd(index: Int): Int = naluRanges[index * 2 + 1]
    fun naluLength(index: Int): Int = naluRanges[index * 2 + 1] - naluRanges[index * 2]

    fun naluType(codec: Codec, index: Int): Int {
        val start = naluRanges[index * 2]
        val end = naluRanges[index * 2 + 1]
        if (end <= start) return -1
        val b = frame[start].toInt() and 0xFF
        return when (codec) {
            Codec.H264 -> b and 0x1F
            Codec.HEVC -> (b ushr 1) and 0x3F
        }
    }

    fun copyNalu(index: Int): ByteArray =
        frame.copyOfRange(naluRanges[index * 2], naluRanges[index * 2 + 1])

    fun naluEquals(index: Int, other: ByteArray): Boolean {
        val start = naluRanges[index * 2]
        val len = naluRanges[index * 2 + 1] - start
        if (len != other.size) return false
        for (i in 0 until len) {
            if (frame[start + i] != other[i]) return false
        }
        return true
    }
}

object AnnexB {
    /**
     * Splits on the 4-byte start code only (5.1: senders MUST NOT emit
     * 3-byte codes). Everything before the first start code is the telemetry
     * prefix. Returns null if the frame carries no start code at all.
     */
    fun parse(frame: ByteArray): AccessUnit? {
        val first = indexOfStartCode(frame, 0)
        if (first < 0) return null
        var captureMs: Double? = null
        var sendMs: Double? = null
        if (first > 0 && frame[0] == '{'.code.toByte()) {
            val fast = parseFastTelemetry(frame, first)
            if (fast != null) {
                captureMs = fast[0]
                sendMs = fast[1]
            } else {
                try {
                    val obj = JSONObject(String(frame, 0, first, Charsets.UTF_8))
                    if (obj.has("cap")) captureMs = obj.optDouble("cap")
                    if (obj.has("snd")) sendMs = obj.optDouble("snd")
                } catch (_: Exception) {
                    // Telemetry is measurement plumbing only; a bad prefix costs nothing.
                }
            }
        }
        var ranges = IntArray(8)
        var count = 0
        var start = first + 4
        while (start <= frame.size) {
            val next = indexOfStartCode(frame, start)
            val end = if (next < 0) frame.size else next
            if (end > start) {
                if (count * 2 + 2 > ranges.size) {
                    ranges = ranges.copyOf(ranges.size * 2)
                }
                ranges[count * 2] = start
                ranges[count * 2 + 1] = end
                count++
            }
            if (next < 0) break
            start = next + 4
        }
        return AccessUnit(captureMs, sendMs, frame, ranges, count)
    }

    /**
     * Zero-String fast parser for `{"cap":<num>,"snd":<num>}`.
     * Returns null to fall back to JSONObject on any unexpected syntax.
     */
    private fun parseFastTelemetry(frame: ByteArray, length: Int): Array<Double?>? {
        if (length < 2 || frame[0] != '{'.code.toByte() || frame[length - 1] != '}'.code.toByte()) {
            return null
        }
        var cap: Double? = null
        var snd: Double? = null
        var i = 1
        val end = length - 1
        while (i < end) {
            while (i < end && (frame[i] == ' '.code.toByte() || frame[i] == ','.code.toByte())) i++
            if (i >= end) break
            if (frame[i] != '"'.code.toByte()) return null
            i++
            val keyStart = i
            while (i < end && frame[i] != '"'.code.toByte()) i++
            if (i >= end) return null
            val keyLen = i - keyStart
            i++ // closing '"'
            while (i < end && frame[i] == ' '.code.toByte()) i++
            if (i >= end || frame[i] != ':'.code.toByte()) return null
            i++
            while (i < end && frame[i] == ' '.code.toByte()) i++

            // Parse ASCII number
            var neg = false
            if (i < end && frame[i] == '-'.code.toByte()) {
                neg = true
                i++
            }
            var intPart = 0L
            var digits = 0
            while (i < end) {
                val c = frame[i].toInt() - '0'.code
                if (c !in 0..9) break
                if (digits >= 18) return null
                intPart = intPart * 10L + c
                digits++
                i++
            }
            if (digits == 0) return null
            var value = intPart.toDouble()
            if (i < end && frame[i] == '.'.code.toByte()) {
                i++
                var scale = 0.1
                var fracDigits = 0
                while (i < end) {
                    val c = frame[i].toInt() - '0'.code
                    if (c !in 0..9) break
                    if (fracDigits < 15) {
                        value += c * scale
                        scale *= 0.1
                    }
                    fracDigits++
                    i++
                }
                if (fracDigits == 0) return null
            }
            if (i < end && (frame[i] == 'e'.code.toByte() || frame[i] == 'E'.code.toByte())) {
                return null
            }
            if (neg) value = -value

            if (keyLen == 3) {
                val b0 = frame[keyStart].toInt()
                val b1 = frame[keyStart + 1].toInt()
                val b2 = frame[keyStart + 2].toInt()
                if (b0 == 'c'.code && b1 == 'a'.code && b2 == 'p'.code) {
                    cap = value
                } else if (b0 == 's'.code && b1 == 'n'.code && b2 == 'd'.code) {
                    snd = value
                }
            }
        }
        return arrayOf(cap, snd)
    }

    fun indexOfStartCode(data: ByteArray, from: Int): Int {
        var i = from
        val last = data.size - 4
        while (i <= last) {
            // 4-byte Boyer-Moore-Horspool skip: if data[i + 3] != 0, no start code
            // can begin at i+1, i+2, or i+3, so non-matching positions jump by 4.
            val b3 = data[i + 3].toInt()
            if (b3 == 0) {
                i++
            } else if (b3 == 1 && data[i].toInt() == 0 && data[i + 1].toInt() == 0 && data[i + 2].toInt() == 0) {
                return i
            } else {
                i += 4
            }
        }
        return -1
    }

    fun nalType(codec: Codec, nalu: ByteArray): Int {
        if (nalu.isEmpty()) return -1
        val b = nalu[0].toInt() and 0xFF
        return when (codec) {
            Codec.H264 -> b and 0x1F
            Codec.HEVC -> (b ushr 1) and 0x3F
        }
    }

    fun isParameterSet(codec: Codec, type: Int): Boolean = when (codec) {
        Codec.H264 -> type == 7 || type == 8
        Codec.HEVC -> type in 32..34
    }

    /** IDR for H.264; any IRAP picture (BLA/IDR/CRA, 16..21) for HEVC. */
    fun isKeyframeSlice(codec: Codec, type: Int): Boolean = when (codec) {
        Codec.H264 -> type == 5
        Codec.HEVC -> type in 16..21
    }

    /** Access unit delimiters and SEI carry nothing a decoder needs here. */
    fun isSkippable(codec: Codec, type: Int): Boolean = when (codec) {
        Codec.H264 -> type == 6 || type == 9
        Codec.HEVC -> type == 35 || type == 39 || type == 40
    }

    /** Joins NALUs back into an Annex B buffer with 4-byte start codes. */
    fun join(nalus: List<ByteArray>): ByteArray {
        var size = 0
        for (n in nalus) size += 4 + n.size
        val out = ByteArray(size)
        var p = 0
        for (n in nalus) {
            out[p + 3] = 1
            p += 4
            System.arraycopy(n, 0, out, p, n.size)
            p += n.size
        }
        return out
    }
}
