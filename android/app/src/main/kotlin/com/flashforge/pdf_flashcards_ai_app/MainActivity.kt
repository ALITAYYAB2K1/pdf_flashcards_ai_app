package com.flashforge.pdf_flashcards_ai_app

import android.Manifest
import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Debug
import android.view.WindowManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val keepScreenChannelName = "folio/keep_screen_on"
    private val memoryChannelName = "folio/memory_info"
    private val downloadChannelName = "folio/download_notification"
    private val downloadChannelId = "folio_model_downloads"
    private val downloadChannelLabel = "Model Downloads"
    private val notificationPermissionRequestCode = 4701
    private var notificationPermissionRequested = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        configureKeepScreenChannel(flutterEngine)
        configureMemoryInfoChannel(flutterEngine)
        configureDownloadNotificationChannel(flutterEngine)
    }

    private fun configureMemoryInfoChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, memoryChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method != "getMemoryStats") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    result.success(readMemoryStats())
                } catch (error: Exception) {
                    result.error(
                        "memory_stats_failed",
                        error.message ?: "Could not read memory statistics.",
                        null,
                    )
                }
            }
    }

    private fun readMemoryStats(): Map<String, Any> {
        val activityManager = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memoryInfo = ActivityManager.MemoryInfo()
        activityManager.getMemoryInfo(memoryInfo)
        return mapOf(
            "totalRamBytes" to memoryInfo.totalMem,
            "availRamBytes" to memoryInfo.availMem,
            "lowMemory" to memoryInfo.lowMemory,
            "appRssBytes" to readAppRssBytes(),
        )
    }

    /**
     * Reads this process's resident set size from `/proc/self/status`.
     *
     * Falls back to the JVM/native heap estimate when procfs is unavailable.
     */
    private fun readAppRssBytes(): Long {
        try {
            val status = File("/proc/self/status")
            if (status.exists()) {
                for (line in status.readLines()) {
                    if (!line.startsWith("VmRSS:")) {
                        continue
                    }
                    val kilobytes = line
                        .substringAfter("VmRSS:")
                        .replace("kB", "")
                        .trim()
                        .toLongOrNull()
                    if (kilobytes != null) {
                        return kilobytes * 1024L
                    }
                }
            }
        } catch (_: Exception) {
            // Fall through to the heap estimate below.
        }
        return Debug.getNativeHeapAllocatedSize() +
            Runtime.getRuntime().totalMemory() - Runtime.getRuntime().freeMemory()
    }

    private fun configureKeepScreenChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, keepScreenChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method != "setKeepScreenOn") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val enabled = call.arguments as? Boolean ?: false
                if (enabled) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                result.success(true)
            }
    }

    private fun configureDownloadNotificationChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, downloadChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "showProgress" -> {
                        val id = call.argument<Number>("id")?.toInt() ?: 0
                        val title = call.argument<String>("title") ?: "Downloading model"
                        val body = call.argument<String>("body") ?: ""
                        val progress = call.argument<Number>("progress")?.toInt() ?: 0
                        val max = call.argument<Number>("max")?.toInt() ?: 100
                        val indeterminate = call.argument<Boolean>("indeterminate") ?: false
                        postNotification(
                            id,
                            buildProgressNotification(id, title, body, progress, max, indeterminate),
                        )
                        result.success(true)
                    }

                    "complete" -> {
                        val id = call.argument<Number>("id")?.toInt() ?: 0
                        val title = call.argument<String>("title") ?: "Download finished"
                        val body = call.argument<String>("body") ?: ""
                        postNotification(
                            id,
                            buildCompletionNotification(id, title, body),
                        )
                        result.success(true)
                    }

                    "cancel" -> {
                        val id = call.argument<Number>("id")?.toInt() ?: 0
                        NotificationManagerCompat.from(this).cancel(id)
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun ensureDownloadChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(downloadChannelId) != null) {
            return
        }
        val channel = NotificationChannel(
            downloadChannelId,
            downloadChannelLabel,
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Progress for on-device GGUF model downloads."
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    /** Asks for POST_NOTIFICATIONS on Android 13+ without blocking the download. */
    private fun ensureNotificationPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
        if (!granted && !notificationPermissionRequested) {
            notificationPermissionRequested = true
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                notificationPermissionRequestCode,
            )
        }
    }

    private fun postNotification(id: Int, notification: Notification) {
        ensureDownloadChannel()
        ensureNotificationPermission()
        try {
            NotificationManagerCompat.from(this).notify(id, notification)
        } catch (_: SecurityException) {
            // The user denied POST_NOTIFICATIONS; the download still proceeds.
        }
    }

    private fun contentIntent(id: Int): PendingIntent {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        return PendingIntent.getActivity(this, id, intent, flags)
    }

    private fun buildProgressNotification(
        id: Int,
        title: String,
        body: String,
        progress: Int,
        max: Int,
        indeterminate: Boolean,
    ): Notification {
        return NotificationCompat.Builder(this, downloadChannelId)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(body)
            .setProgress(max.coerceAtLeast(0), progress.coerceIn(0, max.coerceAtLeast(0)), indeterminate)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setContentIntent(contentIntent(id))
            .build()
    }

    private fun buildCompletionNotification(
        id: Int,
        title: String,
        body: String,
    ): Notification {
        return NotificationCompat.Builder(this, downloadChannelId)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle(title)
            .setContentText(body)
            .setProgress(0, 0, false)
            .setOngoing(false)
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setContentIntent(contentIntent(id))
            .build()
    }
}
