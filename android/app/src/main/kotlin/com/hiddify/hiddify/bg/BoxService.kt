package com.hiddify.hiddify.bg

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.os.ParcelFileDescriptor
import android.os.PowerManager
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.MutableLiveData
import com.hiddify.hiddify.Application
import com.hiddify.hiddify.R
import com.hiddify.hiddify.Settings
import com.hiddify.hiddify.constant.Action
import com.hiddify.hiddify.constant.Alert
import com.hiddify.hiddify.constant.Status
import com.hiddify.core.mobile.SetupOptions

import go.Seq
import com.hiddify.core.libbox.Libbox
import com.hiddify.core.mobile.Mobile


import com.hiddify.core.libbox.CommandServer
import com.hiddify.core.libbox.CommandServerHandler
import com.hiddify.core.libbox.Notification
import com.hiddify.core.libbox.PlatformInterface
import com.hiddify.core.libbox.SystemProxyStatus
import com.hiddify.hiddify.BuildConfig
import com.hiddify.hiddify.MainActivity
import com.hiddify.hiddify.constant.Bugs
import com.hiddify.hiddify.sonar.SonarUpdate
import com.hiddify.hiddify.sonar.shouldStartSonarService
import com.hiddify.hiddify.sonar.SonarServiceLifecycle
import com.hiddify.hiddify.sonar.SonarChannelMonitor
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.DelicateCoroutinesApi
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.GlobalScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import java.io.File

