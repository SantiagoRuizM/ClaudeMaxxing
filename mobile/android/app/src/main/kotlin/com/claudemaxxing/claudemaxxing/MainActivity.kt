package com.claudemaxxing.claudemaxxing

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

private const val APK_URL = "https://github.com/SantiagoRuizM/ClaudeMaxxing/releases/latest/download/ClaudeMaxxing.apk"

/** Hosts the app, and starts the call's service while on screen: Android allows the microphone only that way. */
class MainActivity : FlutterActivity() {
    private var pending: Pair<MethodCall, MethodChannel.Result>? = null
    private var listening: AudioTrack? = null
    private var listenRate = 48000
    private var listenWritten = 0L // frames since start

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The browser downloads the update, so the app needs no permission to install packages.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "claudemaxxing/update").setMethodCallHandler { call, result ->
            if (call.method != "download") {
                result.notImplemented()
            } else {
                try {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(APK_URL)))
                    result.success(true)
                } catch (e: ActivityNotFoundException) {
                    result.success(false)
                }
            }
        }
        // A file from the PC (files.dart), saved in the cache: opened by the app the user picks, which may read it.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "claudemaxxing/files").setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            if (call.method != "open" || path == null) {
                result.notImplemented()
            } else {
                try {
                    val uri = FileProvider.getUriForFile(this, "$packageName.files", File(path))
                    val view = Intent(Intent.ACTION_VIEW).setDataAndType(uri, call.argument<String>("mime") ?: "*/*")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    startActivity(Intent.createChooser(view, null))
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
        }
        // Escuchar el PC (listen.dart): 16-bit stereo PCM as it arrives. Writes never block: what doesn't fit in the
        // track's second is dropped, so a late burst from the network never puts the sound far behind the PC. The
        // track plays once 0.3 s are waiting, and pauses when it runs dry (a network blip, the PC silent): after a gap
        // the sound comes back whole instead of in crackles.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "claudemaxxing/listen").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    stopListening()
                    val rate = call.argument<Int>("rate") ?: 48000
                    listenRate = rate
                    listenWritten = 0
                    val format = AudioFormat.Builder().setSampleRate(rate).setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build()
                    val min = AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT)
                    listening = AudioTrack.Builder()
                        .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
                        .setAudioFormat(format)
                        .setBufferSizeInBytes(maxOf(min, rate * 4))
                        .setTransferMode(AudioTrack.MODE_STREAM)
                        .build()
                    result.success(null)
                }
                "write" -> {
                    val data = call.arguments as? ByteArray
                    val track = listening
                    if (data != null && track != null) {
                        val playing = track.playState == AudioTrack.PLAYSTATE_PLAYING
                        if (playing && listenWritten - (track.playbackHeadPosition.toLong() and 0xFFFFFFFFL) <= 0) track.pause()
                        val n = track.write(data, 0, data.size, AudioTrack.WRITE_NON_BLOCKING)
                        if (n > 0) listenWritten += n / 4
                        val queued = listenWritten - (track.playbackHeadPosition.toLong() and 0xFFFFFFFFL)
                        if (track.playState != AudioTrack.PLAYSTATE_PLAYING && queued >= listenRate * 3 / 10) track.play()
                    }
                    result.success(null)
                }
                "stop" -> {
                    stopListening()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "claudemaxxing/call")
        CallService.channel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> start(call, result)
                "stop" -> {
                    stopService(Intent(this, CallService::class.java))
                    result.success(null)
                }
                else -> {
                    CallService.instance?.handle(call)
                    result.success(null)
                }
            }
        }
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= 23 && checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            pending?.second?.success(false)
            pending = call to result
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MIC_REQUEST)
        } else {
            launchCall(call, result)
        }
    }

    private fun launchCall(call: MethodCall, result: MethodChannel.Result) {
        val intent = Intent(this, CallService::class.java)
        for (key in CallService.EXTRAS) intent.putExtra(key, call.argument<String>(key))
        // startService, not startForegroundService: the app is on screen, and a hang-up before the service is up can't crash it.
        try {
            startService(intent)
            result.success(true)
        } catch (e: IllegalStateException) {
            result.success(false)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != MIC_REQUEST) return
        val (call, result) = pending ?: return
        pending = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) launchCall(call, result) else result.success(false)
    }

    // Back during a call hides the app instead of closing it: the conversation's logic lives in this engine.
    override fun popSystemNavigator(): Boolean {
        if (CallService.instance == null) return super.popSystemNavigator()
        moveTaskToBack(true)
        return true
    }

    private fun stopListening() {
        listening?.run { stop(); release() }
        listening = null
    }

    override fun onDestroy() {
        stopListening()
        // Without the engine nobody would hang up: never leave the microphone's service behind.
        stopService(Intent(this, CallService::class.java))
        CallService.channel = null
        super.onDestroy()
    }

    private companion object {
        const val MIC_REQUEST = 4783
    }
}

/** Its own class: the manifest merger would mix it up with the plugins' FileProviders. */
class PcFileProvider : FileProvider()
