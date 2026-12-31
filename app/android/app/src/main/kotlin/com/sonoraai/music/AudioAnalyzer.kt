package com.sonoraai.music

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/** Decodifica o arquivo e mede a onda e o espectro reais. O formato gravado é lido por lib/services/spectrum.dart. */
object AudioAnalyzer {
    private const val PEAKS = 240
    private const val BANDS = 28
    private const val FPS = 20

    fun analyze(path: String, out: File): Int {
        val meter = Meter()
        decode(path, meter)
        if (meter.total == 0L) throw IOException("O arquivo não tem áudio")
        out.parentFile?.mkdirs()
        val tmp = File(out.path + ".parcial")
        tmp.writeBytes(meter.encode())
        if (!tmp.renameTo(out)) throw IOException("Não foi possível gravar a análise")
        return (meter.total * 1000 / meter.rate).toInt()
    }

    private fun decode(path: String, meter: Meter) {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            val track = (0 until extractor.trackCount).firstOrNull { extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true } ?: throw IOException("O arquivo não tem áudio")
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            meter.rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var float = false
            codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec.configure(format, null, null, 0)
            codec.start()
            val info = MediaCodec.BufferInfo()
            var ended = false
            var idle = 0
            while (idle < 500) {
                if (!ended) {
                    val i = codec.dequeueInputBuffer(5000)
                    if (i >= 0) {
                        val n = extractor.readSampleData(codec.getInputBuffer(i)!!, 0)
                        if (n < 0) { codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); ended = true }
                        else { codec.queueInputBuffer(i, 0, n, extractor.sampleTime, 0); extractor.advance() }
                    }
                }
                val o = codec.dequeueOutputBuffer(info, 5000)
                if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val f = codec.outputFormat
                    channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    meter.rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    float = f.containsKey(MediaFormat.KEY_PCM_ENCODING) && f.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                } else if (o >= 0) {
                    idle = 0
                    val buf = codec.getOutputBuffer(o)!!
                    buf.position(info.offset).limit(info.offset + info.size)
                    push(buf.order(ByteOrder.LITTLE_ENDIAN), channels, float, meter)
                    codec.releaseOutputBuffer(o, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                } else idle++
            }
        } finally {
            try { codec?.stop() } catch (_: IllegalStateException) { }
            codec?.release()
            extractor.release()
        }
    }

    private fun push(buf: ByteBuffer, channels: Int, float: Boolean, meter: Meter) {
        val size = channels * if (float) 4 else 2
        while (buf.remaining() >= size) {
            var sum = 0f
            repeat(channels) { sum += if (float) buf.float else buf.short / 32768f }
            meter.add(sum / channels)
        }
    }

    /** Recebe amostras mono e guarda o pico e as bandas de cada quadro. */
    class Meter {
        var rate = 44100
        var total = 0L
        private val ring = FloatArray(N)
        private val peaks = ArrayList<Float>()
        private val frames = ArrayList<FloatArray>()
        private var peak = 0f
        private var count = 0

        fun add(v: Float) {
            ring[(total++ % N).toInt()] = v
            if (abs(v) > peak) peak = abs(v)
            if (++count >= rate / FPS) { close(); count = 0; peak = 0f }
        }

        private fun close() {
            peaks.add(peak)
            val re = FloatArray(N) { ring[((total + it) % N).toInt()] * WINDOW[it] }
            val im = FloatArray(N)
            fft(re, im)
            frames.add(FloatArray(BANDS) { b ->
                val lo = bin(b)
                val hi = maxOf(lo + 1, bin(b + 1))
                var best = 0f
                for (k in lo until minOf(hi, N / 2)) best = maxOf(best, sqrt(re[k] * re[k] + im[k] * im[k]))
                // Os agudos têm menos energia por natureza: 1,1 dB por banda equilibra o desenho.
                (20 * log10(best / (N / 4) + 1e-6f) + b * 1.1f)
            })
        }

        private fun bin(b: Int) = (45.0 * (13000.0 / 45.0).pow(b.toDouble() / BANDS) * N / rate).toInt()

        fun encode(): ByteArray {
            if (count > 0) close()
            val wave = ByteArray(PEAKS)
            val top = maxOf(peaks.max(), 1e-4f)
            for (i in 0 until PEAKS) {
                val a = (i.toLong() * peaks.size / PEAKS).toInt()
                val b = maxOf(a + 1, ((i + 1L) * peaks.size / PEAKS).toInt())
                wave[i] = (peaks.subList(a, minOf(b, peaks.size)).max() / top * 255).toInt().toByte()
            }
            val all = frames.flatMap { it.asIterable() }.sorted()
            val high = all[(all.size * 0.98).toInt().coerceAtMost(all.size - 1)]
            val low = high - 42f
            val out = ByteBuffer.allocate(5 + PEAKS + frames.size * BANDS)
            out.put(1).put(BANDS.toByte()).put(FPS.toByte()).putShort(PEAKS.toShort()).put(wave)
            for (f in frames) for (v in f) out.put(((v - low) / (high - low) * 255).coerceIn(0f, 255f).toInt().toByte())
            return out.array()
        }
    }

    private const val N = 2048
    private val WINDOW = FloatArray(N) { (0.5 - 0.5 * cos(2 * PI * it / (N - 1))).toFloat() }

    private fun fft(re: FloatArray, im: FloatArray) {
        var j = 0
        for (i in 1 until N) {
            var bit = N shr 1
            while (j and bit != 0) { j = j xor bit; bit = bit shr 1 }
            j = j xor bit
            if (i < j) { val r = re[i]; re[i] = re[j]; re[j] = r; val m = im[i]; im[i] = im[j]; im[j] = m }
        }
        var len = 2
        while (len <= N) {
            val ang = -2 * PI / len
            for (k in 0 until len / 2) {
                val c = cos(ang * k).toFloat()
                val s = sin(ang * k).toFloat()
                var i = k
                while (i < N) {
                    val q = i + len / 2
                    val tr = re[q] * c - im[q] * s
                    val ti = re[q] * s + im[q] * c
                    re[q] = re[i] - tr; im[q] = im[i] - ti
                    re[i] += tr; im[i] += ti
                    i += len
                }
            }
            len = len shl 1
        }
    }
}