class BoxService(
        private val service: Service,
        private val platformInterface: PlatformInterface
)  {

    companion object {
        private const val TAG = "A/BoxService"
        private const val AUTOMATIC_RESTART = "app.sonar.vpn.AUTOMATIC_RESTART"
        private const val UI_START_GENERATION = "app.sonar.vpn.UI_START_GENERATION"
        private var uiStartGeneration = 0

        fun uiStartIntent(): Intent = Intent(Application.application, Settings.serviceClass())
            .putExtra(UI_START_GENERATION, ++uiStartGeneration)

        // The running service's platform interface. The core keeps one per process, and the front
        // core's setup would replace it with null, so MethodHandler passes this one instead.
        @Volatile
        var activePlatformInterface: PlatformInterface? = null
            private set

        private var initializeOnce = false
        private lateinit var workingDir: File
        private fun initialize() {
            System.setProperty("GODEBUG", "efence=1,stacktraceback=2");
            System.setProperty("GOGC", "off");
            if (initializeOnce) return
            val baseDir = Application.application.filesDir

            baseDir.mkdirs()
            workingDir = Application.application.getExternalFilesDir(null) ?: return
            workingDir.mkdirs()
            val tempDir = Application.application.cacheDir
            tempDir.mkdirs()
            Log.d(TAG, "base dir: ${baseDir.path}")
            Log.d(TAG, "working dir: ${workingDir.path}")
            Log.d(TAG, "temp dir: ${tempDir.path}")

//
            //Mobile.setup(baseDir.path, workingDir.path, tempDir.path,  2L ,"127.0.0.1:{Setting}","",false,this)
//            Libbox.setup(baseDir.path, workingDir.path, tempDir.path, false)

//            Libbox.setup(SetupOptions().also {
//                it.basePath = baseDir.path
//                it.workingPath = workingDir.path
//                it.tempPath = tempDir.path
//                it.fixAndroidStack = Bugs.fixAndroidStack
//
//            })
            Libbox.redirectStderr(File(Settings.workingDir, "stderr.log").path)
            initializeOnce = true
            return
        }

        fun start(automaticRestart: Boolean = false) {
            val intent = runBlocking {
                withContext(Dispatchers.IO) {
                    Intent(Application.application, Settings.serviceClass())
                        .putExtra(AUTOMATIC_RESTART, automaticRestart)
                }
            }
            ContextCompat.startForegroundService(Application.application, intent)
        }

        fun stop() {
            // Persist user intent before a process death can race the stop broadcast.
            uiStartGeneration++
            Settings.startedByUser = false
            Application.application.sendBroadcast(
                    Intent(Action.SERVICE_CLOSE).setPackage(
                            Application.application.packageName
                    )
            )
        }


    }

    var fileDescriptor: ParcelFileDescriptor? = null

    private val status = MutableLiveData(Status.Stopped)
    private val binder = ServiceBinder(status)
    private val notification = ServiceNotification(status, service)
//    private var boxService: BoxService? = null
    private var commandServer: CommandServer? = null
    private var receiverRegistered = false
    private val serviceLifecycle = SonarServiceLifecycle()
    private var startupJob: Job? = null
    private var channelMonitorJob: Job? = null
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                Action.SERVICE_CLOSE -> {
                    stopService()
                }

                PowerManager.ACTION_DEVICE_IDLE_MODE_CHANGED -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        serviceUpdateIdleMode()
                    }
                }
            }
        }
    }
    


    private var activeProfileName = ""
    private fun ensureStartupCurrent(generation: Long) {
        if (!serviceLifecycle.isCurrent(generation) || !Settings.startedByUser) {
            throw CancellationException("VPN startup superseded by a stop or a new connection")
        }
    }

    private suspend fun startService(generation: Long) {
        try {
            ensureStartupCurrent(generation)
            status.postValue(Status.Starting)
            Log.d(TAG, "starting service")
            withContext(Dispatchers.Main) {
                ensureStartupCurrent(generation)
                notification.show(activeProfileName, R.string.status_starting)
            }

            val selectedConfigPath = Settings.activeConfigPath
            if (selectedConfigPath.isBlank()) {
                stopAndAlert(Alert.EmptyConfiguration)
                return
            }

            activeProfileName = Settings.activeProfileName

            withContext(Dispatchers.Main) {
                notification.show(activeProfileName, R.string.status_starting)
                binder.broadcast {
                    it.onServiceResetLogs(listOf())
                }
            }

            ensureStartupCurrent(generation)
            DefaultNetworkMonitor.start()
            ensureStartupCurrent(generation)
            Libbox.setMemoryLimit(!Settings.disableMemoryLimit)
            activePlatformInterface = platformInterface
            val newService = try {
                Mobile.setup(
                    SetupOptions().also {
                        it.basePath = Settings.baseDir
                        it.workingDir = Settings.workingDir
                        it.tempDir = Settings.tempDir
                        it.fixAndroidStack = com.hiddify.hiddify.bg.Bugs.fixAndroidStack
                        it.mode=4L//mode.toLong()
                        it.listen= "127.0.0.1:${Settings.grpcServiceModePort}"
                        it.secret=""
                        it.debug = Settings.debugMode
                    },platformInterface)


//                Libbox.newService(content,platformInterface)

            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                ensureStartupCurrent(generation)
                stopAndAlert(Alert.CreateService, e.message)
                return
            }
            ensureStartupCurrent(generation)

            if (Settings.startCoreAfterStartingService){
                Mobile.start("","")
                }
            ensureStartupCurrent(generation)
//            if (delayStart) {
//                delay(1000L)
//            }

//            newService.start()
//            boxService = newService
//            commandServer?.setService(boxService)


            withContext(Dispatchers.Main) {
                ensureStartupCurrent(generation)
                status.value = Status.Started
                notification.show(activeProfileName, R.string.status_started)
                channelMonitorJob?.cancel()
                channelMonitorJob = GlobalScope.launch(Dispatchers.IO) { SonarChannelMonitor(service).run() }
            }
            notification.start()
            // Sonar: пока VPN работает, обновления приходят сами
            SonarUpdate.startLoop(service)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            ensureStartupCurrent(generation)
            stopAndAlert(Alert.StartService, e.message)
            return
        }
    }

    fun serviceReload() {
        runBlocking {
            serviceReload0()
        }
    }

    suspend fun serviceReload0() {
        val generation = serviceLifecycle.current()
        serviceLifecycle.start(generation) {
            if (!Settings.startedByUser || status.value != Status.Started) return@start
            notification.close()
            status.postValue(Status.Starting)
            fileDescriptor?.close()
            fileDescriptor = null
            Mobile.stop()
            startService(generation)
        }
    }

    fun getSystemProxyStatus(): SystemProxyStatus {
        val status = SystemProxyStatus()
        if (service is VPNService) {
            status.available = service.systemProxyAvailable
            status.enabled = service.systemProxyEnabled
        }
        return status
    }

    fun setSystemProxyEnabled(isEnabled: Boolean) {
        serviceReload()
    }

    @RequiresApi(Build.VERSION_CODES.M)
    private fun serviceUpdateIdleMode() {
        if (Application.powerManager.isDeviceIdleMode) {
//            boxService?.pause()
            //Mobile.pause()
        } else {
            Mobile.wake()
//            boxService?.wake()
        }
    }

    private fun stopService() {
        Settings.startedByUser = false
        serviceLifecycle.invalidate()
        startupJob?.cancel()
        startupJob = null
        channelMonitorJob?.cancel()
        channelMonitorJob = null
        if (status.value == Status.Stopped || status.value == Status.Stopping) return
        status.value = Status.Stopping
        SonarUpdate.stopLoop()
        if (receiverRegistered) {
            service.unregisterReceiver(receiver)
            receiverRegistered = false
        }
        notification.close()
        GlobalScope.launch(Dispatchers.IO) {
            serviceLifecycle.stop {
            val pfd = fileDescriptor
            if (pfd != null) {
                pfd.close()
                fileDescriptor = null
            }
//            commandServer?.setService(null)
//            boxService?.apply {
//                runCatching {
//                    close()
//                }.onFailure {
//                    writeLog("service: error when closing: $it")
//                }
//                //Seq.destroyRef(refnum)
//            }

//            boxService = null
//            Libbox.registerLocalDNSTransport(null)
            DefaultNetworkMonitor.stop()

//            commandServer?.apply {
//                close()
//                Seq.destroyRef(refnum)
//            }
//            commandServer = null
            Settings.startedByUser = false
            withContext(Dispatchers.Main) {
                if (activePlatformInterface === platformInterface) activePlatformInterface = null
                Mobile.close(4L)
                status.value = Status.Stopped
                service.stopSelf()
            }
            notification.close()
            }
        }
    }

    private suspend fun stopAndAlert(type: Alert, message: String? = null) {
        Settings.startedByUser = false
        withContext(Dispatchers.Main) {
            if (receiverRegistered) {
                service.unregisterReceiver(receiver)
                receiverRegistered = false
            }
            notification.close()
            binder.broadcast { callback ->
                callback.onServiceAlert(type.ordinal, message)
            }
            status.value = Status.Stopped
        }
    }

    @OptIn(DelicateCoroutinesApi::class)
    @Suppress("SameReturnValue")
    internal fun onStartCommand(intent: Intent?): Int {
        if (intent?.hasExtra(UI_START_GENERATION) == true &&
            intent.getIntExtra(UI_START_GENERATION, -1) != uiStartGeneration) {
            if (status.value != Status.Stopped) return Service.START_STICKY
            service.stopSelf()
            return Service.START_NOT_STICKY
        }
        val systemRestart = intent == null || intent.getBooleanExtra(AUTOMATIC_RESTART, false)
        if (!shouldStartSonarService(systemRestart, Settings.startedByUser)) {
            if (status.value == Status.Stopped) service.stopSelf() else stopService()
            return Service.START_NOT_STICKY
        }
        if (status.value != Status.Stopped) return Service.START_STICKY
        Settings.startedByUser = true
        if (systemRestart) Settings.startCoreAfterStartingService = true
        val generation = serviceLifecycle.beginStart()
        status.value = Status.Starting

        if (!receiverRegistered) {
            ContextCompat.registerReceiver(service, receiver, IntentFilter().apply {
                addAction(Action.SERVICE_CLOSE)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    addAction(PowerManager.ACTION_DEVICE_IDLE_MODE_CHANGED)
                }
            }, ContextCompat.RECEIVER_NOT_EXPORTED)
            receiverRegistered = true
        }

        startupJob = GlobalScope.launch(Dispatchers.IO) {
            serviceLifecycle.start(generation) {
                ensureStartupCurrent(generation)
                initialize()
                ensureStartupCurrent(generation)
//            try {
//                startCommandServer()
//            } catch (e: Exception) {
//                stopAndAlert(Alert.StartCommandServer, e.message)
//                return@launch
//            }
                startService(generation)
            }
        }
        return Service.START_STICKY
    }

    fun onBind(intent: Intent): IBinder {
        return binder
    }

    fun onDestroy() {
        serviceLifecycle.invalidate()
        startupJob?.cancel()
        channelMonitorJob?.cancel()
        if (activePlatformInterface === platformInterface) activePlatformInterface = null
        binder.close()
    }

    fun onRevoke() {
        stopService()
    }

    internal fun sendNotification(notification: Notification) {
        return
        val builder =
            NotificationCompat.Builder(service, notification.identifier).setShowWhen(false)
                .setContentTitle(notification.title).setContentText(notification.body)
                .setOnlyAlertOnce(true).setSmallIcon(R.drawable.ic_stat_logo)
                .setCategory(NotificationCompat.CATEGORY_EVENT)
                .setPriority(NotificationCompat.PRIORITY_HIGH).setAutoCancel(true)
        if (!notification.subtitle.isNullOrBlank()) {
            builder.setContentInfo(notification.subtitle)
        }
        if (!notification.openURL.isNullOrBlank()) {
            builder.setContentIntent(
                PendingIntent.getActivity(
                    service,
                    0,
                    Intent(
                        service,
                        MainActivity::class.java,
                    ).apply {
                        setAction(Action.SERVICE).setData(Uri.parse(notification.openURL))
                        setFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
                    },
                    ServiceNotification.flags,
                ),
            )
        }
        GlobalScope.launch(Dispatchers.Main) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Application.notification.createNotificationChannel(
                    NotificationChannel(
                        notification.identifier,
                        notification.typeName,
                        NotificationManager.IMPORTANCE_HIGH,
                    ),
                )
            }
            Application.notification.notify(notification.identifier, notification.typeID, builder.build())
        }
    }

    internal fun cancelNotification(identifier: String, typeID: Int) {
        GlobalScope.launch(Dispatchers.Main) {
            Application.notification.cancel(identifier, typeID)
        }
    }

     fun writeDebugMessage(message: String?) {
        Log.d("BoxService", message!!)
        binder.broadcast {
            it.onServiceWriteLog(message)
        }
    }

}
