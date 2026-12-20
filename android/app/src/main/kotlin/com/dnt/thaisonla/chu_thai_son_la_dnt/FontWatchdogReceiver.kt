package com.dnt.thaisonla.chu_thai_son_la_dnt

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Build
import android.os.Environment
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import java.io.File

/**
 * Bộ kiểm tra & duy trì trạng thái Font Chữ Thái Sơn La trên toàn hệ thống Android / HyperOS.
 * - Kiểm tra trực tiếp bằng Paint(Typeface.DEFAULT).hasGlyph(...) trên 8 ký tự cốt lõi chữ Thái Sơn La.
 * - Tự chạy lại sau khi khởi động lại máy (BOOT_COMPLETED) và định kỳ mỗi 6 giờ (AlarmManager tiết kiệm pin).
 * - Nếu HyperOS/MIUI Chủ đề tự đặt lại font gốc, gửi thông báo nhắc khôi phục 1 chạm.
 */
class FontWatchdogReceiver : BroadcastReceiver() {
    companion object {
        private const val PREFS_NAME = "chu_thai_font_guard"
        private const val KEY_GUARD_ENABLED = "guard_enabled"
        private const val ACTION_CHECK = "com.dnt.thaisonla.ACTION_CHECK_SYSTEM_FONT"
        private const val CHANNEL_ID = "tai_sonla_font_guard"
        private const val NOTIF_ID = 7428

        private val CORE_TAI_GLYPHS = listOf(
            "ꪀ", // ko
            "ꪂ", // kho
            "ꪚ", // bo
            "ꪣ", // mo
            "ꪙ", // no
            "ꪩ", // lo
            "ꪹ", // mai kua
            "ꪱ"  // mai ka
        )

        fun getSystemFontStatus(context: Context): Map<String, Any> {
            val paint = Paint().apply {
                typeface = Typeface.DEFAULT
                textSize = 36f
            }
            var matched = 0
            for (g in CORE_TAI_GLYPHS) {
                val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    paint.hasGlyph(g)
                } else {
                    paint.measureText(g) > 0f
                }
                if (ok) matched++
            }
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val guardEnabled = prefs.getBoolean(KEY_GUARD_ENABLED, false)
            val backupExists = try {
                File(Environment.getExternalStorageDirectory(), "MIUI/backup/AllBackup/ChuThaiSonLa_Font/descript.xml").exists()
            } catch (_: Exception) {
                false
            }
            return mapOf(
                "active" to (matched >= 6),
                "matchedGlyphs" to matched,
                "totalGlyphs" to CORE_TAI_GLYPHS.size,
                "guardEnabled" to guardEnabled,
                "backupExists" to backupExists
            )
        }

        fun setGuardEnabled(context: Context, enabled: Boolean) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().putBoolean(KEY_GUARD_ENABLED, enabled).apply()
            val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val pi = buildPendingIntent(context)
            am.cancel(pi)
            if (enabled) {
                val sixHoursMs = 6L * 60L * 60L * 1000L
                am.setInexactRepeating(
                    AlarmManager.ELAPSED_REALTIME,
                    SystemClock.elapsedRealtime() + sixHoursMs,
                    sixHoursMs,
                    pi
                )
            }
        }

        private fun buildPendingIntent(context: Context): PendingIntent {
            val intent = Intent(context, FontWatchdogReceiver::class.java).apply {
                action = ACTION_CHECK
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            return PendingIntent.getBroadcast(context, 7428, intent, flags)
        }
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val guardEnabled = prefs.getBoolean(KEY_GUARD_ENABLED, false)
        if (!guardEnabled) return

        if (intent?.action == Intent.ACTION_BOOT_COMPLETED) {
            setGuardEnabled(context, true)
        }

        val st = getSystemFontStatus(context)
        val active = st["active"] as? Boolean ?: false
        if (!active) {
            showResetAlert(context)
        }
    }

    private fun showResetAlert(context: Context) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(
                CHANNEL_ID,
                "Duy trì Font Chữ Thái Sơn La",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Thông báo ngay khi HyperOS/MIUI đặt lại font hệ thống về mặc định"
            }
            nm.createNotificationChannel(ch)
        }
        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val contentPi = if (launchIntent != null) {
            PendingIntent.getActivity(context, 7429, launchIntent, flags)
        } else null

        val notif = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Font Chữ Thái Sơn La đã bị hệ thống đặt lại")
            .setContentText("Chạm để mở app và khôi phục lại font hiển thị trên Zalo / toàn máy.")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .apply { if (contentPi != null) setContentIntent(contentPi) }
            .build()
        try {
            nm.notify(NOTIF_ID, notif)
        } catch (_: SecurityException) {}
    }
}
