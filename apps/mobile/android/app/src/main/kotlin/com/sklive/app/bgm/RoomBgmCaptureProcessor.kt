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
    @Volatile private var loggedFormat = false

    override fun initialize(sampleRateHz: Int, numChannels: Int) {
        this.sampleRateHz = sampleRateHz.coerceAtLeast(8_000)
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
            // JNI wraps audio->channels()[0] and leaves the cursor at 0.
            // Mix that one FloatS16 channel in place. A second zero/copy
            // either skipped the song or clamped the published frame to silence.
            buffer.order(ByteOrder.nativeOrder())
            if (buffer.position() != 0) buffer.position(0)
            val floats = buffer.remaining() / 4
            val frames = when {
                numFrames > 0 && floats >= numFrames -> numFrames
                floats > 0 -> floats
                else -> 0
            }
            if (frames <= 0) return
            if (!loggedFormat) {
                loggedFormat = true
                Log.i(TAG, "mix bands=$numBands frames=$frames floats=$floats rate=$sampleRateHz")
            }
            mixer.mixCapture(buffer, frames, 1, sampleRateHz, int16 = false)
        } catch (_: Throwable) {
        } finally {
            buffer.position(pos)
            buffer.limit(limit)
        }
    }

    companion object {
        private const val TAG = "RoomBgm"
    }
}
