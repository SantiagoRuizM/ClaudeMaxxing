package com.claudemaxxing.claudemaxxing

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.media.MediaCodec
import android.media.MediaFormat
import android.util.Log

/**
 * Escuchar el PC (listen.dart): the PC's sound as it arrives, 16-bit stereo PCM, or AAC in ADTS frames on mobile
 * data (decoded here to the same PCM). Writes never block: what doesn't fit in the track's second is dropped, so a
 * late burst from the network never puts the sound far behind the PC. The track plays once 0.3 s are waiting, and
 * pauses when it runs dry (a network blip, the PC silent): after a gap the sound comes back whole, not in crackles.
 */
class PcSpeaker(private val rate: Int) {
    private val track: AudioTrack = AudioTrack.Builder()
        .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
        .setAudioFormat(AudioFormat.Builder().setSampleRate(rate).setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build())
        .setBufferSizeInBytes(maxOf(AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT), rate * 4))
        .setTransferMode(AudioTrack.MODE_STREAM)
        .build()
    private var written = 0L // frames
    private var decoder: MediaCodec? = null
    private var pending = ByteArray(0) // the start of an ADTS frame still arriving

    private fun played() = track.playbackHeadPosition.toLong() and 0xFFFFFFFFL

    fun pcm(data: ByteArray) {
        if (track.playState == AudioTrack.PLAYSTATE_PLAYING && written - played() <= 0) track.pause()
        val n = track.write(data, 0, data.size, AudioTrack.WRITE_NON_BLOCKING)
        if (n > 0) written += n / 4
        if (track.playState != AudioTrack.PLAYSTATE_PLAYING && written - played() >= rate * 3 / 10) track.play()
    }

    /** A new connection: a half frame left from the last one would spoil the first of this one. */
    fun reset() {
        pending = ByteArray(0)
    }

    fun aac(data: ByteArray) {
        try {
            val all = pending + data
            var at = 0
            while (all.size - at >= 7) {
                // The ADTS sync word; anything else (the PC's keep-alive zeros) is skipped.
                if (all[at] != 0xFF.toByte() || (all[at + 1].toInt() and 0xF6) != 0xF0) { at++; continue }
                val length = ((all[at + 3].toInt() and 3) shl 11) or ((all[at + 4].toInt() and 0xFF) shl 3) or ((all[at + 5].toInt() and 0xFF) ushr 5)
                if (length < 7) { at++; continue }
                if (all.size - at < length) break
                decode(all, at, length)
                at += length
            }
            pending = all.copyOfRange(at, all.size)
            drain()
        } catch (e: Exception) {
            // A broken frame can put the decoder in error: the next frame starts a new one.
            Log.w("PcSpeaker", "aac: $e")
            releaseDecoder()
            pending = ByteArray(0)
        }
    }

    private fun decode(data: ByteArray, at: Int, length: Int) {
        val codec = decoder ?: MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_AUDIO_AAC).apply {
            configure(MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, rate, 2).apply {
                setInteger(MediaFormat.KEY_IS_ADTS, 1)
            }, null, null, 0)
            start()
        }.also { decoder = it }
        drain()
        val index = codec.dequeueInputBuffer(10_000)
        if (index < 0) return // the decoder is full: this frame is dropped, like PCM that doesn't fit
        codec.getInputBuffer(index)!!.apply { clear(); put(data, at, length) }
        codec.queueInputBuffer(index, 0, length, 0, 0)
    }

    private fun drain() {
        val codec = decoder ?: return
        val info = MediaCodec.BufferInfo()
        while (true) {
            val index = codec.dequeueOutputBuffer(info, 0)
            if (index == MediaCodec.INFO_TRY_AGAIN_LATER) return
            if (index < 0) continue // its format or buffers changed: ask again
            val out = ByteArray(info.size)
            codec.getOutputBuffer(index)!!.apply { position(info.offset); get(out) }
            codec.releaseOutputBuffer(index, false)
            if (out.isNotEmpty()) pcm(out)
        }
    }

    private fun releaseDecoder() {
        decoder?.run { try { stop() } catch (_: Exception) {}; release() }
        decoder = null
    }

    fun release() {
        releaseDecoder()
        track.run { stop(); release() }
    }
}
