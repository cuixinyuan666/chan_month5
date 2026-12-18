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
import kotlin.random.Random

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
                        // 切扇区：低沉金属
                        playMetal(freq = 1500.0, durationMs = 85, gain = 0.28)
                        result.success(null)
                    }
                    "playMetalConfirm" -> {
                        // 滑出执行：更低沉、更厚重
                        playMetal(freq = 1100.0, durationMs = 140, gain = 0.36)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * 代码合成金属敲击声：高频不协和泛音（钟/钹模态）+ 起音噪声瞬态（"嚓"）。
     * 用 AudioTrack 直接写 PCM，零音频文件、零第三方依赖。
     */
    private fun playMetal(freq: Double, durationMs: Int, gain: Double) {
        val sampleRate = 44100
        val total = sampleRate * durationMs / 1000
        val data = ShortArray(total)
        // 金属模态泛音（非整数倍 → 金属/钟质感）：基频主导、泛音递减，
        // 衰减偏慢 → 音调更低沉厚重。
        val partials = listOf(
            Triple(1.00, 1.00, 9.0),
            Triple(2.76, 0.62, 13.0),
            Triple(5.40, 0.32, 19.0),
            Triple(8.93, 0.16, 26.0),
            Triple(13.3, 0.08, 34.0)
        )
        val rng = Random(System.nanoTime())
        for (i in 0 until total) {
            val t = i.toDouble() / sampleRate
            var s = 0.0
            for ((ratio, amp, decay) in partials) {
                s += amp * exp(-decay * t) * sin(2.0 * PI * freq * ratio * t)
            }
            // 起音噪声瞬态：前 10ms 白噪声快速衰减，模拟金属被敲击的"嚓"
            if (t < 0.010) {
                val noise = (rng.nextDouble() * 2.0 - 1.0)
                s += noise * 0.35 * exp(-t * 500.0)
            }
            // 极短淡入防爆音
            val attack = minOf(1.0, t / 0.0015)
            // 归一化（泛音叠加可能 >1），留 0.9 余量
            val norm = s / 3.0
            data[i] = (norm * gain * attack * 32767).toInt().coerceIn(-32768, 32767).toShort()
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
