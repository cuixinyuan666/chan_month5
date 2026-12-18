package com.chan.chan_kline

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.sin

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.chan.chan_kline/sfx"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "playMetalTick" -> {
                        // 切扇区：轻、短
                        playMetal(freq = 1760.0, durationMs = 55, gain = 0.22)
                        result.success(null)
                    }
                    "playMetalConfirm" -> {
                        // 滑出执行：亮、略长
                        playMetal(freq = 1320.0, durationMs = 90, gain = 0.30)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * 代码合成金属"叮"：基频 + 三个不协和泛音（金属感），指数衰减包络。
     * 用 AudioTrack 直接写 PCM，零音频文件、零第三方依赖。
     */
    private fun playMetal(freq: Double, durationMs: Int, gain: Double) {
        val sampleRate = 44100
        val total = sampleRate * durationMs / 1000
        val data = ShortArray(total)
        // 金属泛音比（不协和 → 金属感），各自衰减速度不同
        val partials = listOf(
            Triple(1.00, 1.00, 9.0),
            Triple(2.76, 0.55, 13.0),
            Triple(5.40, 0.32, 18.0),
            Triple(8.93, 0.18, 24.0)
        )
        for (i in 0 until total) {
            val t = i.toDouble() / sampleRate
            var s = 0.0
            for ((ratio, amp, decay) in partials) {
                s += amp * exp(-decay * t) * sin(2.0 * PI * freq * ratio * t)
            }
            // 起音 3ms 淡入防爆音
            val attack = minOf(1.0, t / 0.003)
            data[i] = (s * gain * attack * 32767).toInt().coerceIn(-32768, 32767).toShort()
        }
        val track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(sampleRate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()
            )
            .setBufferSizeInBytes(data.size * 2)
            .setTransferMode(AudioTrack.MODE_STATIC)
            .build()
        track.write(data, 0, data.size)
        track.play()
        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
            try { track.stop(); track.release() } catch (_: Exception) {}
        }, durationMs.toLong() + 80)
    }
}
