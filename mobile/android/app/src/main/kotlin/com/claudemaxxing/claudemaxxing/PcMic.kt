package com.claudemaxxing.claudemaxxing

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.util.Log

/**
 * The microphone for the PC to write (lib/ears.dart): 16 kHz mono 16-bit PCM, [got] every 100 ms, until [stop].
 * [got] and [failed] come on [main]'s thread. The permission is asked for before.
 */
class PcMic(private val main: Handler, private val got: (ByteArray) -> Unit, private val failed: () -> Unit) {
    @Volatile private var on = true

    init {
        Thread(::record, "pc-mic").start()
    }

    fun stop() {
        on = false
    }

    @SuppressLint("MissingPermission")
    private fun record() {
        var record: AudioRecord? = null
        try {
            val least = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            record = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, RATE, AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT, maxOf(least, RATE * 2))
            record.startRecording()
            val piece = ByteArray(RATE / 10 * 2)
            while (on) {
                val read = record.read(piece, 0, piece.size)
                check(read > 0) { "read $read" }
                val sound = piece.copyOf(read)
                main.post { if (on) got(sound) }
            }
        } catch (e: RuntimeException) {
            Log.w("PcMic", "no microphone", e)
            main.post { if (on) failed() }
        } finally {
            record?.release()
        }
    }

    companion object {
        private const val RATE = 16000

        /** How loud a piece is, 0 to 100, as its highest sample. */
        fun loudness(pcm: ByteArray): Float {
            var top = 0
            for (i in 0 until pcm.size - 1 step 2) top = maxOf(top, kotlin.math.abs((pcm[i].toInt() and 0xFF) or (pcm[i + 1].toInt() shl 8)))
            return top * 100f / 32768
        }
    }
}
