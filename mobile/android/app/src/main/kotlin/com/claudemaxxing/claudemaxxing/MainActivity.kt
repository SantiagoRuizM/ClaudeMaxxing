package com.claudemaxxing.claudemaxxing

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

private const val APK_URL = "https://github.com/SantiagoRuizM/ClaudeMaxxing/releases/latest/download/ClaudeMaxxing.apk"

/** Hosts the app, and starts the call's service while on screen: Android allows the microphone only that way. */
class MainActivity : FlutterActivity() {
    private var pending: ((Boolean) -> Unit)? = null // waits for the microphone's permission
    private var mic: PcMic? = null
    private var listening: PcSpeaker? = null
    private var watching: ConnectivityManager.NetworkCallback? = null
    private var toOpen: String? = null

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
        // A message dictated in the app, when the PC writes it (session.dart, ears.dart).
        val microphone = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "claudemaxxing/mic")
        microphone.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> withMicrophone { allowed ->
                    mic?.stop()
                    mic = if (allowed) PcMic(Handler(Looper.getMainLooper()), { microphone.invokeMethod("audio", it) }, { microphone.invokeMethod("failed", null) }) else null
                    result.success(allowed)
                }
                "stop" -> {
                    mic?.stop()
                    mic = null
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
                // Tailscale's own entry for automations: it turns on without showing, if it was set up once. False: it is not installed.
                "tailscaleOn" -> {
                    val installed = packageManager.getLaunchIntentForPackage(TAILSCALE) != null
                    if (installed) sendBroadcast(Intent("$TAILSCALE.CONNECT_VPN").setClassName(TAILSCALE, "$TAILSCALE.IPNReceiver").addFlags(Intent.FLAG_INCLUDE_STOPPED_PACKAGES))
                    result.success(installed)
                }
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
                "start" -> withMicrophone { if (it) launchCall(call, result) else result.success(false) }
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

    /** The phone's side now; from here on, [net] hears "network" when it is another one. */
    private fun watchNetwork(net: MethodChannel): Map<String, Any> {
        val manager = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        val side = phoneSide(manager)
        if (watching == null && Build.VERSION.SDK_INT >= 24) {
            var last = manager.activeNetwork to side
            watching = object : ConnectivityManager.NetworkCallback() {
                // Follows every new network, and comes again with each change of its signal.
                override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = tell(network)
                override fun onLinkPropertiesChanged(network: Network, link: LinkProperties) = tell(network)
                override fun onLost(network: Network) = tell(null)
                private fun tell(network: Network?) = runOnUiThread {
                    val now = network to if (network == null) mapOf("net" to "none", "internet" to false, "tailscale" to false) else phoneSide(manager)
                    if (last != now) net.invokeMethod("network", now.second)
                    last = now
                }
            }.also { manager.registerDefaultNetworkCallback(it) }
        }
        return side
    }

    /** PhoneSide in logic.dart: the network in use, whether the phone reaches the internet and whether Tailscale is on. */
    @Suppress("DEPRECATION")
    private fun phoneSide(manager: ConnectivityManager): Map<String, Any> {
        val active = manager.activeNetwork
        val all = manager.allNetworks.associateWith { manager.getNetworkCapabilities(it) }
        val caps = active?.let { manager.getNetworkCapabilities(it) }
        val mobileOnly = caps != null && caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) && !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        return mapOf(
            "net" to if (active == null) "none" else if (mobileOnly) "cellular" else "other",
            // Not by the VPN's word: Android takes it as good without trying it.
            "internet" to all.values.any {
                it != null && it.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) && it.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) &&
                    it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            },
            "tailscale" to all.any { (network, its) ->
                its?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true && manager.getLinkProperties(network)?.linkAddresses.orEmpty().any { isTailscale(it.address.address) }
            },
        )
    }

    /** Where a widget's tap goes. Not when Recents brings the app back with the tap that once opened it. */
    private fun tapped(intent: Intent) =
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) null else intent.getStringExtra(Widgets.OPEN)?.ifEmpty { null }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        tapped(intent)?.let { widgets?.invokeMethod("open", it) }
    }

    private fun withMicrophone(go: (Boolean) -> Unit) {
        if (Build.VERSION.SDK_INT >= 23 && checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            pending?.invoke(false)
            pending = go
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MIC_REQUEST)
        } else {
            go(true)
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
        val go = pending ?: return
        pending = null
        go(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
    }

    // Back hides the app, as the home button does, instead of closing it: a call, the sessions' notification and the
    // widgets live in this engine, and without it they stay as they were.
    override fun popSystemNavigator(): Boolean {
        moveTaskToBack(true)
        return true
    }

    private fun stopListening() {
        listening?.release()
        listening = null
    }

    override fun onDestroy() {
        stopListening()
        mic?.stop()
        mic = null
        watching?.let { (getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager).unregisterNetworkCallback(it) }
        watching = null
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
        private const val TAILSCALE = "com.tailscale.ipn"
    }
}

/** An address of 100.64.0.0/10: Tailscale's on a VPN; on mobile data it can be the carrier's own. */
fun isTailscale(address: ByteArray) = address.size == 4 && address[0].toInt() == 100 && address[1].toInt() and 0xC0 == 64

/** Its own class: the manifest merger would mix it up with the plugins' FileProviders. */
class PcFileProvider : FileProvider()
