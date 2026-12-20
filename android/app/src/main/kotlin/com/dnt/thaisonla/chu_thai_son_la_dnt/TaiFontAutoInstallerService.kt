package com.dnt.thaisonla.chu_thai_son_la_dnt

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.Toast

/**
 * Trợ lý tự động bấm cài Font Chữ Thái Sơn La - DNT trên HyperOS / MIUI (không cần Root).
 * Chỉ hoạt động khi người dùng bấm "Tự động cài Font" và tự động tắt sau khi xong hoặc sau 120 giây.
 */
class TaiFontAutoInstallerService : AccessibilityService() {

    companion object {
        private const val STAGE_IDLE = 0
        private const val STAGE_BACKUP = 1
        private const val STAGE_THEMES = 2

        @Volatile
        private var stage: Int = STAGE_IDLE
        @Volatile
        private var sessionDeadlineMs: Long = 0L
        @Volatile
        private var lastActionMs: Long = 0L
        @Volatile
        private var clickedBackupItem: Boolean = false
        @Volatile
        private var clickedRestoreBtn: Boolean = false
        @Volatile
        private var openedThemes: Boolean = false
        @Volatile
        private var clickedFontItem: Boolean = false

        fun startHyperOsInstallSession(context: Context) {
            stage = STAGE_BACKUP
            sessionDeadlineMs = System.currentTimeMillis() + 120_000L
            lastActionMs = 0L
            clickedBackupItem = false
            clickedRestoreBtn = false
            openedThemes = false
            clickedFontItem = false
            Handler(Looper.getMainLooper()).post {
                Toast.makeText(
                    context.applicationContext,
                    "Trợ lý đang tự động khôi phục và áp dụng Font Chữ Thái Sơn La...",
                    Toast.LENGTH_LONG
                ).show()
            }
        }

        fun stopSession() {
            stage = STAGE_IDLE
            sessionDeadlineMs = 0L
        }

        fun isSessionActive(): Boolean {
            if (stage == STAGE_IDLE) return false
            if (System.currentTimeMillis() > sessionDeadlineMs) {
                stage = STAGE_IDLE
                return false
            }
            return true
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (!isSessionActive()) return
        val pkgName = event?.packageName?.toString() ?: return
        val now = System.currentTimeMillis()
        if (now - lastActionMs < 750L) return
        val root = rootInActiveWindow ?: return

        try {
            if (stage == STAGE_BACKUP && (pkgName == "com.miui.backup" || pkgName == "com.miui.cloudbackup" || pkgName == "com.android.settings")) {
                handleBackupStage(root)
            } else if (stage == STAGE_THEMES && pkgName == "com.android.thememanager") {
                handleThemesStage(root)
            }
        } catch (_: Exception) {
        } finally {
            try { root.recycle() } catch (_: Exception) {}
        }
    }

    override fun onInterrupt() {
        stopSession()
    }

    private fun handleBackupStage(root: AccessibilityNodeInfo) {
        // 1. Nếu đã khôi phục xong -> bấm Hoàn tất & tự mở ứng dụng Chủ đề
        if (clickedRestoreBtn) {
            if (clickFirstMatching(root, listOf("Hoàn tất", "Xong", "Finish", "Done", "完成"))) {
                lastActionMs = System.currentTimeMillis()
                transitionToThemes()
                return
            }
            if (containsAnyText(root, listOf("Khôi phục hoàn tất", "Khôi phục thành công", "Restore completed", "恢复完成"))) {
                lastActionMs = System.currentTimeMillis()
                transitionToThemes()
                return
            }
        }

        // 2. Nếu đang ở màn hình chi tiết bản sao lưu (có nút Khôi phục + mục Chủ đề)
        if (clickedBackupItem && !clickedRestoreBtn) {
            // Đảm bảo tích mục Chủ đề nếu chưa tích
            val themeNode = findFirstMatchingNode(root, listOf("Chủ đề", "Themes", "主题"))
            if (themeNode != null) {
                val cb = findCheckBoxNear(themeNode)
                if (cb != null && !cb.isChecked) {
                    if (performSafeClick(cb)) {
                        lastActionMs = System.currentTimeMillis()
                        return
                    }
                }
            }
            if (clickFirstMatching(root, listOf("Khôi phục", "Restore", "立即恢复"))) {
                clickedRestoreBtn = true
                lastActionMs = System.currentTimeMillis()
                showToast("Đang khôi phục gói Font vào Chủ đề...")
                return
            }
        }

        // 3. Nếu thấy bản sao lưu ChuThaiSonLa_Font -> chạm mở
        if (!clickedBackupItem && clickFirstMatching(root, listOf("ChuThaiSonLa_Font", "ChuThaiSonLa"))) {
            clickedBackupItem = true
            lastActionMs = System.currentTimeMillis()
            return
        }

        // 4. Nếu đang ở Cài đặt -> Giới thiệu điện thoại (About phone): bấm "Back up and restore" / "Sao lưu và khôi phục" (tự cuộn xuống nếu chưa hiện)
        if (clickFirstMatching(root, listOf(
                "Back up and restore", "Backup and restore", "Backup & restore",
                "Sao lưu và khôi phục", "Sao lưu & khôi phục", "备份和恢复"
            ))) {
            lastActionMs = System.currentTimeMillis()
            return
        }

        // 5. Màn hình Sao lưu & khôi phục ban đầu -> chọn Thiết bị di động / Khôi phục
        if (clickFirstMatching(root, listOf("Thiết bị di động", "Mobile device", "移动设备", "Sao lưu cục bộ", "Local backups"))) {
            lastActionMs = System.currentTimeMillis()
            return
        }
        if (clickFirstMatching(root, listOf("Khôi phục", "Restore", "恢复"))) {
            lastActionMs = System.currentTimeMillis()
            return
        }

        // 6. Nếu đang ở About phone nhưng mục "Back up and restore" nằm phía dưới -> tự cuộn xuống
        if (containsAnyText(root, listOf("About phone", "My device", "Giới thiệu điện thoại", "Thiết bị của tôi", "我的设备"))) {
            if (scrollFirstScrollable(root)) {
                lastActionMs = System.currentTimeMillis()
            }
        }
    }

    private fun transitionToThemes() {
        if (openedThemes) return
        openedThemes = true
        stage = STAGE_THEMES
        showToast("Đã khôi phục xong! Đang tự mở Chủ đề để áp dụng Font...")
        mainHandler.postDelayed({
            try {
                val intent = packageManager.getLaunchIntentForPackage("com.android.thememanager")
                if (intent != null) {
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    startActivity(intent)
                }
            } catch (_: Exception) {}
        }, 900L)
    }

    private fun handleThemesStage(root: AccessibilityNodeInfo) {
        // 1. Nếu đã vào chi tiết Font Chữ Thái Sơn La -> bấm Áp dụng
        if (clickedFontItem) {
            if (clickFirstMatching(root, listOf("Áp dụng", "Apply", "应用"))) {
                lastActionMs = System.currentTimeMillis()
                stopSession()
                showToast("Đã tự động áp dụng Font Chữ Thái Sơn La - DNT! Khởi động lại nếu máy yêu cầu.")
                return
            }
        }

        // 2. Nếu thấy mục Font "Chữ Thái Sơn La" -> chạm vào
        if (!clickedFontItem && clickFirstMatching(root, listOf("Chữ Thái Sơn La", "ChuThaiSonLa", "TaiSonLa"))) {
            clickedFontItem = true
            lastActionMs = System.currentTimeMillis()
            return
        }

        // 3. Mở mục Phông chữ của tôi / Phông chữ
        if (clickFirstMatching(root, listOf("Phông chữ của tôi", "My fonts", "我的字体", "Phông chữ", "Fonts", "字体"))) {
            lastActionMs = System.currentTimeMillis()
            return
        }

        // 4. Mở tab Hồ sơ / Tài khoản của tôi trong ứng dụng Chủ đề
        if (clickFirstMatching(root, listOf("Hồ sơ", "Tài khoản của tôi", "Tài khoản", "Cá nhân", "Trang của tôi", "Profile", "My account", "My page", "Account", "Me", "我的"))) {
            lastActionMs = System.currentTimeMillis()
            return
        }
    }

    private fun containsAnyText(root: AccessibilityNodeInfo, labels: List<String>): Boolean {
        return findFirstMatchingNode(root, labels) != null
    }

    private fun clickFirstMatching(root: AccessibilityNodeInfo, labels: List<String>): Boolean {
        val node = findFirstMatchingNode(root, labels) ?: return false
        return performSafeClick(node)
    }

    private fun findFirstMatchingNode(root: AccessibilityNodeInfo, labels: List<String>): AccessibilityNodeInfo? {
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        while (queue.isNotEmpty()) {
            val cur = queue.removeFirst()
            val txt = cur.text?.toString()?.trim() ?: ""
            val desc = cur.contentDescription?.toString()?.trim() ?: ""
            for (lbl in labels) {
                if (txt.equals(lbl, ignoreCase = true) ||
                    desc.equals(lbl, ignoreCase = true) ||
                    (lbl.length >= 8 && (txt.contains(lbl, ignoreCase = true) || desc.contains(lbl, ignoreCase = true)))
                ) {
                    return cur
                }
            }
            for (i in 0 until cur.childCount) {
                val child = cur.getChild(i)
                if (child != null) queue.add(child)
            }
        }
        return null
    }

    private fun findCheckBoxNear(node: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        var parent = node.parent ?: return null
        for (depth in 0 until 2) {
            for (i in 0 until parent.childCount) {
                val c = parent.getChild(i) ?: continue
                if (c.isCheckable) return c
            }
            parent = parent.parent ?: break
        }
        return null
    }

    private fun performSafeClick(node: AccessibilityNodeInfo): Boolean {
        var cur: AccessibilityNodeInfo? = node
        for (i in 0 until 5) {
            if (cur == null) return false
            if (cur.isClickable && cur.isEnabled) {
                return cur.performAction(AccessibilityNodeInfo.ACTION_CLICK)
            }
            cur = cur.parent
        }
        return false
    }

    private fun scrollFirstScrollable(root: AccessibilityNodeInfo): Boolean {
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        while (queue.isNotEmpty()) {
            val cur = queue.removeFirst()
            if (cur.isScrollable) {
                return cur.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD)
            }
            for (i in 0 until cur.childCount) {
                val child = cur.getChild(i)
                if (child != null) queue.add(child)
            }
        }
        return false
    }

    private fun showToast(msg: String) {
        mainHandler.post {
            Toast.makeText(applicationContext, msg, Toast.LENGTH_LONG).show()
        }
    }
}
