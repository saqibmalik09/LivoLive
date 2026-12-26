package com.sklive.app.bgm

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.max
import kotlin.math.min

/**
 * Same mix path as TikTok LiveBgmMixer: decode off the capture thread, add a
 * full 10 ms frame into the published mic PCM, and play a local monitor so
 * the DJ hears the song. Viewers hear it on the LiveKit mic — they never
 * open a second player.
 */
internal class LiveBgmMixer {

    @Volatile var gain: Float = 0.30f
        set(value) {
            field = value
            val v = monitorVol(value)
            synchronized(outLock) {
                try { outTrack?.setVolume(v) } catch (_: Throwable) {}
            }
        }

    @Volatile var paused: Boolean = false
        set(value) {
            field = value
            synchronized(outLock) {
                val t = outTrack ?: return
                try {
                    if (value) {
                        if (t.playState == AudioTrack.PLAYSTATE_PLAYING) t.pause()
                    } else if (t.playState != AudioTrack.PLAYSTATE_PLAYING) {
                        t.play()
                    }
                } catch (_: Throwable) {
                }
            }
        }

    @Volatile var loop: Boolean = false
    @Volatile var micMuted: Boolean = false

    @Volatile var onEnded: (() -> Unit)? = null
    @Volatile var onFailed: (() -> Unit)? = null

    private val running = AtomicBoolean(false)
    private val primed = AtomicBoolean(false)
    private val gen = AtomicInteger(0)

    private val ring = ShortArray(RING)
    private val wPos = AtomicInteger(0)
    private val rPos = AtomicInteger(0)
    private val pull = ShortArray(MAX_PULL)
    private var scratch = ShortArray(0)

    private val outLock = Any()
    private var outTrack: AudioTrack? = null
    private val playDirect = ByteBuffer.allocateDirect(PLAY_BYTES).order(ByteOrder.nativeOrder())
    private var worker: Thread? = null

    @Volatile private var sourceUri: Uri? = null
    @Volatile private var startOffsetUs: Long = 0
    @Volatile private var mixedFrames: Long = 0
    @Volatile var durationMs: Long = 0
        private set

    val active: Boolean get() = running.get()

    fun positionMs(): Double {
        val mixed = mixedFrames
        return (startOffsetUs / 1000.0) + (mixed * 1000.0 / RING_HZ)
    }

    fun start(ctx: Context, uri: Uri, seekMs: Long = 0): Boolean {
        stop()
        try { worker?.join(80) } catch (_: Throwable) {}
        worker = null
        if (!fitsCap(ctx, uri)) return false
        sourceUri = uri
        startOffsetUs = (seekMs.coerceAtLeast(0) * 1000L)
        mixedFrames = 0
        val scheme = uri.scheme?.lowercase()
        // Remote songs stream on the decode thread. A metadata fetch here
        // would block the Flutter main thread before the first beat.
        durationMs = if (scheme == "http" || scheme == "https") 0L else readDurationMs(ctx, uri)
        val g = gen.incrementAndGet()
        running.set(true)
        primed.set(false)
        paused = false
        wPos.set(0)
        rPos.set(0)
        val app = ctx.applicationContext
        val t = Thread({ decodeLoop(app, uri, g, startOffsetUs) }, "live-bgm")
        t.isDaemon = true
        t.uncaughtExceptionHandler = Thread.UncaughtExceptionHandler { _, _ -> fail(g) }
        worker = t
        t.start()
        return true
    }

    fun seekTo(ctx: Context, ms: Long): Boolean {
        val uri = sourceUri ?: return false
        val wasPaused = paused
        val ok = start(ctx, uri, ms)
        if (ok) paused = wasPaused
        return ok
    }

    fun stop() {
        gen.incrementAndGet()
        running.set(false)
        primed.set(false)
        wPos.set(0)
        rPos.set(0)
        mixedFrames = 0
        releaseMonitor()
    }

