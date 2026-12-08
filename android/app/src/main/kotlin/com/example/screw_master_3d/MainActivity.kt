package com.example.screw_master_3d

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val audioExecutor = Executors.newFixedThreadPool(4)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "screw_game")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "playPcm" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes != null && bytes.isNotEmpty()) {
                            playPcmAsync(bytes)
                        }
                        result.success(null)
                    }
                    "loadProgress" -> {
                        val prefs = getSharedPreferences("wood_screw_prefs", Context.MODE_PRIVATE)
                        result.success(
                            mapOf(
                                "level" to prefs.getInt("level", 1),
                                "coins" to prefs.getInt("coins", 0),
                                "sound" to prefs.getBoolean("sound", true),
                                "lastBonusDate" to (prefs.getString("lastBonusDate", "") ?: "")
                            )
                        )
                    }
                    "saveProgress" -> {
                        val prefs = getSharedPreferences("wood_screw_prefs", Context.MODE_PRIVATE)
                        val editor = prefs.edit()
                        call.argument<Int>("level")?.let { editor.putInt("level", it) }
                        call.argument<Int>("coins")?.let { editor.putInt("coins", it) }
                        call.argument<Boolean>("sound")?.let { editor.putBoolean("sound", it) }
                        call.argument<String>("lastBonusDate")?.let { editor.putString("lastBonusDate", it) }
                        editor.apply()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun playPcmAsync(pcmBytes: ByteArray) {
        audioExecutor.execute {
            try {
                val track = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_GAME)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                            .setSampleRate(22050)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                            .build()
                    )
                    .setBufferSizeInBytes(pcmBytes.size)
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .build()

                track.write(pcmBytes, 0, pcmBytes.size)
                track.play()

                val durationMs = (pcmBytes.size.toLong() * 1000L) / (22050L * 2L)
                Thread.sleep(durationMs + 40L)
                track.stop()
                track.release()
            } catch (_: Exception) {
            }
        }
    }
}
