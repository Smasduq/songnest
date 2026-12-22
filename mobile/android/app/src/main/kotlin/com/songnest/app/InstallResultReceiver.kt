package com.songnest.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build

class InstallResultReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(
            PackageInstaller.EXTRA_STATUS,
            PackageInstaller.STATUS_FAILURE,
        )
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)

        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirmIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirmIntent != null) {
                    confirmIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    context.startActivity(confirmIntent)
                } else {
                    listener?.invoke("failed", "Missing installer confirmation intent")
                }
            }
            PackageInstaller.STATUS_SUCCESS -> listener?.invoke("installed", null)
            PackageInstaller.STATUS_FAILURE_ABORTED -> listener?.invoke("cancelled", null)
            else -> listener?.invoke("failed", message ?: "Update installation failed")
        }
    }

    companion object {
        const val ACTION_RESULT = "com.songnest.app.INSTALL_SESSION_RESULT"

        @Volatile
        var listener: ((status: String, message: String?) -> Unit)? = null
    }
}
