package com.dnt.thaisonla.chu_thai_son_la_dnt

import android.Manifest
import android.app.PendingIntent
import android.app.NotificationManager
import android.app.NotificationChannel
import android.app.Notification
import android.media.MediaRecorder
import android.app.Activity
import android.content.ContentValues
import android.content.pm.PackageManager
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.view.inputmethod.InputMethodManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.content.ClipData
import android.content.ClipboardManager
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

class MainActivity : FlutterActivity() {
    private val channelName = "com.dnt.thaisonla/native"
    private val reqRecordAudio = 4102
    private val reqVoiceFallback = 4103
    private val reqImportOnnxModel = 4104
    private var pendingImportOnnxResult: MethodChannel.Result? = null
    private val reqImportOcrSamples = 4107
    private var pendingImportOcrSamplesResult: MethodChannel.Result? = null
    private val reqLiveCameraOcr = 4105
    private var pendingLiveCameraResult: MethodChannel.Result? = null
    private val reqPickAudioFile = 4106
    private val reqRecordAudioFallback = 4107
    private var pendingPickAudioResult: MethodChannel.Result? = null
    private var pendingStartRecordResult: MethodChannel.Result? = null
    private var audioRecorder: MediaRecorder? = null
    private var recordingFilePath: String? = null
    private var speechRecognizer: SpeechRecognizer? = null
    private var pendingVoiceResult: MethodChannel.Result? = null
    private var pendingVoiceLocale: String = "vi-VN"
    private var lastPartialVoiceText: String = ""
    private var nativeChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        nativeChannel = ch
        runCatching { UpdateCheckJobService.schedulePeriodic(applicationContext) }
        ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "startVoiceRecognition" -> {
                        val locale = call.argument<String>("locale") ?: "vi-VN"
                        startVoiceRecognition(locale, result)
                    }
                    "stopVoiceRecognition" -> {
                        stopVoiceRecognition()
                        result.success(true)
                    }
                    "pickAudioFile" -> {
                        if (pendingPickAudioResult != null) {
                            result.error("BUSY", "Đang mở trình chọn tệp âm thanh", null)
                        } else {
                            pendingPickAudioResult = result
                            try {
                                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                    type = "audio/*"
                                    putExtra(
                                        Intent.EXTRA_MIME_TYPES,
                                        arrayOf(
                                            "audio/mpeg", "audio/mp4", "audio/x-m4a", "audio/m4a",
                                            "audio/wav", "audio/x-wav", "audio/ogg", "audio/aac",
                                            "audio/amr", "audio/flac", "audio/webm", "audio/3gpp",
                                            "application/ogg"
                                        )
                                    )
                                }
                                @Suppress("DEPRECATION")
                                startActivityForResult(intent, reqPickAudioFile)
                            } catch (e: Exception) {
                                pendingPickAudioResult = null
                                result.success(mapOf("ok" to false, "message" to (e.message ?: "Không mở được trình chọn tệp âm thanh")))
                            }
                        }
                    }
                    "startAudioRecording" -> {
                        startAudioRecording(result)
                    }
                    "stopAudioRecording" -> {
                        stopAudioRecording(result)
                    }
                    "openLiveCameraOcr" -> {
                        if (pendingLiveCameraResult != null) {
                            result.error("BUSY", "Camera dịch trực tiếp đang mở", null)
                        } else {
                            pendingLiveCameraResult = result
                            val intent = Intent(this, LiveCameraOcrActivity::class.java)
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqLiveCameraOcr)
                        }
                    }
                    "runOfflineOcr" -> {
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        if (imageBytes == null || imageBytes.isEmpty()) {
                            result.error("OCR_EMPTY", "Dữ liệu ảnh trống", null)
                        } else {
                            Thread {
                                try {
                                    val ocrMap = OfflineTaiOcrEngine.recognize(assets, imageBytes, filesDir)
                                    runOnUiThread { result.success(ocrMap) }
                                } catch (e: Exception) {
                                    runOnUiThread { result.error("OCR_ERR", e.message ?: "Lỗi OCR ngoại tuyến", null) }
                                }
                            }.start()
                        }
                    }
                    "getOcrEngineStatus" -> {
                        Thread {
                            try {
                                val srcName = OfflineTaiOcrEngine.getOnnxSource(assets, filesDir)
                                val cnt = getOcrTrainingSampleCount()
                                val statusMap = mapOf(
                                    "onnxLoaded" to (srcName != "none"),
                                    "source" to srcName,
                                    "sampleCount" to cnt
                                )
                                runOnUiThread { result.success(statusMap) }
                            } catch (_: Exception) {
                                runOnUiThread { result.success(mapOf("onnxLoaded" to false, "source" to "none", "sampleCount" to 0)) }
                            }
                        }.start()
                    }
                    "saveOcrTrainingSample" -> {
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val label = call.argument<String>("label")?.trim() ?: ""
                        if (imageBytes == null || imageBytes.isEmpty() || label.isEmpty()) {
                            result.error("SAMPLE_INVALID", "Thiếu ảnh hoặc nhãn chữ Thái", null)
                        } else {
                            Thread {
                                try {
                                    val cnt = saveOcrTrainingSample(imageBytes, label)
                                    runOnUiThread { result.success(mapOf("count" to cnt)) }
                                } catch (e: Exception) {
                                    runOnUiThread { result.error("SAMPLE_ERR", e.message ?: "Lỗi lưu mẫu", null) }
                                }
                            }.start()
                        }
                    }
                    "saveLineCropTrainingSample" -> {
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val x0 = call.argument<Double>("x0") ?: 0.0
                        val y0 = call.argument<Double>("y0") ?: 0.0
                        val x1 = call.argument<Double>("x1") ?: 1.0
                        val y1 = call.argument<Double>("y1") ?: 1.0
                        val label = call.argument<String>("label")?.trim() ?: ""
                        if (imageBytes == null || imageBytes.isEmpty() || label.isEmpty()) {
                            result.error("SAMPLE_INVALID", "Thiếu ảnh hoặc nhãn chữ Thái", null)
                        } else {
                            Thread {
                                try {
                                    val cnt = saveLineCropTrainingSample(imageBytes, x0, y0, x1, y1, label)
                                    runOnUiThread { result.success(mapOf("count" to cnt)) }
                                } catch (e: Exception) {
                                    runOnUiThread { result.error("SAMPLE_ERR", e.message ?: "Lỗi lưu mẫu dòng", null) }
                                }
                            }.start()
                        }
                    }
                    "exportOcrTrainingSamplesZip" -> {
                        Thread {
                            try {
                                val resMap = exportOcrTrainingSamplesZip()
                                runOnUiThread { result.success(resMap) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("EXPORT_SAMPLE_ERR", e.message ?: "Lỗi xuất mẫu", null) }
                            }
                        }.start()
                    }
                    "listOcrTrainingSamples" -> {
                        Thread {
                            try {
                                val items = listOcrTrainingSamples()
                                runOnUiThread { result.success(items) }
                            } catch (e: Exception) {
                                runOnUiThread { result.success(emptyList<Map<String, Any>>()) }
                            }
                        }.start()
                    }
                    "deleteOcrTrainingSample" -> {
                        val id = call.argument<String>("id") ?: ""
                        Thread {
                            val cnt = deleteOcrTrainingSample(id)
                            runOnUiThread { result.success(mapOf("ok" to true, "count" to cnt)) }
                        }.start()
                    }
                    "clearOcrTrainingSamples" -> {
                        Thread {
                            val cnt = clearOcrTrainingSamples()
                            runOnUiThread { result.success(mapOf("ok" to true, "count" to cnt)) }
                        }.start()
                    }
                    "deduplicateOcrTrainingSamples" -> {
                        Thread {
                            val resMap = deduplicateOcrTrainingSamples()
                            runOnUiThread { result.success(resMap) }
                        }.start()
                    }
                    "importOcrTrainingSamplesZip" -> {
                        pendingImportOcrSamplesResult?.success(mapOf("ok" to false, "message" to "Đã mở phiên chọn mới"))
                        pendingImportOcrSamplesResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(Intent.createChooser(intent, "Chọn file TaiSonLa_OCR_Samples.zip"), reqImportOcrSamples)
                    }
                    "importOnnxOcrModel" -> {
                        pendingImportOnnxResult?.success(mapOf("ok" to false, "message" to "Đã mở phiên chọn mới"))
                        pendingImportOnnxResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }
                        @Suppress("DEPRECATION")
                        startActivityForResult(Intent.createChooser(intent, "Chọn TaiSonLa_ONNX_Model.zip hoặc .onnx"), reqImportOnnxModel)
                    }
                    "detectTextQuad" -> {
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val quarterTurns = call.argument<Int>("quarterTurns") ?: 0
                        val mode = call.argument<String>("mode") ?: "text"
                        if (imageBytes == null || imageBytes.isEmpty()) {
                            result.success(listOf(0.06, 0.08, 0.94, 0.08, 0.94, 0.92, 0.06, 0.92))
                        } else {
                            Thread {
                                try {
                                    val quad = OfflineTaiOcrEngine.detectTextQuad(imageBytes, quarterTurns, mode)
                                    runOnUiThread { result.success(quad) }
                                } catch (_: Exception) {
                                    runOnUiThread { result.success(listOf(0.06, 0.08, 0.94, 0.08, 0.94, 0.92, 0.06, 0.92)) }
                                }
                            }.start()
                        }
                    }
                    "warpAndEnhanceDocument" -> {
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val cornersRaw = call.argument<List<Double>>("corners")
                        val quarterTurns = call.argument<Int>("quarterTurns") ?: 0
                        val enhance = call.argument<Boolean>("enhance") ?: true
                        if (imageBytes == null || imageBytes.isEmpty() || cornersRaw == null || cornersRaw.size != 8) {
                            result.success(imageBytes)
                        } else {
                            Thread {
                                try {
                                    val outBytes = OfflineTaiOcrEngine.warpAndEnhanceDocument(
                                        imageBytes, quarterTurns, cornersRaw, enhance
                                    )
                                    runOnUiThread { result.success(outBytes) }
                                } catch (_: Exception) {
                                    runOnUiThread { result.success(imageBytes) }
                                }
                            }.start()
                        }
                    }
                    "rotateImageBytes" -> {
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val quarterTurns = call.argument<Int>("quarterTurns") ?: 1
                        if (imageBytes == null || imageBytes.isEmpty()) {
                            result.error("ROTATE_ERR", "Thiếu dữ liệu ảnh", null)
                        } else {
                            Thread {
                                try {
                                    val outBytes = OfflineTaiOcrEngine.rotateImageBytes(imageBytes, quarterTurns)
                                    runOnUiThread { result.success(outBytes) }
                                } catch (e: Exception) {
                                    runOnUiThread { result.error("ROTATE_ERR", e.message ?: "Lỗi xoay ảnh", null) }
                                }
                            }.start()
                        }
                    }
                    "getDeviceBrandInfo" -> {
                        val manu = (Build.MANUFACTURER ?: "").trim()
                        val brand = (Build.BRAND ?: "").trim()
                        val model = (Build.MODEL ?: "").trim()
                        val combined = "$manu $brand $model".lowercase()
                        val hasXiaomiThemes = isPackageInstalled("com.android.thememanager")
                        val family = when {
                            combined.contains("xiaomi") || combined.contains("redmi") || combined.contains("poco") || hasXiaomiThemes -> "xiaomi_hyperos"
                            combined.contains("samsung") -> "samsung_oneui"
                            combined.contains("oppo") || combined.contains("realme") || combined.contains("oneplus") -> "oppo_realme_oneplus"
                            combined.contains("vivo") || combined.contains("iqoo") -> "vivo_iqoo"
                            combined.contains("huawei") || combined.contains("honor") -> "huawei_honor"
                            else -> "generic_android"
                        }
                        val isRooted = listOf("/system/bin/su", "/system/xbin/su", "/sbin/su", "/data/adb/magisk", "/data/adb/ksu").any { File(it).exists() }
                        val displayModel = if (model.lowercase().startsWith(manu.lowercase())) model else "$manu $model".trim()
                        val info = hashMapOf<String, Any>(
                            "manufacturer" to manu,
                            "brand" to brand,
                            "model" to model,
                            "displayModel" to displayModel,
                            "androidRelease" to (Build.VERSION.RELEASE ?: ""),
                            "sdkInt" to Build.VERSION.SDK_INT,
                            "deviceFamily" to family,
                            "isRooted" to isRooted,
                            "hasZFont" to isPackageInstalled("com.htetznaing.zfont2"),
                            "hasXiaomiThemes" to hasXiaomiThemes
                        )
                        result.success(info)
                    }
                    "exportXiaomiMtz" -> {
                        val openAfter = call.argument<Boolean>("openAfter") ?: true
                        try {
                            val msg = exportXiaomiMtz(openAfter)
                            result.success(msg)
                        } catch (e: Exception) {
                            result.error("MTZ_ERR", e.message ?: "Không thể tạo gói .mtz", null)
                        }
                    }
                    "exportMagiskModule" -> {
                        val shareAfter = call.argument<Boolean>("shareAfter") ?: false
                        try {
                            val msg = exportMagiskModule(shareAfter)
                            result.success(msg)
                        } catch (e: Exception) {
                            result.error("MAGISK_ERR", e.message ?: "Không thể tạo Module Magisk", null)
                        }
                    }
                    "openInZFontOrShare" -> {
                        val assetPath = call.argument<String>("assetPath") ?: "assets/fonts/TaiSonLaQD1428-Regular.ttf"
                        val fileName = call.argument<String>("fileName") ?: "TaiSonLaQD1428-Regular.ttf"
                        try {
                            val msg = openFontInZFontOrShare(assetPath, fileName)
                            result.success(msg)
                        } catch (e: Exception) {
                            result.error("ZFONT_ERR", e.message ?: "Không thể mở tệp font", null)
                        }
                    }
                    "checkSystemFontStatus" -> {
                        result.success(FontWatchdogReceiver.getSystemFontStatus(this))
                    }
                    "setFontGuardEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        if (enabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4105)
                            }
                        }
                        FontWatchdogReceiver.setGuardEnabled(this, enabled)
                        result.success(true)
                    }
                    "exportHyperOsBackupPackage" -> {
                        try {
                            result.success(exportHyperOsBackupPackage())
                        } catch (e: Exception) {
                            result.error("BACKUP_ERR", e.message ?: "Không tạo được gói Sao lưu HyperOS/MIUI", null)
                        }
                    }
                    "openMiuiBackupSettings" -> {
                        openMiuiBackupSettings()
                        result.success(true)
                    }
                    "openThemesApp" -> {
                        openThemesApp()
                        result.success(true)
                    }
                    "getAutoInstallPermissions" -> {
                        result.success(mapOf(
                            "allFiles" to hasAllFilesPermission(),
                            "accessibility" to isFontAutoServiceEnabled(),
                        ))
                    }
                    "openAllFilesPermissionSettings" -> {
                        openAllFilesPermissionSettings()
                        result.success(true)
                    }
                    "openAccessibilitySettings" -> {
                        openAccessibilitySettings()
                        result.success(true)
                    }
                    "startAutoHyperOsFontInstall" -> {
                        try {
                            val pkgRes = exportHyperOsBackupPackage()
                            FontWatchdogReceiver.setGuardEnabled(this, true)
                            val accEnabled = isFontAutoServiceEnabled()
                            if (accEnabled) {
                                TaiFontAutoInstallerService.startHyperOsInstallSession(this)
                            }
                            openMiuiBackupSettings()
                            val outMap = HashMap<String, Any?>(pkgRes)
                            outMap["autoStarted"] = accEnabled
                            outMap["allFiles"] = hasAllFilesPermission()
                            result.success(outMap)
                        } catch (e: Exception) {
                            result.error("AUTO_INSTALL_ERR", e.message ?: "Không thể khởi chạy tự động cài Font", null)
                        }
                    }
                    "stopAutoHyperOsFontInstall" -> {
                        TaiFontAutoInstallerService.stopSession()
                        result.success(true)
                    }
                    "openRegionSettings" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_LOCALE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        } catch (_: Exception) {
                            try { startActivity(Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } catch (_: Exception) {}
                        }
                        result.success(true)
                    }
                    "openSystemFontSettings" -> {
                        openSystemFontSettings()
                        result.success(true)
                    }
                    "shareImageBytes" -> {
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val fileName = call.argument<String>("fileName") ?: "ChuThaiSonLa.png"
                        val caption = call.argument<String>("caption") ?: ""
                        if (imageBytes == null || imageBytes.isEmpty()) {
                            result.error("IMG_EMPTY", "Ảnh trống", null)
                        } else {
                            try {
                                shareImageBytes(imageBytes, fileName, caption)
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("IMG_SHARE_ERR", e.message, null)
                            }
                        }
                    }
                    "copyImageToClipboard" -> {
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val fileName = call.argument<String>("fileName") ?: "ChuThaiSonLa.png"
                        if (imageBytes == null || imageBytes.isEmpty()) {
                            result.error("INVALID_ARG", "Dữ liệu ảnh rỗng", null)
                        } else {
                            try {
                                val msg = copyImageToClipboard(imageBytes, fileName)
                                result.success(msg)
                            } catch (e: Exception) {
                                result.error("COPY_IMG_ERR", e.message, null)
                            }
                        }
                    }
                    "saveImageToGallery" -> {
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val fileName = call.argument<String>("fileName") ?: "ChuThaiSonLa.png"
                        if (imageBytes == null || imageBytes.isEmpty()) {
                            result.error("IMG_EMPTY", "Ảnh trống", null)
                        } else {
                            try {
                                val msg = saveImageToGallery(imageBytes, fileName)
                                result.success(msg)
                            } catch (e: Exception) {
                                result.error("IMG_SAVE_ERR", e.message, null)
                            }
                        }
                    }
                    "saveFontToDownloads" -> {
                        val assetPath = call.argument<String>("assetPath") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "TaiSonLa.ttf"
                        try {
                            val msg = saveFontToDownloads(assetPath, fileName)
                            result.success(msg)
                        } catch (e: Exception) {
                            result.error("FONT_SAVE_ERR", e.message, null)
                        }
                    }
                    "shareFontFile" -> {
                        val assetPath = call.argument<String>("assetPath") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "TaiSonLa.ttf"
                        try {
                            shareFontFile(assetPath, fileName)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("FONT_SHARE_ERR", e.message, null)
                        }
                    }
                    "shareTextDocument" -> {
                        val content = call.argument<String>("content") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "ThaiSonLa.txt"
                        try {
                            shareTextDocument(content, fileName)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("DOC_SHARE_ERR", e.message, null)
                        }
                    }
                    "shareDocxDocument" -> {
                        val title = call.argument<String>("title") ?: "Chữ Thái Sơn La - DNT"
                        val taiScript = call.argument<String>("taiScript") ?: ""
                        val transliteration = call.argument<String>("transliteration") ?: ""
                        val vietnamese = call.argument<String>("vietnamese") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "ChuThaiSonLa.docx"
                        try {
                            shareDocxDocument(title, taiScript, transliteration, vietnamese, fileName)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SHARE_DOCX_ERR", e.message ?: "Lỗi xuất tệp Word (.docx)", null)
                        }
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        if (url.isNotEmpty()) {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                        }
                        result.success(true)
                    }
                    "openKeyboardSettings" -> {
                        val intent = Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    }
                    "showKeyboardPicker" -> {
                        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
                        imm.showInputMethodPicker()
                        result.success(true)
                    }
                    "isTaiKeyboardEnabled" -> {
                        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
                        val enabled = imm.enabledInputMethodList.any {
                            it.serviceName.contains("TaiSonLaInputMethodService")
                        }
                        result.success(enabled)
                    }
                    "hasDownloadedApk" -> {
                        val fileName = call.argument<String>("fileName") ?: "update.apk"
                        val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim()
                        Thread {
                            val ok = hasDownloadedApk(fileName, expectedSize, expectedSha256)
                            runOnUiThread { result.success(ok) }
                        }.start()
                    }
                    "downloadApkOnly" -> {
                        val urlStr = call.argument<String>("url") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "update.apk"
                        val versionLabel = call.argument<String>("version") ?: ""
                        val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim()
                        if (urlStr.isBlank()) {
                            result.error("UPDATE_URL", "Thiếu thông tin gói cập nhật", null)
                        } else {
                            downloadApkInternal(urlStr, fileName, installAfter = false, versionLabel = versionLabel, expectedSize = expectedSize, expectedSha256 = expectedSha256, result = result)
                        }
                    }
                    "showUpdateReadyNotification" -> {
                        val fileName = call.argument<String>("fileName") ?: "update.apk"
                        val versionLabel = call.argument<String>("version") ?: ""
                        val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim()
                        val safeName = if (fileName.endsWith(".apk", ignoreCase = true)) fileName else "$fileName.apk"
                        Thread {
                            val apkFile = resolveUpdateApkFile(safeName)
                            val ok = apkFile != null && verifyApkIntegrity(apkFile, expectedSize, expectedSha256)
                            if (apkFile != null && !ok) runCatching { apkFile.delete() }
                            runOnUiThread {
                                if (ok && apkFile != null) {
                                    showUpdateReadyNotification(apkFile, versionLabel)
                                    result.success(true)
                                } else {
                                    result.success(false)
                                }
                            }
                        }.start()
                    }
                    "installDownloadedApk" -> {
                        val fileName = call.argument<String>("fileName") ?: "update.apk"
                        val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim()
                        val safeName = if (fileName.endsWith(".apk", ignoreCase = true)) fileName else "$fileName.apk"
                        Thread {
                            val apkFile = resolveUpdateApkFile(safeName)
                            val valid = apkFile != null && verifyApkIntegrity(apkFile, expectedSize, expectedSha256)
                            if (apkFile != null && !valid) runCatching { apkFile.delete() }
                            runOnUiThread {
                                if (!valid || apkFile == null) {
                                    result.error("APK_MISSING", "Gói cập nhật chưa có sẵn hoặc bị hỏng, vui lòng tải lại.", null)
                                } else {
                                    try {
                                        result.success(installApkFile(apkFile))
                                    } catch (e: Exception) {
                                        result.error("INSTALL_ERR", e.message ?: "Không thể mở trình cài đặt", null)
                                    }
                                }
                            }
                        }.start()
                    }
                    "downloadAndInstallApk" -> {
                        val urlStr = call.argument<String>("url") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "update.apk"
                        val versionLabel = call.argument<String>("version") ?: ""
                        val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim()
                        if (urlStr.isBlank()) {
                            result.error("UPDATE_URL", "Thiếu thông tin gói cập nhật", null)
                        } else {
                            downloadApkInternal(urlStr, fileName, installAfter = true, versionLabel = versionLabel, expectedSize = expectedSize, expectedSha256 = expectedSha256, result = result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun resolveUpdateApkFile(safeName: String): File? {
        val persistent = File(File(filesDir, "updates"), safeName)
        if (persistent.exists() && persistent.length() > 0L) return persistent
        val legacyCache = File(File(cacheDir, "updates"), safeName)
        if (legacyCache.exists() && legacyCache.length() > 0L) return legacyCache
        return null
    }

    private fun normalizeSha256(raw: String): String {
        val cleaned = raw.trim().lowercase().removePrefix("sha256:")
        return if (cleaned.length == 64 && cleaned.all { it in '0'..'9' || it in 'a'..'f' }) cleaned else ""
    }

    private fun computeFileSha256(file: File): String {
        val md = java.security.MessageDigest.getInstance("SHA-256")
        java.io.FileInputStream(file).use { fis ->
            val buf = ByteArray(16384)
            while (true) {
                val n = fis.read(buf)
                if (n < 0) break
                md.update(buf, 0, n)
            }
        }
        val digest = md.digest()
        val sb = StringBuilder(64)
        for (b in digest) {
            val v = b.toInt() and 0xFF
            sb.append("0123456789abcdef"[v ushr 4])
            sb.append("0123456789abcdef"[v and 0x0F])
        }
        return sb.toString()
    }

    private fun isBadTextHeader(buf: ByteArray, len: Int): Boolean {
        if (len < 2) return false
        val head = String(buf, 0, minOf(len, 16), Charsets.UTF_8).trimStart().lowercase()
        return head.startsWith("<!doc") || head.startsWith("<html") || head.startsWith("<?xml") || head.startsWith("{")
    }

    private fun isApkMagic(buf: ByteArray, len: Int): Boolean {
        return len >= 4 &&
            buf[0] == 0x50.toByte() &&
            buf[1] == 0x4B.toByte() &&
            buf[2] == 0x03.toByte() &&
            buf[3] == 0x04.toByte()
    }

    private fun verifyApkIntegrity(
        file: File,
        expectedSize: Long,
        expectedSha256: String,
        precomputedSha256: String? = null
    ): Boolean {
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
            java.util.zip.ZipFile(file).use { zf ->
                zf.getEntry("AndroidManifest.xml") != null
            }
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

    private fun hasDownloadedApk(fileName: String, expectedSize: Long, expectedSha256: String = ""): Boolean {
        val safeName = if (fileName.endsWith(".apk", ignoreCase = true)) fileName else "$fileName.apk"
        val apkFile = resolveUpdateApkFile(safeName) ?: return false
        val ok = verifyApkIntegrity(apkFile, expectedSize, expectedSha256)
        if (!ok) {
            runCatching { apkFile.delete() }
            return false
        }
        return true
    }

    private fun downloadApkInternal(
        urlStr: String,
        fileName: String,
        installAfter: Boolean,
        versionLabel: String = "",
        expectedSize: Long = 0L,
        expectedSha256: String = "",
        result: MethodChannel.Result
    ) {
        Thread {
            UpdateCheckJobService.isForegroundDownloading.set(true)
            var conn: HttpURLConnection? = null
            try {
                val updatesDir = File(filesDir, "updates").apply { if (!exists()) mkdirs() }
                val safeName = if (fileName.endsWith(".apk", ignoreCase = true)) fileName else "$fileName.apk"
                val outFile = File(updatesDir, safeName)
                val partFile = File(updatesDir, "$safeName.part")
                val wantSha = normalizeSha256(expectedSha256)

                // Nếu file hoàn chỉnh đã tồn tại & đạt chuẩn verifyApkIntegrity thì dùng lại ngay
                if (outFile.exists() && verifyApkIntegrity(outFile, expectedSize, wantSha)) {
                    runOnUiThread {
                        nativeChannel?.invokeMethod(
                            "onApkDownloadProgress",
                            mapOf("percent" to 100, "received" to outFile.length(), "total" to outFile.length())
                        )
                    }
                } else {
                    if (outFile.exists()) runCatching { outFile.delete() }
                    // Dọn sạch các file APK bản cũ khác
                    updatesDir.listFiles()?.forEach { f ->
                        if (f.name != safeName && f.name != "$safeName.part") {
                            runCatching { f.delete() }
                        }
                    }
                    File(cacheDir, "updates").listFiles()?.forEach { f -> runCatching { f.delete() } }

                    var lastErr: Exception? = null
                    var success = false
                    for (attempt in 1..3) {
                        try {
                            var existingBytes = if (partFile.exists()) partFile.length() else 0L
                            if (existingBytes > 0L) {
                                // Kiểm tra 4 byte đầu của .part trước khi nối Range
                                val hdr = ByteArray(4)
                                val readHdr = try {
                                    java.io.FileInputStream(partFile).use { it.read(hdr) }
                                } catch (_: Exception) { 0 }
                                if (!isApkMagic(hdr, readHdr) || (expectedSize > 0L && existingBytes >= expectedSize)) {
                                    runCatching { partFile.delete() }
                                    existingBytes = 0L
                                }
                            }

                            var currentUrl = urlStr
                            var hops = 0
                            conn = null
                            while (hops < 6) {
                                val c = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                                    instanceFollowRedirects = false
                                    connectTimeout = 15000
                                    readTimeout = 30000
                                    requestMethod = "GET"
                                    setRequestProperty("User-Agent", "ChuThaiSonLaDNT-Updater")
                                    if (existingBytes > 0L) {
                                        setRequestProperty("Range", "bytes=$existingBytes-")
                                    }
                                }
                                val code = c.responseCode
                                if (code in 300..308) {
                                    val loc = c.getHeaderField("Location")
                                    c.disconnect()
                                    if (loc.isNullOrBlank()) throw Exception("Không thể chuyển hướng tải gói cập nhật")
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
                                    throw Exception("Máy chủ chưa sẵn sàng (mã $code)")
                                }
                                conn = c
                                break
                            }

                            val activeConn = conn ?: throw Exception("Không thể kết nối máy chủ tải cập nhật")
                            val isPartial = activeConn.responseCode == HttpURLConnection.HTTP_PARTIAL
                            if (!isPartial && existingBytes > 0L) {
                                runCatching { partFile.delete() }
                                existingBytes = 0L
                            }

                            // Fail-Fast #1 (Header 0%): chặn Content-Type text/* hoặc application/json và sai lệch Content-Length
                            val contentType = (activeConn.contentType ?: "").lowercase()
                            if (contentType.startsWith("text/") || contentType.contains("application/json")) {
                                activeConn.disconnect()
                                runCatching { partFile.delete() }
                                throw Exception("Máy chủ trả về nội dung không phải file APK ($contentType)")
                            }
                            val contentLen = activeConn.contentLengthLong
                            if (expectedSize > 0L && contentLen > 0L && (existingBytes + contentLen) != expectedSize) {
                                activeConn.disconnect()
                                runCatching { partFile.delete() }
                                throw Exception("Dung lượng tải không khớp gói phát hành")
                            }
                            val totalBytes = when {
                                isPartial && contentLen > 0L -> existingBytes + contentLen
                                contentLen > 0L -> contentLen
                                expectedSize > 0L -> expectedSize
                                else -> -1L
                            }

                            // Streaming SHA-256 trên RAM (nạp trước phần .part nếu đang nối Range)
                            val md = java.security.MessageDigest.getInstance("SHA-256")
                            if (isPartial && existingBytes > 0L && partFile.exists()) {
                                java.io.FileInputStream(partFile).use { fis ->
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
                                        val n = input.read(buf)
                                        if (n < 0) break
                                        // Fail-Fast #2 (First Chunk < 1s): bắt buộc bắt đầu bằng PK và không phải HTML/XML/JSON
                                        if (!checkedFirstChunk) {
                                            val need = minOf(n, firstProbe.size - probeLen)
                                            System.arraycopy(buf, 0, firstProbe, probeLen, need)
                                            probeLen += need
                                            if (probeLen >= 4) {
                                                checkedFirstChunk = true
                                                if (!isApkMagic(firstProbe, probeLen) || isBadTextHeader(firstProbe, probeLen)) {
                                                    throw Exception("Gói tải về không đúng định dạng APK (chặn sớm)")
                                                }
                                            }
                                        }
                                        received += n
                                        // Fail-Fast #3: chặn ngay nếu vượt quá expectedSize
                                        if (expectedSize > 0L && received > expectedSize) {
                                            throw Exception("Dữ liệu tải vượt quá dung lượng chuẩn")
                                        }
                                        md.update(buf, 0, n)
                                        output.write(buf, 0, n)
                                        val pct = if (totalBytes > 0L) ((received * 100L) / totalBytes).toInt().coerceIn(0, 100) else 0
                                        if (pct != lastPct) {
                                            lastPct = pct
                                            val snapRec = received
                                            if (pct == 0 || pct == 100 || pct % 5 == 0) {
                                                showUpdateProgressNotification(versionLabel, pct)
                                            }
                                            runOnUiThread {
                                                nativeChannel?.invokeMethod(
                                                    "onApkDownloadProgress",
                                                    mapOf("percent" to pct, "received" to snapRec, "total" to totalBytes)
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                            activeConn.disconnect()
                            conn = null

                            val digest = md.digest()
                            val sb = StringBuilder(64)
                            for (b in digest) {
                                val v = b.toInt() and 0xFF
                                sb.append("0123456789abcdef"[v ushr 4])
                                sb.append("0123456789abcdef"[v and 0x0F])
                            }
                            val actualSha = sb.toString()

                            // Kiểm tra toàn vẹn cuối cùng trước khi đổi tên nguyên tử .part -> .apk
                            if (!verifyApkIntegrity(partFile, expectedSize, wantSha, precomputedSha256 = actualSha)) {
                                runCatching { partFile.delete() }
                                throw Exception("Kiểm tra toàn vẹn APK thất bại (file hỏng hoặc sai mã SHA-256)")
                            }

                            if (outFile.exists()) runCatching { outFile.delete() }
                            if (!partFile.renameTo(outFile)) {
                                partFile.copyTo(outFile, overwrite = true)
                                runCatching { partFile.delete() }
                            }
                            success = true
                            break
                        } catch (attemptErr: Exception) {
                            lastErr = attemptErr
                            try { conn?.disconnect() } catch (_: Exception) {}
                            conn = null
                            // Quy tắc bắt buộc: LUÔN xóa sạch file .part / .apk hỏng trước khi retry
                            runCatching { partFile.delete() }
                            if (outFile.exists() && !verifyApkIntegrity(outFile, expectedSize, wantSha)) {
                                runCatching { outFile.delete() }
                            }
                            if (attempt < 3) {
                                try { Thread.sleep(1500L * attempt) } catch (_: InterruptedException) {}
                            }
                        }
                    }
                    if (!success) {
                        throw lastErr ?: Exception("Tải bản cập nhật thất bại sau 3 lần thử.")
                    }
                }

                cancelUpdateProgressNotification()
                runOnUiThread {
                    showUpdateReadyNotification(outFile, versionLabel)
                    if (installAfter) {
                        try {
                            val msg = installApkFile(outFile)
                            result.success(msg)
                        } catch (e: Exception) {
                            result.error("INSTALL_ERR", e.message ?: "Không thể mở trình cài đặt", null)
                        }
                    } else {
                        result.success(safeName)
                    }
                }
            } catch (e: Exception) {
                cancelUpdateProgressNotification()
                try { conn?.disconnect() } catch (_: Exception) {}
                runOnUiThread {
                    result.error("UPDATE_ERR", e.message ?: "Tải bản cập nhật thất bại, vui lòng kiểm tra mạng và thử lại.", null)
                }
            } finally {
                UpdateCheckJobService.isForegroundDownloading.set(false)
            }
        }.start()
    }

    private fun installApkFile(apkFile: File): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            val permIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(permIntent)
            return "Vui lòng bật quyền 'Cho phép cài đặt ứng dụng không xác định' rồi bấm Cập nhật ngay một lần nữa."
        }
        val apkUri = FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.fileprovider",
            apkFile
        )
        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(apkUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(installIntent)
        return "Đã tải xong — vui lòng xác nhận Cài đặt trên màn hình."
    }

    override fun onResume() {
        super.onResume()
        handleInstallIntentIfPresent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleInstallIntentIfPresent(intent)
    }

    private fun handleInstallIntentIfPresent(inIntent: Intent?) {
        val pendingApk = inIntent?.getStringExtra("install_apk_file") ?: return
        if (pendingApk.isBlank()) return
        inIntent.removeExtra("install_apk_file")
        val apkFile = resolveUpdateApkFile(pendingApk) ?: File(File(filesDir, "updates"), pendingApk)
        if (apkFile.exists() && apkFile.length() > 0L) {
            window?.decorView?.post {
                runCatching { installApkFile(apkFile) }
            }
        }
    }

    private fun showUpdateProgressNotification(versionLabel: String, percent: Int) {
        try {
            if (Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            ) return
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val chId = "dnt_app_update_progress"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val ch = NotificationChannel(
                    chId,
                    "Tiến trình tải cập nhật",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    setSound(null, null)
                    enableVibration(false)
                }
                nm.createNotificationChannel(ch)
            }
            val verPart = if (versionLabel.isNotBlank()) " $versionLabel" else ""
            @Suppress("DEPRECATION")
            val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, chId)
            } else {
                Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
            }
            b.setSmallIcon(applicationInfo.icon)
                .setContentTitle("Đang tải Chữ Thái Sơn La$verPart")
                .setContentText("Đang tải ngầm: $percent%")
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setProgress(100, percent.coerceIn(0, 100), percent <= 0)
            nm.notify(7702, b.build())
        } catch (_: Exception) {}
    }

    private fun cancelUpdateProgressNotification() {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(7702)
        } catch (_: Exception) {}
    }

    private fun showUpdateReadyNotification(apkFile: File, versionLabel: String) {
        try {
            if (Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            ) {
                ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4108)
                return
            }
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channelId = "dnt_app_update_ready"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val ch = NotificationChannel(
                    channelId,
                    "Cập nhật ứng dụng",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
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
            val contentPi = PendingIntent.getActivity(this, 7701, tapIntent, piFlags)

            val verPart = if (versionLabel.isNotBlank()) " $versionLabel" else ""
            val title = "Đã tải xong bản cập nhật$verPart"
            val body = "Chạm để cài đặt ngay"

            @Suppress("DEPRECATION")
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, channelId)
            } else {
                Notification.Builder(this)
                    .setPriority(Notification.PRIORITY_HIGH)
                    .setDefaults(Notification.DEFAULT_ALL)
            }
            builder
                .setSmallIcon(applicationInfo.icon)
                .setContentTitle(title)
                .setContentText(body)
                .setAutoCancel(true)
                .setContentIntent(contentPi)
                .addAction(0, "Cài đặt ngay", contentPi)

            nm.notify(7701, builder.build())
        } catch (_: Exception) {}
    }

    private fun isPackageInstalled(pkgName: String): Boolean {
        return try {
            packageManager.getPackageInfo(pkgName, 0)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openFlutterAsset(assetPath: String) =
        assets.open("flutter_assets/$assetPath")

    private fun writeCacheFile(fileName: String, data: ByteArray): File {
        val fontsDir = File(cacheDir, "fonts")
        if (!fontsDir.exists()) fontsDir.mkdirs()
        val outFile = File(fontsDir, fileName)
        FileOutputStream(outFile).use { it.write(data) }
        return outFile
    }

    private fun saveBytesToDownloads(fileName: String, mimeType: String, data: ByteArray): String {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/ThaiSonLa_Fonts")
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Không tạo được tệp trong thư mục Download")
            resolver.openOutputStream(uri)?.use { out ->
                out.write(data)
            }
            "Download/ThaiSonLa_Fonts/$fileName"
        } else {
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                "ThaiSonLa_Fonts"
            )
            if (!dir.exists()) dir.mkdirs()
            val outFile = File(dir, fileName)
            FileOutputStream(outFile).use { it.write(data) }
            outFile.absolutePath
        }
    }

    private fun exportXiaomiMtz(openAfter: Boolean): String {
        val regBytes = openFlutterAsset("assets/fonts/TaiSonLaQD1428-Regular.ttf").use { it.readBytes() }
        val boldBytes = openFlutterAsset("assets/fonts/TaiSonLaQD1428-Bold.ttf").use { it.readBytes() }

        val descXml = buildString {
            appendLine("<?xml version='1.0' encoding='UTF-8'?>")
            appendLine("<MIUI-Theme>")
            appendLine("    <title>Chu Thai Son La chữ Thái Sơn La - DNT</title>")
            appendLine("    <designer>DNT</designer>")
            appendLine("    <author>DNT</author>")
            appendLine("    <version>1.0.19</version>")
            appendLine("    <uiVersion>14</uiVersion>")
            appendLine("    <description>Font Chu Thai Son La chữ Thái Sơn La + Tieng Viet co dau + So 0-9</description>")
            appendLine("</MIUI-Theme>")
        }.toByteArray(Charsets.UTF_8)

        val baos = ByteArrayOutputStream()
        ZipOutputStream(baos).use { zos ->
            fun addEntry(name: String, bytes: ByteArray) {
                zos.putNextEntry(ZipEntry(name))
                zos.write(bytes)
                zos.closeEntry()
            }
            addEntry("description.xml", descXml)
            addEntry("fonts/Roboto-Regular.ttf", regBytes)
            addEntry("fonts/Roboto-Bold.ttf", boldBytes)
            addEntry("fonts/Roboto-Medium.ttf", regBytes)
            addEntry("fonts/Roboto-Light.ttf", regBytes)
            addEntry("fonts/MiLanProVF.ttf", regBytes)
            addEntry("fonts/MiSansVF.ttf", regBytes)
        }
        val mtzBytes = baos.toByteArray()
        val fileName = "TaiSonLaQD1428_Xiaomi_HyperOS.mtz"
        val savedPath = saveBytesToDownloads(fileName, "application/octet-stream", mtzBytes)

        if (openAfter) {
            val cacheFile = writeCacheFile(fileName, mtzBytes)
            val uri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.fileprovider",
                cacheFile
            )
            if (isPackageInstalled("com.htetznaing.zfont2")) {
                try {
                    val zIntent = Intent(Intent.ACTION_SEND).apply {
                        type = "*/*"
                        setPackage("com.htetznaing.zfont2")
                        putExtra(Intent.EXTRA_STREAM, uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(zIntent)
                    return "Đã tạo $savedPath và mở bằng zFont 3"
                } catch (_: Exception) {}
            }
            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = "application/octet-stream"
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_SUBJECT, "Gói Font Chữ Thái Sơn La (.mtz)")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(shareIntent, "Mở gói font .mtz bằng Chủ đề / zFont 3"))
        }
        return "Đã tạo gói font .mtz tại $savedPath"
    }

    private fun exportMagiskModule(shareAfter: Boolean): String {
        val regBytes = openFlutterAsset("assets/fonts/TaiSonLaQD1428-Regular.ttf").use { it.readBytes() }
        val boldBytes = openFlutterAsset("assets/fonts/TaiSonLaQD1428-Bold.ttf").use { it.readBytes() }

        val moduleProp = buildString {
            appendLine("id=tai_sonla_qd1428_dnt")
            appendLine("name=Chu Thai Son La chữ Thái Sơn La - DNT")
            appendLine("version=v1.0.19")
            appendLine("versionCode = 111")
            appendLine("author=DNT")
            appendLine("description=Font Chu Thai Son La chữ Thái Sơn La + Tieng Viet + So 0-9 toan he thong")
        }.toByteArray(Charsets.UTF_8)

        val q = '"'
        val d = '$'
        val updateBinary = buildString {
            appendLine("#!/sbin/sh")
            appendLine("umask 022")
            appendLine("ui_print() { echo ${q}ui_print ${d}1${q}; echo ${q}ui_print${q}; }")
            appendLine("require_new_magisk() { ui_print ${q}Can Magisk 20.4+ hoac KernelSU${q}; exit 1; }")
            appendLine("OUTFD=${d}2")
            appendLine("ZIPFILE=${d}3")
            appendLine("mount /data 2>/dev/null")
            appendLine("[ -f /data/adb/magisk/util_functions.sh ] && . /data/adb/magisk/util_functions.sh || require_new_magisk")
            appendLine("install_module")
            appendLine("exit 0")
        }.toByteArray(Charsets.UTF_8)

        val updaterScript = "#MAGISK".toByteArray(Charsets.UTF_8)

        val baos = ByteArrayOutputStream()
        ZipOutputStream(baos).use { zos ->
            fun addEntry(name: String, bytes: ByteArray) {
                zos.putNextEntry(ZipEntry(name))
                zos.write(bytes)
                zos.closeEntry()
            }
            addEntry("module.prop", moduleProp)
            addEntry("META-INF/com/google/android/update-binary", updateBinary)
            addEntry("META-INF/com/google/android/updater-script", updaterScript)
            addEntry("system/fonts/Roboto-Regular.ttf", regBytes)
            addEntry("system/fonts/Roboto-Bold.ttf", boldBytes)
            addEntry("system/fonts/Roboto-Medium.ttf", regBytes)
        }
        val zipBytes = baos.toByteArray()
        val fileName = "TaiSonLaQD1428_Magisk_Module.zip"
        val savedPath = saveBytesToDownloads(fileName, "application/zip", zipBytes)

        if (shareAfter) {
            val cacheFile = writeCacheFile(fileName, zipBytes)
            val uri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.fileprovider",
                cacheFile
            )
            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = "application/zip"
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_SUBJECT, "Magisk Font Module — Chữ Thái Sơn La")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(shareIntent, "Mở / Chia sẻ Module Magisk (.zip)"))
        }
        return "Đã tạo Module Magisk tại $savedPath"
    }

    private fun openFontInZFontOrShare(assetPath: String, fileName: String): String {
        val inputBytes = openFlutterAsset(assetPath).use { it.readBytes() }
        val savedPath = saveBytesToDownloads(fileName, "font/ttf", inputBytes)
        val outFile = writeCacheFile(fileName, inputBytes)
        val uri = FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.fileprovider",
            outFile
        )
        if (isPackageInstalled("com.htetznaing.zfont2")) {
            try {
                val zIntent = Intent(Intent.ACTION_SEND).apply {
                    type = "font/ttf"
                    setPackage("com.htetznaing.zfont2")
                    putExtra(Intent.EXTRA_STREAM, uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                startActivity(zIntent)
                return "Đã lưu $savedPath và gửi sang zFont 3"
            } catch (_: Exception) {}
        }
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "font/ttf"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, "Font Chữ Thái Sơn La ($fileName)")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(shareIntent, "Chọn zFont 3 hoặc ứng dụng cài Font"))
        return "Đã lưu $savedPath — chọn zFont 3 để áp dụng"
    }

    private fun openSystemFontSettings() {
        val candidates = listOf(
            Intent().setClassName("com.android.thememanager", "com.android.thememanager.ThemeResourceTabActivity"),
            Intent("com.samsung.settings.FONT_STYLE"),
            Intent(Settings.ACTION_DISPLAY_SETTINGS)
        )
        for (intent in candidates) {
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return
            } catch (_: Exception) {}
        }
    }

    private fun shareImageBytes(imageBytes: ByteArray, fileName: String, caption: String) {
        val outFile = writeCacheFile(fileName, imageBytes)
        val uri = FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.fileprovider",
            outFile
        )
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "image/png"
            putExtra(Intent.EXTRA_STREAM, uri)
            if (caption.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, caption)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(shareIntent, "Gửi ảnh Chữ Thái Sơn La (PNG)"))
    }

    private fun copyImageToClipboard(imageBytes: ByteArray, fileName: String): String {
        val outFile = writeCacheFile(fileName, imageBytes)
        val uri = FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.fileprovider",
            outFile
        )
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val clip = ClipData.newUri(contentResolver, "Chữ Thái Sơn La", uri)
        clipboard.setPrimaryClip(clip)
        // Cấp quyền đọc tạm thời cho các app nhắn tin & bàn phím phổ biến để dán ảnh trực tiếp
        val targets = listOf(
            "com.zing.zalo",
            "com.facebook.orca",
            "com.facebook.katana",
            "org.telegram.messenger",
            "com.whatsapp",
            "com.google.android.inputmethod.latin",
            "com.baidu.input_mi",
            "com.sohu.inputmethod.sogou.xiaomi",
            "com.iflytek.inputmethod.miui",
            "com.miui.clipboard"
        )
        for (pkg in targets) {
            try {
                grantUriPermission(pkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (_: Exception) {}
        }
        return "Đã sao chép ảnh chữ Thái — dán trực tiếp vào Zalo/Messenger!"
    }

    private fun saveImageToGallery(imageBytes: ByteArray, fileName: String): String {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/ChuThaiSonLa")
            }
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Không tạo được ảnh trong Thư viện")
            resolver.openOutputStream(uri)?.use { out -> out.write(imageBytes) }
            "Đã lưu ảnh vào Pictures/ChuThaiSonLa/$fileName"
        } else {
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
                "ChuThaiSonLa"
            )
            if (!dir.exists()) dir.mkdirs()
            val outFile = File(dir, fileName)
            FileOutputStream(outFile).use { it.write(imageBytes) }
            "Đã lưu ảnh vào ${outFile.absolutePath}"
        }
    }

    private fun saveFontToDownloads(assetPath: String, fileName: String): String {
        val inputBytes = openFlutterAsset(assetPath).use { it.readBytes() }
        val savedPath = saveBytesToDownloads(fileName, "font/ttf", inputBytes)
        return "Đã lưu font vào $savedPath"
    }

    private fun shareFontFile(assetPath: String, fileName: String) {
        val inputBytes = openFlutterAsset(assetPath).use { it.readBytes() }
        val outFile = writeCacheFile(fileName, inputBytes)
        val uri = FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.fileprovider",
            outFile
        )
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "font/ttf"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, "Font Chữ Thái Sơn La ($fileName)")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(shareIntent, "Chia sẻ / Mở Font Chữ Thái Sơn La"))
    }

    private fun shareTextDocument(content: String, fileName: String) {
        val outFile = writeCacheFile(fileName, content.toByteArray(Charsets.UTF_8))
        val uri = FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.fileprovider",
            outFile
        )
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_TEXT, content)
            putExtra(Intent.EXTRA_SUBJECT, "Văn bản song ngữ Chữ Thái Sơn La")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(shareIntent, "Chia sẻ văn bản song ngữ (.txt)"))
    }

    private fun xmlEscape(s: String): String {
        return s.replace("&", "&amp;")
            .replace("<", "&lt;")
            .replace(">", "&gt;")
            .replace("\"", "&quot;")
            .replace("'", "&apos;")
    }

    private fun buildDocxParagraph(text: String, fontName: String = "Times New Roman", sizeHalfPt: Int = 26, bold: Boolean = false): String {
        val bTag = if (bold) "<w:b/>" else ""
        val escaped = xmlEscape(text)
        return "<w:p><w:r><w:rPr><w:rFonts w:ascii=\"$fontName\" w:hAnsi=\"$fontName\" w:cs=\"$fontName\"/>$bTag<w:sz w:val=\"$sizeHalfPt\"/><w:szCs w:val=\"$sizeHalfPt\"/></w:rPr><w:t xml:space=\"preserve\">$escaped</w:t></w:r></w:p>"
    }

    private fun shareDocxDocument(
        title: String,
        taiScript: String,
        transliteration: String,
        vietnamese: String,
        fileName: String
    ) {
        val body = StringBuilder()
        body.append(buildDocxParagraph(title, "Times New Roman", 32, true))
        if (taiScript.isNotBlank()) {
            body.append(buildDocxParagraph("1. Chữ Thái Sơn La", "Times New Roman", 26, true))
            for (line in taiScript.split("\n")) {
                body.append(buildDocxParagraph(line, "TaiSonLaQD1428", 36, false))
            }
        }
        if (transliteration.isNotBlank()) {
            body.append(buildDocxParagraph("2. Phiên âm cách đọc tiếng Việt", "Times New Roman", 26, true))
            for (line in transliteration.split("\n")) {
                body.append(buildDocxParagraph(line, "Times New Roman", 26, false))
            }
        }
        if (vietnamese.isNotBlank()) {
            body.append(buildDocxParagraph("3. Dịch tiếng Việt (Sơn La)", "Times New Roman", 26, true))
            for (line in vietnamese.split("\n")) {
                body.append(buildDocxParagraph(line, "Times New Roman", 26, false))
            }
        }
        val docXml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
            "<w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\">" +
            "<w:body>${body}<w:sectPr/></w:body></w:document>"
        val contentTypesXml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
            "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">" +
            "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" +
            "<Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
            "<Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/>" +
            "</Types>"
        val relsXml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
            "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
            "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/>" +
            "</Relationships>"

        val baos = java.io.ByteArrayOutputStream()
        ZipOutputStream(baos).use { zos ->
            zos.putNextEntry(ZipEntry("[Content_Types].xml"))
            zos.write(contentTypesXml.toByteArray(Charsets.UTF_8))
            zos.closeEntry()
            zos.putNextEntry(ZipEntry("_rels/.rels"))
            zos.write(relsXml.toByteArray(Charsets.UTF_8))
            zos.closeEntry()
            zos.putNextEntry(ZipEntry("word/document.xml"))
            zos.write(docXml.toByteArray(Charsets.UTF_8))
            zos.closeEntry()
        }
        val docxBytes = baos.toByteArray()
        val safeName = if (fileName.endsWith(".docx", true)) fileName else "$fileName.docx"
        val outFile = writeCacheFile(safeName, docxBytes)
        val uri = FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.fileprovider",
            outFile
        )
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, title)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(shareIntent, "Xuất & Chia sẻ tệp Word (.docx)"))
    }

    private fun startVoiceRecognition(locale: String, result: MethodChannel.Result) {
        runOnUiThread {
            pendingVoiceResult?.let {
                try { it.success(mapOf("status" to "cancelled", "message" to "Đã hủy phiên nghe trước")) } catch (_: Exception) {}
            }
            pendingVoiceResult = result
            pendingVoiceLocale = locale

            if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.RECORD_AUDIO), reqRecordAudio)
                return@runOnUiThread
            }
            beginSpeechListening(locale)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == reqRecordAudio) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                beginSpeechListening(pendingVoiceLocale)
            } else {
                finishVoiceResult(mapOf("status" to "error", "message" to "Cần cấp quyền Micro để dùng Thoại 2 chiều"))
            }
        } else if (requestCode == reqRecordAudioFallback) {
            val pending = pendingStartRecordResult
            pendingStartRecordResult = null
            if (pending != null) {
                if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                    actuallyStartAudioRecording(pending)
                } else {
                    pending.success(mapOf("ok" to false, "message" to "Cần cấp quyền Micro để ghi âm giọng nói"))
                }
            }
        }
    }

    private fun launchVoiceIntentFallback(locale: String): Boolean {
        return try {
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, locale)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
                putExtra(RecognizerIntent.EXTRA_PROMPT, "Hãy nói rõ ràng...")
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, reqVoiceFallback)
            true
        } catch (_: Exception) {
            false
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == reqVoiceFallback) {
            if (resultCode == Activity.RESULT_OK && data != null) {
                val matches = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS) ?: arrayListOf()
                if (matches.isNotEmpty()) {
                    finishVoiceResult(mapOf("status" to "ok", "text" to matches[0], "candidates" to matches))
                    return
                }
            }
            finishVoiceResult(mapOf("status" to "cancelled", "message" to "Đã dừng nghe"))
        } else if (requestCode == reqImportOnnxModel) {
            val pending = pendingImportOnnxResult
            pendingImportOnnxResult = null
            if (pending == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                pending.success(mapOf("ok" to false, "message" to "Đã hủy chọn model"))
                return
            }
            Thread {
                val res = handleImportOnnxUri(uri)
                runOnUiThread { pending.success(res) }
            }.start()
        } else if (requestCode == reqImportOcrSamples) {
            val pending = pendingImportOcrSamplesResult
            pendingImportOcrSamplesResult = null
            if (pending == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                pending.success(mapOf("ok" to false, "cancelled" to true, "message" to "Đã hủy chọn file mẫu"))
                return
            }
            Thread {
                val res = handleImportOcrSamplesUri(uri)
                runOnUiThread { pending.success(res) }
            }.start()
        } else if (requestCode == reqLiveCameraOcr) {
            val pending = pendingLiveCameraResult
            pendingLiveCameraResult = null
            if (pending == null) return
            val path = data?.getStringExtra("imagePath")
            if (resultCode == Activity.RESULT_OK && !path.isNullOrEmpty()) {
                pending.success(mapOf("ok" to true, "path" to path))
            } else {
                pending.success(mapOf("ok" to false))
            }
        } else if (requestCode == reqPickAudioFile) {
            val pending = pendingPickAudioResult
            pendingPickAudioResult = null
            if (pending == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                pending.success(mapOf("ok" to false, "cancelled" to true))
                return
            }
            Thread {
                val res = readPickedAudioUri(uri)
                runOnUiThread { pending.success(res) }
            }.start()
        }
    }

    private fun getOcrTrainingSampleCount(): Int {
        val dir = File(filesDir, "ocr_training_samples")
        if (!dir.exists()) return 0
        return dir.listFiles()?.count { it.isDirectory && File(it, "image.png").exists() && File(it, "label.txt").exists() } ?: 0
    }

    private fun saveOcrTrainingSample(imageBytes: ByteArray, label: String): Int {
        val root = File(filesDir, "ocr_training_samples")
        if (!root.exists()) root.mkdirs()
        val sampleDir = File(root, "sample_${System.currentTimeMillis()}")
        sampleDir.mkdirs()
        File(sampleDir, "image.png").writeBytes(imageBytes)
        File(sampleDir, "label.txt").writeText(label, Charsets.UTF_8)
        return getOcrTrainingSampleCount()
    }

    private fun saveLineCropTrainingSample(
        imageBytes: ByteArray,
        x0: Double,
        y0: Double,
        x1: Double,
        y1: Double,
        label: String
    ): Int {
        val bmp = android.graphics.BitmapFactory.decodeByteArray(imageBytes, 0, imageBytes.size)
            ?: return saveOcrTrainingSample(imageBytes, label)
        try {
            val w = bmp.width
            val h = bmp.height
            val padX = (w * 0.008).toInt().coerceIn(3, 10)
            val padY = (h * 0.003).toInt().coerceIn(2, 5)
            val left = ((x0 * w).toInt() - padX).coerceIn(0, (w - 2).coerceAtLeast(0))
            val top = ((y0 * h).toInt() - padY).coerceIn(0, (h - 2).coerceAtLeast(0))
            val right = ((x1 * w).toInt() + padX).coerceIn(left + 1, w)
            val bottom = ((y1 * h).toInt() + padY).coerceIn(top + 1, h)
            val cropW = (right - left).coerceAtLeast(1)
            val cropH = (bottom - top).coerceAtLeast(1)
            val cropped = android.graphics.Bitmap.createBitmap(bmp, left, top, cropW, cropH)
            val baos = java.io.ByteArrayOutputStream()
            cropped.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, baos)
            cropped.recycle()
            val root = File(filesDir, "ocr_training_samples")
            if (!root.exists()) root.mkdirs()
            val sampleDir = File(root, "line_${System.currentTimeMillis()}")
            sampleDir.mkdirs()
            File(sampleDir, "image.png").writeBytes(baos.toByteArray())
            File(sampleDir, "label.txt").writeText(label, Charsets.UTF_8)
            return getOcrTrainingSampleCount()
        } finally {
            bmp.recycle()
        }
    }

    private fun exportOcrTrainingSamplesZip(): Map<String, Any> {
        val root = File(filesDir, "ocr_training_samples")
        val dirs = root.listFiles()?.filter { it.isDirectory && File(it, "image.png").exists() && File(it, "label.txt").exists() } ?: emptyList()
        if (dirs.isEmpty()) throw IllegalStateException("Chưa có mẫu luyện nào được lưu")
        val cacheDir = File(cacheDir, "fonts")
        if (!cacheDir.exists()) cacheDir.mkdirs()
        val zipFile = File(cacheDir, "TaiSonLa_OCR_Samples.zip")
        ZipOutputStream(FileOutputStream(zipFile)).use { zos ->
            for (d in dirs) {
                for (name in listOf("image.png", "label.txt")) {
                    val f = File(d, name)
                    zos.putNextEntry(ZipEntry("${d.name}/$name"))
                    zos.write(f.readBytes())
                    zos.closeEntry()
                }
            }
        }
        val dlPath = saveBytesToDownloads("TaiSonLa_OCR_Samples.zip", "application/zip", zipFile.readBytes())
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", zipFile)
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "application/zip"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, "TaiSonLa_OCR_Samples.zip")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        runOnUiThread {
            startActivity(Intent.createChooser(shareIntent, "Gửi bộ mẫu luyện OCR lên Drive / Colab"))
        }
        return mapOf("count" to dirs.size, "path" to dlPath)
    }

    private fun listOcrTrainingSamples(): List<Map<String, Any>> {
        val root = File(filesDir, "ocr_training_samples")
        if (!root.exists()) return emptyList()
        val dirs = root.listFiles()
            ?.filter { it.isDirectory && File(it, "image.png").exists() && File(it, "label.txt").exists() }
            ?.sortedByDescending { it.lastModified() }
            ?: return emptyList()
        return dirs.map { d ->
            val img = File(d, "image.png")
            val lbl = try { File(d, "label.txt").readText(Charsets.UTF_8).trim() } catch (_: Exception) { "" }
            mapOf(
                "id" to d.name,
                "label" to lbl,
                "imagePath" to img.absolutePath,
                "createdAt" to d.lastModified()
            )
        }
    }

    private fun deleteOcrTrainingSample(id: String): Int {
        if (id.isBlank() || id.contains("/") || id.contains(92.toChar()) || id.contains("..")) {
            return getOcrTrainingSampleCount()
        }
        val target = File(File(filesDir, "ocr_training_samples"), id)
        if (target.exists() && target.isDirectory) {
            target.deleteRecursively()
        }
        return getOcrTrainingSampleCount()
    }

    private fun clearOcrTrainingSamples(): Int {
        val root = File(filesDir, "ocr_training_samples")
        if (root.exists()) {
            root.listFiles()?.forEach { it.deleteRecursively() }
        }
        return getOcrTrainingSampleCount()
    }

    private fun sha256Hex(bytes: ByteArray): String {
        val digest = java.security.MessageDigest.getInstance("SHA-256").digest(bytes)
        val sb = StringBuilder(digest.size * 2)
        for (b in digest) {
            val v = b.toInt() and 0xFF
            sb.append("0123456789abcdef"[v ushr 4])
            sb.append("0123456789abcdef"[v and 0x0F])
        }
        return sb.toString()
    }

    private fun deduplicateOcrTrainingSamples(): Map<String, Any> {
        val root = File(filesDir, "ocr_training_samples")
        if (!root.exists()) return mapOf("ok" to true, "removed" to 0, "count" to 0)
        val dirs = root.listFiles()
            ?.filter { it.isDirectory && File(it, "image.png").exists() && File(it, "label.txt").exists() }
            ?.sortedByDescending { it.lastModified() }
            ?: return mapOf("ok" to true, "removed" to 0, "count" to 0)
        val seenHashes = HashSet<String>()
        var removed = 0
        for (d in dirs) {
            val imgBytes = try { File(d, "image.png").readBytes() } catch (_: Exception) { continue }
            val h = sha256Hex(imgBytes)
            if (!seenHashes.add(h)) {
                d.deleteRecursively()
                removed++
            }
        }
        val total = getOcrTrainingSampleCount()
        return mapOf("ok" to true, "removed" to removed, "count" to total)
    }

    private fun handleImportOcrSamplesUri(uri: Uri): Map<String, Any> {
        return try {
            val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                ?: return mapOf("ok" to false, "message" to "Không đọc được dữ liệu file")
            if (bytes.size < 4 || bytes[0] != 0x50.toByte() || bytes[1] != 0x4B.toByte()) {
                return mapOf("ok" to false, "message" to "File không phải định dạng .zip hợp lệ")
            }
            val imagesByKey = HashMap<String, ByteArray>()
            val labelsByKey = HashMap<String, String>()
            ZipInputStream(bytes.inputStream()).use { zis ->
                var entry = zis.nextEntry
                while (entry != null) {
                    if (!entry.isDirectory) {
                        val norm = entry.name.replace(92.toChar(), '/').trim('/')
                        val slash = norm.lastIndexOf('/')
                        val folderKey = if (slash > 0) norm.substring(0, slash) else "root"
                        val fileName = if (slash >= 0) norm.substring(slash + 1).lowercase() else norm.lowercase()
                        if (fileName == "image.png" || fileName.endsWith(".png") || fileName.endsWith(".jpg") || fileName.endsWith(".jpeg")) {
                            imagesByKey[folderKey] = zis.readBytes()
                        } else if (fileName == "label.txt" || fileName.endsWith(".txt")) {
                            labelsByKey[folderKey] = zis.readBytes().toString(Charsets.UTF_8).trim()
                        }
                    }
                    zis.closeEntry()
                    entry = zis.nextEntry
                }
            }
            val root = File(filesDir, "ocr_training_samples")
            if (!root.exists()) root.mkdirs()

            // Lập chỉ mục SHA-256 các mẫu đang có sẵn để tự động lọc trùng & cập nhật nhãn mới
            val existingByHash = HashMap<String, Pair<File, String>>()
            root.listFiles()?.forEach { d ->
                if (d.isDirectory) {
                    val imgF = File(d, "image.png")
                    val lblF = File(d, "label.txt")
                    if (imgF.exists() && lblF.exists()) {
                        try {
                            val h = sha256Hex(imgF.readBytes())
                            val l = lblF.readText(Charsets.UTF_8).trim()
                            existingByHash[h] = Pair(d, l)
                        } catch (_: Exception) {}
                    }
                }
            }

            val now = System.currentTimeMillis()
            var validPairs = 0
            var imported = 0
            var updatedLabels = 0
            var skippedDup = 0
            for ((k, imgBytes) in imagesByKey) {
                val lbl = labelsByKey[k] ?: continue
                if (imgBytes.isEmpty() || lbl.isBlank()) continue
                validPairs++
                val h = sha256Hex(imgBytes)
                val existing = existingByHash[h]
                if (existing != null) {
                    if (existing.second == lbl) {
                        skippedDup++
                    } else {
                        File(existing.first, "label.txt").writeText(lbl, Charsets.UTF_8)
                        existingByHash[h] = Pair(existing.first, lbl)
                        updatedLabels++
                    }
                } else {
                    imported++
                    val sampleDir = File(root, "imp_${now}_$imported")
                    sampleDir.mkdirs()
                    File(sampleDir, "image.png").writeBytes(imgBytes)
                    File(sampleDir, "label.txt").writeText(lbl, Charsets.UTF_8)
                    existingByHash[h] = Pair(sampleDir, lbl)
                }
            }
            val total = getOcrTrainingSampleCount()
            if (validPairs == 0) {
                mapOf("ok" to false, "imported" to 0, "skipped" to 0, "updated" to 0, "count" to total, "message" to "Không tìm thấy cặp mẫu (image.png + label.txt) trong file .zip")
            } else {
                val parts = ArrayList<String>()
                if (imported > 0) parts.add("thêm $imported mẫu mới")
                if (updatedLabels > 0) parts.add("cập nhật $updatedLabels nhãn mới")
                if (skippedDup > 0) parts.add("bỏ qua $skippedDup mẫu trùng")
                val summary = if (parts.isEmpty()) "Không có thay đổi" else "Đã " + parts.joinToString(", ")
                mapOf(
                    "ok" to true,
                    "imported" to imported,
                    "updated" to updatedLabels,
                    "skipped" to skippedDup,
                    "count" to total,
                    "message" to "$summary (tổng $total mẫu)!"
                )
            }
        } catch (e: Exception) {
            mapOf("ok" to false, "message" to "Lỗi nhập mẫu: ${e.message}")
        }
    }

    private fun handleImportOnnxUri(uri: Uri): Map<String, Any> {
        return try {
            val modelDir = File(filesDir, "ocr_models")
            if (!modelDir.exists()) modelDir.mkdirs()
            val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                ?: return mapOf("ok" to false, "message" to "Không đọc được dữ liệu file")
            var gotOnnx = false
            var gotVocab = false
            if (bytes.size >= 4 && bytes[0] == 0x50.toByte() && bytes[1] == 0x4B.toByte()) {
                ZipInputStream(bytes.inputStream()).use { zis ->
                    var entry = zis.nextEntry
                    while (entry != null) {
                        val name = File(entry.name).name.lowercase()
                        if (!entry.isDirectory) {
                            if (name.endsWith(".onnx")) {
                                File(modelDir, "tai_ocr_ctc.onnx").writeBytes(zis.readBytes())
                                gotOnnx = true
                            } else if (name.endsWith("vocab.json") || name == "tai_ocr_vocab.json") {
                                File(modelDir, "tai_ocr_vocab.json").writeBytes(zis.readBytes())
                                gotVocab = true
                            }
                        }
                        zis.closeEntry()
                        entry = zis.nextEntry
                    }
                }
            } else {
                File(modelDir, "tai_ocr_ctc.onnx").writeBytes(bytes)
                gotOnnx = true
                gotVocab = File(modelDir, "tai_ocr_vocab.json").exists()
            }
            if (!gotOnnx) {
                return mapOf("ok" to false, "message" to "File không chứa model .onnx hợp lệ")
            }
            OfflineTaiOcrEngine.resetOnnxSession()
            val ready = OfflineTaiOcrEngine.getOnnxSource(assets, filesDir) != "none"
            mapOf(
                "ok" to ready,
                "message" to if (ready) "Đã nạp thành công model AI ONNX CTC!" else if (!gotVocab) "Thiếu tai_ocr_vocab.json trong file .zip" else "Không khởi tạo được ONNX"
            )
        } catch (e: Exception) {
            mapOf("ok" to false, "message" to "Lỗi nạp model: ${e.message}")
        }
    }

    private fun beginSpeechListening(locale: String) {
        lastPartialVoiceText = ""
        try {
            if (!SpeechRecognizer.isRecognitionAvailable(this)) {
                if (!launchVoiceIntentFallback(locale)) {
                    finishVoiceResult(mapOf("status" to "no_speech_service", "message" to "Máy chưa có Dịch vụ giọng nói Google"))
                }
                return
            }
            speechRecognizer?.destroy()
            val sr = SpeechRecognizer.createSpeechRecognizer(this)
            speechRecognizer = sr
            sr.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onEvent(eventType: Int, params: Bundle?) {}
                override fun onPartialResults(partialResults: Bundle?) {
                    val partial = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    val first = partial?.firstOrNull()?.trim() ?: ""
                    if (first.isNotEmpty()) {
                        lastPartialVoiceText = first
                    }
                }
                override fun onError(error: Int) {
                    if (lastPartialVoiceText.isNotEmpty() &&
                        (error == SpeechRecognizer.ERROR_NO_MATCH || error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT)
                    ) {
                        val captured = lastPartialVoiceText
                        lastPartialVoiceText = ""
                        finishVoiceResult(mapOf("status" to "ok", "text" to captured, "candidates" to listOf(captured)))
                        return
                    }
                    if (error == SpeechRecognizer.ERROR_CLIENT ||
                        error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY ||
                        error == SpeechRecognizer.ERROR_SERVER ||
                        error == SpeechRecognizer.ERROR_NETWORK ||
                        error == SpeechRecognizer.ERROR_NETWORK_TIMEOUT ||
                        error == 12 || error == 13
                    ) {
                        if (launchVoiceIntentFallback(locale)) return
                    }
                    val msg = when (error) {
                        SpeechRecognizer.ERROR_NO_MATCH -> "Không nghe rõ giọng nói, hãy nói chậm và gần micro hơn"
                        SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "Hết thời gian chờ giọng nói"
                        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "Lỗi mạng khi nhận diện giọng nói (hoặc hãy tải gói Tiếng Việt ngoại tuyến trong Cài đặt Google)"
                        SpeechRecognizer.ERROR_AUDIO -> "Lỗi thu âm từ micro"
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Chưa cấp quyền Micro"
                        else -> "Không nhận diện được giọng nói (mã $error)"
                    }
                    finishVoiceResult(mapOf("status" to "error", "message" to msg))
                }
                override fun onResults(results: Bundle?) {
                    val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION) ?: arrayListOf()
                    if (matches.isEmpty()) {
                        if (lastPartialVoiceText.isNotEmpty()) {
                            val captured = lastPartialVoiceText
                            lastPartialVoiceText = ""
                            finishVoiceResult(mapOf("status" to "ok", "text" to captured, "candidates" to listOf(captured)))
                        } else {
                            finishVoiceResult(mapOf("status" to "error", "message" to "Không nghe rõ nội dung"))
                        }
                    } else {
                        lastPartialVoiceText = ""
                        finishVoiceResult(mapOf("status" to "ok", "text" to matches[0], "candidates" to matches))
                    }
                }
            })
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, locale)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 1500L)
            }
            sr.startListening(intent)
        } catch (e: Exception) {
            if (!launchVoiceIntentFallback(locale)) {
                finishVoiceResult(mapOf("status" to "error", "message" to (e.message ?: "Lỗi khởi động nhận diện giọng nói")))
            }
        }
    }

    private fun stopVoiceRecognition() {
        runOnUiThread {
            try {
                speechRecognizer?.stopListening()
                speechRecognizer?.cancel()
            } catch (_: Exception) {}
            if (lastPartialVoiceText.isNotEmpty()) {
                val captured = lastPartialVoiceText
                lastPartialVoiceText = ""
                finishVoiceResult(mapOf("status" to "ok", "text" to captured, "candidates" to listOf(captured)))
            } else {
                finishVoiceResult(mapOf("status" to "cancelled", "message" to "Đã dừng nghe"))
            }
        }
    }

    private fun guessAudioMime(name: String, rawMime: String?): String {
        val lower = name.lowercase()
        return when {
            lower.endsWith(".mp3") -> "audio/mpeg"
            lower.endsWith(".m4a") || lower.endsWith(".mp4") -> "audio/mp4"
            lower.endsWith(".wav") -> "audio/wav"
            lower.endsWith(".ogg") || lower.endsWith(".opus") -> "audio/ogg"
            lower.endsWith(".aac") -> "audio/aac"
            lower.endsWith(".flac") -> "audio/flac"
            lower.endsWith(".amr") -> "audio/amr"
            lower.endsWith(".3gp") || lower.endsWith(".3gpp") -> "audio/3gpp"
            lower.endsWith(".webm") -> "audio/webm"
            !rawMime.isNullOrBlank() && rawMime.startsWith("audio/") -> rawMime
            else -> "audio/mp4"
        }
    }

    private fun readPickedAudioUri(uri: android.net.Uri): Map<String, Any> {
        return try {
            var displayName = "audio_input.m4a"
            contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val n = cursor.getString(idx)
                        if (!n.isNullOrBlank()) displayName = n
                    }
                }
            }
            val rawMime = contentResolver.getType(uri)
            val mime = guessAudioMime(displayName, rawMime)
            val maxBytes = 18 * 1024 * 1024
            val baos = java.io.ByteArrayOutputStream()
            contentResolver.openInputStream(uri)?.use { ins ->
                val buf = ByteArray(16384)
                var total = 0
                while (true) {
                    val r = ins.read(buf)
                    if (r <= 0) break
                    total += r
                    if (total > maxBytes) {
                        return mapOf("ok" to false, "message" to "Tệp âm thanh vượt quá 18 MB, vui lòng chọn tệp ngắn hơn")
                    }
                    baos.write(buf, 0, r)
                }
            } ?: return mapOf("ok" to false, "message" to "Không đọc được tệp âm thanh")
            val bytes = baos.toByteArray()
            if (bytes.isEmpty()) {
                return mapOf("ok" to false, "message" to "Tệp âm thanh trống")
            }
            mapOf(
                "ok" to true,
                "name" to displayName,
                "mime" to mime,
                "bytes" to bytes
            )
        } catch (e: Exception) {
            mapOf("ok" to false, "message" to (e.message ?: "Lỗi đọc tệp âm thanh"))
        }
    }

    private fun startAudioRecording(result: MethodChannel.Result) {
        runOnUiThread {
            if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                pendingStartRecordResult = result
                ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.RECORD_AUDIO), reqRecordAudioFallback)
                return@runOnUiThread
            }
            actuallyStartAudioRecording(result)
        }
    }

    private fun actuallyStartAudioRecording(result: MethodChannel.Result) {
        try {
            try {
                audioRecorder?.stop()
            } catch (_: Exception) {}
            try {
                audioRecorder?.release()
            } catch (_: Exception) {}
            audioRecorder = null

            val outFile = File(cacheDir, "voice_rec_${System.currentTimeMillis()}.m4a")
            recordingFilePath = outFile.absolutePath
            @Suppress("DEPRECATION")
            val rec = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) MediaRecorder(this) else MediaRecorder()
            rec.setAudioSource(MediaRecorder.AudioSource.MIC)
            rec.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            rec.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            rec.setAudioSamplingRate(16000)
            rec.setAudioEncodingBitRate(64000)
            rec.setOutputFile(outFile.absolutePath)
            rec.prepare()
            rec.start()
            audioRecorder = rec
            result.success(mapOf("ok" to true))
        } catch (e: Exception) {
            audioRecorder = null
            recordingFilePath = null
            result.success(mapOf("ok" to false, "message" to (e.message ?: "Không khởi động được ghi âm micro")))
        }
    }

    private fun stopAudioRecording(result: MethodChannel.Result) {
        runOnUiThread {
            val rec = audioRecorder
            val path = recordingFilePath
            audioRecorder = null
            recordingFilePath = null
            if (rec == null || path == null) {
                result.success(mapOf("ok" to false, "message" to "Không có phiên ghi âm nào đang chạy"))
                return@runOnUiThread
            }
            try {
                rec.stop()
            } catch (_: Exception) {}
            try {
                rec.release()
            } catch (_: Exception) {}
            val f = File(path)
            if (!f.exists() || f.length() < 512L) {
                result.success(mapOf("ok" to false, "message" to "Đoạn ghi âm quá ngắn, vui lòng nói rõ hơn"))
                return@runOnUiThread
            }
            Thread {
                try {
                    val bytes = f.readBytes()
                    try { f.delete() } catch (_: Exception) {}
                    runOnUiThread {
                        result.success(mapOf("ok" to true, "name" to "ghi_am_micro.m4a", "mime" to "audio/mp4", "bytes" to bytes))
                    }
                } catch (e: Exception) {
                    runOnUiThread {
                        result.success(mapOf("ok" to false, "message" to (e.message ?: "Lỗi đọc tệp ghi âm")))
                    }
                }
            }.start()
        }
    }

    private fun finishVoiceResult(payload: Map<String, Any>) {
        val res = pendingVoiceResult ?: return
        pendingVoiceResult = null
        try {
            res.success(payload)
        } catch (_: Exception) {}
    }

    private fun exportHyperOsBackupPackage(): Map<String, Any> {
        val regularBytes = openFlutterAsset("assets/fonts/TaiSonLaQD1428-Regular.ttf").use { it.readBytes() }
        val boldBytes = openFlutterAsset("assets/fonts/TaiSonLaQD1428-Bold.ttf").use { it.readBytes() }

        // 1. Tạo gói .bak tráo font cho ứng dụng Chủ đề (com.android.thememanager) theo chuẩn MIUI / HyperOS Backup
        val bakBaos = ByteArrayOutputStream()
        ZipOutputStream(bakBaos).use { zos ->
            val descXml = buildString {
                appendLine("<?xml version='1.0' encoding='utf-8'?>")
                appendLine("<MIUI-Theme>")
                appendLine("    <title>Chữ Thái Sơn La - DNT</title>")
                appendLine("    <designer>DNT Sơn La</designer>")
                appendLine("    <author>DNT Sơn La</author>")
                appendLine("    <version>1.0.26</version>")
                appendLine("    <uiVersion>15</uiVersion>")
                appendLine("    <description>Bộ chữ Thái cổ truyền Sơn La kèm đầy đủ tiếng Việt có dấu</description>")
                appendLine("</MIUI-Theme>")
            }.toByteArray(Charsets.UTF_8)
            zos.putNextEntry(ZipEntry("description.xml"))
            zos.write(descXml)
            zos.closeEntry()

            val fontTargets = listOf(
                "fonts/Roboto-Regular.ttf" to regularBytes,
                "fonts/MiLanProVF.ttf" to regularBytes,
                "fonts/MiSans-Regular.ttf" to regularBytes,
                "fonts/MiSansVF.ttf" to regularBytes,
                "fonts/NotoSansTaiViet-Regular.ttf" to regularBytes,
                "fonts/TaiSonLaQD1428-Regular.ttf" to regularBytes,
                "fonts/Roboto-Bold.ttf" to boldBytes,
                "fonts/MiSans-Bold.ttf" to boldBytes,
            )
            for ((entryName, bytes) in fontTargets) {
                zos.putNextEntry(ZipEntry(entryName))
                zos.write(bytes)
                zos.closeEntry()
            }
        }
        val bakBytes = bakBaos.toByteArray()

        val descriptXml = buildString {
            appendLine("<?xml version='1.0' encoding='utf-8'?>")
            appendLine("<MIUI_backup>")
            appendLine("    <version>2</version>")
            appendLine("    <device>${Build.MODEL}</device>")
            appendLine("    <app>")
            appendLine("        <packageName>com.android.thememanager</packageName>")
            appendLine("        <name>Chủ đề</name>")
            appendLine("        <file>ChuThaiSonLa_Themes(com.android.thememanager).bak</file>")
            appendLine("    </app>")
            appendLine("</MIUI_backup>")
        }.toByteArray(Charsets.UTF_8)

        // 2. Luôn lưu bản sao vào Download/ThaiSonLa_Fonts/ChuThaiSonLa_Font
        saveBytesToDownloads("ChuThaiSonLa_Themes(com.android.thememanager).bak", "application/octet-stream", bakBytes)
        val savedDownload = saveBytesToDownloads("descript.xml", "application/xml", descriptXml)

        // 3. Thử ghi trực tiếp vào Bộ nhớ trong/MIUI/backup/AllBackup/ChuThaiSonLa_Font (hoạt động ngay khi máy cho phép)
        var inAllBackup = false
        var finalPath = savedDownload
        try {
            val extRoot = Environment.getExternalStorageDirectory()
            val backupDir = File(extRoot, "MIUI/backup/AllBackup/ChuThaiSonLa_Font")
            if (backupDir.exists() || backupDir.mkdirs()) {
                FileOutputStream(File(backupDir, "descript.xml")).use { it.write(descriptXml) }
                FileOutputStream(File(backupDir, "ChuThaiSonLa_Themes(com.android.thememanager).bak")).use { it.write(bakBytes) }
                inAllBackup = true
                finalPath = backupDir.absolutePath
            }
        } catch (_: Exception) {}

        return mapOf(
            "inAllBackup" to inAllBackup,
            "savedPath" to finalPath,
            "sizeBytes" to bakBytes.size,
        )
    }

    private fun openMiuiBackupSettings() {
        val candidates = listOf(
            Intent().setClassName("com.miui.backup", "com.miui.backup.BackupActivity"),
            Intent("miui.intent.action.BACKUP_PROXY"),
            Intent().setClassName("com.miui.backup", "com.miui.backup.ui.BackupActivity"),
            packageManager.getLaunchIntentForPackage("com.miui.backup"),
            Intent(Settings.ACTION_DEVICE_INFO_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        for (intent in candidates) {
            if (intent == null) continue
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return
            } catch (_: Exception) {}
        }
    }

    private fun openThemesApp() {
        val candidates = listOf(
            packageManager.getLaunchIntentForPackage("com.android.thememanager"),
            Intent(Settings.ACTION_DISPLAY_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        for (intent in candidates) {
            if (intent == null) continue
            try {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return
            } catch (_: Exception) {}
        }
    }

    private fun hasAllFilesPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else true
    }

    private fun openAllFilesPermissionSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val i = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION).apply {
                    data = Uri.parse("package:$packageName")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(i)
                return
            } catch (_: Exception) {}
            try {
                startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return
            } catch (_: Exception) {}
        }
        try {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            })
        } catch (_: Exception) {}
    }

    private fun isFontAutoServiceEnabled(): Boolean {
        return try {
            val enabled = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: ""
            val expected1 = "$packageName/$packageName.TaiFontAutoInstallerService"
            val expected2 = "$packageName/.TaiFontAutoInstallerService"
            enabled.split(':').any { it.equals(expected1, ignoreCase = true) || it.equals(expected2, ignoreCase = true) }
        } catch (_: Exception) {
            false
        }
    }

    private fun openAccessibilitySettings() {
        try {
            startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Exception) {
            try { startActivity(Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } catch (_: Exception) {}
        }
    }

    override fun onDestroy() {
        try {
            speechRecognizer?.destroy()
            speechRecognizer = null
        } catch (_: Exception) {}
        super.onDestroy()
    }
}
