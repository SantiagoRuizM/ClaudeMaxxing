package com.claudemaxxing.claudemaxxing

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.WindowManager

/**
 * The headphones' press and hold: Android turns it into its voice command, which opens this. Invisible, over the lock
 * screen too, because Android gives the microphone only to an app with something on screen; it closes once CallService
 * holds it. What to listen to and where it goes is lib/dictate.dart's. With [WHATSAPP] (PcSpeaker: the headphones'
 * volume up, set on a gesture of their own app) it goes to a WhatsApp chat, never to a session.
 */
class VoiceActivity : Activity() {
    private val main = Handler(Looper.getMainLooper())
    private var asked = false
    private var sent = false
    private val whatsApp get() = intent.getBooleanExtra(WHATSAPP, false)

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
    }

    // In onResume and not before: until then the app is not on screen. The permission's dialog comes back here too.
    override fun onResume() {
        super.onResume()
        if (sent) return
        if (Build.VERSION.SDK_INT >= 23 && checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            if (asked) return finish()
            asked = true
            return requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 1)
        }
        sent = true
        val voice = MainActivity.voice
        if (voice == null) {
            // The app was closed: it opens, and asks for this once it is ready.
            // shortcut: with the phone locked it waits for the unlock, run the dictation without the app's engine if that bites.
            pending = true
            pendingWhatsApp = whatsApp
            packageManager.getLaunchIntentForPackage(packageName)?.let { startActivity(it) }
            return finish()
        }
        voice.invokeMethod("hold", if (whatsApp) "whatsapp" else null)
        waitForService(SystemClock.elapsedRealtime() + 5000)
    }

    private fun waitForService(until: Long) {
        if (CallService.instance != null || SystemClock.elapsedRealtime() > until) finish()
        else main.postDelayed({ waitForService(until) }, 100)
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    companion object {
        var pending = false
        var pendingWhatsApp = false
        const val WHATSAPP = "whatsapp"
    }
}
