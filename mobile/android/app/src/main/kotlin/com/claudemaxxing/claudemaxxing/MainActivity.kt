package com.claudemaxxing.claudemaxxing

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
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
    private var listening: PcSpeaker? = null
    private var toOpen: String? = null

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
        // Escuchar el PC (listen.dart): PcSpeaker plays it; metered says whether to ask the PC for AAC (mobile data).
        val listen = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "claudemaxxing/listen")
        listen.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    stopListening()
                    listening = PcSpeaker(this, call.argument<Int>("rate") ?: 48000) { listen.invokeMethod("button", it) }
                    result.success(null)
                }
                "write" -> {
                    (call.arguments as? ByteArray)?.let { listening?.pcm(it) }
                    result.success(null)
                }
                "aac" -> {
                    (call.arguments as? ByteArray)?.let { listening?.aac(it) }
                    result.success(null)
                }
                "reset" -> {
                    listening?.reset()
                    result.success(null)
                }
                "metered" -> result.success((getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager).isActiveNetworkMetered)
                "stop" -> {
                    stopListening()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // The headphones' press and hold (dictate.dart): VoiceActivity says "hold"; the app asks "pending" when it opens.
        voice = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "claudemaxxing/voice").apply {
            setMethodCallHandler { call, result ->
                if (call.method != "pending") return@setMethodCallHandler result.notImplemented()
                result.success(VoiceActivity.pending)
                VoiceActivity.pending = false
            }
        }
        // The home screen widgets (Widgets.kt, lib/home_widgets.dart): the app asks "pending" for the tap that opened it.
        toOpen = tapped(intent)
        widgets = Widgets.channel(applicationContext, flutterEngine) { toOpen.also { toOpen = null } }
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

    /** Where a widget's tap goes. Not when Recents brings the app back with the tap that once opened it. */
    private fun tapped(intent: Intent) =
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) null else intent.getStringExtra(Widgets.OPEN)?.ifEmpty { null }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        tapped(intent)?.let { widgets?.invokeMethod("open", it) }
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
        listening?.release()
        listening = null
    }

    override fun onDestroy() {
        stopListening()
        // Without the engine nobody would hang up: never leave the microphone's service behind.
        stopService(Intent(this, CallService::class.java))
        CallService.channel = null
        voice = null
        widgets = null
        super.onDestroy()
    }

    companion object {
        var voice: MethodChannel? = null
            private set
        var widgets: MethodChannel? = null
            private set
        private const val MIC_REQUEST = 4783
    }
}

/** Its own class: the manifest merger would mix it up with the plugins' FileProviders. */
class PcFileProvider : FileProvider()
