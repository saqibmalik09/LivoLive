package com.sklive.app.bgm

import android.util.Log
import com.cloudwebrtc.webrtc.audio.AudioProcessingAdapter
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Hooks WebRTC capture-post PCM (after AEC, before encode) and mixes BGM
 * the same way TikTok's LocalAudioTrack AudioBufferCallback does.
 */
internal class RoomBgmCaptureProcessor(
    private val mixer: LiveBgmMixer,
) : AudioProcessingAdapter.ExternalAudioFrameProcessing {

    @Volatile private var sampleRateHz = 48_000
    @Volatile private var numChannels = 1
    @Volatile private var loggedFormat = false

    override fun initialize(sampleRateHz: Int, numChannels: Int) {
        this.sampleRateHz = sampleRateHz.coerceAtLeast(8_000)
        this.numChannels = numChannels.coerceAtLeast(1)
        loggedFormat = false
    }

    override fun reset(newRate: Int) {
        sampleRateHz = newRate.coerceAtLeast(8_000)
        loggedFormat = false
    }

    override fun process(numBands: Int, numFrames: Int, buffer: ByteBuffer) {
        val pos = buffer.position()
        val limit = buffer.limit()
        try {
            buffer.order(ByteOrder.nativeOrder())
            val bytes = buffer.remaining()
            if (bytes <= 0 || numFrames <= 0) return
            // Mute must silence the whole capture frame even when the
            // layout does not match the mixer. Music is mixed after this.
            if (mixer.micMuted) {
                zeroFrame(buffer)
                buffer.position(pos)
                buffer.limit(limit)
                buffer.order(ByteOrder.nativeOrder())
            }
            val channels = numChannels.coerceAtLeast(1)
            // JNI capture-post passes channel-0 PCM. Full-band 48 kHz is
            // 480 frames; some builds expose split bands (numBands * 160).
            val int16Full = bytes == numFrames * 2 || bytes == numFrames * channels * 2
            val floatFull = bytes == numFrames * 4 || bytes == numFrames * channels * 4
            val frames: Int
            val ch: Int
            val int16: Boolean
            when {
                int16Full -> {
                    int16 = true
                    frames = numFrames
                    ch = if (bytes == numFrames * channels * 2) channels else 1
                }
                floatFull -> {
                    int16 = false
                    frames = numFrames
                    ch = if (bytes == numFrames * channels * 4) channels else 1
                }
                else -> {
                    if (!loggedFormat) {
                        loggedFormat = true
                        Log.w(TAG, "skip mix bands=$numBands frames=$numFrames bytes=$bytes ch=$channels rate=$sampleRateHz")
                    }
                    return
                }
            }
            if (!loggedFormat) {
                loggedFormat = true
                Log.i(TAG, "mix bands=$numBands frames=$frames ch=$ch int16=$int16 rate=$sampleRateHz")
            }
            mixer.mixCapture(buffer, frames, ch, sampleRateHz, int16)
        } catch (_: Throwable) {
        } finally {
            buffer.position(pos)
            buffer.limit(limit)
        }
    }

    private fun zeroFrame(buffer: ByteBuffer) {
        val n = buffer.remaining()
        if (n <= 0) return
        val zeros = ByteArray(minOf(n, 512))
        var left = n
        while (left > 0) {
            val w = minOf(left, zeros.size)
            buffer.put(zeros, 0, w)
            left -= w
        }
    }

    companion object {
        private const val TAG = "RoomBgm"
    }
}
