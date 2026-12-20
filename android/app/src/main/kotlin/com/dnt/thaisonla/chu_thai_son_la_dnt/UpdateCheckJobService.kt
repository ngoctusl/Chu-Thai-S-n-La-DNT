package com.dnt.thaisonla.chu_thai_son_la_dnt

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.atomic.AtomicBoolean

class UpdateCheckJobService : JobService() {

    companion object {
        private const val JOB_ID = 7715
        private const val NOTIF_ID_READY = 7701
        private const val NOTIF_ID_PROGRESS = 7702
        private const val PREFS_NAME = "dnt_bg_updater"
        private const val KEY_ETAG = "latest_etag"
        private const val KEY_NOTIFIED_VER = "notified_ver"
        private const val RELEASE_API = "https://api.github.com/repos/ngoctusl/Chu-Thai-S-n-La-DNT/releases/latest"

        fun schedulePeriodic(context: Context) {
            try {
                val js = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return
                val existing = js.allPendingJobs.any { it.id == JOB_ID }
                if (existing) return
                val comp = ComponentName(context, UpdateCheckJobService::class.java)
                val info = JobInfo.Builder(JOB_ID, comp)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPeriodic(15L * 60L * 1000L)
                    .setPersisted(true)
                    .build()
                js.schedule(info)
            } catch (_: Exception) {}
        }
    }

    private val cancelled = AtomicBoolean(false)

