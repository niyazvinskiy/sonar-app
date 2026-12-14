package com.hiddify.hiddify.sonar

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import android.net.TrafficStats
import android.os.PowerManager
import android.os.Process
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.IntentCompat
import com.hiddify.hiddify.R
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.URL

/**
 * Обновления Sonar на Android без участия человека.
 *
 * Пока работает VPN, раз в 10 минут смотрим последний выпуск на GitHub, качаем APK
 * в фоне и ставим его через системный установщик, когда экран погашен. Android 12+
 * разрешает приложению молча обновлять само себя; на старых версиях и в первый раз
 * система может спросить подтверждение, тогда приходит уведомление «Нажмите, чтобы
 * обновить». VPN после обновления включает BootReceiver по MY_PACKAGE_REPLACED.
 *
 * Файл кладётся туда же и с тем же именем, что у SonarUpdater во Flutter, поэтому
 * дважды одно и то же не качается.
 */
object SonarUpdate {
    private const val TAG = "A/SonarUpdate"
    private const val REPOSITORY_API = "https://api.github.com/repos/niyazvinskiy/sonar-app"
    private const val CHANNEL_ID = "sonar-update"
    private const val NOTIFICATION_ID = 7301
    private const val PREFS = "sonar_update"
    private const val EVERY_MS = 10 * 60 * 1000L
    const val ACTION_STATUS = "app.sonar.vpn.UPDATE_STATUS"

    /** Видно ли сейчас окно Sonar: тогда подтверждение показываем сразу, а не уведомлением. */
    @Volatile
    var foreground = false

    private var loop: Job? = null

    fun startLoop(context: Context) {
        if (loop?.isActive == true) return
        val app = context.applicationContext
        // Смешанный вход ядра: Sonar исключён из своего VPN и без него ходил бы к GitHub
        // напрямую, а напрямую из России GitHub отвечает с перебоями
        port = (app.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .all["flutter.mixed-port"] as? Number)?.toInt() ?: 12334
        loop = CoroutineScope(Dispatchers.IO + SupervisorJob()).launch {
            delay(3 * 60 * 1000L) // сначала даём VPN спокойно подключиться
            while (isActive) {
                // Сверяемся с настоящими часами: во сне телефона таймеры отстают
                val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                if (System.currentTimeMillis() - prefs.getLong("checked", 0) >= EVERY_MS) {
                    val ok = runCatching { checkAndInstall(app) }.onFailure { Log.w(TAG, "update check failed", it) }
                    // Не вышло: отметку не ставим, следующая попытка в следующем цикле
                    if (ok.isSuccess) prefs.edit().putLong("checked", System.currentTimeMillis()).apply()
                }
                delay(EVERY_MS)
            }
        }
    }

    fun stopLoop() {
        loop?.cancel()
        loop = null
    }

    private suspend fun checkAndInstall(context: Context) {
        val current = context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: return
        val requestedName = assetName()
        val release = findSonarRelease(requestedName) { path -> fetch(REPOSITORY_API + path) }
            ?: return
        val tag = release.optString("tag_name").removePrefix("sonar-").removePrefix("v")
        val dir = File(context.cacheDir, "sonar-update").apply { mkdirs() }
        if (!newerSonarRelease(tag, current)) {
            dir.listFiles()?.filter { it.name.endsWith(".apk") || it.name.endsWith(".part") }?.forEach { it.delete() }
            return
        }
        val asset = sonarReleaseAsset(release, requestedName) ?: return
        val name = asset.getString("name")
        val file = File(dir, "$tag-$name")
        val size = asset.optLong("size")
        val digest = if (asset.isNull("digest")) null else asset.getString("digest")
        check(!digest.isNullOrBlank()) { "Нет SHA256 обновления" }
        if (!verifySonarApk(file, size, digest)) {
            file.delete()
            // недокачанный кусок этого же файла оставляем: докачаем с места обрыва
            dir.listFiles()?.filter {
                it != file && it.name != file.name + ".part" && it.name != file.name + ".native.part"
            }?.forEach { it.delete() }
            download(asset.getString("browser_download_url"), file, size, digest, asset.optLong("id"))
        }
        // Обновление на несколько секунд выключает VPN. Ставим, только когда экран погашен
        // и через VPN 10 минут подряд почти ничего не идёт: звонок с погашенным экраном,
        // загрузка или игра не прервутся
        waitUntilIdle(context)
        check(verifySonarApk(file, size, digest)) { "Установщик повреждён" }
        Log.i(TAG, "installing $tag over $current")
        install(context, file, tag)
    }

    /** Ждёт 10 минут подряд с погашенным экраном и трафиком меньше 3 КБ/с. */
    private suspend fun waitUntilIdle(context: Context) {
        val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        val uid = Process.myUid()
        fun bytes() = TrafficStats.getUidRxBytes(uid) + TrafficStats.getUidTxBytes(uid)
        var quiet = 0
        var last = bytes()
        while (quiet < 10) {
            delay(60 * 1000L)
            val now = bytes()
            val perMinute = now - last
            last = now
            quiet = if (!power.isInteractive && perMinute in 0 until 180 * 1024) quiet + 1 else 0
        }
    }