    /**
     * Mix into a WebRTC capture buffer in place. [int16] true = PCM16,
     * false = float32 in [-1, 1]. Always restore buffer position so WebRTC
     * still sees a full frame.
     */
    fun mixCapture(
        buffer: ByteBuffer,
        frames: Int,
        channels: Int,
        sampleRate: Int,
        int16: Boolean,
    ) {
        val ch = channels.coerceAtLeast(1)
        // WebRTC capture-post is FloatS16 (same scale as PCM16), not [-1, 1].
        if (micMuted) {
            if (int16) zero16(buffer, frames * ch) else zeroFloat(buffer, frames * ch)
        }
        if (frames <= 0 || frames > MAX_PULL) return
        if (!running.get() || paused || !primed.get()) return
        // Drop a deep ring so a stalled capture cannot leave listeners
        // seconds behind the host monitor. Keep a short prime cushion.
        catchUpIfDeep()
        if (pullRing(pull, frames, sampleRate.coerceAtLeast(8_000)) != frames) return
        mixedFrames += frames.toLong() * RING_HZ / sampleRate.coerceAtLeast(8_000)
        val g = gain.coerceIn(0.05f, 0.70f)
        if (int16) add16(buffer, pull, frames, ch, g) else addFloatS16(buffer, pull, frames, ch, g)
    }

