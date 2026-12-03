package com.hiddify.hiddify.bg

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.hiddify.hiddify.Settings
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
            }

            else -> return
        }
        // Keep this process alive until Android accepts the foreground-service start.
        val pending = goAsync()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                if (Settings.startedByUser) {
                    withContext(Dispatchers.Main) {
                        if (Settings.startedByUser) {
                            Settings.startCoreAfterStartingService = true
                            BoxService.start(automaticRestart = true)
                        }
                    }
                }
            } catch (e: Exception) {
                Log.w("A/BootReceiver", "VPN restart could not be started", e)
            } finally {
                pending.finish()
            }
        }
    }
}
