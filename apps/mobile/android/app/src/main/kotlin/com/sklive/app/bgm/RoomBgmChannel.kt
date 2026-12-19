package com.sklive.app.bgm

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal object RoomBgmChannel {
    const val METHOD = "com.sklive.app/room_bgm"
    const val EVENTS = "com.sklive.app/room_bgm_events"

    private val mixer = LiveBgmMixer()
    private val processor = RoomBgmCaptureProcessor(mixer)
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var attachedTo: Any? = null
    @Volatile private var appContext: Context? = null
    @Volatile private var mainEngine: FlutterEngine? = null
    @Volatile private var eventSink: EventChannel.EventSink? = null

    fun register(context: Context, messenger: BinaryMessenger, engine: FlutterEngine) {
        appContext = context.applicationContext
        mainEngine = engine
        mixer.onEnded = { emit("ended") }
        mixer.onFailed = { emit("failed") }
        MethodChannel(messenger, METHOD).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "attach" -> result.success(attachProcessor())
                    "start" -> {
                        val path = call.argument<String>("path").orEmpty()
                        val seekMs = (call.argument<Number>("seekMs")?.toLong() ?: 0L)
                        result.success(start(path, seekMs))
                    }
                    "stop" -> {
                        mixer.stop()
                        result.success(true)
                    }
                    "pause" -> {
                        mixer.paused = true
                        result.success(true)
                    }
                    "resume" -> {
                        mixer.paused = false
                        result.success(true)
                    }
                    "seek" -> {
                        val ms = call.argument<Number>("ms")?.toLong() ?: 0L
                        val ctx = appContext
                        result.success(ctx != null && mixer.seekTo(ctx, ms))
                    }
                    "setGain" -> {
                        val volume = (call.argument<Number>("volume")?.toFloat() ?: 1f)
                        mixer.gain = LiveBgmMixer.mixGainFromUi(volume)
                        result.success(true)
                    }
                    "setMicMuted" -> {
                        mixer.micMuted = call.argument<Boolean>("muted") == true
                        result.success(true)
                    }
                    "setLoop" -> {
                        mixer.loop = call.argument<Boolean>("loop") == true
                        result.success(true)
                    }
                    "position" -> result.success(mixer.positionMs())
                    "duration" -> result.success(mixer.durationMs / 1000.0)
                    "active" -> result.success(mixer.active)
                    else -> result.notImplemented()
                }
            } catch (t: Throwable) {
                result.error("bgm", t.message, null)
            }
        }
        EventChannel(messenger, EVENTS).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }
                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            },
        )
    }

    private fun start(path: String, seekMs: Long): Boolean {
        val ctx = appContext ?: return false
        if (!attachProcessor()) return false
        val uri = uriFor(path) ?: return false
        return mixer.start(ctx, uri, seekMs)
    }

    private fun uriFor(path: String): Uri? {
        if (path.isBlank()) return null
        return when {
            path.startsWith("http://") || path.startsWith("https://") ||
                path.startsWith("content://") || path.startsWith("file://") -> Uri.parse(path)
            else -> Uri.fromFile(File(path))
        }
    }

    private fun webRtcPlugin(): FlutterWebRTCPlugin? {
        val fromEngine = mainEngine?.plugins?.get(FlutterWebRTCPlugin::class.java)
        if (fromEngine is FlutterWebRTCPlugin) return fromEngine
        return FlutterWebRTCPlugin.sharedSingleton
    }

    private fun attachProcessor(): Boolean {
        return try {
            if (attachedTo is com.cloudwebrtc.webrtc.audio.AudioProcessingController) {
                return true
            }
            val plugin = webRtcPlugin() ?: return false
            val controller = try {
                plugin.audioProcessingController
            } catch (_: Throwable) {
                null
            } ?: return false
            if (attachedTo !== controller) {
                val previous = attachedTo
                if (previous is com.cloudwebrtc.webrtc.audio.AudioProcessingController) {
                    previous.capturePostProcessing.removeProcessor(processor)
                }
                controller.capturePostProcessing.addProcessor(processor)
                attachedTo = controller
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun emit(event: String) {
        main.post {
            try { eventSink?.success(event) } catch (_: Throwable) {}
        }
    }
}
