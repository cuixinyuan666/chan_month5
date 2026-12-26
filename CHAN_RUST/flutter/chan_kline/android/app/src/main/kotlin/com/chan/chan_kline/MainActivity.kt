package com.chan.chan_kline

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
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

    /// 同一时刻只保留一个正在发声的音轨：连续切扇区时先停掉上一个，
    /// 避免多个 AudioTrack 叠加发声、拖尾或耗尽系统音轨资源。
    private var currentTrack: AudioTrack? = null
    private val releaseHandler = Handler(Looper.getMainLooper())
    private val releaseRunnable = Runnable { releaseCurrentTrack() }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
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
                } catch (e: Exception) {
                    releaseCurrentTrack()
                    result.error(
                        "audio_error",
                        e.message ?: "playMetal failed",
                        null,
                    )
                }
            }
    }

    /**
     * 代码合成金属敲击声：高频不协和泛音（钟/钹模态）+ 起音噪声瞬态（"嚓"）。
     * 用 AudioTrack 直接写 PCM，零音频文件、零第三方依赖。
     */
    private fun playMetal(freq: Double, durationMs: Int, gain: Double) {
        try {
            val data = synthesizeMetal(freq, durationMs, gain)
            releaseHandler.removeCallbacks(releaseRunnable)
            releaseCurrentTrack()
            val sampleRate = 44100
            val format = AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(sampleRate)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                .build()
            val minBuffer = AudioTrack.getMinBufferSize(
                sampleRate,
                AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
            )
            val bufferBytes = maxOf(
                data.size * 2,
                if (minBuffer > 0) minBuffer else 0,
            )
            val track = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                .setAudioFormat(format)
                .setBufferSizeInBytes(bufferBytes)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .build()
            currentTrack = track
            val written = track.write(data, 0, data.size)
            if (written < 0) {
                throw IllegalStateException("AudioTrack.write failed: $written")
            }
            track.play()
            releaseHandler.postDelayed(releaseRunnable, durationMs.toLong() + 80)
        } catch (e: Exception) {
            releaseCurrentTrack()
            throw e
        }
    }

    private fun synthesizeMetal(
        freq: Double,
        durationMs: Int,
        gain: Double,
    ): ShortArray {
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
        // 调频（FM）分量：仿 Chowning 钟音算法，用一个快速衰减、非整数比例的
        // 调制器给每个泛音的相位注入非线性边带——这是"金属质感"的关键，
        // 单纯叠加泛音只是浑厚，FM 边带才带来敲击金属特有的"哗啦"高频毛刺。
        val modRatio = 3.43
        val modIndexPeak = 2.6
        val modDecay = 22.0
        val rng = Random(System.nanoTime())
        for (i in 0 until total) {
            val t = i.toDouble() / sampleRate
            var s = 0.0
            val modIndex = modIndexPeak * exp(-modDecay * t)
            val fmPhase = modIndex * sin(2.0 * PI * freq * modRatio * t)
            for ((ratio, amp, decay) in partials) {
                s += amp * exp(-decay * t) * sin(2.0 * PI * freq * ratio * t + fmPhase)
            }
            // 起音噪声瞬态：前 10ms 白噪声快速衰减，模拟金属被敲击的"嚓"
            if (t < 0.010) {
                val noise = (rng.nextDouble() * 2.0 - 1.0)
                s += noise * 0.35 * exp(-t * 500.0)
            }
            // 极短淡入防爆音
            val attack = minOf(1.0, t / 0.0015)
            // 归一化（泛音叠加 + FM 边带能量更高，可能 >1），留足余量防削波
            val norm = s / 3.3
            data[i] = (norm * gain * attack * 32767).toInt().coerceIn(-32768, 32767).toShort()
        }
        return data
    }

    private fun releaseCurrentTrack() {
        val track = currentTrack ?: return
        currentTrack = null
        try {
            track.stop()
        } catch (_: Exception) {
        }
        try {
            track.release()
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        releaseHandler.removeCallbacks(releaseRunnable)
        releaseCurrentTrack()
        super.onDestroy()
    }
}