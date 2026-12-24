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
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.ZipFile

class UpdateCheckJobService : JobService() {

    companion object {
        private const val JOB_ID = 7715
        private const val NOTIF_ID_READY = 7701
        private const val NOTIF_ID_PROGRESS = 7702
        private const val PREFS_NAME = "dnt_bg_updater"
        private const val KEY_ETAG = "latest_etag"
        private const val KEY_CACHED_JSON = "latest_release_json"
        private const val KEY_NOTIFIED_VER = "notified_ver"
        private const val REPO_OWNER = "ngoctusl"
        private const val REPO_NAME = "Chu-Thai-S-n-La-DNT"
        private const val RELEASE_API = "https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/releases/latest"
        private const val RELEASE_WEB = "https://github.com/$REPO_OWNER/$REPO_NAME/releases/latest"

        val isForegroundDownloading = AtomicBoolean(false)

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

    private data class ReleaseCandidate(
        val version: String,
        val apkUrl: String,
        val apkName: String,
        val apkSize: Long,
        val expectedSha256: String
    )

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

    private fun normalizeSha256(raw: String): String {
        val cleaned = raw.trim().lowercase().removePrefix("sha256:")
        return if (cleaned.length == 64 && cleaned.all { it in '0'..'9' || it in 'a'..'f' }) cleaned else ""
    }

    private fun parseReleaseJson(body: String): ReleaseCandidate? {
        return try {
            val root = JSONObject(body)
            val tag = root.optString("tag_name", "").trim().removePrefix("v").removePrefix("V")
            if (tag.isEmpty()) return null
            val assets = root.optJSONArray("assets") ?: return null
            var chosen: JSONObject? = null
            var fallback: JSONObject? = null
            for (i in 0 until assets.length()) {
                val item = assets.optJSONObject(i) ?: continue
                val n = item.optString("name", "")
                val dl = item.optString("browser_download_url", "")
                if (n.endsWith(".apk", ignoreCase = true) && dl.isNotBlank()) {
                    if (fallback == null) fallback = item
                    val low = n.lowercase()
                    if (low.contains("arm64") || low.contains("universal") || low.contains("android")) {
                        chosen = item
                        break
                    }
                }
            }
            val pick = chosen ?: fallback ?: return null
            val apkName = pick.optString("name", "Chu-Thai-Son-La-DNT-v$tag-Android.apk")
            val apkUrl = pick.optString("browser_download_url", "")
            if (apkUrl.isBlank()) return null
            val apkSize = pick.optLong("size", 0L)
            val sha = normalizeSha256(pick.optString("digest", ""))
            ReleaseCandidate(tag, apkUrl, apkName, apkSize, sha)
        } catch (_: Exception) {
            null
        }
    }

    private fun fetchViaRedirectFallback(): ReleaseCandidate? {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(RELEASE_WEB).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                requestMethod = "GET"
                connectTimeout = 12000
                readTimeout = 12000
                setRequestProperty("User-Agent", "ChuThaiSonLaDNT-BgUpdater")
            }
            val code = conn.responseCode
            val loc = conn.getHeaderField("Location") ?: return null
            conn.disconnect()
            conn = null
            if (code !in 300..308) return null
            val marker = "/releases/tag/"
            val idx = loc.indexOf(marker)
            if (idx < 0) return null
            val rawTag = loc.substring(idx + marker.length).trim().trim('/')
            val ver = rawTag.removePrefix("v").removePrefix("V")
            if (ver.isEmpty()) return null
            val apkName = "Chu-Thai-Son-La-DNT-v$ver-Android.apk"
            val apkUrl = "https://github.com/$REPO_OWNER/$REPO_NAME/releases/download/$rawTag/$apkName"
            var apkSize = 0L
            try {
                val headConn = (URL(apkUrl).openConnection() as HttpURLConnection).apply {
                    instanceFollowRedirects = true
                    requestMethod = "HEAD"
                    connectTimeout = 12000
                    readTimeout = 12000
                    setRequestProperty("User-Agent", "ChuThaiSonLaDNT-BgUpdater")
                }
                if (headConn.responseCode in 200..299) {
                    val cl = headConn.contentLengthLong
                    if (cl > 0L) apkSize = cl
                }
                headConn.disconnect()
            } catch (_: Exception) {}
            ReleaseCandidate(ver, apkUrl, apkName, apkSize, "")
        } catch (_: Exception) {
            null
        } finally {
            try { conn?.disconnect() } catch (_: Exception) {}
        }
    }

    private fun isApkMagic(buf: ByteArray, len: Int): Boolean {
        return len >= 4 &&
            buf[0] == 0x50.toByte() &&
            buf[1] == 0x4B.toByte() &&
            buf[2] == 0x03.toByte() &&
            buf[3] == 0x04.toByte()
    }

    private fun isBadTextHeader(buf: ByteArray, len: Int): Boolean {
        if (len < 2) return false
        val head = String(buf, 0, minOf(len, 16), Charsets.UTF_8).trimStart().lowercase()
        return head.startsWith("<!doc") || head.startsWith("<html") || head.startsWith("<?xml") || head.startsWith("{")
    }

    private fun computeFileSha256(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { fis ->
            val buf = ByteArray(16384)
            while (true) {
                val n = fis.read(buf)
                if (n < 0) break
                md.update(buf, 0, n)
            }
        }
        val d = md.digest()
        val sb = StringBuilder(64)
        for (b in d) {
            val v = b.toInt() and 0xFF
            sb.append("0123456789abcdef"[v ushr 4])
            sb.append("0123456789abcdef"[v and 0x0F])
        }
        return sb.toString()
    }

    private fun verifyApkIntegrity(file: File, expectedSize: Long, expectedSha256: String, precomputedSha256: String? = null): Boolean {
        if (!file.exists() || !file.isFile) return false
        val len = file.length()
        if (len < 5L * 1024L * 1024L) return false
        if (expectedSize > 0L && len != expectedSize) return false
        val wantSha = normalizeSha256(expectedSha256)
        if (wantSha.isNotEmpty()) {
            val actualSha = precomputedSha256?.lowercase() ?: try { computeFileSha256(file) } catch (_: Exception) { "" }
            if (actualSha != wantSha) return false
        }
        val hasManifest = try {
            ZipFile(file).use { it.getEntry("AndroidManifest.xml") != null }
        } catch (_: Exception) {
            false
        }
        if (!hasManifest) return false
        @Suppress("DEPRECATION")
        val pkgInfo = try {
            packageManager.getPackageArchiveInfo(file.absolutePath, 0)
        } catch (_: Exception) {
            null
        }
        return pkgInfo != null
    }

    private fun runCheckAndDownload() {
        if (!isAutoDownloadEnabled() || cancelled.get() || isForegroundDownloading.get()) return
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val savedEtag = prefs.getString(KEY_ETAG, null)
        val savedJson = prefs.getString(KEY_CACHED_JSON, null)

        var candidate: ReleaseCandidate? = null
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
            when (code) {
                HttpURLConnection.HTTP_NOT_MODIFIED -> {
                    if (!savedJson.isNullOrBlank()) {
                        candidate = parseReleaseJson(savedJson)
                    }
                }
                HttpURLConnection.HTTP_OK -> {
                    val newEtag = conn.getHeaderField("ETag")
                    val body = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
                    prefs.edit().apply {
                        if (!newEtag.isNullOrBlank()) putString(KEY_ETAG, newEtag)
                        putString(KEY_CACHED_JSON, body)
                    }.apply()
                    candidate = parseReleaseJson(body)
                }
                403, 429 -> {
                    candidate = fetchViaRedirectFallback()
                }
                else -> return
            }
        } catch (_: Exception) {
            candidate = fetchViaRedirectFallback()
        } finally {
            try { conn?.disconnect() } catch (_: Exception) {}
        }

        val rel = candidate ?: return
        val localVer = getInstalledVersionName()
        if (!isRemoteNewer(rel.version, localVer)) return
        if (isForegroundDownloading.get() || cancelled.get()) return

        val updatesDir = File(filesDir, "updates").apply { if (!exists()) mkdirs() }
        val safeName = if (rel.apkName.endsWith(".apk", ignoreCase = true)) rel.apkName else "${rel.apkName}.apk"
        val outFile = File(updatesDir, safeName)
        val partFile = File(updatesDir, "$safeName.part")

        // Tránh xung đột nếu foreground đang ghi .part gần đây
        if (partFile.exists() && (System.currentTimeMillis() - partFile.lastModified()) < 35_000L) {
            return
        }

        val alreadyDone = outFile.exists() && verifyApkIntegrity(outFile, rel.apkSize, rel.expectedSha256)
        if (!alreadyDone) {
            if (outFile.exists()) runCatching { outFile.delete() }
            val ok = downloadWithResume(rel.apkUrl, outFile, rel.apkSize, rel.expectedSha256, "v${rel.version}")
            if (!ok || cancelled.get()) return
        }

        val lastNotified = prefs.getString(KEY_NOTIFIED_VER, "")
        if (lastNotified != rel.version || !alreadyDone) {
            showReadyNotif(outFile, "v${rel.version}")
            prefs.edit().putString(KEY_NOTIFIED_VER, rel.version).apply()
        }
    }

    private fun downloadWithResume(
        urlStr: String,
        outFile: File,
        expectedSize: Long,
        expectedSha256: String,
        versionLabel: String
    ): Boolean {
        val updatesDir = outFile.parentFile ?: return false
        val partFile = File(updatesDir, "${outFile.name}.part")
        val wantSha = normalizeSha256(expectedSha256)

        updatesDir.listFiles()?.forEach { f ->
            if (f.name != outFile.name && f.name != partFile.name) {
                runCatching { f.delete() }
            }
        }

        for (attempt in 1..3) {
            if (cancelled.get() || isForegroundDownloading.get()) return false
            var conn: HttpURLConnection? = null
            try {
                var existingBytes = if (partFile.exists()) partFile.length() else 0L
                if (existingBytes > 0L) {
                    val hdr = ByteArray(4)
                    val r = try { FileInputStream(partFile).use { it.read(hdr) } } catch (_: Exception) { 0 }
                    if (!isApkMagic(hdr, r) || (expectedSize > 0L && existingBytes >= expectedSize)) {
                        runCatching { partFile.delete() }
                        existingBytes = 0L
                    }
                }

                var currentUrl = urlStr
                var hops = 0
                while (hops < 6) {
                    val c = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                        instanceFollowRedirects = false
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
                        if (loc.isNullOrBlank()) throw Exception("Redirect missing")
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
                        throw Exception("HTTP $code")
                    }
                    conn = c
                    break
                }

                val activeConn = conn ?: throw Exception("No connection")
                val isPartial = activeConn.responseCode == HttpURLConnection.HTTP_PARTIAL
                if (!isPartial && existingBytes > 0L) {
                    runCatching { partFile.delete() }
                    existingBytes = 0L
                }

                val contentType = (activeConn.contentType ?: "").lowercase()
                if (contentType.startsWith("text/") || contentType.contains("application/json")) {
                    activeConn.disconnect()
                    throw Exception("Invalid content-type: $contentType")
                }
                val contentLen = activeConn.contentLengthLong
                if (expectedSize > 0L && contentLen > 0L && (existingBytes + contentLen) != expectedSize) {
                    activeConn.disconnect()
                    throw Exception("Size mismatch")
                }
                val totalBytes = when {
                    isPartial && contentLen > 0L -> existingBytes + contentLen
                    contentLen > 0L -> contentLen
                    expectedSize > 0L -> expectedSize
                    else -> -1L
                }

                val md = MessageDigest.getInstance("SHA-256")
                if (isPartial && existingBytes > 0L && partFile.exists()) {
                    FileInputStream(partFile).use { fis ->
                        val hbuf = ByteArray(16384)
                        while (true) {
                            val hn = fis.read(hbuf)
                            if (hn < 0) break
                            md.update(hbuf, 0, hn)
                        }
                    }
                }

                var received = existingBytes
                var lastPct = -1
                var checkedFirstChunk = isPartial && existingBytes >= 4L
                val firstProbe = ByteArray(16)
                var probeLen = 0

                activeConn.inputStream.use { input ->
                    FileOutputStream(partFile, isPartial).use { output ->
                        val buf = ByteArray(16384)
                        while (true) {
                            if (cancelled.get() || isForegroundDownloading.get()) {
                                return false
                            }
                            val n = input.read(buf)
                            if (n < 0) break
                            if (!checkedFirstChunk) {
                                val need = minOf(n, firstProbe.size - probeLen)
                                System.arraycopy(buf, 0, firstProbe, probeLen, need)
                                probeLen += need
                                if (probeLen >= 4) {
                                    checkedFirstChunk = true
                                    if (!isApkMagic(firstProbe, probeLen) || isBadTextHeader(firstProbe, probeLen)) {
                                        throw Exception("Invalid APK magic")
                                    }
                                }
                            }
                            received += n
                            if (expectedSize > 0L && received > expectedSize) {
                                throw Exception("Overflow")
                            }
                            md.update(buf, 0, n)
                            output.write(buf, 0, n)
                            val pct = if (totalBytes > 0L) ((received * 100L) / totalBytes).toInt().coerceIn(0, 100) else 0
                            if (pct != lastPct && (pct == 0 || pct == 100 || pct % 5 == 0)) {
                                lastPct = pct
                                showProgressNotif(versionLabel, pct)
                            }
                        }
                    }
                }
                activeConn.disconnect()
                conn = null
                cancelProgressNotif()

                val digest = md.digest()
                val sb = StringBuilder(64)
                for (b in digest) {
                    val v = b.toInt() and 0xFF
                    sb.append("0123456789abcdef"[v ushr 4])
                    sb.append("0123456789abcdef"[v and 0x0F])
                }
                val actualSha = sb.toString()

                if (!verifyApkIntegrity(partFile, expectedSize, wantSha, precomputedSha256 = actualSha)) {
                    throw Exception("Integrity failed")
                }
                if (outFile.exists()) runCatching { outFile.delete() }
                if (!partFile.renameTo(outFile)) {
                    partFile.copyTo(outFile, overwrite = true)
                    runCatching { partFile.delete() }
                }
                return true
            } catch (_: Exception) {
                try { conn?.disconnect() } catch (_: Exception) {}
                cancelProgressNotif()
                runCatching { partFile.delete() }
                if (attempt < 3 && !cancelled.get()) {
                    try { Thread.sleep(1500L * attempt) } catch (_: InterruptedException) {}
                }
            }
        }
        return false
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
                .setContentTitle("Đang tải bản cập nhật $versionLabel")
                .setContentText("Đang tải ngầm: $percent%")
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
                .setContentTitle("Đã tải xong bản cập nhật $versionLabel")
                .setContentText("Chạm để cài đặt ngay")
                .setAutoCancel(true)
                .setContentIntent(pi)
                .addAction(0, "Cài đặt ngay", pi)
            nm.notify(NOTIF_ID_READY, b.build())
        } catch (_: Exception) {}
    }
}
