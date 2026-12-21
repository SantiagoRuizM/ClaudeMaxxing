package com.claudemaxxing.claudemaxxing

import android.app.Activity
import android.companion.AssociationRequest
import android.companion.BluetoothDeviceFilter
import android.companion.CompanionDeviceManager
import android.content.Context
import android.content.IntentSender
import android.os.Build

/**
 * The headphones' WhatsApp gesture (PcSpeaker): Android lets an app open a screen from the background only for a
 * device it is the companion of, so the phone asks once, in its own dialog, to link the app with the headphones.
 * Linked is also the user's yes to the gesture: without it, the headphones' volume up is only volume.
 */
object Headphones {
    const val LINK_REQUEST = 4784

    private fun manager(context: Context): CompanionDeviceManager? =
        if (Build.VERSION.SDK_INT >= 26) context.getSystemService(CompanionDeviceManager::class.java) else null

    @Suppress("DEPRECATION")
    fun linked(context: Context): Boolean {
        val cdm = manager(context) ?: return false
        return if (Build.VERSION.SDK_INT >= 33) cdm.myAssociations.isNotEmpty() else cdm.associations.isNotEmpty()
    }

    /** Android's dialog, whose answer comes to the activity's onActivityResult; [failed] when it can't show. */
    @Suppress("DEPRECATION")
    fun link(activity: Activity, failed: () -> Unit) {
        val cdm = manager(activity) ?: return failed()
        val request = AssociationRequest.Builder().addDeviceFilter(BluetoothDeviceFilter.Builder().build())
            .setSingleDevice(false).build()
        val show = { sender: IntentSender -> activity.startIntentSenderForResult(sender, LINK_REQUEST, null, 0, 0, 0) }
        if (Build.VERSION.SDK_INT >= 33) {
            cdm.associate(request, activity.mainExecutor, object : CompanionDeviceManager.Callback() {
                override fun onAssociationPending(sender: IntentSender) = show(sender)
                override fun onFailure(error: CharSequence?) = failed()
            })
        } else {
            cdm.associate(request, object : CompanionDeviceManager.Callback() {
                override fun onDeviceFound(sender: IntentSender) = show(sender)
                override fun onFailure(error: CharSequence?) = failed()
            }, null)
        }
    }

    @Suppress("DEPRECATION")
    fun unlink(context: Context) {
        val cdm = manager(context) ?: return
        if (Build.VERSION.SDK_INT >= 33) cdm.myAssociations.forEach { cdm.disassociate(it.id) }
        else cdm.associations.forEach { cdm.disassociate(it) }
    }
}
