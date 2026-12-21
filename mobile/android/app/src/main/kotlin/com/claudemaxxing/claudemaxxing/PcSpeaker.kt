package com.claudemaxxing.claudemaxxing

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaCodec
import android.media.MediaFormat
import android.media.VolumeProvider
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.SystemClock
import android.util.Log
import java.nio.ByteBuffer

/**
 * Escuchar el PC (listen.dart): the PC's sound as it arrives, 16-bit stereo PCM, or AAC in ADTS frames on mobile
 * data (decoded here to the same PCM). The track pauses when it runs dry (a network blip, the PC silent) and comes
 * back where the PC is, not where it stopped (LiveEdge). Writes never block: when the track is full the sound is
 * too far behind, so what it holds plays out and it comes back the same way.
 * While it exists, the headphones' buttons (play/pause, next, previous) go to [onButton] as the PC's action ids, and
 * their volume down lowers the music to a quarter or gives it back, and their volume up starts a WhatsApp dictation.
 */
class PcSpeaker(private val context: Context, private val rate: Int, private val onButton: (String) -> Unit) {
    private val track: AudioTrack = AudioTrack.Builder()
        .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
        .setAudioFormat(AudioFormat.Builder().setSampleRate(rate).setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build())
        .setBufferSizeInBytes(maxOf(AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT), rate * 6))
        .setTransferMode(AudioTrack.MODE_STREAM)
        .build().apply {
            // By default a new track only sounds once it is full, 1.5 s behind the PC.
            if (Build.VERSION.SDK_INT >= 31) setStartThresholdInFrames(rate * LiveEdge.LEAST / 1000)
        }
    private val edge = LiveEdge(rate * 4 / 1000)
    private var written = 0L // frames
    private var late = false // the track filled up: nothing more goes in until it runs dry
    private var decoder: MediaCodec? = null
    private var pending = ByteArray(0) // the start of an ADTS frame still arriving

    // Android gives the headphones' buttons to the media session of the app that last played audio: this one.
    private val session = MediaSession(context, "ClaudeMaxxing PC").apply {
        setCallback(object : MediaSession.Callback() {
            override fun onPlay() = playPause(true)
            override fun onPause() = playPause(false)
            override fun onSkipToNext() = onButton("media-next")
            override fun onSkipToPrevious() = onButton("media-prev")
        })
        isActive = true
    }

    // The headphones change the phone's volume themselves, and all that arrives is the new volume. The phone's own
    // volume keys go through [keys] instead, so they still turn it up and down.
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var low = false
    private var oursAt = 0L // the last volume change made here, which is not the headphones'

    private fun volume(change: () -> Unit) {
        oursAt = SystemClock.elapsedRealtime()
        change()
        keys.currentVolume = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
    }

    private val keys: VolumeProvider = object : VolumeProvider(VOLUME_CONTROL_ABSOLUTE,
        audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC), audio.getStreamVolume(AudioManager.STREAM_MUSIC)) {
        override fun onAdjustVolume(direction: Int) = volume { audio.adjustStreamVolume(AudioManager.STREAM_MUSIC, direction, 0) }
        override fun onSetVolumeTo(to: Int) = volume { audio.setStreamVolume(AudioManager.STREAM_MUSIC, to, 0) }
    }

    private val volumeChanged = object : BroadcastReceiver() {
        override fun onReceive(c: Context, intent: Intent) {
            if (intent.getIntExtra("android.media.EXTRA_VOLUME_STREAM_TYPE", -1) != AudioManager.STREAM_MUSIC) return
            val now = intent.getIntExtra("android.media.EXTRA_VOLUME_STREAM_VALUE", -1)
            val before = intent.getIntExtra("android.media.EXTRA_PREV_VOLUME_STREAM_VALUE", -1)
            if (now == before) return
            keys.currentVolume = now
            // One press is a small step; a bigger one is a finger on Android's volume bar.
            val step = maxOf(1, keys.maxVolume / 7)
            // Up is the WhatsApp gesture only once it is switched on (Headphones.kt): until then it is volume.
            val whatsApp = now - before in 1..step && Headphones.linked(context)
            if (!whatsApp && before - now !in 1..step || SystemClock.elapsedRealtime() - oursAt < 500 || CallService.instance != null) return
            volume { audio.setStreamVolume(AudioManager.STREAM_MUSIC, before, 0) }
            if (whatsApp) {
                // shortcut: at the top of the volume the headphones' up changes nothing and never arrives; keep it below.
                Log.i("PcSpeaker", "headphones' volume up: WhatsApp dictation")
                context.startActivity(Intent(context, VoiceActivity::class.java).putExtra(VoiceActivity.WHATSAPP, true)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return
            }
            low = !low
            track.setVolume(if (low) 0.25f else 1f)
            Log.i("PcSpeaker", "headphones' volume down: ${if (low) "low" else "back"}")
        }
    }

    init {
        report(false)
        session.setPlaybackToRemote(keys)
        val filter = IntentFilter("android.media.VOLUME_CHANGED_ACTION")
        if (Build.VERSION.SDK_INT >= 33) context.registerReceiver(volumeChanged, filter, Context.RECEIVER_NOT_EXPORTED)
        else context.registerReceiver(volumeChanged, filter)
    }

    // The PC only has a play/pause toggle, so both send it. The state flips now, before the sound follows, so the
    // headphones' next press asks for the opposite.
    private fun playPause(playing: Boolean) {
        report(playing)
        onButton("media-play")
    }

    /** What the headphones are told: whether the PC sounds. */
    private fun report(playing: Boolean) {
        // During a call the buttons are the call's, and a session that starts playing would take them.
        if (CallService.instance != null) return
        session.setPlaybackState(PlaybackState.Builder()
            .setActions(PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or
                PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS)
            .setState(if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                PlaybackState.PLAYBACK_POSITION_UNKNOWN, if (playing) 1f else 0f)
            .build())
    }

    private fun played() = track.playbackHeadPosition.toLong() and 0xFFFFFFFFL

    fun pcm(data: ByteArray) {
        if (track.playState == AudioTrack.PLAYSTATE_PLAYING && written - played() <= 0) {
            track.pause()
            late = false
            report(false)
        }
        if (track.playState == AudioTrack.PLAYSTATE_PLAYING) {
            if (!late) late = !write(data)
            return
        }
        write(edge.add(data, SystemClock.elapsedRealtime()) ?: return)
        track.play()
        report(true)
    }

    /** Whether all of it fit. */
    private fun write(data: ByteArray): Boolean {
        val n = track.write(data, 0, data.size, AudioTrack.WRITE_NON_BLOCKING)
        if (n > 0) written += n / 4
        return n == data.size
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

    // Raw frames, their ADTS header taken off: Android's AAC decoder (C2SoftAacDec) refuses ADTS input with
    // is-adts on some phones (a transport sync error each frame, silence out), as its own extractors never send it.
    private fun decode(data: ByteArray, at: Int, length: Int) {
        val header = if (data[at + 1].toInt() and 1 == 1) 7 else 9 // protection_absent: no CRC
        if (length <= header) return
        val codec = decoder ?: newDecoder(data, at).also { decoder = it }
        drain()
        val index = codec.dequeueInputBuffer(10_000)
        if (index < 0) return // the decoder is full: this frame is dropped, like PCM that doesn't fit
        codec.getInputBuffer(index)!!.apply { clear(); put(data, at + header, length - header) }
        codec.queueInputBuffer(index, 0, length - header, 0, 0)
    }

    // The decoder for the stream this ADTS header starts: its AudioSpecificConfig (object type, sample rate index,
    // channels) as csd-0, as Android's AAC extractor builds it. The PC sends AAC-LC, 48 kHz, stereo: 0x11 0x90.
    private fun newDecoder(h: ByteArray, at: Int): MediaCodec {
        val objectType = ((h[at + 2].toInt() ushr 6) and 3) + 1
        val rateIndex = (h[at + 2].toInt() ushr 2) and 0xF
        val channels = ((h[at + 2].toInt() and 1) shl 2) or ((h[at + 3].toInt() ushr 6) and 3)
        val csd = byteArrayOf(((objectType shl 3) or (rateIndex ushr 1)).toByte(), (((rateIndex and 1) shl 7) or (channels shl 3)).toByte())
        val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, rate, channels).apply {
            setByteBuffer("csd-0", ByteBuffer.wrap(csd))
        }
        return MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_AUDIO_AAC).apply {
            configure(format, null, null, 0)
            start()
        }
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
        context.unregisterReceiver(volumeChanged)
        session.release()
        releaseDecoder()
        track.run { stop(); release() }
    }
}
