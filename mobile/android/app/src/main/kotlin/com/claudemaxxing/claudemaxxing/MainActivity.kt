package com.claudemaxxing.claudemaxxing

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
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
    private var watching: ConnectivityManager.NetworkCallback? = null

    // The screen's fastest mode at its own size: Android may leave an app at 60 Hz on a 120 Hz screen.
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT < 23) return
        @Suppress("DEPRECATION")
        val screen = windowManager.defaultDisplay
        val now = screen.mode
        val best = screen.supportedModes
            .filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
            .maxByOrNull { it.refreshRate } ?: return
        window.attributes = window.attributes.apply { preferredDisplayModeId = best.modeId }
    }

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
        // The connection with the PC (link.dart): the phone lost its network, or has another one.
        val net = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "claudemaxxing/net")
        net.setMethodCallHandler { call, result ->
            when (call.method) {
                "watch" -> result.success(watchNetwork(net))
                "tailscale" -> {
                    val app = packageManager.getLaunchIntentForPackage(TAILSCALE)
                        ?: Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$TAILSCALE"))
                    try {
                        startActivity(app)
                        result.success(null)
                    } catch (e: ActivityNotFoundException) {
                        result.error("none", null, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        // The headphones' press and hold (dictate.dart): VoiceActivity says "hold"; the app asks "pending" when it opens.
        voice = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "claudemaxxing/voice").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "pending" -> {
                        result.success(if (!VoiceActivity.pending) false else if (VoiceActivity.pendingWhatsApp) "whatsapp" else true)
                        VoiceActivity.pending = false
                    }
                    // The headphones' WhatsApp gesture (Headphones.kt): each answers whether it is on now.
                    "linked" -> result.success(Headphones.linked(this@MainActivity))
                    "link" -> {
                        linking?.success(Headphones.linked(this@MainActivity))
                        linking = result
                        Headphones.link(this@MainActivity) {
                            linking?.success(false)
                            linking = null
                        }
                    }
                    "unlink" -> {
                        Headphones.unlink(this@MainActivity)
                        result.success(Headphones.linked(this@MainActivity))
                    }
                    else -> result.notImplemented()
                }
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

    /** The network now (PhoneNet in logic.dart); from here on, [net] hears "network" when it is another one. */
    private fun watchNetwork(net: MethodChannel): String {
        val manager = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        if (Build.VERSION.SDK_INT < 24) return "other"
        val start = manager.activeNetwork
        val kind = start?.let { kindOf(manager.getNetworkCapabilities(it)) } ?: "none"
        if (watching == null) {
            var last = start to kind
            watching = object : ConnectivityManager.NetworkCallback() {
                // Follows every new network, and comes again with each change of its signal.
                override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = tell(network, kindOf(caps))
                override fun onLost(network: Network) = tell(null, "none")
                private fun tell(network: Network?, kind: String) = runOnUiThread {
                    if (last != network to kind) net.invokeMethod("network", kind)
                    last = network to kind
                }
            }.also { manager.registerDefaultNetworkCallback(it) }
        }
        return kind
    }

    private fun kindOf(caps: NetworkCapabilities?): String {
        val mobileOnly = caps != null && caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) && !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        return if (mobileOnly) "cellular" else "other"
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

    @Deprecated("Android's own dialog for linking the headphones answers here")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != Headphones.LINK_REQUEST) return
        linking?.success(Headphones.linked(this))
        linking = null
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
        watching?.let { (getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager).unregisterNetworkCallback(it) }
        watching = null
        // Without the engine nobody would hang up: never leave the microphone's service behind.
        stopService(Intent(this, CallService::class.java))
        CallService.channel = null
        voice = null
        super.onDestroy()
    }

    private var linking: MethodChannel.Result? = null

    companion object {
        var voice: MethodChannel? = null
            private set
        private const val MIC_REQUEST = 4783
        private const val TAILSCALE = "com.tailscale.ipn"
    }
}

/** Its own class: the manifest merger would mix it up with the plugins' FileProviders. */
class PcFileProvider : FileProvider()