    fun install(context: Context, file: File, version: String) {
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(context.packageName)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            file.inputStream().use { input ->
                session.openWrite("sonar.apk", 0, file.length()).use { out ->
                    input.copyTo(out)
                    session.fsync(out)
                }
            }
            val status = Intent(context, SonarInstallReceiver::class.java)
                .setAction(ACTION_STATUS)
                .putExtra("version", version)
            // MUTABLE: система дописывает в этот Intent итог установки
            val mutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or mutable
            session.commit(PendingIntent.getBroadcast(context, id, status, flags).intentSender)
        }
    }

    /** Система просит подтвердить: окно Sonar открыто — показываем сразу, иначе уведомление. */
    internal fun askToConfirm(context: Context, confirm: Intent, version: String) {
        confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (foreground) {
            runCatching { context.startActivity(confirm) }.onSuccess { return }
        }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Обновления Sonar", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val open = PendingIntent.getActivity(
            context, NOTIFICATION_ID, confirm,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        manager.notify(
            NOTIFICATION_ID,
            NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_logo)
                .setContentTitle("Sonar $version готов")
                .setContentText("Нажмите, чтобы обновить. VPN включится сам.")
                .setContentIntent(open)
                .setAutoCancel(true)
                .build(),
        )
    }

    private fun assetName(): String = when (Build.SUPPORTED_ABIS.firstOrNull()) {
        "arm64-v8a" -> "Sonar-Android-arm64.apk"
        "armeabi-v7a" -> "Sonar-Android-arm7.apk"
        "x86_64" -> "Sonar-Android-x86_64.apk"
        else -> "Sonar-Android-universal.apk"
    }

    @Volatile
    private var port = 12334

    /** Через локальный вход Sonar или напрямую. */
    private fun open(url: String, viaSonar: Boolean): HttpURLConnection {
        val proxy = if (viaSonar) Proxy(Proxy.Type.HTTP, InetSocketAddress("127.0.0.1", port)) else Proxy.NO_PROXY
        return (URL(url).openConnection(proxy) as HttpURLConnection).also { setup(it) }
    }

    private fun setup(c: HttpURLConnection) = c.apply {
        connectTimeout = 15_000
        readTimeout = 60_000
        setRequestProperty("Accept", "application/vnd.github+json")
        setRequestProperty("User-Agent", "Sonar-Android")
    }

    /** Сначала через Sonar, потом напрямую. */
    private fun fetch(url: String): String {
        var last: Exception? = null
        for (viaSonar in listOf(true, false)) {
            val c = open(url, viaSonar)
            try {
                if (c.responseCode != 200) throw IllegalStateException("GitHub ответил ${c.responseCode}")
                return c.inputStream.bufferedReader().use { it.readText() }
            } catch (e: Exception) {
                last = e
            } finally {
                c.disconnect()
            }
        }
        throw last ?: IllegalStateException("GitHub не ответил")
    }

    /** Три попытки, каждая докачивает с места обрыва: две через Sonar, последняя напрямую. */
    private suspend fun download(url: String, target: File, size: Long, digest: String?, id: Long) {
        // Flutter can download concurrently; give each writer its own partial file.
        val part = File(target.path + ".native.part")
        var last: Exception? = null
        for (attempt in 1..4) {
            try {
                if (part.exists() && part.length() >= size) {
                    if (verifySonarApk(part, size, digest)) {
                        check(part.renameTo(target)) { "не удалось сохранить файл" }
                        return
                    }
                    part.delete()
                }
                val have = if (part.exists()) part.length() else 0L
                val source = if (attempt > 2 && id > 0) "$REPOSITORY_API/releases/assets/$id" else url
                val c = open(source, viaSonar = attempt % 2 == 1)
                c.setRequestProperty("Accept", "application/octet-stream")
                if (have in 1 until size) c.setRequestProperty("Range", "bytes=$have-")
                try {
                    val code = c.responseCode
                    if (code != 200 && code != 206) throw IllegalStateException("файл не скачался: $code")
                    val append = sonarApkAppend(code, have, size, c.getHeaderField("Content-Range"))
                    c.inputStream.use { input -> FileOutputStream(part, append).use { input.copyTo(it) } }
                } finally {
                    c.disconnect()
                }
                if (size > 0 && part.length() != size) throw IllegalStateException("файл скачался не целиком")
                if (!verifySonarApk(part, size, digest)) {
                    part.delete()
                    error("SHA256 обновления не совпадает")
                }
                if (!part.renameTo(target)) throw IllegalStateException("не удалось сохранить файл")
                return
            } catch (e: Exception) {
                last = e
                Log.w(TAG, "download attempt $attempt failed", e)
                delay(5_000L * attempt)
            }
        }
        throw last ?: IllegalStateException("файл не скачался")
    }
}

/** Итог установки от системы. */
class SonarInstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val version = intent.getStringExtra("version") ?: ""
        when (val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm = IntentCompat.getParcelableExtra(intent, Intent.EXTRA_INTENT, Intent::class.java) ?: return
                SonarUpdate.askToConfirm(context, confirm, version)
            }
            PackageInstaller.STATUS_SUCCESS -> Log.i("A/SonarUpdate", "updated to $version")
            else -> Log.w(
                "A/SonarUpdate",
                "install failed: $status ${intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)}",
            )
        }
    }
}

/** Кнопка «Обновить» во Flutter ставит скачанный файл тем же установщиком. */
class SonarUpdatePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "app.sonar/update")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canInstall" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                context.packageManager.canRequestPackageInstalls())
            "install" -> {
                val path = call.argument<String>("path")
                val version = call.argument<String>("version") ?: ""
                if (path == null) return result.error("path", "нет файла", null)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !context.packageManager.canRequestPackageInstalls()) {
                    val permission = Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        android.net.Uri.parse("package:" + context.packageName)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    runCatching { context.startActivity(permission) }
                    return result.error("permission", "Нужно разрешение на установку из Sonar", null)
                }
                Thread {
                    runCatching { SonarUpdate.install(context, File(path), version) }
                        .onSuccess { android.os.Handler(android.os.Looper.getMainLooper()).post { result.success(true) } }
                        .onFailure { e ->
                            android.os.Handler(android.os.Looper.getMainLooper()).post {
                                result.error("install", e.message, null)
                            }
                        }
                }.start()
            }
            else -> result.notImplemented()
        }
    }
}