    private fun decodeLoop(ctx: Context, uri: Uri, g: Int, seekUs: Long) {
        var extractor: MediaExtractor? = null
        var codec: MediaCodec? = null
        var pfd: ParcelFileDescriptor? = null
        try {
            unmuteMusic(ctx)
            synchronized(outLock) { outTrack = openMonitor() }
            val ex = MediaExtractor()
            extractor = ex
            val scheme = uri.scheme?.lowercase()
            if (scheme == "http" || scheme == "https") {
                ex.setDataSource(ctx, uri, null)
            } else {
                pfd = try {
                    ctx.contentResolver.openFileDescriptor(uri, "r")
                } catch (_: Throwable) {
                    null
                }
                val filePath = uri.path
                when {
                    pfd != null -> ex.setDataSource(pfd.fileDescriptor)
                    scheme == "file" && !filePath.isNullOrBlank() -> ex.setDataSource(filePath)
                    else -> ex.setDataSource(ctx, uri, null)
                }
            }
            val idx = (0 until ex.trackCount).firstOrNull { i ->
                ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            }
            if (idx == null) {
                fail(g)
                return
            }
            ex.selectTrack(idx)
            if (seekUs > 0) {
                try { ex.seekTo(seekUs, MediaExtractor.SEEK_TO_CLOSEST_SYNC) } catch (_: Throwable) {}
            }
            var format = ex.getTrackFormat(idx)
            if (durationMs <= 0L && format.containsKey(MediaFormat.KEY_DURATION)) {
                durationMs = format.getLong(MediaFormat.KEY_DURATION) / 1000L
            }
            val mime = format.getString(MediaFormat.KEY_MIME) ?: run { fail(g); return }
            val dec = MediaCodec.createDecoderByType(mime)
            codec = dec
            dec.configure(format, null, null, 0)
            dec.start()
            val info = MediaCodec.BufferInfo()
            var srcRate = format.intOr(MediaFormat.KEY_SAMPLE_RATE, RING_HZ)
            var srcCh = format.intOr(MediaFormat.KEY_CHANNEL_COUNT, 1).coerceIn(1, 8)
            var srcFloat = pcmFloat(format)
            while (gen.get() == g) {
                var inEos = false
                var outEos = false
                var produced = false
                while (gen.get() == g && !outEos) {
                    if (!inEos) {
                        val inIx = dec.dequeueInputBuffer(4_000)
                        if (inIx >= 0) {
                            val inBuf = dec.getInputBuffer(inIx)
                            val n = if (inBuf == null) -1 else ex.readSampleData(inBuf, 0)
                            if (n < 0) {
                                dec.queueInputBuffer(inIx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                inEos = true
                            } else {
                                dec.queueInputBuffer(inIx, 0, n, ex.sampleTime, 0)
                                ex.advance()
                            }
                        }
                    }
                    val outIx = dec.dequeueOutputBuffer(info, 4_000)
                    when {
                        outIx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            format = dec.outputFormat
                            srcRate = format.intOr(MediaFormat.KEY_SAMPLE_RATE, srcRate)
                            srcCh = format.intOr(MediaFormat.KEY_CHANNEL_COUNT, srcCh).coerceIn(1, 8)
                            srcFloat = pcmFloat(format)
                        }
                        outIx >= 0 -> {
                            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outEos = true
                            val out = dec.getOutputBuffer(outIx)
                            if (out != null && info.size > 0 && gen.get() == g) {
                                produced = true
                                pushPcm(out, info.offset, info.size, srcRate, srcCh, srcFloat, g)
                            }
                            dec.releaseOutputBuffer(outIx, false)
                        }
                    }
                    // Pace decode to the capture mix. The old high-water mark
                    // was 7/8 of a 2.7s ring, so viewers heard music that far
                    // behind the DJ as soon as decode ran ahead of the mic.
                    while (gen.get() == g && filled() > HIGH_WATER) {
                        Thread.sleep(4)
                    }
                }
                if (gen.get() != g) return
                if (loop && running.get() && produced) {
                    try {
                        ex.seekTo(0, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
                        dec.flush()
                        startOffsetUs = 0
                        mixedFrames = 0
                        continue
                    } catch (_: Throwable) {
                        break
                    }
                }
                break
            }
            running.set(false)
            if (gen.get() == g) onEnded?.invoke()
        } catch (_: Throwable) {
            fail(g)
        } finally {
            releaseMonitor()
            try { codec?.stop() } catch (_: Throwable) {}
            try { codec?.release() } catch (_: Throwable) {}
            try { extractor?.release() } catch (_: Throwable) {}
            try { pfd?.close() } catch (_: Throwable) {}
        }
    }

    private fun fail(g: Int) {
        if (gen.get() != g) return
        running.set(false)
        primed.set(false)
        onFailed?.invoke()
    }

    private fun pushPcm(
        buf: ByteBuffer,
        offset: Int,
        size: Int,
        srcRate: Int,
        srcCh: Int,
        floatPcm: Boolean,
        g: Int,
    ) {
        if (gen.get() != g) return
        val pcm = buf.duplicate()
        pcm.order(ByteOrder.nativeOrder())
        pcm.position(offset)
        pcm.limit(offset + size)
        val bpe = if (floatPcm) 4 else 2
        val srcFrames = size / (bpe * srcCh)
        if (srcFrames <= 0) return
        val rate = srcRate.coerceAtLeast(8_000)
        if (!floatPcm && rate == RING_HZ && srcCh == 1) {
            val n = min(srcFrames, RING)
            val tmp = shorts(n)
            pcm.asShortBuffer().get(tmp, 0, n)
            writeRing(tmp, n, g)
            writeMonitor(tmp, n)
            return
        }
        val dstFrames = max(1, (srcFrames.toLong() * RING_HZ / rate).toInt())
        val n = min(dstFrames, RING)
        val mono = shorts(n)
        val last = srcFrames - 1
        var i = 0
        while (i < n) {
            val s = (i.toLong() * srcFrames / dstFrames).toInt().coerceIn(0, last)
            val pos = offset + s * srcCh * bpe
            if (pos + bpe * srcCh > offset + size) {
                mono[i] = 0
                i++
                continue
            }
            pcm.position(pos)
            if (floatPcm) {
                var acc = 0f
                var c = 0
                while (c < srcCh) {
                    acc += pcm.float
                    c++
                }
                mono[i] = ((acc / srcCh) * 32767f).toInt().coerceIn(-32768, 32767).toShort()
            } else {
                var acc = 0
                var c = 0
                while (c < srcCh) {
                    acc += pcm.short.toInt()
                    c++
                }
                mono[i] = (acc / srcCh).toShort()
            }
            i++
        }
        writeRing(mono, n, g)
        writeMonitor(mono, n)
    }

    private fun writeRing(src: ShortArray, n: Int, g: Int) {
        var w = wPos.get()
        var i = 0
        while (i < n) {
            if (gen.get() != g) return
            if (filled() >= RING - 1) break
            ring[w and RING_MASK] = src[i]
            w++
            i++
        }
        if (gen.get() != g) return
        wPos.set(w)
        if (!primed.get() && filled() >= PRIME) primed.set(true)
    }

    private fun writeMonitor(src: ShortArray, n: Int) {
        if (paused || n <= 0) return
        synchronized(outLock) {
            val t = outTrack ?: return
            if (t.playState != AudioTrack.PLAYSTATE_PLAYING) {
                try { t.play() } catch (_: Throwable) { return }
            }
            var off = 0
            while (off < n) {
                val chunk = min(n - off, playDirect.capacity() / 2)
                playDirect.clear()
                playDirect.asShortBuffer().put(src, off, chunk)
                playDirect.limit(chunk * 2)
                playDirect.position(0)
                // Blocking write keeps the host monitor in step with decode.
                // Non-blocking drops made the song silent or chopped on the DJ phone.
                val w = t.write(playDirect, chunk * 2, AudioTrack.WRITE_BLOCKING)
                if (w < 2) break
                off += w / 2
            }
        }
    }

    private fun pullRing(dst: ShortArray, frames: Int, outRate: Int): Int {
        val have = filled()
        if (have <= 0) return 0
        val rate = outRate.coerceAtLeast(8_000)
        if (rate == RING_HZ) {
            if (have < frames) return 0
            var r = rPos.get()
            var i = 0
            while (i < frames) {
                dst[i] = ring[r and RING_MASK]
                r++
                i++
            }
            rPos.set(r)
            return frames
        }
        val needSrc = max(1, (frames.toLong() * RING_HZ / rate).toInt())
        if (have < needSrc) return 0
        var r = rPos.get()
        val last = needSrc - 1
        var i = 0
        while (i < frames) {
            val src = (i.toLong() * needSrc / frames).toInt().coerceIn(0, last)
            dst[i] = ring[(r + src) and RING_MASK]
            i++
        }
        rPos.set(r + needSrc)
        return frames
    }

    private fun filled(): Int {
        val d = wPos.get() - rPos.get()
        return if (d < 0) 0 else min(d, RING - 1)
    }

    private fun catchUpIfDeep() {
        val have = filled()
        if (have <= CATCHUP) return
        val drop = have - PRIME
        if (drop > 0) rPos.addAndGet(drop)
    }

    private fun shorts(n: Int): ShortArray {
        if (scratch.size < n) scratch = ShortArray(n)
        return scratch
    }

    private fun releaseMonitor() {
        synchronized(outLock) {
            val t = outTrack ?: return
            outTrack = null
            try { if (t.playState == AudioTrack.PLAYSTATE_PLAYING) t.pause() } catch (_: Throwable) {}
            try { t.stop() } catch (_: Throwable) {}
            try { t.release() } catch (_: Throwable) {}
        }
    }

    companion object {
        private const val MAX_BYTES = 40L * 1024L * 1024L
        private const val RING_HZ = 48_000
        private const val RING = 131_072
        private const val RING_MASK = RING - 1
        private const val MAX_PULL = 4_096
        private const val PRIME = RING_HZ / 10
        private const val HIGH_WATER = RING_HZ / 6
        private const val CATCHUP = RING_HZ / 4
        private const val PLAY_BYTES = 8_192
        private val ZERO16 = ByteArray(256)
        private val ZEROF = ByteArray(256)

        fun mixGainFromUi(volume: Float): Float =
            (0.05f + volume.coerceIn(0f, 1f) * 0.65f)

        private fun monitorVol(gain: Float): Float = (gain / 0.30f).coerceIn(0.40f, 1f)

        private fun fitsCap(ctx: Context, uri: Uri): Boolean {
            return try {
                ctx.contentResolver.openFileDescriptor(uri, "r")?.use { pfd ->
                    val n = pfd.statSize
                    n <= 0L || n <= MAX_BYTES
                } ?: true
            } catch (_: Throwable) {
                true
            }
        }

        private fun readDurationMs(ctx: Context, uri: Uri): Long {
            val r = MediaMetadataRetriever()
            return try {
                r.setDataSource(ctx, uri)
                r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            } catch (_: Throwable) {
                0L
            } finally {
                try { r.release() } catch (_: Throwable) {}
            }
        }

        private fun MediaFormat.intOr(key: String, fallback: Int): Int =
            if (containsKey(key)) getInteger(key) else fallback

        private fun pcmFloat(format: MediaFormat): Boolean =
            format.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                format.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT

        private fun unmuteMusic(ctx: Context) {
            try {
                val am = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                // Host monitor plays on the call stream while the mic is published.
                am.adjustStreamVolume(AudioManager.STREAM_VOICE_CALL, AudioManager.ADJUST_UNMUTE, 0)
                if (am.getStreamVolume(AudioManager.STREAM_VOICE_CALL) == 0) {
                    val max = am.getStreamMaxVolume(AudioManager.STREAM_VOICE_CALL)
                    am.setStreamVolume(AudioManager.STREAM_VOICE_CALL, (max * 3 / 4).coerceAtLeast(1), 0)
                }
            } catch (_: Throwable) {
            }
        }

        private fun openMonitor(): AudioTrack? {
            val min = AudioTrack.getMinBufferSize(
                RING_HZ,
                AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
            )
            if (min <= 0) return null
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .apply {
                    if (Build.VERSION.SDK_INT >= 29) {
                        setAllowedCapturePolicy(AudioAttributes.ALLOW_CAPTURE_BY_NONE)
                    }
                }
                .build()
            val fmt = AudioFormat.Builder()
                .setSampleRate(RING_HZ)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .build()
            return try {
                val t = AudioTrack.Builder()
                    .setAudioAttributes(attrs)
                    .setAudioFormat(fmt)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .setBufferSizeInBytes(max(min, RING_HZ / 5 * 2))
                    .build()
                if (t.state != AudioTrack.STATE_INITIALIZED) {
                    t.release()
                    return null
                }
                t.setVolume(1f)
                t.play()
                t
            } catch (_: Throwable) {
                null
            }
        }

        /** Mix into WebRTC capture-post FloatS16 samples, range about [-32768, 32767]. */
        private fun addFloatS16(buf: ByteBuffer, src: ShortArray, frames: Int, ch: Int, g: Float) {
            val pcm = buf.duplicate().order(ByteOrder.nativeOrder())
            pcm.position(buf.position())
            val f = pcm.asFloatBuffer()
            val cap = f.remaining()
            var i = 0
            while (i < frames) {
                val add = src[i] * g
                var c = 0
                while (c < ch) {
                    val ix = i * ch + c
                    if (ix >= cap) return
                    f.put(ix, (f.get(ix) + add).coerceIn(-32768f, 32767f))
                    c++
                }
                i++
            }
        }

        private fun zero16(buf: ByteBuffer, samples: Int) {
            val pos = buf.position()
            buf.order(ByteOrder.nativeOrder())
            var left = samples * 2
            while (left > 0 && buf.remaining() > 0) {
                val w = min(left, min(ZERO16.size, buf.remaining()))
                buf.put(ZERO16, 0, w)
                left -= w
            }
            buf.position(pos)
        }

        private fun zeroFloat(buf: ByteBuffer, samples: Int) {
            val pos = buf.position()
            buf.order(ByteOrder.nativeOrder())
            var left = samples * 4
            while (left > 0 && buf.remaining() > 0) {
                val w = min(left, min(ZEROF.size, buf.remaining()))
                buf.put(ZEROF, 0, w)
                left -= w
            }
            buf.position(pos)
        }

        private fun add16(buf: ByteBuffer, src: ShortArray, frames: Int, ch: Int, g: Float) {
            val pcm = buf.duplicate().order(ByteOrder.nativeOrder())
            pcm.position(buf.position())
            val s = pcm.asShortBuffer()
            val cap = s.remaining()
            var i = 0
            while (i < frames) {
                val add = (src[i] * g).toInt()
                var c = 0
                while (c < ch) {
                    val ix = i * ch + c
                    if (ix >= cap) return
                    val v = s.get(ix).toInt() + add
                    s.put(ix, v.coerceIn(-32768, 32767).toShort())
                    c++
                }
                i++
            }
        }

    }
}
