package com.puzzlequest50sols.com

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * PuzzleQuest haptics — Android handler for the `puzzlequest/haptics`
 * channel (mega wave). NEW file, not yet wired: the integrator copies it
 * next to MainActivity.kt and registers it (see README in this folder and
 * docs/18_MEGA_HAPTICS_AR.md). Until then the Dart side falls back to
 * Flutter HapticFeedback automatically.
 *
 * Requires `<uses-permission android:name="android.permission.VIBRATE" />`
 * in AndroidManifest.xml (normal permission, no runtime prompt).
 *
 * Protocol: playPattern {event: String, pulses: [{delayMs, durationMs,
 * intensity 0..1}]} -> Boolean handled. cancel -> Boolean.
 */
object PuzzleQuestHaptics {

    fun register(context: Context, dartExecutor: DartExecutor) {
        MethodChannel(dartExecutor.binaryMessenger, "puzzlequest/haptics")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "playPattern" -> {
                        val pulses = call.argument<List<Map<String, Any>>>("pulses")
                        result.success(play(context, pulses))
                    }
                    "cancel" -> {
                        vibrator(context)?.cancel()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun vibrator(context: Context): Vibrator? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val manager =
                context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
            manager?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
    }

    private fun play(context: Context, pulses: List<Map<String, Any>>?): Boolean {
        val vibrator = vibrator(context) ?: return false
        if (!vibrator.hasVibrator() || pulses.isNullOrEmpty()) return false

        // Waveform arrays alternate [off, on, off, on, ...]; amplitudes
        // align per segment (0 = silent gap, 1..255 = motor strength).
        val timings = ArrayList<Long>()
        val amplitudes = ArrayList<Int>()
        for (pulse in pulses) {
            val delay = (pulse["delayMs"] as? Number)?.toLong() ?: 0L
            val duration = (pulse["durationMs"] as? Number)?.toLong() ?: 0L
            val intensity = (pulse["intensity"] as? Number)?.toDouble() ?: 0.5
            if (duration <= 0) continue
            timings.add(delay.coerceAtLeast(0L))
            amplitudes.add(0)
            timings.add(duration)
            amplitudes.add((intensity.coerceIn(0.0, 1.0) * 255).toInt().coerceIn(1, 255))
        }
        if (timings.isEmpty()) return false

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val effect = if (vibrator.hasAmplitudeControl()) {
                    VibrationEffect.createWaveform(
                        timings.toLongArray(),
                        amplitudes.toIntArray(),
                        -1 // no repeat
                    )
                } else {
                    // No amplitude control: timing-only waveform still
                    // preserves the double-thump / stutter shapes.
                    VibrationEffect.createWaveform(timings.toLongArray(), -1)
                }
                vibrator.vibrate(effect)
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(timings.toLongArray(), -1)
            }
            true
        } catch (e: Exception) {
            // Missing VIBRATE permission etc.: report unhandled so the
            // Dart side falls back to HapticFeedback instead of silence.
            false
        }
    }
}