    override fun onStartJob(params: JobParameters?): Boolean {
        cancelled.set(false)
        Thread {
            try {
                runCheckAndDownload()
            } catch (_: Exception) {
            } finally {
                cancelProgressNotif()
                jobFinished(params, false)
            }
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean {
        cancelled.set(true)
        cancelProgressNotif()
        return true
    }

    private fun isAutoDownloadEnabled(): Boolean {
        return try {
            val flutterPrefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            if (flutterPrefs.contains("flutter.dnt_auto_download_update_v1")) {
                flutterPrefs.getBoolean("flutter.dnt_auto_download_update_v1", true)
            } else {
                true
            }
        } catch (_: Exception) {
            true
        }
    }

    private fun getInstalledVersionName(): String {
        return try {
            val pi = packageManager.getPackageInfo(packageName, 0)
            (pi.versionName ?: "0.0.0").trim().removePrefix("v").removePrefix("V")
        } catch (_: Exception) {
            "0.0.0"
        }
    }

    private fun isRemoteNewer(remote: String, local: String): Boolean {
        val rParts = remote.split(".", "-", "+").mapNotNull { it.toIntOrNull() }
        val lParts = local.split(".", "-", "+").mapNotNull { it.toIntOrNull() }
        val len = maxOf(rParts.size, lParts.size)
        for (i in 0 until len) {
            val rv = if (i < rParts.size) rParts[i] else 0
            val lv = if (i < lParts.size) lParts[i] else 0
            if (rv != lv) return rv > lv
        }
        return false
    }

    private fun runCheckAndDownload() {
        if (!isAutoDownloadEnabled() || cancelled.get()) return
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val savedEtag = prefs.getString(KEY_ETAG, null)

        var conn: HttpURLConnection? = null
        try {
            conn = (URL(RELEASE_API).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 15000
                readTimeout = 20000
                setRequestProperty("Accept", "application/vnd.github+json")
                setRequestProperty("User-Agent", "ChuThaiSonLaDNT-BgUpdater")
                if (!savedEtag.isNullOrBlank()) {
                    setRequestProperty("If-None-Match", savedEtag)
                }
            }
            val code = conn.responseCode
            if (code == HttpURLConnection.HTTP_NOT_MODIFIED) {
                return
            }
            if (code != HttpURLConnection.HTTP_OK) {
                return
            }
            val newEtag = conn.getHeaderField("ETag")
            val body = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            if (!newEtag.isNullOrBlank()) {
                prefs.edit().putString(KEY_ETAG, newEtag).apply()
            }

            val root = JSONObject(body)
            val tag = root.optString("tag_name", "").trim().removePrefix("v").removePrefix("V")
            if (tag.isEmpty()) return
            val localVer = getInstalledVersionName()
            if (!isRemoteNewer(tag, localVer)) return

            val assets = root.optJSONArray("assets") ?: return
            var apkUrl = ""
            var apkName = "Chu-Thai-Son-La-DNT-v$tag-Android.apk"
            var apkSize = 0L
            for (i in 0 until assets.length()) {
                val item = assets.optJSONObject(i) ?: continue
                val n = item.optString("name", "")
                val dl = item.optString("browser_download_url", "")
                if (n.endsWith(".apk", ignoreCase = true) && dl.isNotBlank()) {
                    apkName = n
                    apkUrl = dl
                    apkSize = item.optLong("size", 0L)
                    break
                }
            }
            if (apkUrl.isBlank()) return

            val updatesDir = File(cacheDir, "updates").apply { if (!exists()) mkdirs() }
            val safeName = if (apkName.endsWith(".apk", ignoreCase = true)) apkName else "$apkName.apk"
            val outFile = File(updatesDir, safeName)

            val alreadyDone = outFile.exists() && (apkSize <= 0L || outFile.length() == apkSize) && outFile.length() > 100_000L
            if (!alreadyDone) {
                val ok = downloadWithResume(apkUrl, outFile, apkSize, "v$tag")
                if (!ok || cancelled.get()) return
            }

            val lastNotified = prefs.getString(KEY_NOTIFIED_VER, "")
            if (lastNotified != tag || !alreadyDone) {
                showReadyNotif(outFile, "v$tag")
                prefs.edit().putString(KEY_NOTIFIED_VER, tag).apply()
            }
        } finally {
            try { conn?.disconnect() } catch (_: Exception) {}
        }
    }

    private fun downloadWithResume(urlStr: String, outFile: File, expectedSize: Long, versionLabel: String): Boolean {
        val updatesDir = outFile.parentFile ?: return false
        val partFile = File(updatesDir, "${outFile.name}.part")
        var existingBytes = if (partFile.exists()) partFile.length() else 0L
        if (expectedSize > 0L && existingBytes > expectedSize) {
            runCatching { partFile.delete() }
            existingBytes = 0L
        }

        var conn: HttpURLConnection? = null
        try {
            var currentUrl = urlStr
            var hops = 0
            while (hops < 6) {
                val c = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                    instanceFollowRedirects = true
                    connectTimeout = 15000
                    readTimeout = 30000
                    requestMethod = "GET"
                    setRequestProperty("User-Agent", "ChuThaiSonLaDNT-BgUpdater")
                    if (existingBytes > 0L) {
                        setRequestProperty("Range", "bytes=$existingBytes-")
                    }
                }
                val code = c.responseCode
                if (code in 300..308) {
                    val loc = c.getHeaderField("Location")
                    c.disconnect()
                    if (loc.isNullOrBlank()) return false
                    currentUrl = URL(URL(currentUrl), loc).toString()
                    hops++
                    continue
                }
                if (code == 416) {
                    c.disconnect()
                    runCatching { partFile.delete() }
                    existingBytes = 0L
                    hops++
                    continue
                }
                if (code != HttpURLConnection.HTTP_OK && code != HttpURLConnection.HTTP_PARTIAL) {
                    c.disconnect()
                    return false
                }
                conn = c
                break
            }
            val activeConn = conn ?: return false
            val isPartial = activeConn.responseCode == HttpURLConnection.HTTP_PARTIAL
            if (!isPartial && existingBytes > 0L) {
                runCatching { partFile.delete() }
                existingBytes = 0L
            }
            val contentLen = activeConn.contentLengthLong
            val totalBytes = when {
                isPartial && contentLen > 0L -> existingBytes + contentLen
                contentLen > 0L -> contentLen
                expectedSize > 0L -> expectedSize
                else -> -1L
            }

            updatesDir.listFiles()?.forEach { f ->
                if (f.name != outFile.name && f.name != partFile.name) {
                    runCatching { f.delete() }
                }
            }

            activeConn.inputStream.use { input ->
                FileOutputStream(partFile, isPartial).use { output ->
                    val buf = ByteArray(16384)
                    var received = existingBytes
                    var lastPct = -1
                    while (true) {
                        if (cancelled.get()) return false
                        val n = input.read(buf)
                        if (n < 0) break
                        output.write(buf, 0, n)
                        received += n
                        val pct = if (totalBytes > 0L) ((received * 100L) / totalBytes).toInt().coerceIn(0, 100) else 0
                        if (pct != lastPct && (pct == 0 || pct == 100 || pct % 5 == 0)) {
                            lastPct = pct
                            showProgressNotif(versionLabel, pct)
                        }
                    }
                }
            }
            activeConn.disconnect()
            cancelProgressNotif()
            if (outFile.exists()) runCatching { outFile.delete() }
            if (!partFile.renameTo(outFile)) {
                partFile.copyTo(outFile, overwrite = true)
                runCatching { partFile.delete() }
            }
            return outFile.exists() && outFile.length() > 100_000L
        } catch (_: Exception) {
            try { conn?.disconnect() } catch (_: Exception) {}
            return false
        }
    }

    private fun canNotify(): Boolean {
        return Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
    }

    private fun showProgressNotif(versionLabel: String, percent: Int) {
        if (!canNotify()) return
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val chId = "dnt_app_update_progress"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val ch = NotificationChannel(chId, "Tiến trình tải cập nhật", NotificationManager.IMPORTANCE_LOW).apply {
                    setSound(null, null)
                    enableVibration(false)
                }
                nm.createNotificationChannel(ch)
            }
            @Suppress("DEPRECATION")
            val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, chId)
            } else {
                Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
            }
            b.setSmallIcon(applicationInfo.icon)
                .setContentTitle("Đang tải Chữ Thái Sơn La $versionLabel")
                .setContentText("Đang tự động tải ngầm: $percent%")
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setProgress(100, percent.coerceIn(0, 100), percent <= 0)
            nm.notify(NOTIF_ID_PROGRESS, b.build())
        } catch (_: Exception) {}
    }

    private fun cancelProgressNotif() {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(NOTIF_ID_PROGRESS)
        } catch (_: Exception) {}
    }

    private fun showReadyNotif(apkFile: File, versionLabel: String) {
        if (!canNotify()) return
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val chId = "dnt_app_update_ready"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val ch = NotificationChannel(chId, "Cập nhật ứng dụng", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "Thông báo khi đã tải xong bản cập nhật để chạm cài đặt ngay"
                    enableVibration(true)
                }
                nm.createNotificationChannel(ch)
            }
            val tapIntent = Intent(this, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                putExtra("install_apk_file", apkFile.name)
            }
            val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val pi = PendingIntent.getActivity(this, NOTIF_ID_READY, tapIntent, piFlags)

            @Suppress("DEPRECATION")
            val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, chId)
            } else {
                Notification.Builder(this)
                    .setPriority(Notification.PRIORITY_HIGH)
                    .setDefaults(Notification.DEFAULT_ALL)
            }
            b.setSmallIcon(applicationInfo.icon)
                .setContentTitle("Đã tải xong Chữ Thái Sơn La $versionLabel")
                .setContentText("Chạm vào đây để cài đặt bản cập nhật ngay")
                .setAutoCancel(true)
                .setContentIntent(pi)
                .addAction(0, "Cài đặt ngay", pi)
            nm.notify(NOTIF_ID_READY, b.build())
        } catch (_: Exception) {}
    }
}
