package com.hiddify.hiddify

import android.annotation.SuppressLint
import android.content.Intent
import android.Manifest
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import android.util.Log
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.lifecycleScope
import com.hiddify.hiddify.bg.ServiceConnection
import com.hiddify.hiddify.bg.ServiceNotification
import com.hiddify.hiddify.constant.Alert
import com.hiddify.hiddify.constant.ServiceMode
import com.hiddify.hiddify.constant.Status
import com.hiddify.hiddify.sonar.SonarUpdate
import com.hiddify.hiddify.sonar.SonarUpdatePlugin
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.LinkedList


class MainActivity : FlutterFragmentActivity(), ServiceConnection.Callback {
    companion object {
        private const val TAG = "ANDROID/MyActivity"
        lateinit var instance: MainActivity

        const val VPN_PERMISSION_REQUEST_CODE = 1001
        const val NOTIFICATION_PERMISSION_REQUEST_CODE = 1010
    }

    private val connection = ServiceConnection(this, this)

    val logList = LinkedList<String>()
    var logCallback: ((Boolean) -> Unit)? = null
    val serviceStatus = MutableLiveData(Status.Stopped)
    val serviceAlerts = MutableLiveData<ServiceEvent?>(null)
    private var startResult: ((String?) -> Unit)? = null
    private var permissionPending = false
    private var startGeneration = 0

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        instance = this
        reconnect()
        flutterEngine.plugins.add(MethodHandler(lifecycleScope))
        flutterEngine.plugins.add(PlatformSettingsHandler())
        flutterEngine.plugins.add(EventHandler())
        flutterEngine.plugins.add(LogHandler())
        flutterEngine.plugins.add(SonarUpdatePlugin())
//        flutterEngine.plugins.add(GroupsChannel(lifecycleScope))
//        flutterEngine.plugins.add(ActiveGroupsChannel(lifecycleScope))
//        flutterEngine.plugins.add(StatsChannel(lifecycleScope))
    }

    fun reconnect() {
        connection.reconnect()
    }

    override fun onResume() {
        super.onResume()
        SonarUpdate.foreground = true
    }

    override fun onPause() {
        SonarUpdate.foreground = false
        super.onPause()
    }

    @SuppressLint("NewApi")
    fun requestServiceStart(onResult: (String?) -> Unit) {
        cancelServiceStart()
        startResult = onResult
        serviceAlerts.value = null
        if (permissionPending) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !ServiceNotification.checkPermission()) {
            permissionPending = true
            try {
                notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
            } catch (e: Exception) {
                permissionPending = false
                failServiceStart(Alert.RequestNotificationPermission, e.message)
            }
            return
        }
        startService0()
    }

    fun cancelServiceStart() {
        startGeneration++
        finishServiceStart("cancelled")
    }

    private fun finishServiceStart(result: String?) {
        val callback = startResult
        startResult = null
        callback?.invoke(result)
    }

    private fun failServiceStart(alert: Alert, message: String?) {
        onServiceAlert(alert, message)
        finishServiceStart(alert.name)
    }

    private fun startService0() {
        if (startResult == null) return
        val generation = startGeneration
        lifecycleScope.launch(Dispatchers.IO) {
            if (Settings.rebuildServiceMode()) {
                connection.reconnect()
            }
            withContext(Dispatchers.Main) {
                if (generation != startGeneration || startResult == null) return@withContext
                if (Settings.serviceMode == ServiceMode.VPN && prepare()) return@withContext
                try {
                    val intent = com.hiddify.hiddify.bg.BoxService.uiStartIntent()
                    ContextCompat.startForegroundService(this@MainActivity, intent)
                    finishServiceStart(null)
                } catch (e: Exception) {
                    failServiceStart(Alert.StartService, e.message)
                }
            }
        }
    }

    private fun prepare(): Boolean {
        return try {
            val intent = VpnService.prepare(this@MainActivity)
            if (intent != null) {
                permissionPending = true
                prepareLauncher.launch(intent)
                true
            } else {
                false
            }
        } catch (e: Exception) {
            permissionPending = false
            failServiceStart(Alert.RequestVPNPermission, e.message)
            true
        }
    }
    private val notificationPermissionLauncher =
        registerForActivityResult(
            ActivityResultContracts.RequestPermission(),
        ) { isGranted ->
            permissionPending = false
            if (startResult == null) return@registerForActivityResult
            if (Settings.dynamicNotification && !isGranted) {
                failServiceStart(Alert.RequestNotificationPermission, null)
            } else {
                startService0()
            }
        }

    private val prepareLauncher =
        registerForActivityResult(
            ActivityResultContracts.StartActivityForResult(),
        ) { result ->
            permissionPending = false
            if (startResult == null) return@registerForActivityResult
            if (result.resultCode == RESULT_OK) {
                startService0()
            } else {
                failServiceStart(Alert.RequestVPNPermission, null)
            }
        }

    override fun onServiceStatusChanged(status: Status) {
        serviceStatus.postValue(status)
    }

    override fun onServiceAlert(type: Alert, message: String?) {
        serviceAlerts.postValue(ServiceEvent(Status.Stopped, type, message))
    }




    override fun onDestroy() {
        cancelServiceStart()
        connection.disconnect()
        super.onDestroy()
    }

    @SuppressLint("NewApi")
    private fun grantNotificationPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                NOTIFICATION_PERMISSION_REQUEST_CODE
            )
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (requestCode == NOTIFICATION_PERMISSION_REQUEST_CODE) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                startService0()
            } else onServiceAlert(Alert.RequestNotificationPermission, null)
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VPN_PERMISSION_REQUEST_CODE) {
            if (resultCode == RESULT_OK) startService0()
            else onServiceAlert(Alert.RequestVPNPermission, null)
        } else if (requestCode == NOTIFICATION_PERMISSION_REQUEST_CODE) {
            if (resultCode == RESULT_OK) startService0()
            else onServiceAlert(Alert.RequestNotificationPermission, null)
        }
    }
}
