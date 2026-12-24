#!/usr/bin/env python3
"""
Tự động cấu hình Android, Bàn phím hệ thống (IME) Chữ Thái Sơn La - DNT,
FileProvider xuất Font (.ttf), ký APK cố định (thai_sonla_dnt_upload_key.jks),
Adaptive Icon và vá tương thích AGP 9+ sau khi chạy `flutter create` và `flutter pub get`.
"""
import os
import re
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def patch_pub_cache_proguard():
    """Vá proguard-android.txt cũ trong pub-cache sang proguard-android-optimize.txt cho AGP 9+."""
    pub_cache = Path(os.environ.get("PUB_CACHE") or (Path.home() / ".pub-cache"))
    hosted = pub_cache / "hosted" / "pub.dev"
    if not hosted.exists():
        return
    patched = 0
    for gradle_file in hosted.rglob("build.gradle*"):
        if not gradle_file.is_file():
            continue
        try:
            text = gradle_file.read_text(encoding="utf-8", errors="ignore")
        except Exception:
            continue
        if "proguard-android.txt" in text:
            new_text = text.replace(
                "proguard-android.txt", "proguard-android-optimize.txt"
            )
            gradle_file.write_text(new_text, encoding="utf-8")
            patched += 1
            print(f"[OK] Patched proguard-android.txt in {gradle_file}")
    if patched == 0:
        print("[INFO] No legacy proguard-android.txt found in pub-cache")


def detect_kotlin_package():
    """Tìm MainActivity.kt do `flutter create` tạo để lấy đúng package name và thư mục."""
    kotlin_root = ROOT / "android/app/src/main/kotlin"
    if kotlin_root.exists():
        for ma in kotlin_root.rglob("MainActivity.kt"):
            text = ma.read_text(encoding="utf-8", errors="ignore")
            m = re.search(r"^\s*package\s+([A-Za-z0-9_.]+)", text, re.MULTILINE)
            if m:
                return m.group(1), ma.parent
    default_pkg = "com.dnt.thaisonla.chu_thai_son_la_dnt"
    default_dir = kotlin_root / "com/dnt/thaisonla/chu_thai_son_la_dnt"
    default_dir.mkdir(parents=True, exist_ok=True)
    return default_pkg, default_dir


def configure_android():
    manifest_path = ROOT / "android/app/src/main/AndroidManifest.xml"
    if not manifest_path.exists():
        print("[WARN] AndroidManifest.xml not found")
        return

    content = manifest_path.read_text(encoding="utf-8")
    permissions = [
        '<uses-permission android:name="android.permission.INTERNET" />',
        '<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />',
        '<uses-permission android:name="android.permission.CAMERA" />',
        '<uses-permission android:name="android.permission.RECORD_AUDIO" />',
        '<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />',
        '<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />',
        '<uses-permission android:name="android.permission.READ_MEDIA_IMAGES" />',
        '<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />',
        '<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="28" />',
        '<uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE" />',
        '<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />',
    ]
    for perm in permissions:
        if perm not in content:
            content = content.replace("<application", f"    {perm}\n    <application", 1)

    if 'android:usesCleartextTraffic="true"' not in content:
        content = content.replace(
            "<application",
            '<application\n        android:usesCleartextTraffic="true"',
            1,
        )

    content = re.sub(
        r'android:label="[^"]*"',
        'android:label="Chữ Thái Sơn La - DNT"',
        content,
        count=1,
    )

    # Đăng ký FileProvider (chia sẻ file .ttf) & TaiSonLaInputMethodService (Bàn phím hệ thống Android)
    if "TaiSonLaInputMethodService" not in content:
        components_xml = """        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.fileprovider"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/file_paths" />
        </provider>

        <service
            android:name=".TaiSonLaInputMethodService"
            android:label="Bàn phím Chữ Thái Sơn La - DNT"
            android:permission="android.permission.BIND_INPUT_METHOD"
            android:exported="true">
            <intent-filter>
                <action android:name="android.view.InputMethod" />
            </intent-filter>
            <meta-data
                android:name="android.view.im"
                android:resource="@xml/tai_sonla_ime" />
        </service>

        <receiver
            android:name=".FontWatchdogReceiver"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="com.dnt.thaisonla.ACTION_CHECK_SYSTEM_FONT" />
            </intent-filter>
        </receiver>

        <service
            android:name=".TaiFontAutoInstallerService"
            android:label="Trợ lý tự động cài Font Chữ Thái Sơn La"
            android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE"
            android:exported="true">
            <intent-filter>
                <action android:name="android.accessibilityservice.AccessibilityService" />
            </intent-filter>
            <meta-data
                android:name="android.accessibilityservice"
                android:resource="@xml/tai_font_auto_accessibility" />
        </service>
    </application>"""
        content = content.replace("</application>", components_xml.lstrip(), 1)

    if "LiveCameraOcrActivity" not in content:
        live_cam_xml = """        <activity
            android:name=".LiveCameraOcrActivity"
            android:exported="false"
            android:screenOrientation="portrait"
            android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen" />
    </application>"""
        content = content.replace("</application>", live_cam_xml.lstrip(), 1)

    if "UpdateCheckJobService" not in content:
        job_xml = """        <service
            android:name=".UpdateCheckJobService"
            android:permission="android.permission.BIND_JOB_SERVICE"
            android:exported="true" />
    </application>"""
        content = content.replace("</application>", job_xml.lstrip(), 1)

    if "android.intent.action.TTS_SERVICE" not in content:
        tts_query = (
            '    <queries>\n'
            '        <intent>\n'
            '            <action android:name="android.intent.action.TTS_SERVICE" />\n'
            '        </intent>\n'
            '        <package android:name="com.htetznaing.zfont2" />\n'
            '        <package android:name="com.android.thememanager" />\n'
            '        <package android:name="com.miui.backup" />\n'
            '    </queries>\n'
            '</manifest>'
        )
        content = content.replace("</manifest>", tts_query, 1)

    if "android.speech.RecognitionService" not in content:
        speech_query = '''    <queries>
        <intent>
            <action android:name="android.speech.RecognitionService" />
        </intent>
        <intent>
            <action android:name="android.speech.action.RECOGNIZE_SPEECH" />
        </intent>
    </queries>
'''
        content = content.replace("</manifest>", f"{speech_query}</manifest>", 1)
    manifest_path.write_text(content, encoding="utf-8")
    print(f"[OK] Configured {manifest_path}")

    # Tạo res/xml/file_paths.xml và res/xml/tai_sonla_ime.xml
    xml_dir = ROOT / "android/app/src/main/res/xml"
    xml_dir.mkdir(parents=True, exist_ok=True)
    (xml_dir / "file_paths.xml").write_text(
        """<?xml version="1.0" encoding="utf-8"?>
<paths xmlns:android="http://schemas.android.com/apk/res/android">
    <cache-path name="shared_fonts" path="fonts/" />
    <cache-path name="apk_updates" path="updates/" />
    <files-path name="apk_updates_files" path="updates/" />
    <external-path name="external_downloads" path="Download/" />
</paths>
""",
        encoding="utf-8",
    )
    (xml_dir / "tai_font_auto_accessibility.xml").write_text(
        """<?xml version="1.0" encoding="utf-8"?>
<accessibility-service xmlns:android="http://schemas.android.com/apk/res/android"
    android:accessibilityEventTypes="typeWindowStateChanged|typeWindowContentChanged"
    android:accessibilityFeedbackType="feedbackGeneric"
    android:accessibilityFlags="flagReportViewIds|flagRetrieveInteractiveWindows"
    android:canRetrieveWindowContent="true"
    android:notificationTimeout="250"
    android:packageNames="com.miui.backup,com.miui.cloudbackup,com.android.thememanager,com.android.settings" />
""",
        encoding="utf-8",
    )
    (xml_dir / "tai_sonla_ime.xml").write_text(
        """<?xml version="1.0" encoding="utf-8"?>
<input-method xmlns:android="http://schemas.android.com/apk/res/android"
    android:isDefault="false" />
""",
        encoding="utf-8",
    )
    print(f"[OK] Created {xml_dir}/file_paths.xml and tai_sonla_ime.xml")

    # ProGuard rules
    proguard_rules = ROOT / "android/app/proguard-rules.pro"
    proguard_rules.write_text(
        "-keep class com.dnt.thaisonla.** { *; }\n-keep class com.google.mlkit.** { *; }\n-dontwarn com.google.mlkit.**\n-keep class ai.onnxruntime.** { *; }\n-dontwarn ai.onnxruntime.**\n",
        encoding="utf-8",
    )

    root_kts = ROOT / "android/build.gradle.kts"
    if root_kts.exists():
        rg = root_kts.read_text(encoding="utf-8")
        if "maven-central.storage-download.googleapis.com" not in rg:
            if "mavenCentral()" in rg:
                rg = rg.replace(
                    "mavenCentral()",
                    'maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2/") }\n        mavenCentral()',
                )
            elif "allprojects {" in rg:
                rg = rg.replace(
                    "allprojects {",
                    'allprojects {\n    repositories {\n        maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2/") }\n    }',
                    1,
                )
            root_kts.write_text(rg, encoding="utf-8")
            print(f"[OK] Added Google Maven Central mirror to {root_kts}")

    kts_path = ROOT / "android/app/build.gradle.kts"
    if kts_path.exists():
        g = kts_path.read_text(encoding="utf-8")
        g = g.replace("proguard-android.txt", "proguard-android-optimize.txt")
        if "proguard-rules.pro" not in g:
            g = g.replace(
                'signingConfig = signingConfigs.getByName("debug")',
                'signingConfig = signingConfigs.getByName("debug")\n            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")',
                1,
            )
        if "dependencies {" not in g:
            g += '\ndependencies {\n}\n'
        if "com.google.mlkit:text-recognition" not in g:
            g = g.replace(
                "dependencies {",
                'dependencies {\n    implementation("com.google.mlkit:text-recognition:16.0.1")',
                1,
            )
        if "com.microsoft.onnxruntime:onnxruntime-android" not in g:
            g = g.replace(
                "dependencies {",
                'dependencies {\n    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.20.0")',
                1,
            )
        kts_path.write_text(g, encoding="utf-8")
        print(f"[OK] Patched {kts_path}")

    groovy_path = ROOT / "android/app/build.gradle"
    if groovy_path.exists():
        g = groovy_path.read_text(encoding="utf-8")
        g = g.replace("proguard-android.txt", "proguard-android-optimize.txt")
        if "proguard-rules.pro" not in g:
            g = g.replace(
                "signingConfig signingConfigs.debug",
                'signingConfig signingConfigs.debug\n            proguardFiles getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro"',
                1,
            )
        if "com.google.mlkit:text-recognition" not in g:
            if "dependencies {" in g:
                g = g.replace(
                    "dependencies {",
                    "dependencies {\n    implementation 'com.google.mlkit:text-recognition:16.0.1'",
                    1,
                )
            else:
                g += "\ndependencies {\n    implementation 'com.google.mlkit:text-recognition:16.0.1'\n}\n"
        groovy_path.write_text(g, encoding="utf-8")
        print(f"[OK] Patched {groovy_path}")


def configure_android_signing():
    """Cấu hình chữ ký release cố định để Android cho phép cập nhật đè không cần gỡ app."""
    jks = ROOT / "scripts/thai_sonla_dnt_upload_key.jks"
    if not jks.exists():
        print("[WARN] scripts/thai_sonla_dnt_upload_key.jks not found, skipping fixed signing")
        return

    kts = ROOT / "android/app/build.gradle.kts"
    if kts.exists():
        text = kts.read_text(encoding="utf-8")
        if 'create("release")' not in text:
            signing_block = """    signingConfigs {
        create("release") {
            storeFile = file("../../scripts/thai_sonla_dnt_upload_key.jks")
            storePassword = "dnt_thaisonla_2026"
            keyAlias = "thai_sonla_dnt_key"
            keyPassword = "dnt_thaisonla_2026"
        }
    }

    buildTypes {"""
            text = text.replace("    buildTypes {", signing_block, 1)
            text = text.replace(
                'signingConfig = signingConfigs.getByName("debug")',
                'signingConfig = signingConfigs.getByName("release")',
            )
            kts.write_text(text, encoding="utf-8")
            print("[OK] Configured fixed release signing in build.gradle.kts")

    groovy = ROOT / "android/app/build.gradle"
    if groovy.exists():
        text = groovy.read_text(encoding="utf-8")
        if "signingConfigs {" not in text:
            signing_block = """    signingConfigs {
        release {
            storeFile file("../../scripts/thai_sonla_dnt_upload_key.jks")
            storePassword "dnt_thaisonla_2026"
            keyAlias "thai_sonla_dnt_key"
            keyPassword "dnt_thaisonla_2026"
        }
    }

    buildTypes {"""
            text = text.replace("    buildTypes {", signing_block, 1)
            text = text.replace(
                "signingConfig signingConfigs.debug",
                "signingConfig signingConfigs.release",
            )
            groovy.write_text(text, encoding="utf-8")
            print("[OK] Configured fixed release signing in build.gradle")


def configure_kotlin_sources():
    pkg, pkg_dir = detect_kotlin_package()
    print(f"[INFO] Writing Kotlin sources in package {pkg} ({pkg_dir})")

    main_activity_kt = f"""package {pkg}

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

class MainActivity : FlutterActivity() {{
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

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        nativeChannel = ch
        runCatching {{ UpdateCheckJobService.schedulePeriodic(applicationContext) }}
        ch.setMethodCallHandler {{ call, result ->
                when (call.method) {{
                    "startVoiceRecognition" -> {{
                        val locale = call.argument<String>("locale") ?: "vi-VN"
                        startVoiceRecognition(locale, result)
                    }}
                    "stopVoiceRecognition" -> {{
                        stopVoiceRecognition()
                        result.success(true)
                    }}
                    "pickAudioFile" -> {{
                        if (pendingPickAudioResult != null) {{
                            result.error("BUSY", "Đang mở trình chọn tệp âm thanh", null)
                        }} else {{
                            pendingPickAudioResult = result
                            try {{
                                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {{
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
                                }}
                                @Suppress("DEPRECATION")
                                startActivityForResult(intent, reqPickAudioFile)
                            }} catch (e: Exception) {{
                                pendingPickAudioResult = null
                                result.success(mapOf("ok" to false, "message" to (e.message ?: "Không mở được trình chọn tệp âm thanh")))
                            }}
                        }}
                    }}
                    "startAudioRecording" -> {{
                        startAudioRecording(result)
                    }}
                    "stopAudioRecording" -> {{
                        stopAudioRecording(result)
                    }}
                    "openLiveCameraOcr" -> {{
                        if (pendingLiveCameraResult != null) {{
                            result.error("BUSY", "Camera dịch trực tiếp đang mở", null)
                        }} else {{
                            pendingLiveCameraResult = result
                            val intent = Intent(this, LiveCameraOcrActivity::class.java)
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, reqLiveCameraOcr)
                        }}
                    }}
                    "runOfflineOcr" -> {{
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        if (imageBytes == null || imageBytes.isEmpty()) {{
                            result.error("OCR_EMPTY", "Dữ liệu ảnh trống", null)
                        }} else {{
                            Thread {{
                                try {{
                                    val ocrMap = OfflineTaiOcrEngine.recognize(assets, imageBytes, filesDir)
                                    runOnUiThread {{ result.success(ocrMap) }}
                                }} catch (e: Exception) {{
                                    runOnUiThread {{ result.error("OCR_ERR", e.message ?: "Lỗi OCR ngoại tuyến", null) }}
                                }}
                            }}.start()
                        }}
                    }}
                    "getOcrEngineStatus" -> {{
                        Thread {{
                            try {{
                                val srcName = OfflineTaiOcrEngine.getOnnxSource(assets, filesDir)
                                val cnt = getOcrTrainingSampleCount()
                                val statusMap = mapOf(
                                    "onnxLoaded" to (srcName != "none"),
                                    "source" to srcName,
                                    "sampleCount" to cnt
                                )
                                runOnUiThread {{ result.success(statusMap) }}
                            }} catch (_: Exception) {{
                                runOnUiThread {{ result.success(mapOf("onnxLoaded" to false, "source" to "none", "sampleCount" to 0)) }}
                            }}
                        }}.start()
                    }}
                    "saveOcrTrainingSample" -> {{
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val label = call.argument<String>("label")?.trim() ?: ""
                        if (imageBytes == null || imageBytes.isEmpty() || label.isEmpty()) {{
                            result.error("SAMPLE_INVALID", "Thiếu ảnh hoặc nhãn chữ Thái", null)
                        }} else {{
                            Thread {{
                                try {{
                                    val cnt = saveOcrTrainingSample(imageBytes, label)
                                    runOnUiThread {{ result.success(mapOf("count" to cnt)) }}
                                }} catch (e: Exception) {{
                                    runOnUiThread {{ result.error("SAMPLE_ERR", e.message ?: "Lỗi lưu mẫu", null) }}
                                }}
                            }}.start()
                        }}
                    }}
                    "saveLineCropTrainingSample" -> {{
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val x0 = call.argument<Double>("x0") ?: 0.0
                        val y0 = call.argument<Double>("y0") ?: 0.0
                        val x1 = call.argument<Double>("x1") ?: 1.0
                        val y1 = call.argument<Double>("y1") ?: 1.0
                        val label = call.argument<String>("label")?.trim() ?: ""
                        if (imageBytes == null || imageBytes.isEmpty() || label.isEmpty()) {{
                            result.error("SAMPLE_INVALID", "Thiếu ảnh hoặc nhãn chữ Thái", null)
                        }} else {{
                            Thread {{
                                try {{
                                    val cnt = saveLineCropTrainingSample(imageBytes, x0, y0, x1, y1, label)
                                    runOnUiThread {{ result.success(mapOf("count" to cnt)) }}
                                }} catch (e: Exception) {{
                                    runOnUiThread {{ result.error("SAMPLE_ERR", e.message ?: "Lỗi lưu mẫu dòng", null) }}
                                }}
                            }}.start()
                        }}
                    }}
                    "exportOcrTrainingSamplesZip" -> {{
                        Thread {{
                            try {{
                                val resMap = exportOcrTrainingSamplesZip()
                                runOnUiThread {{ result.success(resMap) }}
                            }} catch (e: Exception) {{
                                runOnUiThread {{ result.error("EXPORT_SAMPLE_ERR", e.message ?: "Lỗi xuất mẫu", null) }}
                            }}
                        }}.start()
                    }}
                    "listOcrTrainingSamples" -> {{
                        Thread {{
                            try {{
                                val items = listOcrTrainingSamples()
                                runOnUiThread {{ result.success(items) }}
                            }} catch (e: Exception) {{
                                runOnUiThread {{ result.success(emptyList<Map<String, Any>>()) }}
                            }}
                        }}.start()
                    }}
                    "deleteOcrTrainingSample" -> {{
                        val id = call.argument<String>("id") ?: ""
                        Thread {{
                            val cnt = deleteOcrTrainingSample(id)
                            runOnUiThread {{ result.success(mapOf("ok" to true, "count" to cnt)) }}
                        }}.start()
                    }}
                    "clearOcrTrainingSamples" -> {{
                        Thread {{
                            val cnt = clearOcrTrainingSamples()
                            runOnUiThread {{ result.success(mapOf("ok" to true, "count" to cnt)) }}
                        }}.start()
                    }}
                    "deduplicateOcrTrainingSamples" -> {{
                        Thread {{
                            val resMap = deduplicateOcrTrainingSamples()
                            runOnUiThread {{ result.success(resMap) }}
                        }}.start()
                    }}
                    "importOcrTrainingSamplesZip" -> {{
                        pendingImportOcrSamplesResult?.success(mapOf("ok" to false, "message" to "Đã mở phiên chọn mới"))
                        pendingImportOcrSamplesResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {{
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }}
                        @Suppress("DEPRECATION")
                        startActivityForResult(Intent.createChooser(intent, "Chọn file TaiSonLa_OCR_Samples.zip"), reqImportOcrSamples)
                    }}
                    "importOnnxOcrModel" -> {{
                        pendingImportOnnxResult?.success(mapOf("ok" to false, "message" to "Đã mở phiên chọn mới"))
                        pendingImportOnnxResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {{
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                        }}
                        @Suppress("DEPRECATION")
                        startActivityForResult(Intent.createChooser(intent, "Chọn TaiSonLa_ONNX_Model.zip hoặc .onnx"), reqImportOnnxModel)
                    }}
                    "detectTextQuad" -> {{
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val quarterTurns = call.argument<Int>("quarterTurns") ?: 0
                        val mode = call.argument<String>("mode") ?: "text"
                        if (imageBytes == null || imageBytes.isEmpty()) {{
                            result.success(listOf(0.06, 0.08, 0.94, 0.08, 0.94, 0.92, 0.06, 0.92))
                        }} else {{
                            Thread {{
                                try {{
                                    val quad = OfflineTaiOcrEngine.detectTextQuad(imageBytes, quarterTurns, mode)
                                    runOnUiThread {{ result.success(quad) }}
                                }} catch (_: Exception) {{
                                    runOnUiThread {{ result.success(listOf(0.06, 0.08, 0.94, 0.08, 0.94, 0.92, 0.06, 0.92)) }}
                                }}
                            }}.start()
                        }}
                    }}
                    "warpAndEnhanceDocument" -> {{
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val cornersRaw = call.argument<List<Double>>("corners")
                        val quarterTurns = call.argument<Int>("quarterTurns") ?: 0
                        val enhance = call.argument<Boolean>("enhance") ?: true
                        if (imageBytes == null || imageBytes.isEmpty() || cornersRaw == null || cornersRaw.size != 8) {{
                            result.success(imageBytes)
                        }} else {{
                            Thread {{
                                try {{
                                    val outBytes = OfflineTaiOcrEngine.warpAndEnhanceDocument(
                                        imageBytes, quarterTurns, cornersRaw, enhance
                                    )
                                    runOnUiThread {{ result.success(outBytes) }}
                                }} catch (_: Exception) {{
                                    runOnUiThread {{ result.success(imageBytes) }}
                                }}
                            }}.start()
                        }}
                    }}
                    "rotateImageBytes" -> {{
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val quarterTurns = call.argument<Int>("quarterTurns") ?: 1
                        if (imageBytes == null || imageBytes.isEmpty()) {{
                            result.error("ROTATE_ERR", "Thiếu dữ liệu ảnh", null)
                        }} else {{
                            Thread {{
                                try {{
                                    val outBytes = OfflineTaiOcrEngine.rotateImageBytes(imageBytes, quarterTurns)
                                    runOnUiThread {{ result.success(outBytes) }}
                                }} catch (e: Exception) {{
                                    runOnUiThread {{ result.error("ROTATE_ERR", e.message ?: "Lỗi xoay ảnh", null) }}
                                }}
                            }}.start()
                        }}
                    }}
                    "getDeviceBrandInfo" -> {{
                        val manu = (Build.MANUFACTURER ?: "").trim()
                        val brand = (Build.BRAND ?: "").trim()
                        val model = (Build.MODEL ?: "").trim()
                        val combined = "$manu $brand $model".lowercase()
                        val hasXiaomiThemes = isPackageInstalled("com.android.thememanager")
                        val family = when {{
                            combined.contains("xiaomi") || combined.contains("redmi") || combined.contains("poco") || hasXiaomiThemes -> "xiaomi_hyperos"
                            combined.contains("samsung") -> "samsung_oneui"
                            combined.contains("oppo") || combined.contains("realme") || combined.contains("oneplus") -> "oppo_realme_oneplus"
                            combined.contains("vivo") || combined.contains("iqoo") -> "vivo_iqoo"
                            combined.contains("huawei") || combined.contains("honor") -> "huawei_honor"
                            else -> "generic_android"
                        }}
                        val isRooted = listOf("/system/bin/su", "/system/xbin/su", "/sbin/su", "/data/adb/magisk", "/data/adb/ksu").any {{ File(it).exists() }}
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
                    }}
                    "exportXiaomiMtz" -> {{
                        val openAfter = call.argument<Boolean>("openAfter") ?: true
                        try {{
                            val msg = exportXiaomiMtz(openAfter)
                            result.success(msg)
                        }} catch (e: Exception) {{
                            result.error("MTZ_ERR", e.message ?: "Không thể tạo gói .mtz", null)
                        }}
                    }}
                    "exportMagiskModule" -> {{
                        val shareAfter = call.argument<Boolean>("shareAfter") ?: false
                        try {{
                            val msg = exportMagiskModule(shareAfter)
                            result.success(msg)
                        }} catch (e: Exception) {{
                            result.error("MAGISK_ERR", e.message ?: "Không thể tạo Module Magisk", null)
                        }}
                    }}
                    "openInZFontOrShare" -> {{
                        val assetPath = call.argument<String>("assetPath") ?: "assets/fonts/TaiSonLaQD1428-Regular.ttf"
                        val fileName = call.argument<String>("fileName") ?: "TaiSonLaQD1428-Regular.ttf"
                        try {{
                            val msg = openFontInZFontOrShare(assetPath, fileName)
                            result.success(msg)
                        }} catch (e: Exception) {{
                            result.error("ZFONT_ERR", e.message ?: "Không thể mở tệp font", null)
                        }}
                    }}
                    "checkSystemFontStatus" -> {{
                        result.success(FontWatchdogReceiver.getSystemFontStatus(this))
                    }}
                    "setFontGuardEnabled" -> {{
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        if (enabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {{
                            if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {{
                                ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4105)
                            }}
                        }}
                        FontWatchdogReceiver.setGuardEnabled(this, enabled)
                        result.success(true)
                    }}
                    "exportHyperOsBackupPackage" -> {{
                        try {{
                            result.success(exportHyperOsBackupPackage())
                        }} catch (e: Exception) {{
                            result.error("BACKUP_ERR", e.message ?: "Không tạo được gói Sao lưu HyperOS/MIUI", null)
                        }}
                    }}
                    "openMiuiBackupSettings" -> {{
                        openMiuiBackupSettings()
                        result.success(true)
                    }}
                    "openThemesApp" -> {{
                        openThemesApp()
                        result.success(true)
                    }}
                    "getAutoInstallPermissions" -> {{
                        result.success(mapOf(
                            "allFiles" to hasAllFilesPermission(),
                            "accessibility" to isFontAutoServiceEnabled(),
                        ))
                    }}
                    "openAllFilesPermissionSettings" -> {{
                        openAllFilesPermissionSettings()
                        result.success(true)
                    }}
                    "openAccessibilitySettings" -> {{
                        openAccessibilitySettings()
                        result.success(true)
                    }}
                    "startAutoHyperOsFontInstall" -> {{
                        try {{
                            val pkgRes = exportHyperOsBackupPackage()
                            FontWatchdogReceiver.setGuardEnabled(this, true)
                            val accEnabled = isFontAutoServiceEnabled()
                            if (accEnabled) {{
                                TaiFontAutoInstallerService.startHyperOsInstallSession(this)
                            }}
                            openMiuiBackupSettings()
                            val outMap = HashMap<String, Any?>(pkgRes)
                            outMap["autoStarted"] = accEnabled
                            outMap["allFiles"] = hasAllFilesPermission()
                            result.success(outMap)
                        }} catch (e: Exception) {{
                            result.error("AUTO_INSTALL_ERR", e.message ?: "Không thể khởi chạy tự động cài Font", null)
                        }}
                    }}
                    "stopAutoHyperOsFontInstall" -> {{
                        TaiFontAutoInstallerService.stopSession()
                        result.success(true)
                    }}
                    "openRegionSettings" -> {{
                        try {{
                            startActivity(Intent(Settings.ACTION_LOCALE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        }} catch (_: Exception) {{
                            try {{ startActivity(Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }} catch (_: Exception) {{}}
                        }}
                        result.success(true)
                    }}
                    "openSystemFontSettings" -> {{
                        openSystemFontSettings()
                        result.success(true)
                    }}
                    "shareImageBytes" -> {{
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val fileName = call.argument<String>("fileName") ?: "ChuThaiSonLa.png"
                        val caption = call.argument<String>("caption") ?: ""
                        if (imageBytes == null || imageBytes.isEmpty()) {{
                            result.error("IMG_EMPTY", "Ảnh trống", null)
                        }} else {{
                            try {{
                                shareImageBytes(imageBytes, fileName, caption)
                                result.success(true)
                            }} catch (e: Exception) {{
                                result.error("IMG_SHARE_ERR", e.message, null)
                            }}
                        }}
                    }}
                    "copyImageToClipboard" -> {{
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val fileName = call.argument<String>("fileName") ?: "ChuThaiSonLa.png"
                        if (imageBytes == null || imageBytes.isEmpty()) {{
                            result.error("INVALID_ARG", "Dữ liệu ảnh rỗng", null)
                        }} else {{
                            try {{
                                val msg = copyImageToClipboard(imageBytes, fileName)
                                result.success(msg)
                            }} catch (e: Exception) {{
                                result.error("COPY_IMG_ERR", e.message, null)
                            }}
                        }}
                    }}
                    "saveImageToGallery" -> {{
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val fileName = call.argument<String>("fileName") ?: "ChuThaiSonLa.png"
                        if (imageBytes == null || imageBytes.isEmpty()) {{
                            result.error("IMG_EMPTY", "Ảnh trống", null)
                        }} else {{
                            try {{
                                val msg = saveImageToGallery(imageBytes, fileName)
                                result.success(msg)
                            }} catch (e: Exception) {{
                                result.error("IMG_SAVE_ERR", e.message, null)
                            }}
                        }}
                    }}
                    "saveFontToDownloads" -> {{
                        val assetPath = call.argument<String>("assetPath") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "TaiSonLa.ttf"
                        try {{
                            val msg = saveFontToDownloads(assetPath, fileName)
                            result.success(msg)
                        }} catch (e: Exception) {{
                            result.error("FONT_SAVE_ERR", e.message, null)
                        }}
                    }}
                    "shareFontFile" -> {{
                        val assetPath = call.argument<String>("assetPath") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "TaiSonLa.ttf"
                        try {{
                            shareFontFile(assetPath, fileName)
                            result.success(true)
                        }} catch (e: Exception) {{
                            result.error("FONT_SHARE_ERR", e.message, null)
                        }}
                    }}
                    "shareTextDocument" -> {{
                        val content = call.argument<String>("content") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "ThaiSonLa.txt"
                        try {{
                            shareTextDocument(content, fileName)
                            result.success(true)
                        }} catch (e: Exception) {{
                            result.error("DOC_SHARE_ERR", e.message, null)
                        }}
                    }}
                    "shareDocxDocument" -> {{
                        val title = call.argument<String>("title") ?: "Chữ Thái Sơn La - DNT"
                        val taiScript = call.argument<String>("taiScript") ?: ""
                        val transliteration = call.argument<String>("transliteration") ?: ""
                        val vietnamese = call.argument<String>("vietnamese") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "ChuThaiSonLa.docx"
                        try {{
                            shareDocxDocument(title, taiScript, transliteration, vietnamese, fileName)
                            result.success(true)
                        }} catch (e: Exception) {{
                            result.error("SHARE_DOCX_ERR", e.message ?: "Lỗi xuất tệp Word (.docx)", null)
                        }}
                    }}
                    "openUrl" -> {{
                        val url = call.argument<String>("url") ?: ""
                        if (url.isNotEmpty()) {{
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                        }}
                        result.success(true)
                    }}
                    "openKeyboardSettings" -> {{
                        val intent = Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    }}
                    "showKeyboardPicker" -> {{
                        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
                        imm.showInputMethodPicker()
                        result.success(true)
                    }}
                    "isTaiKeyboardEnabled" -> {{
                        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
                        val enabled = imm.enabledInputMethodList.any {{
                            it.serviceName.contains("TaiSonLaInputMethodService")
                        }}
                        result.success(enabled)
                    }}
                    "hasDownloadedApk" -> {{
                        val fileName = call.argument<String>("fileName") ?: "update.apk"
                        val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim()
                        Thread {{
                            val ok = hasDownloadedApk(fileName, expectedSize, expectedSha256)
                            runOnUiThread {{ result.success(ok) }}
                        }}.start()
                    }}
                    "downloadApkOnly" -> {{
                        val urlStr = call.argument<String>("url") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "update.apk"
                        val versionLabel = call.argument<String>("version") ?: ""
                        val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim()
                        if (urlStr.isBlank()) {{
                            result.error("UPDATE_URL", "Thiếu thông tin gói cập nhật", null)
                        }} else {{
                            downloadApkInternal(urlStr, fileName, installAfter = false, versionLabel = versionLabel, expectedSize = expectedSize, expectedSha256 = expectedSha256, result = result)
                        }}
                    }}
                    "showUpdateReadyNotification" -> {{
                        val fileName = call.argument<String>("fileName") ?: "update.apk"
                        val versionLabel = call.argument<String>("version") ?: ""
                        val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim()
                        val safeName = if (fileName.endsWith(".apk", ignoreCase = true)) fileName else "$fileName.apk"
                        Thread {{
                            val apkFile = resolveUpdateApkFile(safeName)
                            val ok = apkFile != null && verifyApkIntegrity(apkFile, expectedSize, expectedSha256)
                            if (apkFile != null && !ok) runCatching {{ apkFile.delete() }}
                            runOnUiThread {{
                                if (ok && apkFile != null) {{
                                    showUpdateReadyNotification(apkFile, versionLabel)
                                    result.success(true)
                                }} else {{
                                    result.success(false)
                                }}
                            }}
                        }}.start()
                    }}
                    "installDownloadedApk" -> {{
                        val fileName = call.argument<String>("fileName") ?: "update.apk"
                        val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim()
                        val safeName = if (fileName.endsWith(".apk", ignoreCase = true)) fileName else "$fileName.apk"
                        Thread {{
                            val apkFile = resolveUpdateApkFile(safeName)
                            val valid = apkFile != null && verifyApkIntegrity(apkFile, expectedSize, expectedSha256)
                            if (apkFile != null && !valid) runCatching {{ apkFile.delete() }}
                            runOnUiThread {{
                                if (!valid || apkFile == null) {{
                                    result.error("APK_MISSING", "Gói cập nhật chưa có sẵn hoặc bị hỏng, vui lòng tải lại.", null)
                                }} else {{
                                    try {{
                                        result.success(installApkFile(apkFile))
                                    }} catch (e: Exception) {{
                                        result.error("INSTALL_ERR", e.message ?: "Không thể mở trình cài đặt", null)
                                    }}
                                }}
                            }}
                        }}.start()
                    }}
                    "downloadAndInstallApk" -> {{
                        val urlStr = call.argument<String>("url") ?: ""
                        val fileName = call.argument<String>("fileName") ?: "update.apk"
                        val versionLabel = call.argument<String>("version") ?: ""
                        val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                        val expectedSha256 = (call.argument<String>("expectedSha256") ?: "").trim()
                        if (urlStr.isBlank()) {{
                            result.error("UPDATE_URL", "Thiếu thông tin gói cập nhật", null)
                        }} else {{
                            downloadApkInternal(urlStr, fileName, installAfter = true, versionLabel = versionLabel, expectedSize = expectedSize, expectedSha256 = expectedSha256, result = result)
                        }}
                    }}
                    else -> result.notImplemented()
                }}
            }}
    }}

    private fun resolveUpdateApkFile(safeName: String): File? {{
        val persistent = File(File(filesDir, "updates"), safeName)
        if (persistent.exists() && persistent.length() > 0L) return persistent
        val legacyCache = File(File(cacheDir, "updates"), safeName)
        if (legacyCache.exists() && legacyCache.length() > 0L) return legacyCache
        return null
    }}

    private fun normalizeSha256(raw: String): String {{
        val cleaned = raw.trim().lowercase().removePrefix("sha256:")
        return if (cleaned.length == 64 && cleaned.all {{ it in '0'..'9' || it in 'a'..'f' }}) cleaned else ""
    }}

    private fun computeFileSha256(file: File): String {{
        val md = java.security.MessageDigest.getInstance("SHA-256")
        java.io.FileInputStream(file).use {{ fis ->
            val buf = ByteArray(16384)
            while (true) {{
                val n = fis.read(buf)
                if (n < 0) break
                md.update(buf, 0, n)
            }}
        }}
        val digest = md.digest()
        val sb = StringBuilder(64)
        for (b in digest) {{
            val v = b.toInt() and 0xFF
            sb.append("0123456789abcdef"[v ushr 4])
            sb.append("0123456789abcdef"[v and 0x0F])
        }}
        return sb.toString()
    }}

    private fun isBadTextHeader(buf: ByteArray, len: Int): Boolean {{
        if (len < 2) return false
        val head = String(buf, 0, minOf(len, 16), Charsets.UTF_8).trimStart().lowercase()
        return head.startsWith("<!doc") || head.startsWith("<html") || head.startsWith("<?xml") || head.startsWith("{{")
    }}

    private fun isApkMagic(buf: ByteArray, len: Int): Boolean {{
        return len >= 4 &&
            buf[0] == 0x50.toByte() &&
            buf[1] == 0x4B.toByte() &&
            buf[2] == 0x03.toByte() &&
            buf[3] == 0x04.toByte()
    }}

    private fun verifyApkIntegrity(
        file: File,
        expectedSize: Long,
        expectedSha256: String,
        precomputedSha256: String? = null
    ): Boolean {{
        if (!file.exists() || !file.isFile) return false
        val len = file.length()
        if (len < 5L * 1024L * 1024L) return false
        if (expectedSize > 0L && len != expectedSize) return false
        val wantSha = normalizeSha256(expectedSha256)
        if (wantSha.isNotEmpty()) {{
            val actualSha = precomputedSha256?.lowercase() ?: try {{ computeFileSha256(file) }} catch (_: Exception) {{ "" }}
            if (actualSha != wantSha) return false
        }}
        val hasManifest = try {{
            java.util.zip.ZipFile(file).use {{ zf ->
                zf.getEntry("AndroidManifest.xml") != null
            }}
        }} catch (_: Exception) {{
            false
        }}
        if (!hasManifest) return false
        @Suppress("DEPRECATION")
        val pkgInfo = try {{
            packageManager.getPackageArchiveInfo(file.absolutePath, 0)
        }} catch (_: Exception) {{
            null
        }}
        return pkgInfo != null
    }}

    private fun hasDownloadedApk(fileName: String, expectedSize: Long, expectedSha256: String = ""): Boolean {{
        val safeName = if (fileName.endsWith(".apk", ignoreCase = true)) fileName else "$fileName.apk"
        val apkFile = resolveUpdateApkFile(safeName) ?: return false
        val ok = verifyApkIntegrity(apkFile, expectedSize, expectedSha256)
        if (!ok) {{
            runCatching {{ apkFile.delete() }}
            return false
        }}
        return true
    }}

    private fun downloadApkInternal(
        urlStr: String,
        fileName: String,
        installAfter: Boolean,
        versionLabel: String = "",
        expectedSize: Long = 0L,
        expectedSha256: String = "",
        result: MethodChannel.Result
    ) {{
        Thread {{
            UpdateCheckJobService.isForegroundDownloading.set(true)
            var conn: HttpURLConnection? = null
            try {{
                val updatesDir = File(filesDir, "updates").apply {{ if (!exists()) mkdirs() }}
                val safeName = if (fileName.endsWith(".apk", ignoreCase = true)) fileName else "$fileName.apk"
                val outFile = File(updatesDir, safeName)
                val partFile = File(updatesDir, "$safeName.part")
                val wantSha = normalizeSha256(expectedSha256)

                // Nếu file hoàn chỉnh đã tồn tại & đạt chuẩn verifyApkIntegrity thì dùng lại ngay
                if (outFile.exists() && verifyApkIntegrity(outFile, expectedSize, wantSha)) {{
                    runOnUiThread {{
                        nativeChannel?.invokeMethod(
                            "onApkDownloadProgress",
                            mapOf("percent" to 100, "received" to outFile.length(), "total" to outFile.length())
                        )
                    }}
                }} else {{
                    if (outFile.exists()) runCatching {{ outFile.delete() }}
                    // Dọn sạch các file APK bản cũ khác
                    updatesDir.listFiles()?.forEach {{ f ->
                        if (f.name != safeName && f.name != "$safeName.part") {{
                            runCatching {{ f.delete() }}
                        }}
                    }}
                    File(cacheDir, "updates").listFiles()?.forEach {{ f -> runCatching {{ f.delete() }} }}

                    var lastErr: Exception? = null
                    var success = false
                    for (attempt in 1..3) {{
                        try {{
                            var existingBytes = if (partFile.exists()) partFile.length() else 0L
                            if (existingBytes > 0L) {{
                                // Kiểm tra 4 byte đầu của .part trước khi nối Range
                                val hdr = ByteArray(4)
                                val readHdr = try {{
                                    java.io.FileInputStream(partFile).use {{ it.read(hdr) }}
                                }} catch (_: Exception) {{ 0 }}
                                if (!isApkMagic(hdr, readHdr) || (expectedSize > 0L && existingBytes >= expectedSize)) {{
                                    runCatching {{ partFile.delete() }}
                                    existingBytes = 0L
                                }}
                            }}

                            var currentUrl = urlStr
                            var hops = 0
                            conn = null
                            while (hops < 6) {{
                                val c = (URL(currentUrl).openConnection() as HttpURLConnection).apply {{
                                    instanceFollowRedirects = false
                                    connectTimeout = 15000
                                    readTimeout = 30000
                                    requestMethod = "GET"
                                    setRequestProperty("User-Agent", "ChuThaiSonLaDNT-Updater")
                                    if (existingBytes > 0L) {{
                                        setRequestProperty("Range", "bytes=$existingBytes-")
                                    }}
                                }}
                                val code = c.responseCode
                                if (code in 300..308) {{
                                    val loc = c.getHeaderField("Location")
                                    c.disconnect()
                                    if (loc.isNullOrBlank()) throw Exception("Không thể chuyển hướng tải gói cập nhật")
                                    currentUrl = URL(URL(currentUrl), loc).toString()
                                    hops++
                                    continue
                                }}
                                if (code == 416) {{
                                    c.disconnect()
                                    runCatching {{ partFile.delete() }}
                                    existingBytes = 0L
                                    hops++
                                    continue
                                }}
                                if (code != HttpURLConnection.HTTP_OK && code != HttpURLConnection.HTTP_PARTIAL) {{
                                    c.disconnect()
                                    throw Exception("Máy chủ chưa sẵn sàng (mã $code)")
                                }}
                                conn = c
                                break
                            }}

                            val activeConn = conn ?: throw Exception("Không thể kết nối máy chủ tải cập nhật")
                            val isPartial = activeConn.responseCode == HttpURLConnection.HTTP_PARTIAL
                            if (!isPartial && existingBytes > 0L) {{
                                runCatching {{ partFile.delete() }}
                                existingBytes = 0L
                            }}

                            // Fail-Fast #1 (Header 0%): chặn Content-Type text/* hoặc application/json và sai lệch Content-Length
                            val contentType = (activeConn.contentType ?: "").lowercase()
                            if (contentType.startsWith("text/") || contentType.contains("application/json")) {{
                                activeConn.disconnect()
                                runCatching {{ partFile.delete() }}
                                throw Exception("Máy chủ trả về nội dung không phải file APK ($contentType)")
                            }}
                            val contentLen = activeConn.contentLengthLong
                            if (expectedSize > 0L && contentLen > 0L && (existingBytes + contentLen) != expectedSize) {{
                                activeConn.disconnect()
                                runCatching {{ partFile.delete() }}
                                throw Exception("Dung lượng tải không khớp gói phát hành")
                            }}
                            val totalBytes = when {{
                                isPartial && contentLen > 0L -> existingBytes + contentLen
                                contentLen > 0L -> contentLen
                                expectedSize > 0L -> expectedSize
                                else -> -1L
                            }}

                            // Streaming SHA-256 trên RAM (nạp trước phần .part nếu đang nối Range)
                            val md = java.security.MessageDigest.getInstance("SHA-256")
                            if (isPartial && existingBytes > 0L && partFile.exists()) {{
                                java.io.FileInputStream(partFile).use {{ fis ->
                                    val hbuf = ByteArray(16384)
                                    while (true) {{
                                        val hn = fis.read(hbuf)
                                        if (hn < 0) break
                                        md.update(hbuf, 0, hn)
                                    }}
                                }}
                            }}

                            var received = existingBytes
                            var lastPct = -1
                            var checkedFirstChunk = isPartial && existingBytes >= 4L
                            val firstProbe = ByteArray(16)
                            var probeLen = 0

                            activeConn.inputStream.use {{ input ->
                                FileOutputStream(partFile, isPartial).use {{ output ->
                                    val buf = ByteArray(16384)
                                    while (true) {{
                                        val n = input.read(buf)
                                        if (n < 0) break
                                        // Fail-Fast #2 (First Chunk < 1s): bắt buộc bắt đầu bằng PK\x03\x04 và không phải HTML/XML/JSON
                                        if (!checkedFirstChunk) {{
                                            val need = minOf(n, firstProbe.size - probeLen)
                                            System.arraycopy(buf, 0, firstProbe, probeLen, need)
                                            probeLen += need
                                            if (probeLen >= 4) {{
                                                checkedFirstChunk = true
                                                if (!isApkMagic(firstProbe, probeLen) || isBadTextHeader(firstProbe, probeLen)) {{
                                                    throw Exception("Gói tải về không đúng định dạng APK (chặn sớm)")
                                                }}
                                            }}
                                        }}
                                        received += n
                                        // Fail-Fast #3: chặn ngay nếu vượt quá expectedSize
                                        if (expectedSize > 0L && received > expectedSize) {{
                                            throw Exception("Dữ liệu tải vượt quá dung lượng chuẩn")
                                        }}
                                        md.update(buf, 0, n)
                                        output.write(buf, 0, n)
                                        val pct = if (totalBytes > 0L) ((received * 100L) / totalBytes).toInt().coerceIn(0, 100) else 0
                                        if (pct != lastPct) {{
                                            lastPct = pct
                                            val snapRec = received
                                            if (pct == 0 || pct == 100 || pct % 5 == 0) {{
                                                showUpdateProgressNotification(versionLabel, pct)
                                            }}
                                            runOnUiThread {{
                                                nativeChannel?.invokeMethod(
                                                    "onApkDownloadProgress",
                                                    mapOf("percent" to pct, "received" to snapRec, "total" to totalBytes)
                                                )
                                            }}
                                        }}
                                    }}
                                }}
                            }}
                            activeConn.disconnect()
                            conn = null

                            val digest = md.digest()
                            val sb = StringBuilder(64)
                            for (b in digest) {{
                                val v = b.toInt() and 0xFF
                                sb.append("0123456789abcdef"[v ushr 4])
                                sb.append("0123456789abcdef"[v and 0x0F])
                            }}
                            val actualSha = sb.toString()

                            // Kiểm tra toàn vẹn cuối cùng trước khi đổi tên nguyên tử .part -> .apk
                            if (!verifyApkIntegrity(partFile, expectedSize, wantSha, precomputedSha256 = actualSha)) {{
                                runCatching {{ partFile.delete() }}
                                throw Exception("Kiểm tra toàn vẹn APK thất bại (file hỏng hoặc sai mã SHA-256)")
                            }}

                            if (outFile.exists()) runCatching {{ outFile.delete() }}
                            if (!partFile.renameTo(outFile)) {{
                                partFile.copyTo(outFile, overwrite = true)
                                runCatching {{ partFile.delete() }}
                            }}
                            success = true
                            break
                        }} catch (attemptErr: Exception) {{
                            lastErr = attemptErr
                            try {{ conn?.disconnect() }} catch (_: Exception) {{}}
                            conn = null
                            // Quy tắc bắt buộc: LUÔN xóa sạch file .part / .apk hỏng trước khi retry
                            runCatching {{ partFile.delete() }}
                            if (outFile.exists() && !verifyApkIntegrity(outFile, expectedSize, wantSha)) {{
                                runCatching {{ outFile.delete() }}
                            }}
                            if (attempt < 3) {{
                                try {{ Thread.sleep(1500L * attempt) }} catch (_: InterruptedException) {{}}
                            }}
                        }}
                    }}
                    if (!success) {{
                        throw lastErr ?: Exception("Tải bản cập nhật thất bại sau 3 lần thử.")
                    }}
                }}

                cancelUpdateProgressNotification()
                runOnUiThread {{
                    showUpdateReadyNotification(outFile, versionLabel)
                    if (installAfter) {{
                        try {{
                            val msg = installApkFile(outFile)
                            result.success(msg)
                        }} catch (e: Exception) {{
                            result.error("INSTALL_ERR", e.message ?: "Không thể mở trình cài đặt", null)
                        }}
                    }} else {{
                        result.success(safeName)
                    }}
                }}
            }} catch (e: Exception) {{
                cancelUpdateProgressNotification()
                try {{ conn?.disconnect() }} catch (_: Exception) {{}}
                runOnUiThread {{
                    result.error("UPDATE_ERR", e.message ?: "Tải bản cập nhật thất bại, vui lòng kiểm tra mạng và thử lại.", null)
                }}
            }} finally {{
                UpdateCheckJobService.isForegroundDownloading.set(false)
            }}
        }}.start()
    }}

    private fun installApkFile(apkFile: File): String {{
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {{
            val permIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            ).apply {{
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }}
            startActivity(permIntent)
            return "Vui lòng bật quyền 'Cho phép cài đặt ứng dụng không xác định' rồi bấm Cập nhật ngay một lần nữa."
        }}
        val apkUri = FileProvider.getUriForFile(
            this,
            "${{applicationContext.packageName}}.fileprovider",
            apkFile
        )
        val installIntent = Intent(Intent.ACTION_VIEW).apply {{
            setDataAndType(apkUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }}
        startActivity(installIntent)
        return "Đã tải xong — vui lòng xác nhận Cài đặt trên màn hình."
    }}

    override fun onResume() {{
        super.onResume()
        handleInstallIntentIfPresent(intent)
    }}

    override fun onNewIntent(intent: Intent) {{
        super.onNewIntent(intent)
        setIntent(intent)
        handleInstallIntentIfPresent(intent)
    }}

    private fun handleInstallIntentIfPresent(inIntent: Intent?) {{
        val pendingApk = inIntent?.getStringExtra("install_apk_file") ?: return
        if (pendingApk.isBlank()) return
        inIntent.removeExtra("install_apk_file")
        val apkFile = resolveUpdateApkFile(pendingApk) ?: File(File(filesDir, "updates"), pendingApk)
        if (apkFile.exists() && apkFile.length() > 0L) {{
            window?.decorView?.post {{
                runCatching {{ installApkFile(apkFile) }}
            }}
        }}
    }}

    private fun showUpdateProgressNotification(versionLabel: String, percent: Int) {{
        try {{
            if (Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            ) return
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val chId = "dnt_app_update_progress"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                val ch = NotificationChannel(
                    chId,
                    "Tiến trình tải cập nhật",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {{
                    setSound(null, null)
                    enableVibration(false)
                }}
                nm.createNotificationChannel(ch)
            }}
            val verPart = if (versionLabel.isNotBlank()) " $versionLabel" else ""
            @Suppress("DEPRECATION")
            val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                Notification.Builder(this, chId)
            }} else {{
                Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
            }}
            b.setSmallIcon(applicationInfo.icon)
                .setContentTitle("Đang tải Chữ Thái Sơn La$verPart")
                .setContentText("Đang tải ngầm: $percent%")
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setProgress(100, percent.coerceIn(0, 100), percent <= 0)
            nm.notify(7702, b.build())
        }} catch (_: Exception) {{}}
    }}

    private fun cancelUpdateProgressNotification() {{
        try {{
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(7702)
        }} catch (_: Exception) {{}}
    }}

    private fun showUpdateReadyNotification(apkFile: File, versionLabel: String) {{
        try {{
            if (Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            ) {{
                ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4108)
                return
            }}
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channelId = "dnt_app_update_ready"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                val ch = NotificationChannel(
                    channelId,
                    "Cập nhật ứng dụng",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {{
                    description = "Thông báo khi đã tải xong bản cập nhật để chạm cài đặt ngay"
                    enableVibration(true)
                }}
                nm.createNotificationChannel(ch)
            }}

            val tapIntent = Intent(this, MainActivity::class.java).apply {{
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                putExtra("install_apk_file", apkFile.name)
            }}

            val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val contentPi = PendingIntent.getActivity(this, 7701, tapIntent, piFlags)

            val verPart = if (versionLabel.isNotBlank()) " $versionLabel" else ""
            val title = "Đã tải xong bản cập nhật$verPart"
            val body = "Chạm để cài đặt ngay"

            @Suppress("DEPRECATION")
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                Notification.Builder(this, channelId)
            }} else {{
                Notification.Builder(this)
                    .setPriority(Notification.PRIORITY_HIGH)
                    .setDefaults(Notification.DEFAULT_ALL)
            }}
            builder
                .setSmallIcon(applicationInfo.icon)
                .setContentTitle(title)
                .setContentText(body)
                .setAutoCancel(true)
                .setContentIntent(contentPi)
                .addAction(0, "Cài đặt ngay", contentPi)

            nm.notify(7701, builder.build())
        }} catch (_: Exception) {{}}
    }}

    private fun isPackageInstalled(pkgName: String): Boolean {{
        return try {{
            packageManager.getPackageInfo(pkgName, 0)
            true
        }} catch (_: Exception) {{
            false
        }}
    }}

    private fun openFlutterAsset(assetPath: String) =
        assets.open("flutter_assets/$assetPath")

    private fun writeCacheFile(fileName: String, data: ByteArray): File {{
        val fontsDir = File(cacheDir, "fonts")
        if (!fontsDir.exists()) fontsDir.mkdirs()
        val outFile = File(fontsDir, fileName)
        FileOutputStream(outFile).use {{ it.write(data) }}
        return outFile
    }}

    private fun saveBytesToDownloads(fileName: String, mimeType: String, data: ByteArray): String {{
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {{
            val resolver = contentResolver
            val values = ContentValues().apply {{
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, "${{Environment.DIRECTORY_DOWNLOADS}}/ThaiSonLa_Fonts")
            }}
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Không tạo được tệp trong thư mục Download")
            resolver.openOutputStream(uri)?.use {{ out ->
                out.write(data)
            }}
            "Download/ThaiSonLa_Fonts/$fileName"
        }} else {{
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                "ThaiSonLa_Fonts"
            )
            if (!dir.exists()) dir.mkdirs()
            val outFile = File(dir, fileName)
            FileOutputStream(outFile).use {{ it.write(data) }}
            outFile.absolutePath
        }}
    }}

    private fun exportXiaomiMtz(openAfter: Boolean): String {{
        val regBytes = openFlutterAsset("assets/fonts/TaiSonLaQD1428-Regular.ttf").use {{ it.readBytes() }}
        val boldBytes = openFlutterAsset("assets/fonts/TaiSonLaQD1428-Bold.ttf").use {{ it.readBytes() }}

        val descXml = buildString {{
            appendLine("<?xml version='1.0' encoding='UTF-8'?>")
            appendLine("<MIUI-Theme>")
            appendLine("    <title>Chu Thai Son La chữ Thái Sơn La - DNT</title>")
            appendLine("    <designer>DNT</designer>")
            appendLine("    <author>DNT</author>")
            appendLine("    <version>1.0.19</version>")
            appendLine("    <uiVersion>14</uiVersion>")
            appendLine("    <description>Font Chu Thai Son La chữ Thái Sơn La + Tieng Viet co dau + So 0-9</description>")
            appendLine("</MIUI-Theme>")
        }}.toByteArray(Charsets.UTF_8)

        val baos = ByteArrayOutputStream()
        ZipOutputStream(baos).use {{ zos ->
            fun addEntry(name: String, bytes: ByteArray) {{
                zos.putNextEntry(ZipEntry(name))
                zos.write(bytes)
                zos.closeEntry()
            }}
            addEntry("description.xml", descXml)
            addEntry("fonts/Roboto-Regular.ttf", regBytes)
            addEntry("fonts/Roboto-Bold.ttf", boldBytes)
            addEntry("fonts/Roboto-Medium.ttf", regBytes)
            addEntry("fonts/Roboto-Light.ttf", regBytes)
            addEntry("fonts/MiLanProVF.ttf", regBytes)
            addEntry("fonts/MiSansVF.ttf", regBytes)
        }}
        val mtzBytes = baos.toByteArray()
        val fileName = "TaiSonLaQD1428_Xiaomi_HyperOS.mtz"
        val savedPath = saveBytesToDownloads(fileName, "application/octet-stream", mtzBytes)

        if (openAfter) {{
            val cacheFile = writeCacheFile(fileName, mtzBytes)
            val uri = FileProvider.getUriForFile(
                this,
                "${{applicationContext.packageName}}.fileprovider",
                cacheFile
            )
            if (isPackageInstalled("com.htetznaing.zfont2")) {{
                try {{
                    val zIntent = Intent(Intent.ACTION_SEND).apply {{
                        type = "*/*"
                        setPackage("com.htetznaing.zfont2")
                        putExtra(Intent.EXTRA_STREAM, uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }}
                    startActivity(zIntent)
                    return "Đã tạo $savedPath và mở bằng zFont 3"
                }} catch (_: Exception) {{}}
            }}
            val shareIntent = Intent(Intent.ACTION_SEND).apply {{
                type = "application/octet-stream"
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_SUBJECT, "Gói Font Chữ Thái Sơn La (.mtz)")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }}
            startActivity(Intent.createChooser(shareIntent, "Mở gói font .mtz bằng Chủ đề / zFont 3"))
        }}
        return "Đã tạo gói font .mtz tại $savedPath"
    }}

    private fun exportMagiskModule(shareAfter: Boolean): String {{
        val regBytes = openFlutterAsset("assets/fonts/TaiSonLaQD1428-Regular.ttf").use {{ it.readBytes() }}
        val boldBytes = openFlutterAsset("assets/fonts/TaiSonLaQD1428-Bold.ttf").use {{ it.readBytes() }}

        val moduleProp = buildString {{
            appendLine("id=tai_sonla_qd1428_dnt")
            appendLine("name=Chu Thai Son La chữ Thái Sơn La - DNT")
            appendLine("version=v1.0.19")
            appendLine("versionCode = 111")
            appendLine("author=DNT")
            appendLine("description=Font Chu Thai Son La chữ Thái Sơn La + Tieng Viet + So 0-9 toan he thong")
        }}.toByteArray(Charsets.UTF_8)

        val q = '"'
        val d = '$'
        val updateBinary = buildString {{
            appendLine("#!/sbin/sh")
            appendLine("umask 022")
            appendLine("ui_print() {{ echo ${{q}}ui_print ${{d}}1${{q}}; echo ${{q}}ui_print${{q}}; }}")
            appendLine("require_new_magisk() {{ ui_print ${{q}}Can Magisk 20.4+ hoac KernelSU${{q}}; exit 1; }}")
            appendLine("OUTFD=${{d}}2")
            appendLine("ZIPFILE=${{d}}3")
            appendLine("mount /data 2>/dev/null")
            appendLine("[ -f /data/adb/magisk/util_functions.sh ] && . /data/adb/magisk/util_functions.sh || require_new_magisk")
            appendLine("install_module")
            appendLine("exit 0")
        }}.toByteArray(Charsets.UTF_8)

        val updaterScript = "#MAGISK".toByteArray(Charsets.UTF_8)

        val baos = ByteArrayOutputStream()
        ZipOutputStream(baos).use {{ zos ->
            fun addEntry(name: String, bytes: ByteArray) {{
                zos.putNextEntry(ZipEntry(name))
                zos.write(bytes)
                zos.closeEntry()
            }}
            addEntry("module.prop", moduleProp)
            addEntry("META-INF/com/google/android/update-binary", updateBinary)
            addEntry("META-INF/com/google/android/updater-script", updaterScript)
            addEntry("system/fonts/Roboto-Regular.ttf", regBytes)
            addEntry("system/fonts/Roboto-Bold.ttf", boldBytes)
            addEntry("system/fonts/Roboto-Medium.ttf", regBytes)
        }}
        val zipBytes = baos.toByteArray()
        val fileName = "TaiSonLaQD1428_Magisk_Module.zip"
        val savedPath = saveBytesToDownloads(fileName, "application/zip", zipBytes)

        if (shareAfter) {{
            val cacheFile = writeCacheFile(fileName, zipBytes)
            val uri = FileProvider.getUriForFile(
                this,
                "${{applicationContext.packageName}}.fileprovider",
                cacheFile
            )
            val shareIntent = Intent(Intent.ACTION_SEND).apply {{
                type = "application/zip"
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_SUBJECT, "Magisk Font Module — Chữ Thái Sơn La")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }}
            startActivity(Intent.createChooser(shareIntent, "Mở / Chia sẻ Module Magisk (.zip)"))
        }}
        return "Đã tạo Module Magisk tại $savedPath"
    }}

    private fun openFontInZFontOrShare(assetPath: String, fileName: String): String {{
        val inputBytes = openFlutterAsset(assetPath).use {{ it.readBytes() }}
        val savedPath = saveBytesToDownloads(fileName, "font/ttf", inputBytes)
        val outFile = writeCacheFile(fileName, inputBytes)
        val uri = FileProvider.getUriForFile(
            this,
            "${{applicationContext.packageName}}.fileprovider",
            outFile
        )
        if (isPackageInstalled("com.htetznaing.zfont2")) {{
            try {{
                val zIntent = Intent(Intent.ACTION_SEND).apply {{
                    type = "font/ttf"
                    setPackage("com.htetznaing.zfont2")
                    putExtra(Intent.EXTRA_STREAM, uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }}
                startActivity(zIntent)
                return "Đã lưu $savedPath và gửi sang zFont 3"
            }} catch (_: Exception) {{}}
        }}
        val shareIntent = Intent(Intent.ACTION_SEND).apply {{
            type = "font/ttf"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, "Font Chữ Thái Sơn La ($fileName)")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }}
        startActivity(Intent.createChooser(shareIntent, "Chọn zFont 3 hoặc ứng dụng cài Font"))
        return "Đã lưu $savedPath — chọn zFont 3 để áp dụng"
    }}

    private fun openSystemFontSettings() {{
        val candidates = listOf(
            Intent().setClassName("com.android.thememanager", "com.android.thememanager.ThemeResourceTabActivity"),
            Intent("com.samsung.settings.FONT_STYLE"),
            Intent(Settings.ACTION_DISPLAY_SETTINGS)
        )
        for (intent in candidates) {{
            try {{
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return
            }} catch (_: Exception) {{}}
        }}
    }}

    private fun shareImageBytes(imageBytes: ByteArray, fileName: String, caption: String) {{
        val outFile = writeCacheFile(fileName, imageBytes)
        val uri = FileProvider.getUriForFile(
            this,
            "${{applicationContext.packageName}}.fileprovider",
            outFile
        )
        val shareIntent = Intent(Intent.ACTION_SEND).apply {{
            type = "image/png"
            putExtra(Intent.EXTRA_STREAM, uri)
            if (caption.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, caption)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }}
        startActivity(Intent.createChooser(shareIntent, "Gửi ảnh Chữ Thái Sơn La (PNG)"))
    }}

    private fun copyImageToClipboard(imageBytes: ByteArray, fileName: String): String {{
        val outFile = writeCacheFile(fileName, imageBytes)
        val uri = FileProvider.getUriForFile(
            this,
            "${{applicationContext.packageName}}.fileprovider",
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
        for (pkg in targets) {{
            try {{
                grantUriPermission(pkg, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }} catch (_: Exception) {{}}
        }}
        return "Đã sao chép ảnh chữ Thái — dán trực tiếp vào Zalo/Messenger!"
    }}

    private fun saveImageToGallery(imageBytes: ByteArray, fileName: String): String {{
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {{
            val resolver = contentResolver
            val values = ContentValues().apply {{
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, "${{Environment.DIRECTORY_PICTURES}}/ChuThaiSonLa")
            }}
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Không tạo được ảnh trong Thư viện")
            resolver.openOutputStream(uri)?.use {{ out -> out.write(imageBytes) }}
            "Đã lưu ảnh vào Pictures/ChuThaiSonLa/$fileName"
        }} else {{
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
                "ChuThaiSonLa"
            )
            if (!dir.exists()) dir.mkdirs()
            val outFile = File(dir, fileName)
            FileOutputStream(outFile).use {{ it.write(imageBytes) }}
            "Đã lưu ảnh vào ${{outFile.absolutePath}}"
        }}
    }}

    private fun saveFontToDownloads(assetPath: String, fileName: String): String {{
        val inputBytes = openFlutterAsset(assetPath).use {{ it.readBytes() }}
        val savedPath = saveBytesToDownloads(fileName, "font/ttf", inputBytes)
        return "Đã lưu font vào $savedPath"
    }}

    private fun shareFontFile(assetPath: String, fileName: String) {{
        val inputBytes = openFlutterAsset(assetPath).use {{ it.readBytes() }}
        val outFile = writeCacheFile(fileName, inputBytes)
        val uri = FileProvider.getUriForFile(
            this,
            "${{applicationContext.packageName}}.fileprovider",
            outFile
        )
        val shareIntent = Intent(Intent.ACTION_SEND).apply {{
            type = "font/ttf"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, "Font Chữ Thái Sơn La ($fileName)")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }}
        startActivity(Intent.createChooser(shareIntent, "Chia sẻ / Mở Font Chữ Thái Sơn La"))
    }}

    private fun shareTextDocument(content: String, fileName: String) {{
        val outFile = writeCacheFile(fileName, content.toByteArray(Charsets.UTF_8))
        val uri = FileProvider.getUriForFile(
            this,
            "${{applicationContext.packageName}}.fileprovider",
            outFile
        )
        val shareIntent = Intent(Intent.ACTION_SEND).apply {{
            type = "text/plain"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_TEXT, content)
            putExtra(Intent.EXTRA_SUBJECT, "Văn bản song ngữ Chữ Thái Sơn La")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }}
        startActivity(Intent.createChooser(shareIntent, "Chia sẻ văn bản song ngữ (.txt)"))
    }}

    private fun xmlEscape(s: String): String {{
        return s.replace("&", "&amp;")
            .replace("<", "&lt;")
            .replace(">", "&gt;")
            .replace("\\"", "&quot;")
            .replace("'", "&apos;")
    }}

    private fun buildDocxParagraph(text: String, fontName: String = "Times New Roman", sizeHalfPt: Int = 26, bold: Boolean = false): String {{
        val bTag = if (bold) "<w:b/>" else ""
        val escaped = xmlEscape(text)
        return "<w:p><w:r><w:rPr><w:rFonts w:ascii=\\"$fontName\\" w:hAnsi=\\"$fontName\\" w:cs=\\"$fontName\\"/>$bTag<w:sz w:val=\\"$sizeHalfPt\\"/><w:szCs w:val=\\"$sizeHalfPt\\"/></w:rPr><w:t xml:space=\\"preserve\\">$escaped</w:t></w:r></w:p>"
    }}

    private fun shareDocxDocument(
        title: String,
        taiScript: String,
        transliteration: String,
        vietnamese: String,
        fileName: String
    ) {{
        val body = StringBuilder()
        body.append(buildDocxParagraph(title, "Times New Roman", 32, true))
        if (taiScript.isNotBlank()) {{
            body.append(buildDocxParagraph("1. Chữ Thái Sơn La", "Times New Roman", 26, true))
            for (line in taiScript.split("\\n")) {{
                body.append(buildDocxParagraph(line, "TaiSonLaQD1428", 36, false))
            }}
        }}
        if (transliteration.isNotBlank()) {{
            body.append(buildDocxParagraph("2. Phiên âm cách đọc tiếng Việt", "Times New Roman", 26, true))
            for (line in transliteration.split("\\n")) {{
                body.append(buildDocxParagraph(line, "Times New Roman", 26, false))
            }}
        }}
        if (vietnamese.isNotBlank()) {{
            body.append(buildDocxParagraph("3. Dịch tiếng Việt (Sơn La)", "Times New Roman", 26, true))
            for (line in vietnamese.split("\\n")) {{
                body.append(buildDocxParagraph(line, "Times New Roman", 26, false))
            }}
        }}
        val docXml = "<?xml version=\\"1.0\\" encoding=\\"UTF-8\\" standalone=\\"yes\\"?>" +
            "<w:document xmlns:w=\\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\\">" +
            "<w:body>${{body}}<w:sectPr/></w:body></w:document>"
        val contentTypesXml = "<?xml version=\\"1.0\\" encoding=\\"UTF-8\\" standalone=\\"yes\\"?>" +
            "<Types xmlns=\\"http://schemas.openxmlformats.org/package/2006/content-types\\">" +
            "<Default Extension=\\"rels\\" ContentType=\\"application/vnd.openxmlformats-package.relationships+xml\\"/>" +
            "<Default Extension=\\"xml\\" ContentType=\\"application/xml\\"/>" +
            "<Override PartName=\\"/word/document.xml\\" ContentType=\\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\\"/>" +
            "</Types>"
        val relsXml = "<?xml version=\\"1.0\\" encoding=\\"UTF-8\\" standalone=\\"yes\\"?>" +
            "<Relationships xmlns=\\"http://schemas.openxmlformats.org/package/2006/relationships\\">" +
            "<Relationship Id=\\"rId1\\" Type=\\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\\" Target=\\"word/document.xml\\"/>" +
            "</Relationships>"

        val baos = java.io.ByteArrayOutputStream()
        ZipOutputStream(baos).use {{ zos ->
            zos.putNextEntry(ZipEntry("[Content_Types].xml"))
            zos.write(contentTypesXml.toByteArray(Charsets.UTF_8))
            zos.closeEntry()
            zos.putNextEntry(ZipEntry("_rels/.rels"))
            zos.write(relsXml.toByteArray(Charsets.UTF_8))
            zos.closeEntry()
            zos.putNextEntry(ZipEntry("word/document.xml"))
            zos.write(docXml.toByteArray(Charsets.UTF_8))
            zos.closeEntry()
        }}
        val docxBytes = baos.toByteArray()
        val safeName = if (fileName.endsWith(".docx", true)) fileName else "$fileName.docx"
        val outFile = writeCacheFile(safeName, docxBytes)
        val uri = FileProvider.getUriForFile(
            this,
            "${{applicationContext.packageName}}.fileprovider",
            outFile
        )
        val shareIntent = Intent(Intent.ACTION_SEND).apply {{
            type = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, title)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }}
        startActivity(Intent.createChooser(shareIntent, "Xuất & Chia sẻ tệp Word (.docx)"))
    }}

    private fun startVoiceRecognition(locale: String, result: MethodChannel.Result) {{
        runOnUiThread {{
            pendingVoiceResult?.let {{
                try {{ it.success(mapOf("status" to "cancelled", "message" to "Đã hủy phiên nghe trước")) }} catch (_: Exception) {{}}
            }}
            pendingVoiceResult = result
            pendingVoiceLocale = locale

            if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {{
                ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.RECORD_AUDIO), reqRecordAudio)
                return@runOnUiThread
            }}
            beginSpeechListening(locale)
        }}
    }}

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {{
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == reqRecordAudio) {{
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {{
                beginSpeechListening(pendingVoiceLocale)
            }} else {{
                finishVoiceResult(mapOf("status" to "error", "message" to "Cần cấp quyền Micro để dùng Thoại 2 chiều"))
            }}
        }} else if (requestCode == reqRecordAudioFallback) {{
            val pending = pendingStartRecordResult
            pendingStartRecordResult = null
            if (pending != null) {{
                if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {{
                    actuallyStartAudioRecording(pending)
                }} else {{
                    pending.success(mapOf("ok" to false, "message" to "Cần cấp quyền Micro để ghi âm giọng nói"))
                }}
            }}
        }}
    }}

    private fun launchVoiceIntentFallback(locale: String): Boolean {{
        return try {{
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {{
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, locale)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
                putExtra(RecognizerIntent.EXTRA_PROMPT, "Hãy nói rõ ràng...")
            }}
            @Suppress("DEPRECATION")
            startActivityForResult(intent, reqVoiceFallback)
            true
        }} catch (_: Exception) {{
            false
        }}
    }}

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {{
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == reqVoiceFallback) {{
            if (resultCode == Activity.RESULT_OK && data != null) {{
                val matches = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS) ?: arrayListOf()
                if (matches.isNotEmpty()) {{
                    finishVoiceResult(mapOf("status" to "ok", "text" to matches[0], "candidates" to matches))
                    return
                }}
            }}
            finishVoiceResult(mapOf("status" to "cancelled", "message" to "Đã dừng nghe"))
        }} else if (requestCode == reqImportOnnxModel) {{
            val pending = pendingImportOnnxResult
            pendingImportOnnxResult = null
            if (pending == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {{
                pending.success(mapOf("ok" to false, "message" to "Đã hủy chọn model"))
                return
            }}
            Thread {{
                val res = handleImportOnnxUri(uri)
                runOnUiThread {{ pending.success(res) }}
            }}.start()
        }} else if (requestCode == reqImportOcrSamples) {{
            val pending = pendingImportOcrSamplesResult
            pendingImportOcrSamplesResult = null
            if (pending == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {{
                pending.success(mapOf("ok" to false, "cancelled" to true, "message" to "Đã hủy chọn file mẫu"))
                return
            }}
            Thread {{
                val res = handleImportOcrSamplesUri(uri)
                runOnUiThread {{ pending.success(res) }}
            }}.start()
        }} else if (requestCode == reqLiveCameraOcr) {{
            val pending = pendingLiveCameraResult
            pendingLiveCameraResult = null
            if (pending == null) return
            val path = data?.getStringExtra("imagePath")
            if (resultCode == Activity.RESULT_OK && !path.isNullOrEmpty()) {{
                pending.success(mapOf("ok" to true, "path" to path))
            }} else {{
                pending.success(mapOf("ok" to false))
            }}
        }} else if (requestCode == reqPickAudioFile) {{
            val pending = pendingPickAudioResult
            pendingPickAudioResult = null
            if (pending == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {{
                pending.success(mapOf("ok" to false, "cancelled" to true))
                return
            }}
            Thread {{
                val res = readPickedAudioUri(uri)
                runOnUiThread {{ pending.success(res) }}
            }}.start()
        }}
    }}

    private fun getOcrTrainingSampleCount(): Int {{
        val dir = File(filesDir, "ocr_training_samples")
        if (!dir.exists()) return 0
        return dir.listFiles()?.count {{ it.isDirectory && File(it, "image.png").exists() && File(it, "label.txt").exists() }} ?: 0
    }}

    private fun saveOcrTrainingSample(imageBytes: ByteArray, label: String): Int {{
        val root = File(filesDir, "ocr_training_samples")
        if (!root.exists()) root.mkdirs()
        val sampleDir = File(root, "sample_${{System.currentTimeMillis()}}")
        sampleDir.mkdirs()
        File(sampleDir, "image.png").writeBytes(imageBytes)
        File(sampleDir, "label.txt").writeText(label, Charsets.UTF_8)
        return getOcrTrainingSampleCount()
    }}

    private fun saveLineCropTrainingSample(
        imageBytes: ByteArray,
        x0: Double,
        y0: Double,
        x1: Double,
        y1: Double,
        label: String
    ): Int {{
        val bmp = android.graphics.BitmapFactory.decodeByteArray(imageBytes, 0, imageBytes.size)
            ?: return saveOcrTrainingSample(imageBytes, label)
        try {{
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
            val sampleDir = File(root, "line_${{System.currentTimeMillis()}}")
            sampleDir.mkdirs()
            File(sampleDir, "image.png").writeBytes(baos.toByteArray())
            File(sampleDir, "label.txt").writeText(label, Charsets.UTF_8)
            return getOcrTrainingSampleCount()
        }} finally {{
            bmp.recycle()
        }}
    }}

    private fun exportOcrTrainingSamplesZip(): Map<String, Any> {{
        val root = File(filesDir, "ocr_training_samples")
        val dirs = root.listFiles()?.filter {{ it.isDirectory && File(it, "image.png").exists() && File(it, "label.txt").exists() }} ?: emptyList()
        if (dirs.isEmpty()) throw IllegalStateException("Chưa có mẫu luyện nào được lưu")
        val cacheDir = File(cacheDir, "fonts")
        if (!cacheDir.exists()) cacheDir.mkdirs()
        val zipFile = File(cacheDir, "TaiSonLa_OCR_Samples.zip")
        ZipOutputStream(FileOutputStream(zipFile)).use {{ zos ->
            for (d in dirs) {{
                for (name in listOf("image.png", "label.txt")) {{
                    val f = File(d, name)
                    zos.putNextEntry(ZipEntry("${{d.name}}/$name"))
                    zos.write(f.readBytes())
                    zos.closeEntry()
                }}
            }}
        }}
        val dlPath = saveBytesToDownloads("TaiSonLa_OCR_Samples.zip", "application/zip", zipFile.readBytes())
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", zipFile)
        val shareIntent = Intent(Intent.ACTION_SEND).apply {{
            type = "application/zip"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, "TaiSonLa_OCR_Samples.zip")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }}
        runOnUiThread {{
            startActivity(Intent.createChooser(shareIntent, "Gửi bộ mẫu luyện OCR lên Drive / Colab"))
        }}
        return mapOf("count" to dirs.size, "path" to dlPath)
    }}

    private fun listOcrTrainingSamples(): List<Map<String, Any>> {{
        val root = File(filesDir, "ocr_training_samples")
        if (!root.exists()) return emptyList()
        val dirs = root.listFiles()
            ?.filter {{ it.isDirectory && File(it, "image.png").exists() && File(it, "label.txt").exists() }}
            ?.sortedByDescending {{ it.lastModified() }}
            ?: return emptyList()
        return dirs.map {{ d ->
            val img = File(d, "image.png")
            val lbl = try {{ File(d, "label.txt").readText(Charsets.UTF_8).trim() }} catch (_: Exception) {{ "" }}
            mapOf(
                "id" to d.name,
                "label" to lbl,
                "imagePath" to img.absolutePath,
                "createdAt" to d.lastModified()
            )
        }}
    }}

    private fun deleteOcrTrainingSample(id: String): Int {{
        if (id.isBlank() || id.contains("/") || id.contains(92.toChar()) || id.contains("..")) {{
            return getOcrTrainingSampleCount()
        }}
        val target = File(File(filesDir, "ocr_training_samples"), id)
        if (target.exists() && target.isDirectory) {{
            target.deleteRecursively()
        }}
        return getOcrTrainingSampleCount()
    }}

    private fun clearOcrTrainingSamples(): Int {{
        val root = File(filesDir, "ocr_training_samples")
        if (root.exists()) {{
            root.listFiles()?.forEach {{ it.deleteRecursively() }}
        }}
        return getOcrTrainingSampleCount()
    }}

    private fun sha256Hex(bytes: ByteArray): String {{
        val digest = java.security.MessageDigest.getInstance("SHA-256").digest(bytes)
        val sb = StringBuilder(digest.size * 2)
        for (b in digest) {{
            val v = b.toInt() and 0xFF
            sb.append("0123456789abcdef"[v ushr 4])
            sb.append("0123456789abcdef"[v and 0x0F])
        }}
        return sb.toString()
    }}

    private fun deduplicateOcrTrainingSamples(): Map<String, Any> {{
        val root = File(filesDir, "ocr_training_samples")
        if (!root.exists()) return mapOf("ok" to true, "removed" to 0, "count" to 0)
        val dirs = root.listFiles()
            ?.filter {{ it.isDirectory && File(it, "image.png").exists() && File(it, "label.txt").exists() }}
            ?.sortedByDescending {{ it.lastModified() }}
            ?: return mapOf("ok" to true, "removed" to 0, "count" to 0)
        val seenHashes = HashSet<String>()
        var removed = 0
        for (d in dirs) {{
            val imgBytes = try {{ File(d, "image.png").readBytes() }} catch (_: Exception) {{ continue }}
            val h = sha256Hex(imgBytes)
            if (!seenHashes.add(h)) {{
                d.deleteRecursively()
                removed++
            }}
        }}
        val total = getOcrTrainingSampleCount()
        return mapOf("ok" to true, "removed" to removed, "count" to total)
    }}

    private fun handleImportOcrSamplesUri(uri: Uri): Map<String, Any> {{
        return try {{
            val bytes = contentResolver.openInputStream(uri)?.use {{ it.readBytes() }}
                ?: return mapOf("ok" to false, "message" to "Không đọc được dữ liệu file")
            if (bytes.size < 4 || bytes[0] != 0x50.toByte() || bytes[1] != 0x4B.toByte()) {{
                return mapOf("ok" to false, "message" to "File không phải định dạng .zip hợp lệ")
            }}
            val imagesByKey = HashMap<String, ByteArray>()
            val labelsByKey = HashMap<String, String>()
            ZipInputStream(bytes.inputStream()).use {{ zis ->
                var entry = zis.nextEntry
                while (entry != null) {{
                    if (!entry.isDirectory) {{
                        val norm = entry.name.replace(92.toChar(), '/').trim('/')
                        val slash = norm.lastIndexOf('/')
                        val folderKey = if (slash > 0) norm.substring(0, slash) else "root"
                        val fileName = if (slash >= 0) norm.substring(slash + 1).lowercase() else norm.lowercase()
                        if (fileName == "image.png" || fileName.endsWith(".png") || fileName.endsWith(".jpg") || fileName.endsWith(".jpeg")) {{
                            imagesByKey[folderKey] = zis.readBytes()
                        }} else if (fileName == "label.txt" || fileName.endsWith(".txt")) {{
                            labelsByKey[folderKey] = zis.readBytes().toString(Charsets.UTF_8).trim()
                        }}
                    }}
                    zis.closeEntry()
                    entry = zis.nextEntry
                }}
            }}
            val root = File(filesDir, "ocr_training_samples")
            if (!root.exists()) root.mkdirs()

            // Lập chỉ mục SHA-256 các mẫu đang có sẵn để tự động lọc trùng & cập nhật nhãn mới
            val existingByHash = HashMap<String, Pair<File, String>>()
            root.listFiles()?.forEach {{ d ->
                if (d.isDirectory) {{
                    val imgF = File(d, "image.png")
                    val lblF = File(d, "label.txt")
                    if (imgF.exists() && lblF.exists()) {{
                        try {{
                            val h = sha256Hex(imgF.readBytes())
                            val l = lblF.readText(Charsets.UTF_8).trim()
                            existingByHash[h] = Pair(d, l)
                        }} catch (_: Exception) {{}}
                    }}
                }}
            }}

            val now = System.currentTimeMillis()
            var validPairs = 0
            var imported = 0
            var updatedLabels = 0
            var skippedDup = 0
            for ((k, imgBytes) in imagesByKey) {{
                val lbl = labelsByKey[k] ?: continue
                if (imgBytes.isEmpty() || lbl.isBlank()) continue
                validPairs++
                val h = sha256Hex(imgBytes)
                val existing = existingByHash[h]
                if (existing != null) {{
                    if (existing.second == lbl) {{
                        skippedDup++
                    }} else {{
                        File(existing.first, "label.txt").writeText(lbl, Charsets.UTF_8)
                        existingByHash[h] = Pair(existing.first, lbl)
                        updatedLabels++
                    }}
                }} else {{
                    imported++
                    val sampleDir = File(root, "imp_${{now}}_$imported")
                    sampleDir.mkdirs()
                    File(sampleDir, "image.png").writeBytes(imgBytes)
                    File(sampleDir, "label.txt").writeText(lbl, Charsets.UTF_8)
                    existingByHash[h] = Pair(sampleDir, lbl)
                }}
            }}
            val total = getOcrTrainingSampleCount()
            if (validPairs == 0) {{
                mapOf("ok" to false, "imported" to 0, "skipped" to 0, "updated" to 0, "count" to total, "message" to "Không tìm thấy cặp mẫu (image.png + label.txt) trong file .zip")
            }} else {{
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
            }}
        }} catch (e: Exception) {{
            mapOf("ok" to false, "message" to "Lỗi nhập mẫu: ${{e.message}}")
        }}
    }}

    private fun handleImportOnnxUri(uri: Uri): Map<String, Any> {{
        return try {{
            val modelDir = File(filesDir, "ocr_models")
            if (!modelDir.exists()) modelDir.mkdirs()
            val bytes = contentResolver.openInputStream(uri)?.use {{ it.readBytes() }}
                ?: return mapOf("ok" to false, "message" to "Không đọc được dữ liệu file")
            var gotOnnx = false
            var gotVocab = false
            if (bytes.size >= 4 && bytes[0] == 0x50.toByte() && bytes[1] == 0x4B.toByte()) {{
                ZipInputStream(bytes.inputStream()).use {{ zis ->
                    var entry = zis.nextEntry
                    while (entry != null) {{
                        val name = File(entry.name).name.lowercase()
                        if (!entry.isDirectory) {{
                            if (name.endsWith(".onnx")) {{
                                File(modelDir, "tai_ocr_ctc.onnx").writeBytes(zis.readBytes())
                                gotOnnx = true
                            }} else if (name.endsWith("vocab.json") || name == "tai_ocr_vocab.json") {{
                                File(modelDir, "tai_ocr_vocab.json").writeBytes(zis.readBytes())
                                gotVocab = true
                            }}
                        }}
                        zis.closeEntry()
                        entry = zis.nextEntry
                    }}
                }}
            }} else {{
                File(modelDir, "tai_ocr_ctc.onnx").writeBytes(bytes)
                gotOnnx = true
                gotVocab = File(modelDir, "tai_ocr_vocab.json").exists()
            }}
            if (!gotOnnx) {{
                return mapOf("ok" to false, "message" to "File không chứa model .onnx hợp lệ")
            }}
            OfflineTaiOcrEngine.resetOnnxSession()
            val ready = OfflineTaiOcrEngine.getOnnxSource(assets, filesDir) != "none"
            mapOf(
                "ok" to ready,
                "message" to if (ready) "Đã nạp thành công model AI ONNX CTC!" else if (!gotVocab) "Thiếu tai_ocr_vocab.json trong file .zip" else "Không khởi tạo được ONNX"
            )
        }} catch (e: Exception) {{
            mapOf("ok" to false, "message" to "Lỗi nạp model: ${{e.message}}")
        }}
    }}

    private fun beginSpeechListening(locale: String) {{
        lastPartialVoiceText = ""
        try {{
            if (!SpeechRecognizer.isRecognitionAvailable(this)) {{
                if (!launchVoiceIntentFallback(locale)) {{
                    finishVoiceResult(mapOf("status" to "no_speech_service", "message" to "Máy chưa có Dịch vụ giọng nói Google"))
                }}
                return
            }}
            speechRecognizer?.destroy()
            val sr = SpeechRecognizer.createSpeechRecognizer(this)
            speechRecognizer = sr
            sr.setRecognitionListener(object : RecognitionListener {{
                override fun onReadyForSpeech(params: Bundle?) {{}}
                override fun onBeginningOfSpeech() {{}}
                override fun onRmsChanged(rmsdB: Float) {{}}
                override fun onBufferReceived(buffer: ByteArray?) {{}}
                override fun onEndOfSpeech() {{}}
                override fun onEvent(eventType: Int, params: Bundle?) {{}}
                override fun onPartialResults(partialResults: Bundle?) {{
                    val partial = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    val first = partial?.firstOrNull()?.trim() ?: ""
                    if (first.isNotEmpty()) {{
                        lastPartialVoiceText = first
                    }}
                }}
                override fun onError(error: Int) {{
                    if (lastPartialVoiceText.isNotEmpty() &&
                        (error == SpeechRecognizer.ERROR_NO_MATCH || error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT)
                    ) {{
                        val captured = lastPartialVoiceText
                        lastPartialVoiceText = ""
                        finishVoiceResult(mapOf("status" to "ok", "text" to captured, "candidates" to listOf(captured)))
                        return
                    }}
                    if (error == SpeechRecognizer.ERROR_CLIENT ||
                        error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY ||
                        error == SpeechRecognizer.ERROR_SERVER ||
                        error == SpeechRecognizer.ERROR_NETWORK ||
                        error == SpeechRecognizer.ERROR_NETWORK_TIMEOUT ||
                        error == 12 || error == 13
                    ) {{
                        if (launchVoiceIntentFallback(locale)) return
                    }}
                    val msg = when (error) {{
                        SpeechRecognizer.ERROR_NO_MATCH -> "Không nghe rõ giọng nói, hãy nói chậm và gần micro hơn"
                        SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "Hết thời gian chờ giọng nói"
                        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "Lỗi mạng khi nhận diện giọng nói (hoặc hãy tải gói Tiếng Việt ngoại tuyến trong Cài đặt Google)"
                        SpeechRecognizer.ERROR_AUDIO -> "Lỗi thu âm từ micro"
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "Chưa cấp quyền Micro"
                        else -> "Không nhận diện được giọng nói (mã $error)"
                    }}
                    finishVoiceResult(mapOf("status" to "error", "message" to msg))
                }}
                override fun onResults(results: Bundle?) {{
                    val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION) ?: arrayListOf()
                    if (matches.isEmpty()) {{
                        if (lastPartialVoiceText.isNotEmpty()) {{
                            val captured = lastPartialVoiceText
                            lastPartialVoiceText = ""
                            finishVoiceResult(mapOf("status" to "ok", "text" to captured, "candidates" to listOf(captured)))
                        }} else {{
                            finishVoiceResult(mapOf("status" to "error", "message" to "Không nghe rõ nội dung"))
                        }}
                    }} else {{
                        lastPartialVoiceText = ""
                        finishVoiceResult(mapOf("status" to "ok", "text" to matches[0], "candidates" to matches))
                    }}
                }}
            }})
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {{
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, locale)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 1500L)
            }}
            sr.startListening(intent)
        }} catch (e: Exception) {{
            if (!launchVoiceIntentFallback(locale)) {{
                finishVoiceResult(mapOf("status" to "error", "message" to (e.message ?: "Lỗi khởi động nhận diện giọng nói")))
            }}
        }}
    }}

    private fun stopVoiceRecognition() {{
        runOnUiThread {{
            try {{
                speechRecognizer?.stopListening()
                speechRecognizer?.cancel()
            }} catch (_: Exception) {{}}
            if (lastPartialVoiceText.isNotEmpty()) {{
                val captured = lastPartialVoiceText
                lastPartialVoiceText = ""
                finishVoiceResult(mapOf("status" to "ok", "text" to captured, "candidates" to listOf(captured)))
            }} else {{
                finishVoiceResult(mapOf("status" to "cancelled", "message" to "Đã dừng nghe"))
            }}
        }}
    }}

    private fun guessAudioMime(name: String, rawMime: String?): String {{
        val lower = name.lowercase()
        return when {{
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
        }}
    }}

    private fun readPickedAudioUri(uri: android.net.Uri): Map<String, Any> {{
        return try {{
            var displayName = "audio_input.m4a"
            contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use {{ cursor ->
                if (cursor.moveToFirst()) {{
                    val idx = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {{
                        val n = cursor.getString(idx)
                        if (!n.isNullOrBlank()) displayName = n
                    }}
                }}
            }}
            val rawMime = contentResolver.getType(uri)
            val mime = guessAudioMime(displayName, rawMime)
            val maxBytes = 18 * 1024 * 1024
            val baos = java.io.ByteArrayOutputStream()
            contentResolver.openInputStream(uri)?.use {{ ins ->
                val buf = ByteArray(16384)
                var total = 0
                while (true) {{
                    val r = ins.read(buf)
                    if (r <= 0) break
                    total += r
                    if (total > maxBytes) {{
                        return mapOf("ok" to false, "message" to "Tệp âm thanh vượt quá 18 MB, vui lòng chọn tệp ngắn hơn")
                    }}
                    baos.write(buf, 0, r)
                }}
            }} ?: return mapOf("ok" to false, "message" to "Không đọc được tệp âm thanh")
            val bytes = baos.toByteArray()
            if (bytes.isEmpty()) {{
                return mapOf("ok" to false, "message" to "Tệp âm thanh trống")
            }}
            mapOf(
                "ok" to true,
                "name" to displayName,
                "mime" to mime,
                "bytes" to bytes
            )
        }} catch (e: Exception) {{
            mapOf("ok" to false, "message" to (e.message ?: "Lỗi đọc tệp âm thanh"))
        }}
    }}

    private fun startAudioRecording(result: MethodChannel.Result) {{
        runOnUiThread {{
            if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {{
                pendingStartRecordResult = result
                ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.RECORD_AUDIO), reqRecordAudioFallback)
                return@runOnUiThread
            }}
            actuallyStartAudioRecording(result)
        }}
    }}

    private fun actuallyStartAudioRecording(result: MethodChannel.Result) {{
        try {{
            try {{
                audioRecorder?.stop()
            }} catch (_: Exception) {{}}
            try {{
                audioRecorder?.release()
            }} catch (_: Exception) {{}}
            audioRecorder = null

            val outFile = File(cacheDir, "voice_rec_${{System.currentTimeMillis()}}.m4a")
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
        }} catch (e: Exception) {{
            audioRecorder = null
            recordingFilePath = null
            result.success(mapOf("ok" to false, "message" to (e.message ?: "Không khởi động được ghi âm micro")))
        }}
    }}

    private fun stopAudioRecording(result: MethodChannel.Result) {{
        runOnUiThread {{
            val rec = audioRecorder
            val path = recordingFilePath
            audioRecorder = null
            recordingFilePath = null
            if (rec == null || path == null) {{
                result.success(mapOf("ok" to false, "message" to "Không có phiên ghi âm nào đang chạy"))
                return@runOnUiThread
            }}
            try {{
                rec.stop()
            }} catch (_: Exception) {{}}
            try {{
                rec.release()
            }} catch (_: Exception) {{}}
            val f = File(path)
            if (!f.exists() || f.length() < 512L) {{
                result.success(mapOf("ok" to false, "message" to "Đoạn ghi âm quá ngắn, vui lòng nói rõ hơn"))
                return@runOnUiThread
            }}
            Thread {{
                try {{
                    val bytes = f.readBytes()
                    try {{ f.delete() }} catch (_: Exception) {{}}
                    runOnUiThread {{
                        result.success(mapOf("ok" to true, "name" to "ghi_am_micro.m4a", "mime" to "audio/mp4", "bytes" to bytes))
                    }}
                }} catch (e: Exception) {{
                    runOnUiThread {{
                        result.success(mapOf("ok" to false, "message" to (e.message ?: "Lỗi đọc tệp ghi âm")))
                    }}
                }}
            }}.start()
        }}
    }}

    private fun finishVoiceResult(payload: Map<String, Any>) {{
        val res = pendingVoiceResult ?: return
        pendingVoiceResult = null
        try {{
            res.success(payload)
        }} catch (_: Exception) {{}}
    }}

    private fun exportHyperOsBackupPackage(): Map<String, Any> {{
        val regularBytes = openFlutterAsset("assets/fonts/TaiSonLaQD1428-Regular.ttf").use {{ it.readBytes() }}
        val boldBytes = openFlutterAsset("assets/fonts/TaiSonLaQD1428-Bold.ttf").use {{ it.readBytes() }}

        // 1. Tạo gói .bak tráo font cho ứng dụng Chủ đề (com.android.thememanager) theo chuẩn MIUI / HyperOS Backup
        val bakBaos = ByteArrayOutputStream()
        ZipOutputStream(bakBaos).use {{ zos ->
            val descXml = buildString {{
                appendLine("<?xml version='1.0' encoding='utf-8'?>")
                appendLine("<MIUI-Theme>")
                appendLine("    <title>Chữ Thái Sơn La - DNT</title>")
                appendLine("    <designer>DNT Sơn La</designer>")
                appendLine("    <author>DNT Sơn La</author>")
                appendLine("    <version>1.0.26</version>")
                appendLine("    <uiVersion>15</uiVersion>")
                appendLine("    <description>Bộ chữ Thái cổ truyền Sơn La kèm đầy đủ tiếng Việt có dấu</description>")
                appendLine("</MIUI-Theme>")
            }}.toByteArray(Charsets.UTF_8)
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
            for ((entryName, bytes) in fontTargets) {{
                zos.putNextEntry(ZipEntry(entryName))
                zos.write(bytes)
                zos.closeEntry()
            }}
        }}
        val bakBytes = bakBaos.toByteArray()

        val descriptXml = buildString {{
            appendLine("<?xml version='1.0' encoding='utf-8'?>")
            appendLine("<MIUI_backup>")
            appendLine("    <version>2</version>")
            appendLine("    <device>${{Build.MODEL}}</device>")
            appendLine("    <app>")
            appendLine("        <packageName>com.android.thememanager</packageName>")
            appendLine("        <name>Chủ đề</name>")
            appendLine("        <file>ChuThaiSonLa_Themes(com.android.thememanager).bak</file>")
            appendLine("    </app>")
            appendLine("</MIUI_backup>")
        }}.toByteArray(Charsets.UTF_8)

        // 2. Luôn lưu bản sao vào Download/ThaiSonLa_Fonts/ChuThaiSonLa_Font
        saveBytesToDownloads("ChuThaiSonLa_Themes(com.android.thememanager).bak", "application/octet-stream", bakBytes)
        val savedDownload = saveBytesToDownloads("descript.xml", "application/xml", descriptXml)

        // 3. Thử ghi trực tiếp vào Bộ nhớ trong/MIUI/backup/AllBackup/ChuThaiSonLa_Font (hoạt động ngay khi máy cho phép)
        var inAllBackup = false
        var finalPath = savedDownload
        try {{
            val extRoot = Environment.getExternalStorageDirectory()
            val backupDir = File(extRoot, "MIUI/backup/AllBackup/ChuThaiSonLa_Font")
            if (backupDir.exists() || backupDir.mkdirs()) {{
                FileOutputStream(File(backupDir, "descript.xml")).use {{ it.write(descriptXml) }}
                FileOutputStream(File(backupDir, "ChuThaiSonLa_Themes(com.android.thememanager).bak")).use {{ it.write(bakBytes) }}
                inAllBackup = true
                finalPath = backupDir.absolutePath
            }}
        }} catch (_: Exception) {{}}

        return mapOf(
            "inAllBackup" to inAllBackup,
            "savedPath" to finalPath,
            "sizeBytes" to bakBytes.size,
        )
    }}

    private fun openMiuiBackupSettings() {{
        val candidates = listOf(
            Intent().setClassName("com.miui.backup", "com.miui.backup.BackupActivity"),
            Intent("miui.intent.action.BACKUP_PROXY"),
            Intent().setClassName("com.miui.backup", "com.miui.backup.ui.BackupActivity"),
            packageManager.getLaunchIntentForPackage("com.miui.backup"),
            Intent(Settings.ACTION_DEVICE_INFO_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        for (intent in candidates) {{
            if (intent == null) continue
            try {{
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return
            }} catch (_: Exception) {{}}
        }}
    }}

    private fun openThemesApp() {{
        val candidates = listOf(
            packageManager.getLaunchIntentForPackage("com.android.thememanager"),
            Intent(Settings.ACTION_DISPLAY_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        for (intent in candidates) {{
            if (intent == null) continue
            try {{
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
                return
            }} catch (_: Exception) {{}}
        }}
    }}

    private fun hasAllFilesPermission(): Boolean {{
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {{
            Environment.isExternalStorageManager()
        }} else true
    }}

    private fun openAllFilesPermissionSettings() {{
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {{
            try {{
                val i = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION).apply {{
                    data = Uri.parse("package:$packageName")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }}
                startActivity(i)
                return
            }} catch (_: Exception) {{}}
            try {{
                startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return
            }} catch (_: Exception) {{}}
        }}
        try {{
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {{
                data = Uri.parse("package:$packageName")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }})
        }} catch (_: Exception) {{}}
    }}

    private fun isFontAutoServiceEnabled(): Boolean {{
        return try {{
            val enabled = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: ""
            val expected1 = "$packageName/$packageName.TaiFontAutoInstallerService"
            val expected2 = "$packageName/.TaiFontAutoInstallerService"
            enabled.split(':').any {{ it.equals(expected1, ignoreCase = true) || it.equals(expected2, ignoreCase = true) }}
        }} catch (_: Exception) {{
            false
        }}
    }}

    private fun openAccessibilitySettings() {{
        try {{
            startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }} catch (_: Exception) {{
            try {{ startActivity(Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }} catch (_: Exception) {{}}
        }}
    }}

    override fun onDestroy() {{
        try {{
            speechRecognizer?.destroy()
            speechRecognizer = null
        }} catch (_: Exception) {{}}
        super.onDestroy()
    }}
}}
"""
    (pkg_dir / "MainActivity.kt").write_text(main_activity_kt, encoding="utf-8")

    ime_service_kt = f"""package {pkg}

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.inputmethodservice.InputMethodService
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.HorizontalScrollView
import android.widget.LinearLayout

/**
 * Bàn phím hệ thống Android cho Bộ chữ Thái cổ truyền Sơn La.
 * Tự nạp font TaiSonLaQD1428-Regular.ttf từ flutter_assets để hiển thị sắc nét trên mọi máy Android.
 */
class TaiSonLaInputMethodService : InputMethodService() {{
    private var taiTypeface: Typeface = Typeface.DEFAULT
    private var currentLayer: Int = 0 // 0: Tổ thấp, 1: Tổ cao, 2: Nguyên âm & Thanh, 3: Số & Dấu câu
    private lateinit var rootLayout: LinearLayout
    private lateinit var gridContainer: LinearLayout
    private lateinit var suggestionRow: LinearLayout
    private var currentPrefix: String = ""

    private val commonWords = listOf(
        Pair("\uAA9A\uAAB1\uAA99", "bản"),
        Pair("\uAAB9\uAAA3\uAA89", "mương"),
        Pair("\uAA99\uAABE", "nặm"),
        Pair("\uAA9A\uAAAE\uAA80", "bóc"),
        Pair("\uAABC\uAA95", "Táy"),
        Pair("\uAA92\uAABE", "Đăm"),
        Pair("\uAAB9\uAA8E\uAAB7\uAA99", "Sơn"),
        Pair("\uAAA9\uAAB1", "La"),
        Pair("\uAAB9\uAA82\uAAB1", "khảu"),
        Pair("\uAA9C\uAAB1", "pa"),
        Pair("\uAA9C\uAAB0\uAA92", "pắt"),
        Pair("\uAA80\uAAB2\uAA99", "kin"),
        Pair("\uAABC\uAA9C", "pây"),
        Pair("\uAAB9\uAAAC\uAAB1", "hau"),
        Pair("\uAAB9\uAAAC\uAA99", "hươn"),
        Pair("\uAA92\uAAB2", "đi"),
        Pair("\uAA89\uAAB1\uAAA3", "ngam"),
        Pair("\uAA82\uAAAE\uAA9A", "khọp"),
        Pair("\uAABB\uAA8A", "chơ"),
        Pair("\uAAB6\uAA80\uAA99", "côn"),
        Pair("\uAAB9\uAA9A\uAA99", "bươn"),
        Pair("\uAAAB\uAABD", "văn")
    )
    private val tabButtons = mutableListOf<Button>()

    private val lowConsonants = listOf(
        Pair("\\uAA9A", "bo"), Pair("\\uAA80", "co"), Pair("\\uAAA4", "do"), Pair("\\uAA92", "đo"),
        Pair("\\uAAAC", "ho"), Pair("\\uAAA8", "lo"), Pair("\\uAAA2", "mo"), Pair("\\uAA98", "no"),
        Pair("\\uAA9C", "po"), Pair("\\uAA88", "ngo"), Pair("\\uAA8E", "xo"), Pair("\\uAA94", "to"),
        Pair("\\uAA96", "tho"), Pair("\\uAAAA", "vo"), Pair("\\uAAA0", "pho"), Pair("\\uAA8A", "cho"),
        Pair("\\uAA90", "nho"), Pair("\\uAA82", "kho"), Pair("\\uAAAE", "o"), Pair("\\uAA84", "khho"),
        Pair("\\uAA8C", "Tro"), Pair("\\uAA9E", "phho"), Pair("\\uAA86", "Go"), Pair("\\uAAA6", "Ro")
    )

    private val highConsonants = listOf(
        Pair("\\uAA9B", "bŏ"), Pair("\\uAA81", "cŏ"), Pair("\\uAAA5", "dŏ"), Pair("\\uAA93", "đŏ"),
        Pair("\\uAAAD", "hŏ"), Pair("\\uAAA9", "lŏ"), Pair("\\uAAA3", "mŏ"), Pair("\\uAA99", "nŏ"),
        Pair("\\uAA9D", "pŏ"), Pair("\\uAA89", "ngŏ"), Pair("\\uAA8F", "xŏ"), Pair("\\uAA95", "tŏ"),
        Pair("\\uAA97", "thŏ"), Pair("\\uAAAB", "vŏ"), Pair("\\uAAA1", "phŏ"), Pair("\\uAA8B", "chŏ"),
        Pair("\\uAA91", "nhŏ"), Pair("\\uAA83", "khŏ"), Pair("\\uAAAF", "ŏ"), Pair("\\uAA85", "khhŏ"),
        Pair("\\uAA8D", "Trŏ"), Pair("\\uAA9F", "phhŏ"), Pair("\\uAA87", "gŏ"), Pair("\\uAAA7", "Rŏ")
    )

    private val vowelsAndSpecial = listOf(
        Pair("\\uAAB1", "a"), Pair("\\uAABA", "ua"), Pair("\\uAAAE", "o"), Pair("\\uAAB9", "ưa"),
        Pair("\\uAAB5", "e"), Pair("\\uAABC", "ay"), Pair("\\uAAB6", "ô"), Pair("\\uAABB", "aư"),
        Pair("\\uAAB2", "i"), Pair("\\uAAB8", "ia"), Pair("\\uAABE", "ăm"), Pair("\\uAAB3", "ư"),
        Pair("\\uAAB7", "khít"), Pair("\\uAAB4", "u"), Pair("\\uAABD", "ăn"), Pair("\\uAAB0", "ă"),
        Pair("\\uAABF", "S1"), Pair("\\uAAC1", "S2"), Pair("\\uAADB", "côn"), Pair("\\uAADC", "nưng"),
        Pair("\\uAADD", "xặm"), Pair("\\uAADE", "mở"), Pair("\\uAADF", "kết"), Pair("\\uAAAB", "-w")
    )

    private val digitsAndPunct = listOf(
        Pair("1", ""), Pair("2", ""), Pair("3", ""), Pair("4", ""),
        Pair("5", ""), Pair("6", ""), Pair("7", ""), Pair("8", ""),
        Pair("9", ""), Pair("0", ""), Pair(",", ""), Pair(".", ""),
        Pair("?", ""), Pair("!", ""), Pair(":", ""), Pair("-", ""),
        Pair("(", ""), Pair(")", ""), Pair("/", ""), Pair("\\"", ""),
        Pair("'", ""), Pair(";", ""), Pair("+", ""), Pair("=", "")
    )

    override fun onCreate() {{
        super.onCreate()
        taiTypeface = try {{
            Typeface.createFromAsset(assets, "flutter_assets/assets/fonts/TaiSonLaQD1428-Regular.ttf")
        }} catch (_: Exception) {{
            Typeface.DEFAULT
        }}
    }}

    override fun onCreateInputView(): View {{
        val dp = resources.displayMetrics.density
        rootLayout = LinearLayout(this).apply {{
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#E6EAF0"))
            setPadding((6 * dp).toInt(), (6 * dp).toInt(), (6 * dp).toInt(), (10 * dp).toInt())
        }}

        // Thanh gợi ý từ Thái Sơn La thông minh
        val suggScroll = HorizontalScrollView(this).apply {{
            isHorizontalScrollBarEnabled = false
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                (36 * dp).toInt()
            ).apply {{ bottomMargin = (4 * dp).toInt() }}
        }}
        suggestionRow = LinearLayout(this).apply {{
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }}
        suggScroll.addView(suggestionRow)
        rootLayout.addView(suggScroll)

        // Hàng tab chọn tầng phím
        val tabRow = LinearLayout(this).apply {{
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {{ bottomMargin = (5 * dp).toInt() }}
        }}

        tabButtons.clear()
        val tabLabels = listOf("Tổ thấp", "Tổ cao", "May & Thanh", "123")
        tabLabels.forEachIndexed {{ idx, label ->
            val btn = Button(this).apply {{
                text = label
                isAllCaps = false
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                setPadding(4, 6, 4, 6)
                layoutParams = LinearLayout.LayoutParams(0, (36 * dp).toInt(), 1f).apply {{
                    marginEnd = if (idx < tabLabels.lastIndex) (4 * dp).toInt() else 0
                }}
                setOnClickListener {{
                    currentLayer = idx
                    refreshLayer()
                }}
            }}
            tabButtons.add(btn)
            tabRow.addView(btn)
        }}
        rootLayout.addView(tabRow)

        gridContainer = LinearLayout(this).apply {{
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }}
        rootLayout.addView(gridContainer)

        // Hàng phím điều khiển cuối
        val bottomRow = LinearLayout(this).apply {{
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                (42 * dp).toInt()
            ).apply {{ topMargin = (5 * dp).toInt() }}
        }}

        bottomRow.addView(makeActionBtn("🌐", 1.1f) {{
            val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
            imm.showInputMethodPicker()
        }})
        bottomRow.addView(makeActionBtn("Cách (Thái Sơn La)", 3.2f, primary = true) {{
            currentInputConnection?.commitText(" ", 1)
        }})
        bottomRow.addView(makeActionBtn("⌫", 1.3f) {{
            currentInputConnection?.deleteSurroundingText(1, 0)
        }})
        bottomRow.addView(makeActionBtn("↵", 1.2f) {{
            currentInputConnection?.commitText("\\n", 1)
        }})
        rootLayout.addView(bottomRow)

        refreshLayer()
        refreshSuggestions()
        return rootLayout
    }}

    private fun refreshLayer() {{
        val dp = resources.displayMetrics.density
        tabButtons.forEachIndexed {{ idx, btn ->
            val active = idx == currentLayer
            btn.background = makeRoundedBg(
                if (active) Color.parseColor("#1B3B5A") else Color.WHITE,
                (8 * dp)
            )
            btn.setTextColor(if (active) Color.WHITE else Color.parseColor("#1C2430"))
        }}

        gridContainer.removeAllViews()
        val items = when (currentLayer) {{
            0 -> lowConsonants
            1 -> highConsonants
            2 -> vowelsAndSpecial
            else -> digitsAndPunct
        }}

        val cols = 6
        val rows = (items.size + cols - 1) / cols
        for (r in 0 until rows) {{
            val rowLayout = LinearLayout(this).apply {{
                orientation = LinearLayout.HORIZONTAL
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    (46 * dp).toInt()
                ).apply {{ bottomMargin = (4 * dp).toInt() }}
            }}
            for (c in 0 until cols) {{
                val pos = r * cols + c
                if (pos >= items.size) break
                val (glyph, hint) = items[pos]
                val keyBtn = Button(this).apply {{
                    text = if (hint.isNotEmpty()) "$glyph\\n$hint" else glyph
                    isAllCaps = false
                    typeface = if (currentLayer == 3) Typeface.DEFAULT_BOLD else taiTypeface
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, if (currentLayer == 3) 15f else 15.5f)
                    setLineSpacing(0f, 0.85f)
                    gravity = Gravity.CENTER
                    setPadding(2, 2, 2, 2)
                    setTextColor(Color.parseColor("#1C2430"))
                    background = makeRoundedBg(Color.WHITE, 7 * dp)
                    layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f).apply {{
                        marginEnd = if (c < cols - 1) (4 * dp).toInt() else 0
                    }}
                    setOnClickListener {{
                        currentInputConnection?.commitText(glyph, 1)
                        if (currentLayer != 3) {{
                            currentPrefix += glyph
                            refreshSuggestions()
                        }}
                    }}
                }}
                rowLayout.addView(keyBtn)
            }}
            gridContainer.addView(rowLayout)
        }}
    }}

    private fun makeActionBtn(label: String, weight: Float, primary: Boolean = false, onClick: () -> Unit): Button {{
        val dp = resources.displayMetrics.density
        return Button(this).apply {{
            text = label
            isAllCaps = false
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            setTextColor(if (primary) Color.WHITE else Color.parseColor("#1C2430"))
            background = makeRoundedBg(
                if (primary) Color.parseColor("#1B3B5A") else Color.WHITE,
                8 * dp
            )
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, weight).apply {{
                marginEnd = (4 * dp).toInt()
            }}
            setOnClickListener {{ onClick() }}
        }}
    }}

    private fun refreshSuggestions() {{
        val dp = resources.displayMetrics.density
        suggestionRow.removeAllViews()
        val matches = if (currentPrefix.isEmpty()) {{
            commonWords.take(8)
        }} else {{
            val filtered = commonWords.filter {{ it.first.startsWith(currentPrefix) }}
            if (filtered.isNotEmpty()) filtered.take(8) else commonWords.take(6)
        }}
        for ((wordTai, roman) in matches) {{
            val chip = Button(this).apply {{
                text = "$wordTai ($roman)"
                isAllCaps = false
                typeface = taiTypeface
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
                setTextColor(Color.parseColor("#1B3B5A"))
                background = makeRoundedBg(Color.parseColor("#FFF8E7"), 14 * dp)
                setPadding((10 * dp).toInt(), 2, (10 * dp).toInt(), 2)
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    (32 * dp).toInt()
                ).apply {{ marginEnd = (5 * dp).toInt() }}
                setOnClickListener {{
                    if (currentPrefix.isNotEmpty() && wordTai.startsWith(currentPrefix)) {{
                        val rest = wordTai.substring(currentPrefix.length)
                        currentInputConnection?.commitText("$rest ", 1)
                    }} else {{
                        currentInputConnection?.commitText("$wordTai ", 1)
                    }}
                    currentPrefix = ""
                    refreshSuggestions()
                }}
            }}
            suggestionRow.addView(chip)
        }}
    }}

    private fun makeRoundedBg(color: Int, radius: Float): GradientDrawable {{
        return GradientDrawable().apply {{
            setColor(color)
            cornerRadius = radius
            setStroke(1, Color.parseColor("#CFD6DF"))
        }}
    }}
}}
"""
    (pkg_dir / "TaiSonLaInputMethodService.kt").write_text(ime_service_kt, encoding="utf-8")

    offline_ocr_kt = f"""package {pkg}

import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.media.ExifInterface
import android.os.Build
import java.io.BufferedInputStream
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import kotlin.math.cos
import kotlin.math.sin
import java.io.DataInputStream
import org.json.JSONObject
import kotlin.math.exp
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.floor
import android.graphics.Rect
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import java.util.concurrent.TimeUnit
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.File
import java.nio.FloatBuffer
import java.util.Collections
import org.json.JSONArray

/**
 * Bộ máy nhận dạng chữ Thái Sơn La chạy 100% NGOẠI TUYẾN trên Android.
 * Không cần Internet, không cần API Key.
 * - Khử nhiễu bóng tối (Adaptive Bradley Threshold) và lọc đường kẻ ô ly vở viết tay
 * - Tách dòng theo hình chiếu ngang, tách nét liên thông (BFS), ghép dấu nguyên âm/thanh điệu
 * - Đối khớp đặc trưng 16x16 + HOG 4 hướng trực tiếp với 70x3 mẫu ký tự gốc chữ Thái Sơn La
 */
object OfflineTaiOcrEngine {{

    private data class Proto(
        val grid: FloatArray,
        val hog: FloatArray,
        val aspect: Float
    )

    private data class GlyphTemplate(
        val cp: Int,
        val ch: String,
        val role: String,
        val variants: List<Proto>
    )

    private data class Comp(
        var x0: Int,
        var y0: Int,
        var x1: Int,
        var y1: Int,
        var area: Int,
        val pixels: MutableList<Int>
    ) {{
        val w: Int get() = x1 - x0 + 1
        val h: Int get() = y1 - y0 + 1
        val cx: Float get() = (x0 + x1) * 0.5f
        val cy: Float get() = (y0 + y1) * 0.5f
    }}

    private class HwNnModel(
        val dIn: Int,
        val dHid: Int,
        val dOut: Int,
        val cps: IntArray,
        val roles: ByteArray,
        val sW1: Float,
        val sW2: Float,
        val b1: FloatArray,
        val b2: FloatArray,
        val qW1: ByteArray,
        val qW2: ByteArray
    )

    @Volatile
    private var cachedHwNn: HwNnModel? = null

    private fun loadHwNn(assets: AssetManager): HwNnModel? {{
        cachedHwNn?.let {{ return it }}
        synchronized(this) {{
            cachedHwNn?.let {{ return it }}
            return try {{
                DataInputStream(BufferedInputStream(assets.open("flutter_assets/assets/ocr/tai_sonla_hw_nn.bin"))).use {{ dis ->
                    val m0 = dis.readByte().toInt()
                    val m1 = dis.readByte().toInt()
                    val m2 = dis.readByte().toInt()
                    val m3 = dis.readByte().toInt()
                    if (m0 != 'T'.code || m1 != 'H'.code || m2 != 'W'.code || m3 != '1'.code) return null
                    val dIn = dis.readInt()
                    val dHid = dis.readInt()
                    val dOut = dis.readInt()
                    val cps = IntArray(dOut) {{ dis.readInt() }}
                    val roles = ByteArray(dOut)
                    dis.readFully(roles)
                    val sW1 = dis.readFloat()
                    val qW1 = ByteArray(dIn * dHid)
                    dis.readFully(qW1)
                    val b1 = FloatArray(dHid) {{ dis.readFloat() }}
                    val sW2 = dis.readFloat()
                    val qW2 = ByteArray(dHid * dOut)
                    dis.readFully(qW2)
                    val b2 = FloatArray(dOut) {{ dis.readFloat() }}
                    HwNnModel(dIn, dHid, dOut, cps, roles, sW1, sW2, b1, b2, qW1, qW2).also {{
                        cachedHwNn = it
                    }}
                }}
            }} catch (_: Exception) {{
                null
            }}
        }}
    }}

    private fun roleNameToCode(role: String): Int = when (role) {{
        "base" -> 0
        "special" -> 1
        "above" -> 2
        "below" -> 3
        "tone" -> 4
        "digit" -> 5
        else -> -1
    }}

    private fun predictHwNn(
        model: HwNnModel,
        feat: FloatArray,
        allowedRoles: Set<String>
    ): Pair<String?, Float> {{
        if (feat.size != model.dIn) return Pair(null, 0f)
        val allowedCodes = BooleanArray(6)
        for (r in allowedRoles) {{
            val c = roleNameToCode(r)
            if (c in 0..5) allowedCodes[c] = true
        }}

        val dIn = model.dIn
        val dHid = model.dHid
        val dOut = model.dOut
        val hid = FloatArray(dHid)
        val qW1 = model.qW1
        val sW1 = model.sW1
        for (j in 0 until dHid) hid[j] = model.b1[j]
        for (i in 0 until dIn) {{
            val xv = feat[i]
            if (xv == 0f) continue
            val scaledX = xv * sW1
            val rowOff = i * dHid
            for (j in 0 until dHid) {{
                hid[j] += scaledX * qW1[rowOff + j]
            }}
        }}
        for (j in 0 until dHid) {{
            if (hid[j] < 0f) hid[j] = 0f
        }}

        val logits = FloatArray(dOut)
        val qW2 = model.qW2
        val sW2 = model.sW2
        for (k in 0 until dOut) logits[k] = model.b2[k]
        for (j in 0 until dHid) {{
            val hv = hid[j]
            if (hv <= 0f) continue
            val scaledH = hv * sW2
            val rowOff = j * dOut
            for (k in 0 until dOut) {{
                logits[k] += scaledH * qW2[rowOff + k]
            }}
        }}

        // GLOBAL softmax tren toan bo 80 lop de chu so (10 lop) KHONG the cuop xac suat cua chu Thai (70 lop)
        var globalMax = Float.NEGATIVE_INFINITY
        for (k in 0 until dOut) {{
            if (logits[k] > globalMax) globalMax = logits[k]
        }}
        var globalSumExp = 0.0
        for (k in 0 until dOut) {{
            globalSumExp += exp((logits[k] - globalMax).toDouble())
        }}

        var bestIdx = -1
        var bestLogit = Float.NEGATIVE_INFINITY
        for (k in 0 until dOut) {{
            val rc = model.roles[k].toInt()
            if (rc in 0..5 && allowedCodes[rc]) {{
                if (logits[k] > bestLogit) {{
                    bestLogit = logits[k]
                    bestIdx = k
                }}
            }}
        }}
        if (bestIdx < 0 || globalSumExp <= 1e-9) return Pair(null, 0f)
        val prob = (exp((bestLogit - globalMax).toDouble()) / globalSumExp).toFloat()
        val ch = String(Character.toChars(model.cps[bestIdx]))
        return Pair(ch, prob)
    }}

    @Volatile
    private var cachedTemplates: List<GlyphTemplate>? = null

    private fun loadTemplates(assets: AssetManager): List<GlyphTemplate> {{
        cachedTemplates?.let {{ return it }}
        synchronized(this) {{
            cachedTemplates?.let {{ return it }}
            val jsonStr = assets.open("flutter_assets/assets/ocr/tai_sonla_templates.json")
                .bufferedReader(Charsets.UTF_8)
                .use {{ it.readText() }}
            val root = JSONObject(jsonStr)
            val arr = root.getJSONArray("templates")
            val list = ArrayList<GlyphTemplate>(arr.length())
            for (i in 0 until arr.length()) {{
                val obj = arr.getJSONObject(i)
                val cp = obj.getInt("cp")
                val ch = obj.getString("ch")
                val role = obj.getString("role")
                val vArr = obj.getJSONArray("v")
                val vars = ArrayList<Proto>(vArr.length())
                for (j in 0 until vArr.length()) {{
                    val vo = vArr.getJSONObject(j)
                    val gJson = vo.getJSONArray("g")
                    val hJson = vo.getJSONArray("h")
                    val gArr = FloatArray(gJson.length()) {{ idx -> gJson.getInt(idx) / 1000f }}
                    val hArr = FloatArray(hJson.length()) {{ idx -> hJson.getInt(idx) / 1000f }}
                    val ar = vo.getDouble("a").toFloat()
                    vars.add(Proto(gArr, hArr, ar))
                }}
                list.add(GlyphTemplate(cp, ch, role, vars))
            }}
            cachedTemplates = list
            return list
        }}
    }}

    /**
     * Giải mã ảnh có chuẩn hóa hướng EXIF (khắc phục lỗi ảnh chụp camera dọc bị xoay ngang 90°
     * giữa Flutter Image.memory và Android BitmapFactory.decodeByteArray).
     */
    private fun decodeExifAwareBitmap(imageBytes: ByteArray): Bitmap? {{
        val raw = BitmapFactory.decodeByteArray(imageBytes, 0, imageBytes.size) ?: return null
        if (Build.VERSION.SDK_INT < 24) return raw
        val orientation = try {{
            ExifInterface(ByteArrayInputStream(imageBytes)).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL
            )
        }} catch (_: Exception) {{
            ExifInterface.ORIENTATION_NORMAL
        }}
        val m = Matrix()
        when (orientation) {{
            ExifInterface.ORIENTATION_ROTATE_90 -> m.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> m.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> m.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> m.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> {{ m.postRotate(90f); m.postScale(-1f, 1f) }}
            ExifInterface.ORIENTATION_TRANSVERSE -> {{ m.postRotate(270f); m.postScale(-1f, 1f) }}
            else -> return raw
        }}
        val out = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
        if (out != raw) raw.recycle()
        return out
    }}

    private fun rotateBitmap(src: Bitmap, quarterTurns: Int): Bitmap {{
        val q = ((quarterTurns % 4) + 4) % 4
        if (q == 0) return src
        val m = Matrix()
        m.postRotate(q * 90f)
        val out = Bitmap.createBitmap(src, 0, 0, src.width, src.height, m, true)
        if (out != src) src.recycle()
        return out
    }}

    private data class CleanedPaper(
        val cleanInv: FloatArray,
        val bg: FloatArray,
        val bw: ByteArray,
        val floorT: Float,
        val paperBg: Float,
        val vDividers: List<Int> = emptyList(),
        val hRules: List<Int> = emptyList()
    )

    // O(1)/pixel 1D sliding-window min/max using monotonic deque (for fast morphological grid removal)
    private fun morph1D(src: FloatArray, len: Int, k: Int, isMax: Boolean, out: FloatArray) {{
        if (len <= 0) return
        val half = k / 2
        val dq = IntArray(len + k + 2)
        var head = 0
        var tail = 0
        for (i in 0 until len + half) {{
            val idx = i.coerceIn(0, len - 1)
            val v = src[idx]
            if (isMax) {{
                while (tail > head && src[dq[tail - 1]] <= v) tail--
            }} else {{
                while (tail > head && src[dq[tail - 1]] >= v) tail--
            }}
            dq[tail++] = idx
            val outPos = i - half
            if (outPos >= 0) {{
                val minValid = max(0, outPos - half)
                while (head < tail && dq[head] < minValid && i < len) head++
                out[outPos] = src[dq[head]]
            }}
        }}
    }}

    private fun morphH(src: FloatArray, w: Int, h: Int, k: Int, isMax: Boolean): FloatArray {{
        val out = FloatArray(w * h)
        val rowIn = FloatArray(w)
        val rowOut = FloatArray(w)
        for (y in 0 until h) {{
            val off = y * w
            System.arraycopy(src, off, rowIn, 0, w)
            morph1D(rowIn, w, k, isMax, rowOut)
            System.arraycopy(rowOut, 0, out, off, w)
        }}
        return out
    }}

    private fun morphV(src: FloatArray, w: Int, h: Int, k: Int, isMax: Boolean): FloatArray {{
        val out = FloatArray(w * h)
        val colIn = FloatArray(h)
        val colOut = FloatArray(h)
        for (x in 0 until w) {{
            for (y in 0 until h) colIn[y] = src[y * w + x]
            morph1D(colIn, h, k, isMax, colOut)
            for (y in 0 until h) out[y * w + x] = colOut[y]
        }}
        return out
    }}

    /**
     * Bộ tiền xử lý tự động kiểu CamScanner:
     * 1) Chuẩn hóa ánh sáng (chia nền box-blur 2D O(1)/pixel -> giấy trắng đều, mất bóng đổ)
     * 2) Tự động phát hiện & xóa đường kẻ ô ly ngang/dọc (cả xanh lẫn xám, chịu nghiêng ±3°)
     *    nhưng giữ nguyên nét mực viết tay tại điểm giao cắt và không ảnh hưởng ảnh in sạch.
     * 3) Ngưỡng mực thích nghi theo phân vị p90 loại sạch chấm nhiễu ô ly mờ.
     */
    private fun cleanNotebookPaper(pixels: IntArray, w: Int, h: Int): CleanedPaper {{
        val n = w * h
        val gray = FloatArray(n)
        val integ = DoubleArray((w + 1) * (h + 1))
        for (y in 0 until h) {{
            var rowSum = 0.0
            val yOff = y * w
            val iyOff = (y + 1) * (w + 1)
            val iyPrev = y * (w + 1)
            for (x in 0 until w) {{
                val p = pixels[yOff + x]
                val r = (p shr 16) and 0xFF
                val g = (p shr 8) and 0xFF
                val b = p and 0xFF
                val lum = 0.299f * r + 0.587f * g + 0.114f * b
                gray[yOff + x] = lum
                rowSum += lum.toDouble()
                integ[iyOff + x + 1] = integ[iyPrev + x + 1] + rowSum
            }}
        }}

        // Ước lượng nền cục bộ bằng morphological closing (dilate + erode) cỡ vừa để khử sạch nền highlight xám từng dòng
        val kBg = (min(w, h) / 22).coerceIn(19, 39) or 1
        val dilatedBg = morphV(morphH(gray, w, h, kBg, true), w, h, kBg, true)
        val bg = morphV(morphH(dilatedBg, w, h, kBg, false), w, h, kBg, false)
        val bgHist = IntArray(256)
        for (i in 0 until n) {{
            if (bg[i] < 1f) bg[i] = 1f
            bgHist[bg[i].toInt().coerceIn(0, 255)]++
        }}

        // Ước lượng độ sáng nền giấy (phân vị 85% của bg) và khóa sàn nền để chữ in đậm KHÔNG bị rỗng ruột
        var accBg = 0
        val targetBg = (n * 0.85).toInt()
        var paperBg = 220f
        for (v in 0..255) {{
            accBg += bgHist[v]
            if (accBg >= targetBg) {{
                paperBg = v.toFloat()
                break
            }}
        }}
        // Tính lại paperBg trên vùng giữa trang (10%..90%) để không bị mép bàn đen làm lệch nền giấy
        val intBgHist = IntArray(256)
        var intBgCnt = 0
        for (y in (h / 10) until (h * 9 / 10)) {{
            val off = y * w
            for (x in (w / 10) until (w * 9 / 10)) {{
                intBgHist[bg[off + x].toInt().coerceIn(0, 255)]++
                intBgCnt++
            }}
        }}
        if (intBgCnt > 100) {{
            var accI = 0
            val tgtI = (intBgCnt * 0.85).toInt()
            for (v in 0..255) {{
                accI += intBgHist[v]
                if (accI >= tgtI) {{
                    paperBg = v.toFloat()
                    break
                }}
            }}
        }}
        val safeBgFloor = max(60f, paperBg * 0.72f)
        val nonPaperFloor = paperBg * 0.62f

        // Phát hiện trang IN MỰC ĐEN có ghi chú tiếng Việt BÚT BI XANH xen giữa các dòng (như tờ Bài 4)
        // Chỉ lọc mực xanh khi mực in đen trung tính áp đảo rõ rệt -> tuyệt đối KHÔNG xóa vở viết tay bút xanh!
        var blackPrintCnt = 0
        var brightBlueCnt = 0
        for (i in 0 until n) {{
            if (bg[i] < nonPaperFloor) continue
            val p = pixels[i]
            val r = (p shr 16) and 0xFF
            val g = (p shr 8) and 0xFF
            val b = p and 0xFF
            val lum = gray[i]
            if (lum < 95f && abs(b - r) <= 12) {{
                blackPrintCnt++
            }} else if ((b - r) > 20 && (b - g) > 5 && lum > 65f && (bg[i] - lum) > 25f) {{
                brightBlueCnt++
            }}
        }}
        val suppressBlueGloss = blackPrintCnt > 8000 && brightBlueCnt > 1500 && blackPrintCnt > (brightBlueCnt * 1.5f).toInt()

        val inv = FloatArray(n)
        for (i in 0 until n) {{
            // Loại bỏ vùng nền tối ngoài trang giấy (mép bàn đen, gáy vở đậm) để không làm dính toàn bộ các dòng
            if (bg[i] < nonPaperFloor) {{
                inv[i] = 0f
                continue
            }}
            val p = pixels[i]
            val r = (p shr 16) and 0xFF
            val g = (p shr 8) and 0xFF
            val b = p and 0xFF
            val lum = gray[i]
            val isPaleBlueGrid = (lum > 138f && (paperBg - lum) < 42f && (b - r) > 8) || (lum > 158f && (paperBg - lum) < 26f && abs(b - r) <= 10)
            val isBlueGloss = suppressBlueGloss && (b - r) > 10 && (b - g) > 2 && lum > 45f
            if (isPaleBlueGrid || isBlueGloss) {{
                inv[i] = 0f
            }} else {{
                // Tăng tương phản chữ mực đỏ trên slide/máy chiếu để không bị mờ khi nhị phân hóa
                val isRedInk = (r - g) > 28 && (r - b) > 25
                val effLum = if (isRedInk) min(lum, (g + b) * 0.5f) else lum
                val safeBg = max(bg[i], safeBgFloor)
                val norm = ((effLum / safeBg) * 255f).coerceIn(0f, 255f)
                inv[i] = 255f - norm
            }}
        }}

        // Ước lượng độ đậm p90 của nét mực thật trước khi lọc ô ly để TUYỆT ĐỐI không nối/xóa chữ in đen mảnh
        val rawInkHist = IntArray(256)
        var rawInkCnt = 0
        for (i in 0 until n) {{
            val iv = inv[i]
            if (iv > 35f) {{
                rawInkHist[iv.toInt().coerceIn(0, 255)]++
                rawInkCnt++
            }}
        }}
        var rawP90 = 180f
        if (rawInkCnt > 40) {{
            var acc = 0
            val tgt = (rawInkCnt * 0.90).toInt()
            for (v in 0..255) {{
                acc += rawInkHist[v]
                if (acc >= tgt) {{
                    rawP90 = v.toFloat()
                    break
                }}
            }}
        }}
        val faintGridCeiling = (rawP90 * 0.64f).coerceIn(75f, 155f)

        // Tách riêng 2 lớp đường kẻ:
        // (A) Đường kẻ liền nét (khung Word, dòng kẻ liền): mở trực tiếp KHÔNG nối ngang/dọc 27px -> không bao giờ dính chữ in
        // (B) Đường kẻ ô ly nét đứt mờ (vở học sinh): CHỈ nối 27px trên pixel xám mờ (inv <= faintGridCeiling) -> chữ in đen 100% miễn nhiễm
        val hGrid: FloatArray
        val vGrid: FloatArray
        val detectedVDividers = ArrayList<Int>()
        val detectedHRules = ArrayList<Int>()
        val kThin = (min(w, h) / 220).coerceIn(5, 9) or 1
        if (w >= 180 && h >= 180) {{
            val erodeV = morphV(inv, w, h, kThin, false)
            val erodeH = morphH(inv, w, h, kThin, false)
            val thinH = FloatArray(n)
            val thinV = FloatArray(n)
            val faintH = FloatArray(n)
            val faintV = FloatArray(n)
            for (i in 0 until n) {{
                val th = max(0f, inv[i] - erodeV[i])
                val tv = max(0f, inv[i] - erodeH[i])
                thinH[i] = th
                thinV[i] = tv
                if (inv[i] <= faintGridCeiling) {{
                    faintH[i] = th
                    faintV[i] = tv
                }}
            }}
            val lhSolid = max(52, w / 6)
            val lvSolid = max(52, h / 6)
            // Nới giãn 5px theo chiều vuông góc để bắt chuẩn đường kẻ bảng hơi nghiêng 1–2°
            val solidH = morphH(morphH(morphV(thinH, w, h, 5, true), w, h, lhSolid, false), w, h, lhSolid, true)
            val solidV = morphV(morphV(morphH(thinV, w, h, 5, true), w, h, lvSolid, false), w, h, lvSolid, true)

            val lhDash = max(60, w / 6)
            val lvDash = max(60, h / 6)
            val bridgedH = morphH(morphV(faintH, w, h, 7, true), w, h, 27, true)
            val bridgedV = morphV(morphH(faintV, w, h, 5, true), w, h, 27, true)
            val dashH = morphH(morphH(bridgedH, w, h, lhDash, false), w, h, lhDash, true)
            val dashV = morphV(morphV(bridgedV, w, h, lvDash, false), w, h, lvDash, true)

            // Ghi nhận tọa độ đường kẻ bảng dọc (vDividers) và đường kẻ bảng ngang (hRules) trước khi xóa
            val ruleSignalThr = max(22f, rawP90 * 0.14f)
            val vMinX = (w * 0.05f).toInt()
            val vMaxX = (w * 0.94f).toInt()
            val vScore = IntArray(w)
            val vMinSpan = (h * 0.22f).toInt()
            for (x in vMinX..vMaxX) {{
                var cnt = 0
                for (y in 0 until h) {{
                    if (solidV[y * w + x] >= ruleSignalThr) cnt++
                }}
                vScore[x] = cnt
            }}
            val vMergeGap = max(10, w / 55)
            var vx = vMinX
            while (vx <= vMaxX) {{
                if (vScore[vx] >= vMinSpan) {{
                    var vEnd = vx
                    var sumW = 0L
                    var sumPos = 0L
                    var cur = vx
                    while (cur <= vMaxX && cur <= vEnd + vMergeGap) {{
                        if (vScore[cur] >= vMinSpan) {{
                            vEnd = cur
                            sumW += vScore[cur].toLong()
                            sumPos += cur.toLong() * vScore[cur].toLong()
                        }}
                        cur++
                    }}
                    if (sumW > 0L) {{
                        detectedVDividers.add((sumPos / sumW).toInt())
                    }}
                    vx = vEnd + vMergeGap + 1
                }} else {{
                    vx++
                }}
            }}

            val hMinY = (h * 0.015f).toInt()
            val hMaxY = (h * 0.985f).toInt()
            val hScore = IntArray(h)
            val hMinSpan = (w * 0.26f).toInt()
            for (y in hMinY..hMaxY) {{
                val off = y * w
                var cnt = 0
                for (x in 0 until w) {{
                    if (solidH[off + x] >= ruleSignalThr) cnt++
                }}
                hScore[y] = cnt
            }}
            val hMergeGap = max(8, h / 110)
            var hy = hMinY
            while (hy <= hMaxY) {{
                if (hScore[hy] >= hMinSpan) {{
                    var hEnd = hy
                    var sumW = 0L
                    var sumPos = 0L
                    var cur = hy
                    while (cur <= hMaxY && cur <= hEnd + hMergeGap) {{
                        if (hScore[cur] >= hMinSpan) {{
                            hEnd = cur
                            sumW += hScore[cur].toLong()
                            sumPos += cur.toLong() * hScore[cur].toLong()
                        }}
                        cur++
                    }}
                    if (sumW > 0L) {{
                        detectedHRules.add((sumPos / sumW).toInt())
                    }}
                    hy = hEnd + hMergeGap + 1
                }} else {{
                    hy++
                }}
            }}

            hGrid = FloatArray(n) {{ i -> min(max(solidH[i], dashH[i]), thinH[i]) }}
            vGrid = FloatArray(n) {{ i -> min(max(solidV[i], dashV[i]), thinV[i]) }}
        }} else {{
            hGrid = FloatArray(n)
            vGrid = FloatArray(n)
        }}

        val cleanInv = FloatArray(n)
        val inkHist = IntArray(256)
        var inkCount = 0
        val yA = (h * 0.08f).toInt()
        val yB = (h * 0.92f).toInt()
        val xA = (w * 0.08f).toInt()
        val xB = (w * 0.92f).toInt()

        for (y in 0 until h) {{
            val off = y * w
            val inCenterY = y in yA until yB
            for (x in 0 until w) {{
                val i = off + x
                val iv = inv[i]
                val g = max(hGrid[i], vGrid[i])
                val ci = if (iv > g * 1.40f + 16f) {{
                    max(0f, iv - g * 0.45f)
                }} else {{
                    max(0f, iv - g * 1.50f)
                }}
                cleanInv[i] = ci
                if (inCenterY && x in xA until xB && ci > 25f) {{
                    inkHist[ci.toInt().coerceIn(0, 255)]++
                    inkCount++
                }}
            }}
        }}

        // Ngưỡng sàn mực thích nghi theo p90 của nét mực thật
        var p90 = 105f
        if (inkCount > 40) {{
            var acc = 0
            val target90 = (inkCount * 0.90).toInt()
            for (v in 0..255) {{
                acc += inkHist[v]
                if (acc >= target90) {{
                    p90 = v.toFloat()
                    break
                }}
            }}
        }}
        val floorT = (p90 * 0.34f).coerceIn(36f, 72f)
        val bw = ByteArray(n)
        for (i in 0 until n) {{
            if (cleanInv[i] >= floorT) {{
                bw[i] = 1
            }} else {{
                cleanInv[i] = 0f
            }}
        }}
        // Cắt sạch dải mép dọc đen ở rìa trái/phải (gáy vở, mép bàn) để không làm dính các dòng khi chiếu ngang
        if (w >= 200 && h >= 120) {{
            val colCnt = IntArray(w)
            for (y in 0 until h) {{
                val off = y * w
                for (x in 0 until w) {{
                    if (bw[off + x].toInt() == 1) colCnt[x]++
                }}
            }}
            val denseColThr = (h * 0.55f).toInt()
            var xSafe0 = 0
            while (xSafe0 < (w * 14 / 100) && colCnt[xSafe0] > denseColThr) {{
                xSafe0++
            }}
            var xSafe1 = w
            while (xSafe1 > (w * 82 / 100) && colCnt[xSafe1 - 1] > denseColThr) {{
                xSafe1--
            }}
            if (xSafe0 > 0 || xSafe1 < w) {{
                for (y in 0 until h) {{
                    val off = y * w
                    for (x in 0 until xSafe0) {{
                        bw[off + x] = 0
                        cleanInv[off + x] = 0f
                    }}
                    for (x in xSafe1 until w) {{
                        bw[off + x] = 0
                        cleanInv[off + x] = 0f
                    }}
                }}
            }}
            // Xóa thêm đường viền khung mảnh (TextBox Word, đường kẻ bảng, gạch chân dài) dày <= 3px trải dài >= 28% trang
            val hRuleThr = (w * 0.28f).toInt()
            for (y in 2 until h - 2) {{
                val off = y * w
                var thinCnt = 0
                for (x in 0 until w) {{
                    if (bw[off + x].toInt() == 1 && (bw[(y - 2) * w + x].toInt() == 0 || bw[(y + 2) * w + x].toInt() == 0)) {{
                        thinCnt++
                    }}
                }}
                if (thinCnt >= hRuleThr) {{
                    for (x in 0 until w) {{
                        if (bw[off + x].toInt() == 1 && bw[(y - 2) * w + x].toInt() == 0 && bw[(y + 2) * w + x].toInt() == 0) {{
                            bw[off + x] = 0
                            cleanInv[off + x] = 0f
                        }}
                    }}
                }}
            }}
            val vRuleThr = (h * 0.28f).toInt()
            for (x in 2 until w - 2) {{
                var thinCnt = 0
                for (y in 0 until h) {{
                    val off = y * w
                    if (bw[off + x].toInt() == 1 && (bw[off + x - 2].toInt() == 0 || bw[off + x + 2].toInt() == 0)) {{
                        thinCnt++
                    }}
                }}
                if (thinCnt >= vRuleThr) {{
                    for (y in 0 until h) {{
                        val off = y * w
                        if (bw[off + x].toInt() == 1 && bw[off + x - 2].toInt() == 0 && bw[off + x + 2].toInt() == 0) {{
                            bw[off + x] = 0
                            cleanInv[off + x] = 0f
                        }}
                    }}
                }}
            }}
        }}
        // Xóa chấm nhiễu li ti (<=3px) và đường viền khung cắt mảnh kéo dài dọc/ngang (>45% trang)
        val visited = ByteArray(n)
        val queue = IntArray(n)
        val compPts = IntArray(n)
        for (startIdx in 0 until n) {{
            if (bw[startIdx].toInt() != 1 || visited[startIdx].toInt() != 0) continue
            var qh = 0
            var qt = 0
            var cCnt = 0
            queue[qt++] = startIdx
            visited[startIdx] = 1
            var minX = startIdx % w
            var maxX = minX
            var minY = startIdx / w
            var maxY = minY
            while (qh < qt) {{
                val cur = queue[qh++]
                compPts[cCnt++] = cur
                val cx = cur % w
                val cy = cur / w
                if (cx < minX) minX = cx
                if (cx > maxX) maxX = cx
                if (cy < minY) minY = cy
                if (cy > maxY) maxY = cy
                val y0n = max(0, cy - 1)
                val y1n = min(h - 1, cy + 1)
                val x0n = max(0, cx - 1)
                val x1n = min(w - 1, cx + 1)
                for (ny in y0n..y1n) {{
                    val nOff = ny * w
                    for (nx in x0n..x1n) {{
                        val ni = nOff + nx
                        if (bw[ni].toInt() == 1 && visited[ni].toInt() == 0) {{
                            visited[ni] = 1
                            queue[qt++] = ni
                        }}
                    }}
                }}
            }}
            val cw = maxX - minX + 1
            val ch = maxY - minY + 1
            val isBorderLine = (ch > h * 0.45f && cw <= 16) || (cw > w * 0.45f && ch <= 16)
            if (cCnt <= 3 || isBorderLine) {{
                for (k in 0 until cCnt) {{
                    val pi = compPts[k]
                    bw[pi] = 0
                    cleanInv[pi] = 0f
                }}
            }}
        }}
        // Xóa sạch phần dư đường kẻ bảng ngang/dọc đã phát hiện (chỉ xóa nét mảnh <= kThin+2, giữ nguyên nét chữ cắt ngang)
        val maxRuleThick = max(5, kThin + 2)
        for (yRule in detectedHRules) {{
            val yA0 = max(0, yRule - 4)
            val yB0 = min(h - 1, yRule + 4)
            for (x in 0 until w) {{
                var anyInk = false
                for (yy in yA0..yB0) {{
                    if (bw[yy * w + x].toInt() == 1) {{
                        anyInk = true
                        break
                    }}
                }}
                if (!anyInk) continue
                // Đo bề dày nét mực theo phương dọc tại vị trí yRule
                var topY = yRule.coerceIn(0, h - 1)
                while (topY > 0 && bw[topY * w + x].toInt() == 0 && topY > yA0) topY--
                if (bw[topY * w + x].toInt() == 0) {{
                    topY = yA0
                    while (topY <= yB0 && bw[topY * w + x].toInt() == 0) topY++
                }}
                if (topY > yB0) continue
                var rUp = topY
                while (rUp > 0 && bw[(rUp - 1) * w + x].toInt() == 1 && (topY - rUp) <= maxRuleThick + 2) rUp--
                var rDn = topY
                while (rDn < h - 1 && bw[(rDn + 1) * w + x].toInt() == 1 && (rDn - topY) <= maxRuleThick + 2) rDn++
                if (rDn - rUp + 1 <= maxRuleThick) {{
                    for (yy in rUp..rDn) {{
                        bw[yy * w + x] = 0
                        cleanInv[yy * w + x] = 0f
                    }}
                }}
            }}
        }}
        for (xDiv in detectedVDividers) {{
            val xA0 = max(0, xDiv - 4)
            val xB0 = min(w - 1, xDiv + 4)
            for (y in 0 until h) {{
                val off = y * w
                var hitX = -1
                for (xx in xA0..xB0) {{
                    if (bw[off + xx].toInt() == 1) {{
                        hitX = xx
                        break
                    }}
                }}
                if (hitX < 0) continue
                var rL = hitX
                while (rL > 0 && bw[off + rL - 1].toInt() == 1 && (hitX - rL) <= maxRuleThick + 2) rL--
                var rR = hitX
                while (rR < w - 1 && bw[off + rR + 1].toInt() == 1 && (rR - hitX) <= maxRuleThick + 2) rR++
                if (rR - rL + 1 <= maxRuleThick) {{
                    for (xx in rL..rR) {{
                        bw[off + xx] = 0
                        cleanInv[off + xx] = 0f
                    }}
                }}
            }}
        }}
        return CleanedPaper(cleanInv, bg, bw, floorT, paperBg, detectedVDividers, detectedHRules)
    }}

    /**
     * Xây dựng mặt nạ vùng trang giấy (tách nền bàn/tay/viền tối xung quanh trang vở)
     * bằng độ sáng + độ bão hòa thấp (giấy trắng/kem ít màu) + đóng hình thái học.
     * Trả về null nếu toàn khung ảnh đã là trang giấy/ảnh chụp gần (>88% khung).
     */
    private fun buildPaperMask(px: IntArray, w: Int, h: Int): ByteArray? {{
        val n = w * h
        val score = IntArray(n)
        val hist = IntArray(256)
        for (i in 0 until n) {{
            val p = px[i]
            val r = (p shr 16) and 0xFF
            val g = (p shr 8) and 0xFF
            val b = p and 0xFF
            val lum = (299 * r + 587 * g + 114 * b) / 1000
            val cMax = max(r, max(g, b))
            val cMin = min(r, min(g, b))
            val sat = cMax - cMin
            val ps = (lum - max(0, sat - 38) * 3 / 4).coerceIn(0, 255)
            score[i] = ps
            hist[ps]++
        }}

        // Ngưỡng Otsu trên điểm giấy (độ sáng + ít bão hòa màu)
        var sumAll = 0.0
        for (t in 0..255) sumAll += t * hist[t]
        var sumB = 0.0
        var wB = 0
        var maxVar = -1.0
        var thresh = 145
        for (t in 0..255) {{
            wB += hist[t]
            if (wB == 0) continue
            val wF = n - wB
            if (wF == 0) break
            sumB += t * hist[t]
            val mB = sumB / wB
            val mF = (sumAll - sumB) / wF
            val v = wB.toDouble() * wF.toDouble() * (mB - mF) * (mB - mF)
            if (v > maxVar) {{
                maxVar = v
                thresh = t
            }}
        }}
        val paperT = thresh.coerceIn(105, 205)
        val rawMask = FloatArray(n)
        for (i in 0 until n) {{
            if (score[i] >= paperT) rawMask[i] = 1f
        }}

        // Đóng hình thái học bán kính 5px để lấp kín các nét chữ tối nằm bên trong trang giấy
        val closed = FloatArray(n)
        val tmp1 = FloatArray(n)
        val rowIn = FloatArray(max(w, h))
        val rowOut = FloatArray(max(w, h))
        val kClose = max(5, (min(w, h) / 70) or 1)
        // Dilation H -> V
        for (y in 0 until h) {{
            val off = y * w
            for (x in 0 until w) rowIn[x] = rawMask[off + x]
            morph1D(rowIn, w, kClose, true, rowOut)
            for (x in 0 until w) tmp1[off + x] = rowOut[x]
        }}
        for (x in 0 until w) {{
            for (y in 0 until h) rowIn[y] = tmp1[y * w + x]
            morph1D(rowIn, h, kClose, true, rowOut)
            for (y in 0 until h) closed[y * w + x] = rowOut[y]
        }}
        // Erosion H -> V
        for (y in 0 until h) {{
            val off = y * w
            for (x in 0 until w) rowIn[x] = closed[off + x]
            morph1D(rowIn, w, kClose, false, rowOut)
            for (x in 0 until w) tmp1[off + x] = rowOut[x]
        }}
        for (x in 0 until w) {{
            for (y in 0 until h) rowIn[y] = tmp1[y * w + x]
            morph1D(rowIn, h, kClose, false, rowOut)
            for (y in 0 until h) closed[y * w + x] = rowOut[y]
        }}

        val visited = ByteArray(n)
        val queue = IntArray(n)
        val tmpPts = IntArray(n)
        var bestPts = IntArray(0)
        var bestCount = 0
        var bestScore = -1.0
        for (y in 0 until h step 2) {{
            for (x in 0 until w step 2) {{
                val start = y * w + x
                if (closed[start] > 0.5f && visited[start].toInt() == 0) {{
                    var head = 0; var tail = 0; var cnt = 0
                    queue[tail++] = start
                    visited[start] = 1
                    var sx = 0.0; var sy = 0.0
                    while (head < tail) {{
                        val cur = queue[head++]
                        tmpPts[cnt++] = cur
                        val cx = cur % w; val cy = cur / w
                        sx += cx; sy += cy
                        if (cx + 1 < w && closed[cur + 1] > 0.5f && visited[cur + 1].toInt() == 0) {{ visited[cur + 1] = 1; queue[tail++] = cur + 1 }}
                        if (cx - 1 >= 0 && closed[cur - 1] > 0.5f && visited[cur - 1].toInt() == 0) {{ visited[cur - 1] = 1; queue[tail++] = cur - 1 }}
                        if (cy + 1 < h && closed[cur + w] > 0.5f && visited[cur + w].toInt() == 0) {{ visited[cur + w] = 1; queue[tail++] = cur + w }}
                        if (cy - 1 >= 0 && closed[cur - w] > 0.5f && visited[cur - w].toInt() == 0) {{ visited[cur - w] = 1; queue[tail++] = cur - w }}
                    }}
                    if (cnt < n * 0.10) continue
                    val mx = sx / cnt; val my = sy / cnt
                    val dx = (mx - w * 0.5) / (w * 0.5)
                    val dy = (my - h * 0.5) / (h * 0.5)
                    val sc = cnt * (1.30 - 0.50 * (dx * dx + dy * dy))
                    if (sc > bestScore) {{
                        bestScore = sc
                        bestCount = cnt
                        bestPts = tmpPts.copyOf(cnt)
                    }}
                }}
            }}
        }}

        val ratio = bestCount.toDouble() / max(1, n)
        if (ratio < 0.10 || ratio > 0.89) return null
        val mask = ByteArray(n)
        for (i in 0 until bestCount) mask[bestPts[i]] = 1
        return mask
    }}

    /**
     * Sắp xếp 4 điểm thành đúng thứ tự chuẩn [TL, TR, BR, BL] và kiểm tra tứ giác lồi hợp lệ.
     */
    private fun orderQuadPoints(pts: List<Pair<Double, Double>>): List<Pair<Double, Double>> {{
        if (pts.size != 4) return pts
        val cx = pts.sumOf {{ it.first }} / 4.0
        val cy = pts.sumOf {{ it.second }} / 4.0
        val sorted = pts.sortedBy {{ atan2(it.second - cy, it.first - cx) }}
        // Tìm đỉnh góc trên-trái (min x + y) rồi xoay vòng theo chiều kim đồng hồ
        var tlIdx = 0
        var minSum = Double.POSITIVE_INFINITY
        for (i in 0 until 4) {{
            val s = sorted[i].first + sorted[i].second
            if (s < minSum) {{
                minSum = s
                tlIdx = i
            }}
        }}
        val ordered = List(4) {{ sorted[(tlIdx + it) % 4] }}
        // Đảm bảo chiều kim đồng hồ (diện tích có hướng dương trong hệ trục ảnh Y hướng xuống)
        var area2 = 0.0
        for (i in 0 until 4) {{
            val a = ordered[i]
            val b = ordered[(i + 1) % 4]
            area2 += (b.first - a.first) * (b.second + a.second)
        }}
        return if (area2 > 0) listOf(ordered[0], ordered[3], ordered[2], ordered[1]) else ordered
    }}

    private fun isConvexQuad(pts: List<Pair<Double, Double>>): Boolean {{
        if (pts.size != 4) return false
        var sign = 0
        for (i in 0 until 4) {{
            val a = pts[i]
            val b = pts[(i + 1) % 4]
            val c = pts[(i + 2) % 4]
            val cross = (b.first - a.first) * (c.second - b.second) - (b.second - a.second) * (c.first - b.first)
            if (abs(cross) < 1e-6) return false
            val s = if (cross > 0) 1 else -1
            if (sign == 0) sign = s else if (sign != s) return false
        }}
        return true
    }}

    /**
     * Tự động tìm vùng chữ thông minh (mode="text") hoặc 4 góc trang giấy kiểu CamScanner (mode="page").
     * Nâng cấp v1.0.45:
     * - Chuẩn hóa EXIF orientation (khớp 100% ảnh chụp camera dọc)
     * - Độ phân giải phân tích 720px giữ sắc nét nét chữ viết tay mảnh
     * - Tách nền bàn/viền tối bằng mặt nạ giấy trước khi gom cụm chữ
     * - Gom ĐA CỤM (multi-paragraph) không bao giờ cắt mất dòng đầu/cuối hay đoạn cách dòng rộng
     * - Ước lượng góc nghiêng dòng chữ & chiếu 4 góc bám phối cảnh + đệm an toàn cho dấu Mai xiêng
     */
    fun detectTextQuad(imageBytes: ByteArray, quarterTurns: Int, mode: String = "text"): List<Double> {{
        val raw = decodeExifAwareBitmap(imageBytes)
            ?: return listOf(0.05, 0.06, 0.95, 0.06, 0.95, 0.94, 0.05, 0.94)
        val rot = rotateBitmap(raw, quarterTurns)
        val targetMax = 720
        val sc = min(1f, min(targetMax.toFloat() / max(1, rot.width), targetMax.toFloat() / max(1, rot.height)))
        val sw = max(48, (rot.width * sc).toInt())
        val sh = max(48, (rot.height * sc).toInt())
        val small = Bitmap.createScaledBitmap(rot, sw, sh, true)
        if (small != rot) rot.recycle()

        val px = IntArray(sw * sh)
        small.getPixels(px, 0, sw, 0, 0, sw, sh)
        small.recycle()

        if (mode == "page") {{
            return detectPageQuad(px, sw, sh)
        }}

        // 1. Xác định mặt nạ giấy (nếu ảnh có nền bàn/tay/viền tối xung quanh)
        val paperMask = buildPaperMask(px, sw, sh)

        // 2. Xóa ô ly vở (kẻ liền + kẻ nét đứt) + tách nét mực sạch
        val cleaned = cleanNotebookPaper(px, sw, sh)
        val bw = cleaned.bw
        val bg = cleaned.bg
        val paperFloor = max(134f, cleaned.paperBg * 0.78f)

        val visited = ByteArray(sw * sh)
        val queue = IntArray(sw * sh)
        data class Box(val x0: Int, val y0: Int, val x1: Int, val y1: Int, val cx: Float, val cy: Float, val area: Int)
        val chars = ArrayList<Box>()
        val mx = max(2, (sw * 0.015f).toInt())
        val my = max(2, (sh * 0.015f).toInt())

        for (y in my until sh - my) {{
            val off = y * sw
            for (x in mx until sw - mx) {{
                val idx = off + x
                if (bw[idx].toInt() == 1 && visited[idx].toInt() == 0) {{
                    var head = 0; var tail = 0
                    queue[tail++] = idx
                    visited[idx] = 1
                    var x0 = x; var x1 = x; var y0 = y; var y1 = y
                    var cnt = 0
                    var bgSum = 0f
                    var inPaperCnt = 0
                    while (head < tail) {{
                        val cur = queue[head++]
                        val cx = cur % sw
                        val cy = cur / sw
                        cnt++
                        bgSum += bg[cur]
                        if (paperMask == null || paperMask[cur].toInt() == 1) inPaperCnt++
                        if (cx < x0) x0 = cx; if (cx > x1) x1 = cx
                        if (cy < y0) y0 = cy; if (cy > y1) y1 = cy
                        for (dy in -1..1) {{
                            val ny = cy + dy
                            if (ny < 0 || ny >= sh) continue
                            val nOff = ny * sw
                            for (dx in -1..1) {{
                                val nx = cx + dx
                                if (nx < 0 || nx >= sw) continue
                                val nIdx = nOff + nx
                                if (bw[nIdx].toInt() == 1 && visited[nIdx].toInt() == 0) {{
                                    visited[nIdx] = 1
                                    queue[tail++] = nIdx
                                }}
                            }}
                        }}
                    }}
                    // Bỏ nét nằm ngoài trang giấy (mép bàn, ngón tay, viền máy)
                    if (paperMask != null && inPaperCnt < cnt * 0.60f) continue
                    val cw = x1 - x0 + 1
                    val ch = y1 - y0 + 1
                    // Bỏ khối dài xuyên suốt viền ảnh (mép bàn / gáy vở / thanh điều hướng)
                    if ((x0 <= mx && x1 >= sw - mx - 1) || (y0 <= my && y1 >= sh - my - 1)) continue
                    if (x0 <= mx || x1 >= sw - mx - 1 || y0 <= my || y1 >= sh - my - 1) {{
                        if (cw > sw * 0.16f || ch > sh * 0.16f) continue
                    }}
                    if (bgSum / max(1, cnt) < paperFloor) continue
                    if (cnt < 8 || ch < 4 || cw < 2 || cw > sw * 0.55f || ch > sh * 0.55f) continue
                    val ar = cw.toFloat() / max(1, ch)
                    if (ar > 5.0f || ar < 0.12f) continue
                    chars.add(Box(x0, y0, x1, y1, (x0 + x1) * 0.5f, (y0 + y1) * 0.5f, cw * ch))
                }}
            }}
        }}

        if (chars.size < 2) {{
            return detectPageQuad(px, sw, sh)
        }}

        // 3. Gom cụm đa đoạn (multi-cluster) thích nghi theo chiều cao chữ trung vị
        val sortedCh = chars.map {{ it.y1 - it.y0 + 1 }}.sorted()
        val medCharH = sortedCh[sortedCh.size / 2].toFloat().coerceIn(6f, sh * 0.16f)
        val linkX = (medCharH * 2.8f).coerceIn(sw * 0.055f, sw * 0.24f)
        val linkY = (medCharH * 2.2f).coerceIn(sh * 0.065f, sh * 0.24f)

        data class Cluster(
            val boxes: ArrayList<Box>,
            val score: Double,
            val medH: Float,
            val x0: Int, val y0: Int, val x1: Int, val y1: Int
        )
        val nC = chars.size
        val seen = BooleanArray(nC)
        val cQueue = IntArray(nC)
        val clusters = ArrayList<Cluster>()
        for (i in 0 until nC) {{
            if (seen[i]) continue
            var hq = 0; var tq = 0
            cQueue[tq++] = i
            seen[i] = true
            val cl = ArrayList<Box>()
            var areaSum = 0.0
            var cx0 = sw; var cx1 = 0; var cy0 = sh; var cy1 = 0
            var sx = 0.0; var sy = 0.0
            while (hq < tq) {{
                val u = cQueue[hq++]
                val bu = chars[u]
                cl.add(bu)
                areaSum += bu.area.toDouble()
                sx += bu.cx; sy += bu.cy
                if (bu.x0 < cx0) cx0 = bu.x0; if (bu.x1 > cx1) cx1 = bu.x1
                if (bu.y0 < cy0) cy0 = bu.y0; if (bu.y1 > cy1) cy1 = bu.y1
                for (v in 0 until nC) {{
                    if (!seen[v]) {{
                        val bv = chars[v]
                        if (abs(bu.cx - bv.cx) <= linkX && abs(bu.cy - bv.cy) <= linkY) {{
                            seen[v] = true
                            cQueue[tq++] = v
                        }}
                    }}
                }}
            }}
            val mxC = (sx / cl.size - sw * 0.5) / (sw * 0.5)
            val myC = (sy / cl.size - sh * 0.5) / (sh * 0.5)
            val centerW = (1.20 - 0.30 * (mxC * mxC + myC * myC)).coerceIn(0.65, 1.20)
            val clScore = areaSum * (cl.size + 2.0) * centerW
            val hs = cl.map {{ it.y1 - it.y0 + 1 }}.sorted()
            val clMedH = hs[hs.size / 2].toFloat()
            clusters.add(Cluster(cl, clScore, clMedH, cx0, cy0, cx1, cy1))
        }}

        if (clusters.isEmpty()) {{
            return detectPageQuad(px, sw, sh)
        }}

        clusters.sortByDescending {{ it.score }}
        val primary = clusters[0]
        if (primary.boxes.size < 2 && clusters.size < 2) {{
            return detectPageQuad(px, sw, sh)
        }}

        // Giữ cụm chính + TẤT CẢ các đoạn/dòng chữ hợp lệ khác (không cắt mất đoạn cách dòng rộng)
        val kept = ArrayList<Box>(primary.boxes)
        var mainX0 = primary.x0
        var mainX1 = primary.x1
        for (ci in 1 until clusters.size) {{
            val c = clusters[ci]
            val sameScale = c.medH in (primary.medH * 0.38f)..(primary.medH * 2.5f)
            val horizOverlap = c.x1 >= mainX0 - sw * 0.14f && c.x0 <= mainX1 + sw * 0.14f
            val strongCluster = c.boxes.size >= 3 && c.score >= primary.score * 0.045
            val alignedLine = c.boxes.size >= 2 && sameScale && horizOverlap
            if (strongCluster || alignedLine) {{
                kept.addAll(c.boxes)
                if (c.x0 < mainX0) mainX0 = c.x0
                if (c.x1 > mainX1) mainX1 = c.x1
            }}
        }}

        // 4. Ước lượng góc nghiêng dòng chữ chủ đạo bằng trung vị độ dốc các cặp chữ kề nhau
        val slopes = ArrayList<Double>()
        val sortedByX = kept.sortedBy {{ it.cx }}
        for (i in sortedByX.indices) {{
            val a = sortedByX[i]
            var found = 0
            for (j in i + 1 until sortedByX.size) {{
                val b = sortedByX[j]
                val dx = b.cx - a.cx
                if (dx > medCharH * 6.0f) break
                if (dx < medCharH * 0.8f) continue
                val dy = b.cy - a.cy
                if (abs(dy) <= dx * 0.25f && abs(dy) <= medCharH * 0.75f) {{
                    slopes.add((dy / dx).toDouble())
                    found++
                    if (found >= 2) break
                }}
            }}
        }}
        val angleRad = if (slopes.size >= 6) {{
            slopes.sort()
            val medSlope = slopes[slopes.size / 2].coerceIn(-0.21, 0.21) // giới hạn ±12°
            val a = atan2(medSlope, 1.0)
            if (abs(a) < Math.toRadians(0.8)) 0.0 else a
        }} else 0.0

        val cosA = cos(angleRad)
        val sinA = sin(angleRad)
        val cxAll = kept.sumOf {{ it.cx.toDouble() }} / kept.size
        val cyAll = kept.sumOf {{ it.cy.toDouble() }} / kept.size

        // Chiếu toàn bộ các hộp chữ sang hệ trục (u, v) bám theo góc nghiêng dòng chữ
        val uMins = ArrayList<Double>(kept.size)
        val uMaxs = ArrayList<Double>(kept.size)
        val vMins = ArrayList<Double>(kept.size)
        val vMaxs = ArrayList<Double>(kept.size)
        for (b in kept) {{
            val bx = doubleArrayOf(b.x0.toDouble(), b.x1.toDouble(), b.x1.toDouble(), b.x0.toDouble())
            val by = doubleArrayOf(b.y0.toDouble(), b.y0.toDouble(), b.y1.toDouble(), b.y1.toDouble())
            var bu0 = Double.POSITIVE_INFINITY; var bu1 = Double.NEGATIVE_INFINITY
            var bv0 = Double.POSITIVE_INFINITY; var bv1 = Double.NEGATIVE_INFINITY
            for (k in 0..3) {{
                val dx = bx[k] - cxAll
                val dy = by[k] - cyAll
                val u = dx * cosA + dy * sinA
                val v = -dx * sinA + dy * cosA
                if (u < bu0) bu0 = u; if (u > bu1) bu1 = u
                if (v < bv0) bv0 = v; if (v > bv1) bv1 = v
            }}
            uMins.add(bu0); uMaxs.add(bu1); vMins.add(bv0); vMaxs.add(bv1)
        }}
        uMins.sort(); uMaxs.sort(); vMins.sort(); vMaxs.sort()

        // Lọc 1 chấm nhiễu cô lập cực xa mép nếu có >= 25 nét chữ
        fun robustMin(arr: List<Double>, gapThr: Double): Double {{
            if (arr.size >= 25 && (arr[1] - arr[0]) > gapThr) return arr[1]
            return arr[0]
        }}
        fun robustMax(arr: List<Double>, gapThr: Double): Double {{
            val last = arr.size - 1
            if (arr.size >= 25 && (arr[last] - arr[last - 1]) > gapThr) return arr[last - 1]
            return arr[last]
        }}
        val outlierGap = (medCharH * 4.5).coerceAtLeast(sw * 0.08)
        val uMin = robustMin(uMins, outlierGap)
        val uMax = robustMax(uMaxs, outlierGap)
        val vMin = robustMin(vMins, outlierGap)
        val vMax = robustMax(vMaxs, outlierGap)

        // Đệm an toàn theo cỡ chữ thực tế để không cắt mất dấu Mai xiêng (꪿, ꫁) và dấu trên/dưới
        val padX = max(sw * 0.024, medCharH * 1.0)
        val padTop = max(sh * 0.032, medCharH * 1.35)
        val padBot = max(sh * 0.028, medCharH * 1.10)

        var rU0 = uMin - padX
        var rU1 = uMax + padX
        var rV0 = vMin - padTop
        var rV1 = vMax + padBot
        // Đảm bảo kích thước khung tối thiểu >= 8% ảnh (không bó cứng 0.45/0.55 như bản cũ)
        if (rU1 - rU0 < sw * 0.08) {{
            val mid = (rU0 + rU1) * 0.5
            rU0 = mid - sw * 0.04; rU1 = mid + sw * 0.04
        }}
        if (rV1 - rV0 < sh * 0.08) {{
            val mid = (rV0 + rV1) * 0.5
            rV0 = mid - sh * 0.04; rV1 = mid + sh * 0.04
        }}

        fun toImgNorm(u: Double, v: Double): Pair<Double, Double> {{
            val x = cxAll + u * cosA - v * sinA
            val y = cyAll + u * sinA + v * cosA
            return Pair((x / sw).coerceIn(0.005, 0.995), (y / sh).coerceIn(0.005, 0.995))
        }}
        val rawPts = listOf(
            toImgNorm(rU0, rV0),
            toImgNorm(rU1, rV0),
            toImgNorm(rU1, rV1),
            toImgNorm(rU0, rV1)
        )
        val ordered = orderQuadPoints(rawPts)
        return listOf(
            ordered[0].first, ordered[0].second,
            ordered[1].first, ordered[1].second,
            ordered[2].first, ordered[2].second,
            ordered[3].first, ordered[3].second
        )
    }}

    /**
     * Phát hiện 4 góc trang giấy kiểu CamScanner (v1.0.45):
     * Mặt nạ giấy theo độ sáng + ít bão hòa màu + đóng hình thái học -> Bao lồi Andrew's Monotone Chain
     * -> Rút gọn đa giác về đúng 4 đỉnh tối ưu (loại đỉnh có diện tích tam giác nhỏ nhất).
     */
    private fun detectPageQuad(px: IntArray, w: Int, h: Int): List<Double> {{
        val mask = buildPaperMask(px, w, h)
            ?: return listOf(0.03, 0.03, 0.97, 0.03, 0.97, 0.97, 0.03, 0.97)

        // Thu thập các điểm biên của vùng giấy
        val boundary = ArrayList<Pair<Int, Int>>()
        for (y in 0 until h) {{
            val off = y * w
            var firstX = -1
            var lastX = -1
            for (x in 0 until w) {{
                if (mask[off + x].toInt() == 1) {{
                    if (firstX < 0) firstX = x
                    lastX = x
                }}
            }}
            if (firstX >= 0) {{
                boundary.add(Pair(firstX, y))
                if (lastX != firstX) boundary.add(Pair(lastX, y))
            }}
        }}
        if (boundary.size < 4) {{
            return listOf(0.04, 0.05, 0.96, 0.05, 0.96, 0.95, 0.04, 0.95)
        }}

        // Bao lồi 2D (Andrew's monotone chain)
        boundary.sortWith(compareBy<Pair<Int, Int>> {{ it.first }}.thenBy {{ it.second }})
        fun cross(o: Pair<Int, Int>, a: Pair<Int, Int>, b: Pair<Int, Int>): Long {{
            return (a.first - o.first).toLong() * (b.second - o.second).toLong() -
                (a.second - o.second).toLong() * (b.first - o.first).toLong()
        }}
        val lower = ArrayList<Pair<Int, Int>>()
        for (p in boundary) {{
            while (lower.size >= 2 && cross(lower[lower.size - 2], lower[lower.size - 1], p) <= 0L) {{
                lower.removeAt(lower.size - 1)
            }}
            lower.add(p)
        }}
        val upper = ArrayList<Pair<Int, Int>>()
        for (i in boundary.indices.reversed()) {{
            val p = boundary[i]
            while (upper.size >= 2 && cross(upper[upper.size - 2], upper[upper.size - 1], p) <= 0L) {{
                upper.removeAt(upper.size - 1)
            }}
            upper.add(p)
        }}
        lower.removeAt(lower.size - 1)
        upper.removeAt(upper.size - 1)
        val hull = ArrayList<Pair<Double, Double>>(lower.size + upper.size)
        for (p in lower) hull.add(Pair(p.first.toDouble(), p.second.toDouble()))
        for (p in upper) hull.add(Pair(p.first.toDouble(), p.second.toDouble()))

        if (hull.size < 4) {{
            return listOf(0.04, 0.05, 0.96, 0.05, 0.96, 0.95, 0.04, 0.95)
        }}

        // Rút gọn bao lồi về đúng 4 góc trang giấy bằng cách loại dần đỉnh có diện tích tam giác nhỏ nhất
        while (hull.size > 4) {{
            var minArea = Double.POSITIVE_INFINITY
            var removeIdx = 0
            val m = hull.size
            for (i in 0 until m) {{
                val prev = hull[(i + m - 1) % m]
                val curr = hull[i]
                val next = hull[(i + 1) % m]
                val triArea = abs(
                    (curr.first - prev.first) * (next.second - prev.second) -
                    (curr.second - prev.second) * (next.first - prev.first)
                )
                if (triArea < minArea) {{
                    minArea = triArea
                    removeIdx = i
                }}
            }}
            hull.removeAt(removeIdx)
        }}

        val normPts = orderQuadPoints(hull.map {{ Pair(it.first / w, it.second / h) }})
        if (!isConvexQuad(normPts)) {{
            return listOf(0.04, 0.05, 0.96, 0.05, 0.96, 0.95, 0.04, 0.95)
        }}

        // Co nhẹ 1% vào trong để cắt bỏ viền mép giấy rách/bóng
        val cx = normPts.sumOf {{ it.first }} / 4.0
        val cy = normPts.sumOf {{ it.second }} / 4.0
        val inset = 0.012
        val pulled = normPts.map {{ (pxv, pyv) ->
            Pair(
                (pxv + (cx - pxv) * inset).coerceIn(0.005, 0.995),
                (pyv + (cy - pyv) * inset).coerceIn(0.005, 0.995)
            )
        }}
        return listOf(
            pulled[0].first, pulled[0].second,
            pulled[1].first, pulled[1].second,
            pulled[2].first, pulled[2].second,
            pulled[3].first, pulled[3].second
        )
    }}

    /**
     * Duỗi thẳng phối cảnh 4 góc (Matrix.setPolyToPoly) chuẩn hóa EXIF + cân thẳng góc nghiêng nhẹ
     * + làm phẳng ánh sáng nền giấy nhẹ nhàng (KHÔNG cắt ngưỡng nhị phân sớm để giữ 100% nét viết tay mảnh cho bước OCR).
     */
    fun warpAndEnhanceDocument(
        imageBytes: ByteArray,
        quarterTurns: Int,
        corners: List<Double>,
        enhance: Boolean
    ): ByteArray {{
        val raw = decodeExifAwareBitmap(imageBytes) ?: return imageBytes
        val rot = rotateBitmap(raw, quarterTurns)
        val rw = rot.width.toFloat()
        val rh = rot.height.toFloat()

        // Chuẩn hóa & kiểm tra tứ giác lồi (tránh lỗi khi người dùng kéo chéo góc)
        val rawPts = listOf(
            Pair(corners[0].coerceIn(0.0, 1.0), corners[1].coerceIn(0.0, 1.0)),
            Pair(corners[2].coerceIn(0.0, 1.0), corners[3].coerceIn(0.0, 1.0)),
            Pair(corners[4].coerceIn(0.0, 1.0), corners[5].coerceIn(0.0, 1.0)),
            Pair(corners[6].coerceIn(0.0, 1.0), corners[7].coerceIn(0.0, 1.0))
        )
        val validPts = orderQuadPoints(rawPts).let {{ ord ->
            if (isConvexQuad(ord)) ord else {{
                val minX = rawPts.minOf {{ it.first }}
                val maxX = rawPts.maxOf {{ it.first }}
                val minY = rawPts.minOf {{ it.second }}
                val maxY = rawPts.maxOf {{ it.second }}
                listOf(Pair(minX, minY), Pair(maxX, minY), Pair(maxX, maxY), Pair(minX, maxY))
            }}
        }}

        val x0 = (validPts[0].first * rw).toFloat()
        val y0 = (validPts[0].second * rh).toFloat()
        val x1 = (validPts[1].first * rw).toFloat()
        val y1 = (validPts[1].second * rh).toFloat()
        val x2 = (validPts[2].first * rw).toFloat()
        val y2 = (validPts[2].second * rh).toFloat()
        val x3 = (validPts[3].first * rw).toFloat()
        val y3 = (validPts[3].second * rh).toFloat()

        val topW = sqrt(((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0)).toDouble()).toFloat()
        val botW = sqrt(((x2 - x3) * (x2 - x3) + (y2 - y3) * (y2 - y3)).toDouble()).toFloat()
        val leftH = sqrt(((x3 - x0) * (x3 - x0) + (y3 - y0) * (y3 - y0)).toDouble()).toFloat()
        val rightH = sqrt(((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1)).toDouble()).toFloat()

        var outW = max(64, max(topW, botW).toInt())
        var outH = max(64, max(leftH, rightH).toInt())
        val maxSide = 2400
        if (outW > maxSide || outH > maxSide) {{
            val s = min(maxSide.toFloat() / outW, maxSide.toFloat() / outH)
            outW = max(64, (outW * s).toInt())
            outH = max(64, (outH * s).toInt())
        }}

        val srcPts = floatArrayOf(x0, y0, x1, y1, x2, y2, x3, y3)
        val dstPts = floatArrayOf(0f, 0f, outW.toFloat(), 0f, outW.toFloat(), outH.toFloat(), 0f, outH.toFloat())
        val matrix = Matrix()
        matrix.setPolyToPoly(srcPts, 0, dstPts, 0, 4)

        var warped = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(warped)
        canvas.drawColor(Color.WHITE)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        canvas.drawBitmap(rot, matrix, paint)
        rot.recycle()

        // Tự động cân thẳng thêm góc nghiêng nhỏ còn sót lại sau khi cắt
        warped = autoDeskewBitmap(warped)
        val fw = warped.width
        val fh = warped.height

        if (enhance) {{
            // Làm phẳng bóng đổ & sáng nền giấy KHÔNG phá hủy nét viết tay mảnh (giữ sắc độ xám mượt cho OCR)
            val px = IntArray(fw * fh)
            warped.getPixels(px, 0, fw, 0, 0, fw, fh)
            val n = fw * fh
            val lum = FloatArray(n)
            for (i in 0 until n) {{
                val p = px[i]
                lum[i] = 0.299f * ((p shr 16) and 0xFF) + 0.587f * ((p shr 8) and 0xFF) + 0.114f * (p and 0xFF)
            }}
            // Ước lượng nền sáng cục bộ bằng sliding-window max bán kính lớn (không bị ảnh hưởng bởi chữ)
            val bgK = (min(fw, fh) / 14).coerceIn(25, 111) or 1
            val bgTmp = FloatArray(n)
            val bg = FloatArray(n)
            val lineIn = FloatArray(max(fw, fh))
            val lineOut = FloatArray(max(fw, fh))
            for (y in 0 until fh) {{
                val off = y * fw
                for (x in 0 until fw) lineIn[x] = lum[off + x]
                morph1D(lineIn, fw, bgK, true, lineOut)
                for (x in 0 until fw) bgTmp[off + x] = lineOut[x]
            }}
            for (x in 0 until fw) {{
                for (y in 0 until fh) lineIn[y] = bgTmp[y * fw + x]
                morph1D(lineIn, fh, bgK, true, lineOut)
                for (y in 0 until fh) bg[y * fw + x] = lineOut[y]
            }}
            for (i in 0 until n) {{
                val p = px[i]
                val r = (p shr 16) and 0xFF
                val g = (p shr 8) and 0xFF
                val b = p and 0xFF
                val localBg = max(90f, bg[i])
                val ratio = (lum[i] / localBg).coerceIn(0f, 1.05f)
                // Tẩy sạch ô li xanh mờ vở học sinh & nền highlight xám nhạt ngay từ bước làm sáng ảnh (giữ nguyên màu mực bút!)
                val isPaleGridOrTint = (ratio >= 0.80f && (b - r) >= 8) ||
                    (ratio >= 0.885f) ||
                    (ratio >= 0.83f && abs(b - r) <= 10 && lum[i] > 155f)
                if (isPaleGridOrTint) {{
                    px[i] = Color.WHITE
                }} else {{
                    val stretched = ((ratio - 0.10f) / 0.785f * 255f).coerceIn(0f, 255f)
                    val gain = stretched / max(1f, lum[i])
                    val nr = (r * gain).toInt().coerceIn(0, 255)
                    val ng = (g * gain).toInt().coerceIn(0, 255)
                    val nb = (b * gain).toInt().coerceIn(0, 255)
                    px[i] = Color.rgb(nr, ng, nb)
                }}
            }}
            warped.setPixels(px, 0, fw, 0, 0, fw, fh)
        }}

        val upright = autoOrientHorizontal(warped)
        if (upright !== warped) warped.recycle()
        val baos = ByteArrayOutputStream()
        upright.compress(Bitmap.CompressFormat.PNG, 95, baos)
        upright.recycle()
        return baos.toByteArray()
    }}

    /**
     * Tự động phát hiện trang chữ bị chụp ngang (dòng chữ chạy dọc) dựa trên phương sai hình chiếu ngang/dọc
     * và tự xoay ngược 90° về nằm ngang trước khi nhận diện OCR.
     */
    private fun autoOrientHorizontal(src: Bitmap): Bitmap {{
        val maxDim = 320
        val scale = min(1f, maxDim.toFloat() / max(src.width, src.height).toFloat())
        val sw = max(32, (src.width * scale).toInt())
        val sh = max(32, (src.height * scale).toInt())
        val small = if (sw < src.width || sh < src.height) {{
            Bitmap.createScaledBitmap(src, sw, sh, true)
        }} else src
        val px = IntArray(sw * sh)
        small.getPixels(px, 0, sw, 0, 0, sw, sh)
        if (small !== src) small.recycle()

        val hProj = FloatArray(sh)
        val vProj = FloatArray(sw)
        var totalInk = 0
        for (y in 0 until sh) {{
            val off = y * sw
            for (x in 0 until sw) {{
                val c = px[off + x]
                val lum = (((c shr 16) and 0xFF) * 77 + ((c shr 8) and 0xFF) * 150 + (c and 0xFF) * 29) shr 8
                if (lum < 175) {{
                    hProj[y] += 1f
                    vProj[x] += 1f
                    totalInk++
                }}
            }}
        }}
        if (totalInk < 80) return src

        fun profileScore(arr: FloatArray): Float {{
            var sum = 0f
            for (v in arr) sum += v
            val mean = sum / max(1, arr.size)
            if (mean <= 0.1f) return 0f
            var varSum = 0f
            for (v in arr) {{
                val d = v - mean
                varSum += d * d
            }}
            return (varSum / arr.size) / (mean * mean)
        }}

        val hScore = profileScore(hProj)
        val vScore = profileScore(vProj)
        // Khi ảnh xoay 90° (dòng chữ chạy dọc), phương sai hình chiếu dọc vượt trội rõ rệt so với ngang
        return if (vScore > hScore * 1.32f) {{
            rotateBitmap(src, 3)
        }} else {{
            src
        }}
    }}

    fun rotateImageBytes(imageBytes: ByteArray, quarterTurns: Int): ByteArray {{
        val raw = BitmapFactory.decodeByteArray(imageBytes, 0, imageBytes.size) ?: return imageBytes
        val rot = rotateBitmap(raw, quarterTurns)
        if (rot !== raw) raw.recycle()
        val baos = ByteArrayOutputStream()
        rot.compress(Bitmap.CompressFormat.PNG, 95, baos)
        rot.recycle()
        return baos.toByteArray()
    }}

    private data class MlWord(val text: String, val box: Rect, var used: Boolean = false)

    private fun hasVietnameseDiacritic(s: String): Boolean {{
        for (ch in s) {{
            val c = ch.code
            if (c in 0x00C0..0x024F || c in 0x1E00..0x1EFF) return true
        }}
        return false
    }}

    private fun isValidVietLatinToken(s: String): Boolean {{
        val t = s.trim()
        if (t.isEmpty()) return false
        var letters = 0
        var vowels = 0
        var digits = 0
        for (ch in t) {{
            val lc = ch.lowercaseChar()
            if (ch.isLetter()) {{
                letters++
                if (lc in "aeiouyăâêôơưàáảãạằắẳẵặầấẩẫậèéẻẽẹềếểễệìíỉĩịòóỏõọồốổỗộờớởỡợùúủũụừứửữựỳýỷỹỵ") {{
                    vowels++
                }}
            }} else if (ch.isDigit()) {{
                digits++
            }}
        }}
        if (letters == 0) return digits > 0
        if (hasVietnameseDiacritic(t)) return true
        // Từ Latin/Việt không dấu hợp lệ cần có nguyên âm (loại chuỗi vô nghĩa như "XOU", "UOH", "VNH" từ ML Kit đọc nhầm chữ Thái)
        if (letters == 1) return t.lowercase() in setOf("a", "o", "i", "u", "e", "y")
        return vowels > 0 && letters >= (t.length * 0.6f).toInt()
    }}

    private fun runMlKitVietnamese(bmp: Bitmap): List<MlWord> {{
        val out = ArrayList<MlWord>()
        try {{
            val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            val visionText = Tasks.await(recognizer.process(InputImage.fromBitmap(bmp, 0)), 8, TimeUnit.SECONDS)
            for (block in visionText.textBlocks) {{
                for (line in block.lines) {{
                    for (el in line.elements) {{
                        val box = el.boundingBox ?: continue
                        val txt = el.text.trim()
                        if (txt.isNotEmpty()) {{
                            out.add(MlWord(txt, box))
                        }}
                    }}
                }}
            }}
            try {{ recognizer.close() }} catch (_: Exception) {{}}
        }} catch (_: Exception) {{}}
        return out
    }}

    /**
     * Tự động cân thẳng góc nghiêng nhẹ (±1.5° đến ±6°) cho ảnh chụp vở/tài liệu bị nghiêng tay
     * bằng phương sai hình chiếu ngang (Horizontal Projection Variance) trên ảnh thu nhỏ (<20ms).
     * Chỉ xoay khi cải thiện phương sai >= 12% để tuyệt đối không làm lệch ảnh thẳng.
     */
    private fun autoDeskewBitmap(src: Bitmap): Bitmap {{
        if (src.width < 160 || src.height < 100) return src
        val previewMax = 420
        val sc = min(previewMax.toFloat() / src.width, previewMax.toFloat() / src.height).coerceAtMost(1f)
        val pw = max(48, (src.width * sc).toInt())
        val ph = max(36, (src.height * sc).toInt())
        val small = Bitmap.createScaledBitmap(src, pw, ph, true)
        val px = IntArray(pw * ph)
        small.getPixels(px, 0, pw, 0, 0, pw, ph)
        if (small != src) small.recycle()

        val lum = FloatArray(pw * ph)
        val integ = DoubleArray((pw + 1) * (ph + 1))
        for (y in 0 until ph) {{
            var rowSum = 0.0
            val off = y * pw
            val iyOff = (y + 1) * (pw + 1)
            val iyPrev = y * (pw + 1)
            for (x in 0 until pw) {{
                val p = px[off + x]
                val v = 0.299f * ((p shr 16) and 0xFF) + 0.587f * ((p shr 8) and 0xFF) + 0.114f * (p and 0xFF)
                lum[off + x] = v
                rowSum += v.toDouble()
                integ[iyOff + x + 1] = integ[iyPrev + x + 1] + rowSum
            }}
        }}
        val rad = max(8, min(pw, ph) / 18)
        val diff = FloatArray(pw * ph)
        val diffHist = IntArray(256)
        for (y in 0 until ph) {{
            val y1 = max(0, y - rad)
            val y2 = min(ph - 1, y + rad)
            val off = y * pw
            for (x in 0 until pw) {{
                val x1 = max(0, x - rad)
                val x2 = min(pw - 1, x + rad)
                val cnt = (x2 - x1 + 1) * (y2 - y1 + 1)
                val sum = integ[(y2 + 1) * (pw + 1) + (x2 + 1)] -
                    integ[y1 * (pw + 1) + (x2 + 1)] -
                    integ[(y2 + 1) * (pw + 1) + x1] +
                    integ[y1 * (pw + 1) + x1]
                val d = max(0f, (sum / cnt).toFloat() - lum[off + x])
                diff[off + x] = d
                diffHist[d.toInt().coerceIn(0, 255)]++
            }}
        }}
        var acc = 0
        val tgt92 = ((pw * ph) * 0.92).toInt()
        var p92 = 30f
        for (v in 0..255) {{
            acc += diffHist[v]
            if (acc >= tgt92) {{
                p92 = v.toFloat()
                break
            }}
        }}
        val thr = max(14f, p92 * 0.45f)
        val inkX = IntArray(pw * ph)
        val inkY = IntArray(pw * ph)
        var inkCount = 0
        for (y in 2 until ph - 2) {{
            val off = y * pw
            for (x in 2 until pw - 2) {{
                if (diff[off + x] > thr) {{
                    inkX[inkCount] = x
                    inkY[inkCount] = y
                    inkCount++
                }}
            }}
        }}
        if (inkCount < 60) return src

        val cx = pw * 0.5
        val cy = ph * 0.5
        val padHist = max(40, pw / 3)
        val hist = IntArray(ph + padHist * 2)

        fun scoreAngle(deg: Float): Double {{
            val radA = Math.toRadians(deg.toDouble())
            val sinA = kotlin.math.sin(radA)
            val cosA = kotlin.math.cos(radA)
            hist.fill(0)
            for (i in 0 until inkCount) {{
                val dx = inkX[i] - cx
                val dy = inkY[i] - cy
                val ny = (dx * sinA + dy * cosA + cy).toInt() + padHist
                if (ny in hist.indices) hist[ny]++
            }}
            var sumSq = 0.0
            for (v in hist) {{
                if (v > 0) sumSq += v.toDouble() * v.toDouble()
            }}
            return sumSq
        }}

        val baseScore = scoreAngle(0f)
        var bestAngle = 0f
        var bestScore = baseScore
        var a = -18f
        while (a <= 18.01f) {{
            val s = scoreAngle(a)
            if (s > bestScore) {{
                bestScore = s
                bestAngle = a
            }}
            a += 1.5f
        }}
        var fa = bestAngle - 1.5f
        val faEnd = bestAngle + 1.51f
        while (fa <= faEnd) {{
            val s = scoreAngle(fa)
            if (s > bestScore) {{
                bestScore = s
                bestAngle = fa
            }}
            fa += 0.25f
        }}
        if (kotlin.math.abs(bestAngle) < 0.4f || bestScore < baseScore * 1.04) {{
            return src
        }}

        val out = Bitmap.createBitmap(src.width, src.height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        canvas.drawColor(Color.WHITE)
        val matrix = Matrix()
        matrix.postRotate(bestAngle, src.width * 0.5f, src.height * 0.5f)
        canvas.drawBitmap(src, matrix, Paint(Paint.FILTER_BITMAP_FLAG))
        src.recycle()
        return out
    }}

    private var ortEnv: OrtEnvironment? = null
    private var ortSession: OrtSession? = null
    private var onnxVocab: List<String>? = null
    private var onnxSource: String = "none"
    private var dictQdExact: HashSet<String>? = null
    private var dictQdNoTone: HashSet<String>? = null
    private var dictSylsExact: HashSet<String>? = null
    private var dictSylsNoTone: HashSet<String>? = null
    private var dictQdByLen: Map<Int, List<String>>? = null
    private var dictAllByLen: Map<Int, List<String>>? = null
    private var dictBigrams: HashSet<String>? = null

    fun resetOnnxSession() {{
        try {{ ortSession?.close() }} catch (_: Exception) {{}}
        ortSession = null
        onnxVocab = null
        onnxSource = "none"
    }}

    private fun ensureDictSets(assets: AssetManager) {{
        if (dictSylsExact != null) return
        val qdExact = HashSet<String>()
        val qdNoTone = HashSet<String>()
        val exact = HashSet<String>()
        val noTone = HashSet<String>()
        val bigrams = HashSet<String>()
        try {{
            val raw = assets.open("flutter_assets/assets/data/thai_sonla_dictionary.json").bufferedReader().use {{ it.readText() }}
            val trimmed = raw.trim()
            val arr = if (trimmed.startsWith("{{")) JSONObject(trimmed).getJSONArray("entries") else JSONArray(trimmed)
            val vowelRegex = Regex("[aăâeêioôơuưyàáảãạằắẳẵặầấẩẫậèéẻẽẹềếểễệìíỉĩịòóỏõọồốổỗộờớởỡợùúủũụừứửữựỳýỷỹỵ]", RegexOption.IGNORE_CASE)
            for (i in 0 until arr.length()) {{
                val obj = arr.getJSONObject(i)
                val t = obj.optString("t", "").trim()
                if (t.isEmpty()) continue
                val isQd = obj.optString("s", "") == "chữ Thái Sơn La" || obj.optString("d", "") == "SL"
                val r = obj.optString("r", "").trim()
                val rToks = if (r.isNotEmpty()) r.split(Regex("\\\\s+")) else emptyList()
                val tToks = t.split(Regex("\\\\s+"))
                for (idx in tToks.indices) {{
                    val tok = tToks[idx]
                    if (tok.isEmpty()) continue
                    // Tuyệt đối không nạp phụ âm/ký tự đơn 1 chữ cái vào từ điển chấm điểm CTC
                    // (tránh lỗi beam search chèn dấu cách cắt vụn âm tiết như "ꪚꪱ ꪙ" thay vì "ꪚꪱꪙ")
                    if (tok.length == 1 && tok != "\uAADB" && tok != "\uAADC") continue
                    if (!isQd && idx < rToks.size && !vowelRegex.containsMatchIn(rToks[idx])) continue
                    val stripped = tok.replace("\uAABF", "").replace("\uAAC1", "")
                    if (isQd) {{
                        qdExact.add(tok)
                        qdNoTone.add(stripped)
                    }}
                    exact.add(tok)
                    noTone.add(stripped)
                    if (idx > 0 && tToks[idx - 1].length >= 2) {{
                        bigrams.add("${{tToks[idx - 1]}} $tok")
                    }}
                }}
            }}
        }} catch (_: Exception) {{}}
        dictQdExact = qdExact
        dictQdNoTone = qdNoTone
        dictSylsExact = exact
        dictSylsNoTone = noTone
        dictQdByLen = qdExact.filter {{ isValidQd1428Syllable(it) }}.groupBy {{ it.length }}
        dictAllByLen = exact.filter {{ isValidQd1428Syllable(it) }}.groupBy {{ it.length }}
        dictBigrams = bigrams
    }}

    private fun ensureOnnxLoaded(assets: AssetManager, filesDir: File?): Boolean {{
        if (ortSession != null && onnxVocab != null) return true
        return try {{
            var modelBytes: ByteArray? = null
            var vocabJson: String? = null
            var srcLabel = "none"
            if (filesDir != null) {{
                val mDir = File(filesDir, "ocr_models")
                val mf = File(mDir, "tai_ocr_ctc.onnx")
                val vf = File(mDir, "tai_ocr_vocab.json")
                if (mf.exists() && vf.exists()) {{
                    modelBytes = mf.readBytes()
                    vocabJson = vf.readText(Charsets.UTF_8)
                    srcLabel = "imported"
                }}
            }}
            if (modelBytes == null) {{
                try {{
                    modelBytes = assets.open("flutter_assets/assets/ocr/tai_ocr_ctc.onnx").use {{ it.readBytes() }}
                    vocabJson = assets.open("flutter_assets/assets/ocr/tai_ocr_vocab.json").bufferedReader().use {{ it.readText() }}
                    srcLabel = "bundled"
                }} catch (_: Exception) {{}}
            }}
            if (modelBytes == null || vocabJson == null) return false
            val vArr = JSONObject(vocabJson).getJSONArray("vocab")
            val vList = ArrayList<String>(vArr.length())
            for (i in 0 until vArr.length()) vList.add(vArr.getString(i))
            val env = ortEnv ?: OrtEnvironment.getEnvironment().also {{ ortEnv = it }}
            ortSession = env.createSession(modelBytes, OrtSession.SessionOptions())
            onnxVocab = vList
            onnxSource = srcLabel
            ensureDictSets(assets)
            true
        }} catch (_: Exception) {{
            resetOnnxSession()
            false
        }}
    }}

    fun getOnnxSource(assets: AssetManager, filesDir: File?): String {{
        ensureOnnxLoaded(assets, filesDir)
        return onnxSource
    }}

    private fun logSumExp(a: Float, b: Float): Float {{
        if (a == Float.NEGATIVE_INFINITY) return b
        if (b == Float.NEGATIVE_INFINITY) return a
        val m = max(a, b)
        return m + ln(1f + exp(-abs(a - b)))
    }}

    private fun scoreTaiWord(tok: String): Float {{
        if (tok.isEmpty()) return 0f
        val qdExact = dictQdExact
        val qdNoTone = dictQdNoTone
        val exact = dictSylsExact ?: return 0f
        val noTone = dictSylsNoTone ?: return 0f
        val firstCp = tok.codePointAt(0)
        if (firstCp == 0xAAB1 || firstCp == 0xAABA || firstCp == 0xAABD ||
            firstCp == 0xAAB0 || firstCp == 0xAAB2 || firstCp == 0xAAB3 ||
            firstCp == 0xAAB4 || firstCp == 0xAAB7 || firstCp == 0xAAB8 ||
            firstCp == 0xAABE || firstCp == 0xAABF || firstCp == 0xAAC1) {{
            return -2.5f
        }}
        if (tok.length == 1) {{
            return if (tok == "\uAADB" || tok == "\uAADC") 0.25f else -1.4f
        }}
        val stripped = tok.replace("\uAABF", "").replace("\uAAC1", "")
        // Luôn kèm phạt ranh giới khoảng trắng (-0.70f) để không bao giờ thưởng cho việc tách vụn 1 âm tiết thành 2 mảnh
        return when {{
            qdExact?.contains(tok) == true -> 0.25f
            exact.contains(tok) -> 0.10f
            qdNoTone?.contains(stripped) == true -> -0.05f
            noTone.contains(stripped) -> -0.20f
            else -> -0.70f
        }}
    }}

    private fun isTaiToneChar(s: String): Boolean {{
        return s == "\uAABF" || s == "\uAAC1"
    }}

    private fun isTaiCombiningChar(s: String): Boolean {{
        if (s.isEmpty()) return false
        val cp = s.codePointAt(0)
        return cp == 0xAAB0 || cp == 0xAAB2 || cp == 0xAAB3 ||
            cp == 0xAAB4 || cp == 0xAAB7 || cp == 0xAAB8 ||
            cp == 0xAABE || cp == 0xAABF || cp == 0xAAC1
    }}

    private fun isCombiningAnchor(s: String): Boolean {{
        if (s.isEmpty()) return false
        val cp = s.codePointAt(0)
        return cp in 0xAA80..0xAAAF || cp == 0xAAB1 || cp == 0xAAB5 ||
            cp == 0xAAB6 || cp == 0xAAB9 || cp == 0xAABA || cp == 0xAABB ||
            cp == 0xAABC || cp == 0xAABD || cp == 0xAAC0 || cp == 0xAAC2 ||
            isTaiCombiningChar(s)
    }}

    private fun stripOrphanCombiningMarks(raw: String): String {{
        if (raw.isEmpty()) return raw
        val sb = StringBuilder(raw.length)
        var prevCanAttach = false
        var i = 0
        while (i < raw.length) {{
            val cp = raw.codePointAt(i)
            val step = Character.charCount(cp)
            val chStr = raw.substring(i, i + step)
            val isComb = isTaiCombiningChar(chStr)
            if (isComb && !prevCanAttach) {{
                i += step
                continue
            }}
            sb.append(chStr)
            prevCanAttach = isCombiningAnchor(chStr)
            i += step
        }}
        return sb.toString()
    }}

    private fun repairSplitTaiSyllables(line: String): String {{
        val toks = line.split(Regex("\\\\s+")).filter {{ it.isNotEmpty() }}
        if (toks.size < 2) return line
        val qdExact = dictQdExact ?: emptySet()
        val qdNoTone = dictQdNoTone ?: emptySet()
        val exact = dictSylsExact ?: emptySet()
        val out = ArrayList<String>(toks.size)
        var i = 0
        while (i < toks.size) {{
            var merged = false
            for (k in 3 downTo 2) {{
                if (i + k <= toks.size) {{
                    val slice = toks.subList(i, i + k)
                    val hasFrag = slice.any {{ (it.length == 1 && it != "\uAADB" && it != "\uAADC") || !exact.contains(it) }}
                    if (hasFrag) {{
                        val cand = slice.joinToString("")
                        val candNt = cand.replace("\uAABF", "").replace("\uAAC1", "")
                        if (qdExact.contains(cand) || exact.contains(cand) || qdNoTone.contains(candNt)) {{
                            out.add(cand)
                            i += k
                            merged = true
                            break
                        }}
                    }}
                }}
            }}
            if (!merged) {{
                out.add(toks[i])
                i++
            }}
        }}
        return out.joinToString(" ")
    }}

    private val taiPreVowels = setOf('\uAAB5', '\uAAB6', '\uAAB9', '\uAABB', '\uAABC')
    private val taiLegalFinals = setOf('\uAA80', '\uAA89', '\uAA92', '\uAA99', '\uAA9A', '\uAAA3', '\uAAA5', '\uAAAB')
    private val taiToneChars = setOf('\uAABF', '\uAAC1')
    private val taiPostVowels = setOf('\uAAB0', '\uAAB1', '\uAAB2', '\uAAB3', '\uAAB4', '\uAAB7', '\uAAB8', '\uAABA', '\uAABD', '\uAABE')

    private val strokeConfusionPairs: HashSet<Int> by lazy {{
        val pairs = arrayOf(
            '\uAA80' to '\uAA81', '\uAA82' to '\uAA83', '\uAA89' to '\uAA8A', '\uAA8A' to '\uAA8B',
            '\uAA8E' to '\uAA8F', '\uAA92' to '\uAA93', '\uAA94' to '\uAA95', '\uAA96' to '\uAA97',
            '\uAA98' to '\uAA99', '\uAA9A' to '\uAA9B', '\uAA9C' to '\uAA9D', '\uAAA0' to '\uAAA1',
            '\uAAA2' to '\uAAA3', '\uAAA4' to '\uAAA5', '\uAAA8' to '\uAAA9', '\uAAAC' to '\uAAAD',
            '\uAAAE' to '\uAAAF', '\uAA9A' to '\uAA9C', '\uAA92' to '\uAA94', '\uAA89' to '\uAAAB',
            '\uAAB9' to '\uAAB5', '\uAABB' to '\uAABC', '\uAAB1' to '\uAABD', '\uAAB2' to '\uAAB3',
            '\uAABF' to '\uAAC1', '\uAAB7' to '\uAAB8', '\uAAB0' to '\uAAB7', '\uAA81' to '\uAA8F',
            '\uAA82' to '\uAA81', '\uAA8A' to '\uAA99', '\uAAA8' to '\uAAA5', '\uAA96' to '\uAA95',
            '\uAAA0' to '\uAA9C', '\uAA90' to '\uAA91', '\uAAA4' to '\uAAA8'
        )
        val set = HashSet<Int>(pairs.size * 2)
        for ((a, b) in pairs) {{
            set.add((a.code shl 16) or b.code)
            set.add((b.code shl 16) or a.code)
        }}
        set
    }}

    /// Kiểm định cấu trúc âm tiết:
    /// [Nguyên âm trước?] + Phụ âm đầu + [Đệm ꪫ?] + [Nguyên âm trên/dưới/sau + tối đa 1 dấu thanh] + [1 trong 8 âm cuối hợp lệ?]
    private fun isValidQd1428Syllable(tok: String): Boolean {{
        if (tok.isEmpty()) return false
        if (tok == "\uAADB" || tok == "\uAADC" || tok == "\uAADD") return true
        val core = tok.trimEnd('.', ',', ';', ':', '!', '?')
        if (core.isEmpty()) return false
        var i = 0
        val n = core.length
        if (i < n && core[i] in taiPreVowels) i++
        if (i >= n || core[i].code !in 0xAA80..0xAAAF) return false
        i++
        if (i < n && core[i] == '\uAAAB' && i + 1 < n && core[i + 1] in taiPostVowels) i++
        var toneCnt = 0
        var seenVowelsMask = 0
        var hasNasalVowel = false
        while (i < n && (core[i] in taiPostVowels || core[i] in taiToneChars)) {{
            val ch = core[i]
            if (ch in taiToneChars) {{
                toneCnt++
                if (toneCnt > 1) return false
            }} else {{
                val bit = 1 shl (ch.code - 0xAAB0)
                if ((seenVowelsMask and bit) != 0) return false
                seenVowelsMask = seenVowelsMask or bit
                if (ch == '\uAABD' || ch == '\uAABE') hasNasalVowel = true
            }}
            i++
        }}
        if (i < n) {{
            if (core[i] in taiLegalFinals && !hasNasalVowel) {{
                i++
                while (i < n && core[i] in taiToneChars) {{
                    toneCnt++
                    if (toneCnt > 1) return false
                    i++
                }}
            }} else {{
                return false
            }}
        }}
        return i == n
    }}

    private fun strokeWeightedDist(a: String, b: String, limit: Float): Float {{
        val la = a.length
        val lb = b.length
        if (abs(la - lb) > 1) return 9.9f
        var prev = FloatArray(lb + 1) {{ it * 0.65f }}
        var cur = FloatArray(lb + 1)
        for (i in 1..la) {{
            val ca = a[i - 1]
            cur[0] = i * 0.65f
            var rowMin = cur[0]
            val insDelA = if (ca in taiToneChars) 0.45f else 0.70f
            for (j in 1..lb) {{
                val cb = b[j - 1]
                val sub = when {{
                    ca == cb -> 0f
                    strokeConfusionPairs.contains((ca.code shl 16) or cb.code) -> 0.35f
                    else -> 1.0f
                }}
                val insDelB = if (cb in taiToneChars) 0.45f else 0.70f
                val v = min(prev[j - 1] + sub, min(prev[j] + insDelA, cur[j - 1] + insDelB))
                cur[j] = v
                if (v < rowMin) rowMin = v
            }}
            if (rowMin > limit) return 9.9f
            val tmp = prev
            prev = cur
            cur = tmp
        }}
        return prev[lb]
    }}

    /// Tầng 4.5: Kiểm định cấu trúc âm tiết chữ Thái Sơn La + sửa nhầm nét gần giống theo từ điển Sơn La
    private fun validateAndRepairTaiLine(line: String): String {{
        val toks = line.split(Regex("\\\\s+")).filter {{ it.isNotEmpty() }}
        if (toks.isEmpty()) return line
        val qdExact = dictQdExact ?: return line
        val exact = dictSylsExact ?: return line
        val qdByLen = dictQdByLen ?: return line
        val allByLen = dictAllByLen ?: return line
        val bigrams = dictBigrams ?: emptySet()
        val out = ArrayList<String>(toks.size)
        for (tok in toks) {{
            var core = tok
            var punct = ""
            while (core.isNotEmpty() && core.last() in ".,;:!?") {{
                punct = core.last() + punct
                core = core.dropLast(1)
            }}
            if (core.isEmpty() || qdExact.contains(core)) {{
                out.add(tok)
                continue
            }}
            val validStruct = isValidQd1428Syllable(core)
            if (exact.contains(core) && validStruct) {{
                out.add(tok)
                continue
            }}
            val prevWord = if (out.isNotEmpty()) out.last().trimEnd('.', ',', ';', ':', '!', '?') else ""
            var bestW: String? = null
            var bestD = (if (validStruct) 0.75f else 1.05f) + 0.01f
            val len = core.length
            for (l in intArrayOf(len, len - 1, len + 1)) {{
                val cands = qdByLen[l] ?: continue
                for (cand in cands) {{
                    val rawD = strokeWeightedDist(core, cand, bestD + 0.36f)
                    if (rawD > bestD + 0.36f) continue
                    val ctxBonus = if (prevWord.isNotEmpty() && bigrams.contains("$prevWord $cand")) 0.35f else 0f
                    val d = max(0f, rawD - ctxBonus)
                    if (d < bestD) {{
                        bestD = d
                        bestW = cand
                    }}
                }}
            }}
            if (bestW == null && !validStruct) {{
                for (l in intArrayOf(len, len - 1, len + 1)) {{
                    val cands = allByLen[l] ?: continue
                    for (cand in cands) {{
                        val rawD = strokeWeightedDist(core, cand, bestD + 0.36f)
                        if (rawD > bestD + 0.36f) continue
                        val ctxBonus = if (prevWord.isNotEmpty() && bigrams.contains("$prevWord $cand")) 0.35f else 0f
                        val d = max(0f, rawD - ctxBonus)
                        if (d < bestD) {{
                            bestD = d
                            bestW = cand
                        }}
                    }}
                }}
            }}
            out.add((bestW ?: core) + punct)
        }}
        return out.joinToString(" ")
    }}

    private fun runOnnxLine(
        bw: ByteArray,
        imgW: Int,
        imgH: Int,
        ly0: Int,
        ly1: Int,
        minX: Int = 0,
        maxX: Int = imgW - 1
    ): Pair<String, Float> {{
        val sess = ortSession ?: return Pair("", 0f)
        val env = ortEnv ?: return Pair("", 0f)
        val vocab = onnxVocab ?: return Pair("", 0f)
        val startX = minX.coerceIn(0, max(0, imgW - 1))
        val endX = maxX.coerceIn(startX, max(0, imgW - 1))
        var x0 = endX
        var x1 = startX - 1
        for (y in ly0..ly1) {{
            val off = y * imgW
            for (x in startX..endX) {{
                if (bw[off + x].toInt() == 1) {{
                    if (x < x0) x0 = x
                    if (x > x1) x1 = x
                }}
            }}
        }}
        if (x1 <= x0) return Pair("", 0f)
        // Cắt đúng vùng mực của dòng hiện tại + chèn lề trắng sạch (không đọc lấn sang dòng trên/dưới)
        val cropW = x1 - x0 + 1
        val cropH = ly1 - ly0 + 1
        val cropBw = ByteArray(cropW * cropH)
        for (yy in 0 until cropH) {{
            val srcOff = (ly0 + yy) * imgW + x0
            val dstOff = yy * cropW
            System.arraycopy(bw, srcOff, cropBw, dstOff, cropW)
        }}

        // Khử mẩu nét đuôi/dấu bị cắt ngang lấn từ dòng trên (chạm y=0 và nối tiếp lên ly0-1) hoặc dòng dưới (chạm y=cropH-1 và nối xuống ly1+1)
        if (cropH >= 14) {{
            val visited = BooleanArray(cropW * cropH)
            val qx = IntArray(cropW * cropH)
            val qy = IntArray(cropW * cropH)
            val topLimit = max(3, (cropH * 0.30f).toInt())
            val botLimit = min(cropH - 4, (cropH * 0.70f).toInt())
            fun cleanBoundaryBleed(isTop: Boolean) {{
                val edgeY = if (isTop) 0 else cropH - 1
                val outsideY = if (isTop) ly0 - 1 else ly1 + 1
                if (outsideY < 0 || outsideY >= imgH) return
                val outOff = outsideY * imgW
                for (sx in 0 until cropW) {{
                    val idx = edgeY * cropW + sx
                    if (cropBw[idx].toInt() != 1 || visited[idx]) continue
                    val gx = x0 + sx
                    val hasOutside = bw[outOff + gx].toInt() == 1 ||
                        (gx > 0 && bw[outOff + gx - 1].toInt() == 1) ||
                        (gx + 1 < imgW && bw[outOff + gx + 1].toInt() == 1)
                    if (!hasOutside) continue
                    var head = 0
                    var tail = 0
                    qx[tail] = sx
                    qy[tail] = edgeY
                    tail++
                    visited[idx] = true
                    var minY = edgeY
                    var maxY = edgeY
                    while (head < tail) {{
                        val cx = qx[head]
                        val cy = qy[head]
                        head++
                        if (cy < minY) minY = cy
                        if (cy > maxY) maxY = cy
                        for (dy in -1..1) {{
                            val ny = cy + dy
                            if (ny < 0 || ny >= cropH) continue
                            val nOff = ny * cropW
                            for (dx in -1..1) {{
                                if (dx == 0 && dy == 0) continue
                                val nx = cx + dx
                                if (nx < 0 || nx >= cropW) continue
                                val nIdx = nOff + nx
                                if (cropBw[nIdx].toInt() == 1 && !visited[nIdx]) {{
                                    visited[nIdx] = true
                                    qx[tail] = nx
                                    qy[tail] = ny
                                    tail++
                                }}
                            }}
                        }}
                    }}
                    val isBleedTip = if (isTop) (maxY <= topLimit) else (minY >= botLimit)
                    if (isBleedTip) {{
                        for (k in 0 until tail) {{
                            cropBw[qy[k] * cropW + qx[k]] = 0
                        }}
                    }}
                }}
            }}
            cleanBoundaryBleed(true)
            cleanBoundaryBleed(false)
        }}

        // Khử nét gạch chân ngang mảnh (underline trong Word/Docs/sách) nằm sát dưới đáy dòng
        if (cropH >= 16 && cropW >= 20) {{
            val ulStartY = (cropH * 0.72f).toInt().coerceAtLeast(1)
            val maxThick = max(3, (cropH * 0.09f).toInt()).coerceAtMost(6)
            val minRunLen = max(12, (cropH * 0.36f).toInt())
            val ulMask = BooleanArray(cropW * cropH)
            for (y in ulStartY until cropH) {{
                var x = 0
                val rowOff = y * cropW
                while (x < cropW) {{
                    if (cropBw[rowOff + x].toInt() == 1) {{
                        val xStart = x
                        while (x < cropW && cropBw[rowOff + x].toInt() == 1) x++
                        val runLen = x - xStart
                        if (runLen >= minRunLen) {{
                            // Kiểm tra đây là nét gạch mảnh nằm ngang (không phải thân chữ dày)
                            var thinCols = 0
                            for (rx in xStart until x) {{
                                var up = 0
                                while (y - 1 - up >= 0 && up <= maxThick && cropBw[(y - 1 - up) * cropW + rx].toInt() == 1) up++
                                var dn = 0
                                while (y + 1 + dn < cropH && dn <= maxThick && cropBw[(y + 1 + dn) * cropW + rx].toInt() == 1) dn++
                                if (up + dn + 1 <= maxThick) thinCols++
                            }}
                            if (thinCols * 100 >= runLen * 72) {{
                                for (rx in xStart until x) {{
                                    var up = 0
                                    while (y - 1 - up >= 0 && up <= maxThick && cropBw[(y - 1 - up) * cropW + rx].toInt() == 1) up++
                                    var dn = 0
                                    while (y + 1 + dn < cropH && dn <= maxThick && cropBw[(y + 1 + dn) * cropW + rx].toInt() == 1) dn++
                                    if (up + dn + 1 <= maxThick) {{
                                        for (ry in (y - up)..(y + dn)) {{
                                            ulMask[ry * cropW + rx] = true
                                        }}
                                    }}
                                }}
                            }}
                        }}
                    }} else {{
                        x++
                    }}
                }}
            }}
            for (idx in ulMask.indices) {{
                if (ulMask[idx]) cropBw[idx] = 0
            }}
        }}

        // Co chặt lại biên dọc & ngang sau khi khử gạch chân + bỏ chấm nhiễu lẻ trôi xa trên/dưới dòng
        var tightY0 = 0
        var tightY1 = cropH - 1
        val rowCounts = IntArray(cropH)
        for (yy in 0 until cropH) {{
            var c = 0
            val off = yy * cropW
            for (xx in 0 until cropW) {{
                if (cropBw[off + xx].toInt() == 1) c++
            }}
            rowCounts[yy] = c
        }}
        while (tightY0 < tightY1 && rowCounts[tightY0] == 0) tightY0++
        while (tightY1 > tightY0 && rowCounts[tightY1] == 0) tightY1--
        // Nếu ở mép trên cùng có 1 cụm chấm nhiễu siêu nhỏ tách rời thân chữ bằng khe trắng rộng, bỏ qua để không làm bẹp chữ
        val curSpanH = tightY1 - tightY0 + 1
        if (curSpanH >= 24) {{
            val minGap = max(5, (curSpanH * 0.14f).toInt())
            var scanY = tightY0
            var topDotPx = 0
            var topDotRows = 0
            while (scanY < tightY0 + curSpanH / 3 && rowCounts[scanY] > 0) {{
                topDotPx += rowCounts[scanY]
                topDotRows++
                scanY++
            }}
            var gapRows = 0
            while (scanY < tightY1 && rowCounts[scanY] == 0) {{
                gapRows++
                scanY++
            }}
            if (gapRows >= minGap && topDotRows <= 6 && topDotPx <= max(28, cropW / 18)) {{
                tightY0 = scanY
            }}
        }}
        val finalH = (tightY1 - tightY0 + 1).coerceAtLeast(1)
        val padX = 6
        val padY = 5
        val cw = cropW + padX * 2
        val ch = finalH + padY * 2
        val paddedBw = ByteArray(cw * ch)
        for (yy in 0 until finalH) {{
            System.arraycopy(cropBw, (tightY0 + yy) * cropW, paddedBw, (yy + padY) * cw + padX, cropW)
        }}

        val inputName = sess.inputNames.firstOrNull() ?: "input"
        val inShape = (sess.inputInfo[inputName]?.info as? ai.onnxruntime.TensorInfo)?.shape
        val inChannels = if (inShape != null && inShape.size >= 4 && inShape[1] == 3L) 3 else 1
        val targetH = if (inShape != null && inShape.size >= 4 && inShape[2] > 0L) {{
            inShape[2].toInt().coerceIn(32, 256)
        }} else 64
        val fixedW = if (inShape != null && inShape.size >= 4 && inShape[3] > 0L) inShape[3].toInt() else -1
        val maxW = if (fixedW > 0) fixedW else 1600
        val rawW = max(16, (cw * (targetH.toFloat() / ch)).toInt()).coerceAtMost(maxW)
        val targetW = if (fixedW > 0) fixedW else ((rawW + 3) / 4) * 4
        val planeSize = targetH * targetW
        val plane = FloatArray(planeSize)
        val scaleY = ch.toFloat() / targetH.toFloat()
        val scaleX = cw.toFloat() / rawW.toFloat()
        var pi = 0
        for (y in 0 until targetH) {{
            val fy = (y + 0.5f) * scaleY - 0.5f
            val y0i = fy.toInt().coerceIn(0, ch - 1)
            val y1i = (y0i + 1).coerceIn(0, ch - 1)
            val wy = (fy - y0i).coerceIn(0f, 1f)
            val off0 = y0i * cw
            val off1 = y1i * cw
            for (x in 0 until targetW) {{
                if (x >= rawW) {{
                    plane[pi++] = 0.95f
                }} else {{
                    val fx = (x + 0.5f) * scaleX - 0.5f
                    val x0i = fx.toInt().coerceIn(0, cw - 1)
                    val x1i = (x0i + 1).coerceIn(0, cw - 1)
                    val wx = (fx - x0i).coerceIn(0f, 1f)
                    val v00 = if (paddedBw[off0 + x0i].toInt() == 1) -0.85f else 0.95f
                    val v01 = if (paddedBw[off0 + x1i].toInt() == 1) -0.85f else 0.95f
                    val v10 = if (paddedBw[off1 + x0i].toInt() == 1) -0.85f else 0.95f
                    val v11 = if (paddedBw[off1 + x1i].toInt() == 1) -0.85f else 0.95f
                    val top = v00 + (v01 - v00) * wx
                    val bot = v10 + (v11 - v10) * wx
                    plane[pi++] = top + (bot - top) * wy
                }}
            }}
        }}
        val buf = FloatBuffer.allocate(inChannels * planeSize)
        for (chIdx in 0 until inChannels) {{
            buf.put(plane)
        }}
        buf.rewind()
        val tensor = OnnxTensor.createTensor(env, buf, longArrayOf(1L, inChannels.toLong(), targetH.toLong(), targetW.toLong()))
        val res = sess.run(Collections.singletonMap(inputName, tensor))
        tensor.close()
        @Suppress("UNCHECKED_CAST")
        val logits3d = res[0].value as Array<Array<FloatArray>>
        res.close()
        val batchFirst = logits3d.size == 1 && logits3d[0].size > 1
        val tSteps = if (batchFirst) logits3d[0].size else logits3d.size
        val numC = vocab.size
        val beamWidth = 16
        var beams = HashMap<String, Pair<Float, Float>>()
        beams[""] = Pair(0f, Float.NEGATIVE_INFINITY)

        for (t in 0 until tSteps) {{
            val row = if (batchFirst) logits3d[0][t] else logits3d[t][0]
            var maxV = Float.NEGATIVE_INFINITY
            for (v in row) if (v > maxV) maxV = v
            var sumE = 0f
            val logP = FloatArray(numC)
            for (c in 0 until min(numC, row.size)) sumE += exp(row[c] - maxV)
            val logZ = maxV + ln(max(1e-9f, sumE))
            for (c in 0 until min(numC, row.size)) logP[c] = row[c] - logZ

            val topIdx = (1 until min(numC, row.size)).sortedByDescending {{ logP[it] }}.take(6)
            val next = HashMap<String, Pair<Float, Float>>()
            for ((prefix, scores) in beams) {{
                val pb = scores.first
                val pnb = scores.second
                val pTotal = logSumExp(pb, pnb)
                val curBlank = next[prefix] ?: Pair(Float.NEGATIVE_INFINITY, Float.NEGATIVE_INFINITY)
                next[prefix] = Pair(logSumExp(curBlank.first, pTotal + logP[0]), curBlank.second)

                for (c in topIdx) {{
                    val chStr = vocab[c]
                    if (isTaiToneChar(chStr) && prefix.isNotEmpty() && isTaiToneChar(prefix.takeLast(1))) {{
                        continue
                    }}
                    if (isTaiCombiningChar(chStr)) {{
                        if (prefix.isEmpty() || !isCombiningAnchor(prefix.takeLast(1))) {{
                            continue
                        }}
                    }}
                    if (prefix.isNotEmpty() && chStr.length == 1) {{
                        val ch0 = chStr[0]
                        val prev0 = prefix.last()
                        // Quy tắc chính tả chữ Thái Sơn La trong Beam Search:
                        // 1) Cấm 2 nguyên âm đứng trước liên tiếp (ꪵ, ꪶ, ꪹ, ꪻ, ꪼ)
                        if (ch0 in taiPreVowels && prev0 in taiPreVowels) continue
                        // 2) Sau nguyên âm đứng trước bắt buộc là phụ âm đầu, cấm nguyên âm sau / dấu thanh
                        if (prev0 in taiPreVowels && (ch0 in taiPostVowels || ch0 in taiToneChars)) continue
                        // 3) Cấm lặp 2 nguyên âm giống hệt nhau liền kề (ꪱꪱ, ꪲꪲ, ꪴꪴ...)
                        if (ch0 == prev0 && (ch0 in taiPostVowels || ch0 in taiPreVowels)) continue
                    }}
                    val pChar = logP[c]
                    val endsWithSame = prefix.isNotEmpty() && prefix.endsWith(chStr)
                    if (endsWithSame) {{
                        val cStay = next[prefix] ?: Pair(Float.NEGATIVE_INFINITY, Float.NEGATIVE_INFINITY)
                        next[prefix] = Pair(cStay.first, logSumExp(cStay.second, pnb + pChar))
                    }}
                    val np = prefix + chStr
                    var wordBonus = 0f
                    if (chStr == " " && prefix.isNotEmpty() && !prefix.endsWith(" ")) {{
                        val lastTok = prefix.substringAfterLast(' ')
                        wordBonus = scoreTaiWord(lastTok)
                    }}
                    val baseScore = (if (endsWithSame) pb + pChar else pTotal + pChar) + wordBonus
                    val cNew = next[np] ?: Pair(Float.NEGATIVE_INFINITY, Float.NEGATIVE_INFINITY)
                    next[np] = Pair(cNew.first, logSumExp(cNew.second, baseScore))
                }}
            }}
            beams = HashMap(
                next.entries.sortedByDescending {{ logSumExp(it.value.first, it.value.second) }}
                    .take(beamWidth)
                    .associate {{ it.key to it.value }}
            )
        }}
        val best = beams.entries.maxByOrNull {{
            val lastTok = it.key.substringAfterLast(' ')
            logSumExp(it.value.first, it.value.second) + scoreTaiWord(lastTok)
        }}
        val rawText = best?.key?.trim()?.replace(Regex("\\\\s+"), " ") ?: ""
        val cleanedText = stripOrphanCombiningMarks(rawText).trim().replace(Regex("\\\\s+"), " ")
        val text = validateAndRepairTaiLine(repairSplitTaiSyllables(cleanedText))
        return Pair(text, if (text.isNotEmpty()) 0.92f else 0f)
    }}

    fun recognize(assets: AssetManager, imageBytes: ByteArray, filesDir: File? = null, autoOrient: Boolean = true): Map<String, Any> {{
        val templates = loadTemplates(assets)
        val hwNn = loadHwNn(assets)
        val rawBmp = decodeExifAwareBitmap(imageBytes)
            ?: throw IllegalArgumentException("Không giải mã được dữ liệu ảnh")

        val maxDim = 2400
        val scaledBmp = if (rawBmp.width > maxDim || rawBmp.height > maxDim) {{
            val sc = min(maxDim.toFloat() / rawBmp.width, maxDim.toFloat() / rawBmp.height)
            val nw = max(1, (rawBmp.width * sc).toInt())
            val nh = max(1, (rawBmp.height * sc).toInt())
            Bitmap.createScaledBitmap(rawBmp, nw, nh, true).also {{
                if (it != rawBmp) rawBmp.recycle()
            }}
        }} else {{
            rawBmp
        }}
        val orientedBmp = if (autoOrient) autoOrientHorizontal(scaledBmp) else scaledBmp
        val autoRotatedTurns = if (orientedBmp !== scaledBmp) 3 else 0
        val bmp = autoDeskewBitmap(orientedBmp)

        val w = bmp.width
        val h = bmp.height
        // Chạy song song Google ML Kit Latin/Tiếng Việt 100% ngoại tuyến để tách chuẩn tiếng Việt khỏi chữ Thái chữ Thái Sơn La
        val mlWords = runMlKitVietnamese(bmp)
        val pixels = IntArray(w * h)
        bmp.getPixels(pixels, 0, w, 0, 0, w, h)
        bmp.recycle()

        // 1. Tự động chuẩn hóa ánh sáng + xóa 99% đường kẻ ô ly ngang/dọc + tách nét mực sạch
        val cleaned = cleanNotebookPaper(pixels, w, h)
        val bw = cleaned.bw

        // 2. Lấp lỗ rỗng 1px bên trong nét mực (>= 6/8 điểm lân cận là mực) mà KHÔNG làm dính 2 chữ in sát nhau
        val bridged = bw.copyOf()
        for (y in 1 until h - 1) {{
            val off = y * w
            val up = (y - 1) * w
            val dn = (y + 1) * w
            for (x in 1 until w - 1) {{
                if (bw[off + x].toInt() == 0) {{
                    val nb = bw[up + x - 1].toInt() + bw[up + x].toInt() + bw[up + x + 1].toInt() +
                        bw[off + x - 1].toInt() + bw[off + x + 1].toInt() +
                        bw[dn + x - 1].toInt() + bw[dn + x].toInt() + bw[dn + x + 1].toInt()
                    if (nb >= 6) bridged[off + x] = 1
                }}
            }}
        }}
        System.arraycopy(bridged, 0, bw, 0, bw.size)

        // 3. Ước lượng chiều cao ký tự thực (p75 thành phần liên thông) và phát hiện bố cục bảng / 2 cột
        val charHeights = ArrayList<Int>()
        run {{
            val vis = ByteArray(w * h)
            val q = IntArray(w * h)
            val maxCharH = max(24, (h * 0.25f).toInt())
            for (idx in 0 until w * h) {{
                if (bw[idx].toInt() != 1 || vis[idx].toInt() != 0) continue
                var qh = 0
                var qt = 0
                q[qt++] = idx
                vis[idx] = 1
                var minY = idx / w
                var maxY = minY
                while (qh < qt) {{
                    val cur = q[qh++]
                    val cx = cur % w
                    val cy = cur / w
                    if (cy < minY) minY = cy
                    if (cy > maxY) maxY = cy
                    val y0n = max(0, cy - 1)
                    val y1n = min(h - 1, cy + 1)
                    val x0n = max(0, cx - 1)
                    val x1n = min(w - 1, cx + 1)
                    for (ny in y0n..y1n) {{
                        val nOff = ny * w
                        for (nx in x0n..x1n) {{
                            val ni = nOff + nx
                            if (bw[ni].toInt() == 1 && vis[ni].toInt() == 0) {{
                                vis[ni] = 1
                                q[qt++] = ni
                            }}
                        }}
                    }}
                }}
                val ch = maxY - minY + 1
                if (qt >= 12 && ch in 8..maxCharH) charHeights.add(ch)
            }}
        }}
        charHeights.sort()
        val estCharH = if (charHeights.size >= 5) charHeights[(charHeights.size * 3) / 4].toFloat() else 34f

        // 3a. Xác định các cột (colRanges) từ đường kẻ dọc bảng hoặc rãnh trắng bảng song ngữ 2 cột
        val minColW = max(22, (w * 0.045f).toInt())
        val validVDivs = ArrayList<Int>()
        for (xDiv in cleaned.vDividers) {{
            var leftInk = 0
            var rightInk = 0
            val l0 = max(0, xDiv - (w / 3))
            val l1 = max(0, xDiv - 5)
            val r0 = min(w - 1, xDiv + 5)
            val r1 = min(w - 1, xDiv + (w / 3))
            for (y in 0 until h step 2) {{
                val off = y * w
                for (x in l0..l1) if (bw[off + x].toInt() == 1) leftInk++
                for (x in r0..r1) if (bw[off + x].toInt() == 1) rightInk++
            }}
            if (leftInk >= 20 && rightInk >= 20) {{
                validVDivs.add(xDiv)
            }}
        }}
        val colRanges = ArrayList<Pair<Int, Int>>()
        if (validVDivs.isNotEmpty()) {{
            var curX = 0
            for (xd in validVDivs) {{
                val cEnd = max(curX, xd - 4)
                if (cEnd - curX + 1 >= minColW) colRanges.add(Pair(curX, cEnd))
                curX = min(w - 1, xd + 4)
            }}
            if (w - 1 - curX + 1 >= minColW) colRanges.add(Pair(curX, w - 1))
        }}
        // Dự phòng: bảng song ngữ 2 cột KHÔNG có đường kẻ dọc nhưng có rãnh trắng tách cột Việt bên phải
        if (colRanges.size <= 1 && mlWords.size >= 4) {{
            val vietAnchorWords = mlWords.filter {{ mw ->
                hasVietnameseDiacritic(mw.text) && isValidVietLatinToken(mw.text.trim('.', ',', ':', ';', '!', '?', '(', ')'))
            }}
            val rightViet = vietAnchorWords.filter {{ it.box.left >= (w * 0.36f).toInt() }}
            if (rightViet.size >= 3 && rightViet.size >= (vietAnchorWords.size * 0.72f).toInt()) {{
                val leftEdge = rightViet.minOf {{ it.box.left }}
                val gSearchA = max((w * 0.25f).toInt(), leftEdge - (w * 0.10f).toInt())
                val gSearchB = min((w * 0.78f).toInt(), leftEdge - 2)
                if (gSearchB > gSearchA + 6) {{
                    var bestGutterX = -1
                    var bestGutterInk = Int.MAX_VALUE
                    for (gx in gSearchA..gSearchB) {{
                        var gInk = 0
                        for (y in 0 until h step 2) {{
                            val off = y * w
                            for (dx in -3..3) {{
                                val xx = (gx + dx).coerceIn(0, w - 1)
                                if (bw[off + xx].toInt() == 1) gInk++
                            }}
                        }}
                        if (gInk < bestGutterInk) {{
                            bestGutterInk = gInk
                            bestGutterX = gx
                        }}
                    }}
                    if (bestGutterX > 0 && bestGutterInk <= max(10, h / 30)) {{
                        var lInk = 0
                        for (y in 0 until h step 2) {{
                            val off = y * w
                            for (x in 0 until bestGutterX - 4) if (bw[off + x].toInt() == 1) lInk++
                        }}
                        if (lInk >= 120) {{
                            colRanges.clear()
                            colRanges.add(Pair(0, bestGutterX - 3))
                            colRanges.add(Pair(bestGutterX + 3, w - 1))
                        }}
                    }}
                }}
            }}
        }}
        if (colRanges.isEmpty()) {{
            colRanges.add(Pair(0, w - 1))
        }}
        val isMultiColTable = colRanges.size >= 2

        // 3b. Xác định các băng hàng (rowBands) từ đường kẻ ngang bảng nếu có
        val rowBands = ArrayList<Pair<Int, Int>>()
        if (cleaned.hRules.size >= 2 && (isMultiColTable || cleaned.hRules.size >= 3)) {{
            var prevY = 0
            for (yr in cleaned.hRules) {{
                val rEnd = max(prevY, yr - 2)
                if (rEnd - prevY + 1 >= 10) rowBands.add(Pair(prevY, rEnd))
                prevY = min(h - 1, yr + 2)
            }}
            if (h - 1 - prevY + 1 >= 10) rowBands.add(Pair(prevY, h - 1))
        }} else {{
            rowBands.add(Pair(0, h - 1))
        }}

        // Hàm tách dòng theo hình chiếu ngang bên trong một vùng (rx0..rx1, ry0..ry1)
        fun segmentLinesInRegion(rx0: Int, ry0: Int, rx1: Int, ry1: Int): List<Pair<Int, Int>> {{
            val rw = rx1 - rx0 + 1
            val rh = ry1 - ry0 + 1
            if (rw < 6 || rh < 8) return emptyList()
            val rInk = IntArray(rh)
            for (dy in 0 until rh) {{
                val off = (ry0 + dy) * w
                var ink = 0
                for (x in rx0..rx1) if (bw[off + x].toInt() == 1) ink++
                rInk[dy] = ink
            }}
            val raw = ArrayList<Pair<Int, Int>>()
            var inL = false
            var lStart = 0
            var emptyS = 0
            val minInk = max(2, rw / 160)
            val gapNeed = if (isMultiColTable || rowBands.size > 1) 3 else 4
            for (dy in 0 until rh) {{
                if (rInk[dy] >= minInk) {{
                    if (!inL) {{
                        inL = true
                        lStart = dy
                    }}
                    emptyS = 0
                }} else if (inL) {{
                    emptyS++
                    if (emptyS >= gapNeed) {{
                        val lEnd = dy - emptyS
                        if (lEnd - lStart >= 4) raw.add(Pair(ry0 + lStart, ry0 + lEnd))
                        inL = false
                        emptyS = 0
                    }}
                }}
            }}
            if (inL && (rh - 1 - lStart) >= 4) raw.add(Pair(ry0 + lStart, ry0 + rh - 1))
            if (raw.isEmpty()) return emptyList()

            val sm = FloatArray(rh)
            for (dy in 0 until rh) {{
                val up = if (dy > 0) rInk[dy - 1] else rInk[dy]
                val dn = if (dy + 1 < rh) rInk[dy + 1] else rInk[dy]
                sm[dy] = 0.25f * up + 0.50f * rInk[dy] + 0.25f * dn
            }}
            val smallHs = raw.map {{ it.second - it.first + 1 }}.filter {{ it in 20..95 }}.sorted()
            val expLH = if (smallHs.size >= 2) {{
                max(26f, smallHs[smallHs.size / 2].toFloat())
            }} else {{
                max(26f, estCharH * 1.50f)
            }}
            val splitOut = ArrayList<Pair<Int, Int>>()
            for ((y0, y1) in raw) {{
                val lh = y1 - y0 + 1
                if (lh > (expLH * 1.70f).toInt()) {{
                    var curStart = y0
                    while (y1 - curStart + 1 > (expLH * 1.50f).toInt()) {{
                        val searchA = curStart + (expLH * 0.58f).toInt()
                        val searchB = min(y1 - (expLH * 0.42f).toInt(), curStart + (expLH * 1.45f).toInt())
                        if (searchB <= searchA) break
                        var bestY = -1
                        var minV = Float.MAX_VALUE
                        for (yy in searchA..searchB) {{
                            val v = sm[yy - ry0]
                            if (v < minV) {{
                                minV = v
                                bestY = yy
                            }}
                        }}
                        var peakAbove = 1f
                        for (yy in curStart until bestY) {{
                            val v = sm[yy - ry0]
                            if (v > peakAbove) peakAbove = v
                        }}
                        var peakBelow = 1f
                        val belowEnd = min(y1, bestY + expLH.toInt())
                        for (yy in (bestY + 1)..belowEnd) {{
                            val v = sm[yy - ry0]
                            if (v > peakBelow) peakBelow = v
                        }}
                        val minPeak = min(peakAbove, peakBelow)
                        val valleyRatio = if (y1 - curStart + 1 > (expLH * 2.35f).toInt()) 0.78f else 0.64f
                        if (bestY > curStart + 10 && minV <= minPeak * valleyRatio) {{
                            splitOut.add(Pair(curStart, bestY))
                            curStart = bestY + 1
                        }} else break
                    }}
                    if (y1 - curStart >= 7) splitOut.add(Pair(curStart, y1))
                }} else {{
                    splitOut.add(Pair(y0, y1))
                }}
            }}
            // Gộp dải dấu thanh / nguyên âm mảnh trôi lơ lửng vào dòng chính liền kề
            val merged = ArrayList<Pair<Int, Int>>()
            if (splitOut.size >= 2) {{
                val hAll = splitOut.map {{ it.second - it.first + 1 }}.sorted()
                val mainH = max(22, hAll[hAll.size * 7 / 10])
                var idxL = 0
                while (idxL < splitOut.size) {{
                    val cur = splitOut[idxL]
                    val curH = cur.second - cur.first + 1
                    if (curH < (mainH * 0.48f).toInt()) {{
                        if (idxL + 1 < splitOut.size && (splitOut[idxL + 1].first - cur.second) <= (mainH * 0.55f).toInt()) {{
                            val nxt = splitOut[idxL + 1]
                            merged.add(Pair(cur.first, nxt.second))
                            idxL += 2
                            continue
                        }}
                        if (merged.isNotEmpty() && (cur.first - merged.last().second) <= (mainH * 0.45f).toInt()) {{
                            val prv = merged.removeAt(merged.size - 1)
                            merged.add(Pair(prv.first, cur.second))
                            idxL++
                            continue
                        }}
                    }}
                    merged.add(cur)
                    idxL++
                }}
            }} else {{
                merged.addAll(splitOut)
            }}
            val minLineH = max(8, (estCharH * 0.30f).toInt()).coerceAtMost(14)
            return merged.filter {{ (it.second - it.first + 1) >= minLineH }}
        }}

        data class SegBox(val x0: Int, val y0: Int, val x1: Int, val y1: Int, val colIdx: Int, val rowIdx: Int)
        val segBoxes = ArrayList<SegBox>()
        for ((rIdx, band) in rowBands.withIndex()) {{
            val (ry0, ry1) = band
            for ((cIdx, col) in colRanges.withIndex()) {{
                val (cx0, cx1) = col
                val subLines = segmentLinesInRegion(cx0, ry0, cx1, ry1)
                for ((ly0, ly1) in subLines) {{
                    var ix0 = cx1
                    var ix1 = cx0
                    var iy0 = ly1
                    var iy1 = ly0
                    var inkPx = 0
                    for (yy in ly0..ly1) {{
                        val off = yy * w
                        for (xx in cx0..cx1) {{
                            if (bw[off + xx].toInt() == 1) {{
                                inkPx++
                                if (xx < ix0) ix0 = xx
                                if (xx > ix1) ix1 = xx
                                if (yy < iy0) iy0 = yy
                                if (yy > iy1) iy1 = yy
                            }}
                        }}
                    }}
                    val bwSpan = ix1 - ix0 + 1
                    val bhSpan = iy1 - iy0 + 1
                    // Bỏ qua vệt kẻ ngang mảnh còn sót lại sau lọc lưới
                    val isResidualThinRule = (bhSpan <= 5 && bwSpan >= bhSpan * 6) || inkPx < 14
                    if (!isResidualThinRule && bwSpan >= 5 && bhSpan >= 7) {{
                        segBoxes.add(SegBox(ix0, iy0, ix1, iy1, cIdx, rIdx))
                    }}
                }}
            }}
        }}
        if (isMultiColTable && rowBands.size == 1 && segBoxes.size >= 2) {{
            val bucketH = max(18, (estCharH * 1.25f).toInt())
            segBoxes.sortWith(compareBy<SegBox>({{ (it.y0 + it.y1) / (2 * bucketH) }}, {{ it.colIdx }}, {{ it.y0 }}))
        }} else {{
            segBoxes.sortWith(compareBy<SegBox>({{ it.rowIdx }}, {{ it.colIdx }}, {{ it.y0 }}))
        }}

        // Gộp tự động các dải dấu mũ/dấu thanh mỏng bị tách riêng vào dòng chữ Thái chính ngay sát dưới/trên
        if (segBoxes.size >= 2) {{
            val hs = segBoxes.map {{ it.y1 - it.y0 + 1 }}.sorted()
            val refMainH = hs[(hs.size * 65 / 100).coerceIn(0, hs.size - 1)].coerceAtLeast(16)
            val thinMaxH = max(12, (refMainH * 0.48f).toInt())
            val maxGapBelow = max(10, (refMainH * 0.44f).toInt())
            val maxGapAbove = max(8, (refMainH * 0.30f).toInt())
            val maxMergedH = (refMainH * 1.68f).toInt()
            val consumed = BooleanArray(segBoxes.size)
            val mergedSegs = ArrayList<SegBox>()
            for (i in segBoxes.indices) {{
                if (consumed[i]) continue
                var cur = segBoxes[i]
                val curH = cur.y1 - cur.y0 + 1
                if (curH <= thinMaxH) {{
                    // Ưu tiên gộp xuống dòng chính bên dưới (dấu thanh/mũ chữ Thái nằm phía trên thân chữ)
                    var targetIdx = -1
                    for (j in (i + 1) until segBoxes.size) {{
                        if (consumed[j]) continue
                        val cand = segBoxes[j]
                        if (cand.rowIdx != cur.rowIdx || cand.colIdx != cur.colIdx) continue
                        val gap = cand.y0 - cur.y1
                        if (gap > maxGapBelow) break
                        val xOverlap = min(cur.x1, cand.x1) - max(cur.x0, cand.x0)
                        val candH = cand.y1 - cand.y0 + 1
                        val newH = max(cur.y1, cand.y1) - min(cur.y0, cand.y0) + 1
                        if (gap >= -8 && xOverlap >= -16 && candH > thinMaxH && newH <= maxMergedH) {{
                            targetIdx = j
                            break
                        }}
                    }}
                    if (targetIdx >= 0) {{
                        val cand = segBoxes[targetIdx]
                        segBoxes[targetIdx] = SegBox(
                            min(cur.x0, cand.x0),
                            min(cur.y0, cand.y0),
                            max(cur.x1, cand.x1),
                            max(cur.y1, cand.y1),
                            cand.colIdx,
                            cand.rowIdx
                        )
                        consumed[i] = true
                        continue
                    }}
                    // Dự phòng: gộp lên dòng chính ngay phía trên nếu là mẩu đuôi chữ rơi xuống dưới
                    if (mergedSegs.isNotEmpty()) {{
                        val prev = mergedSegs.last()
                        val gap = cur.y0 - prev.y1
                        val xOverlap = min(cur.x1, prev.x1) - max(cur.x0, prev.x0)
                        val newH = max(cur.y1, prev.y1) - min(cur.y0, prev.y0) + 1
                        if (prev.rowIdx == cur.rowIdx && prev.colIdx == cur.colIdx &&
                            gap in -8..maxGapAbove && xOverlap >= -16 && newH <= maxMergedH
                        ) {{
                            mergedSegs[mergedSegs.size - 1] = SegBox(
                                min(cur.x0, prev.x0),
                                min(cur.y0, prev.y0),
                                max(cur.x1, prev.x1),
                                max(cur.y1, prev.y1),
                                prev.colIdx,
                                prev.rowIdx
                            )
                            consumed[i] = true
                            continue
                        }}
                    }}
                }}
                mergedSegs.add(cur)
            }}
            if (mergedSegs.size != segBoxes.size) {{
                segBoxes.clear()
                segBoxes.addAll(mergedSegs)
            }}
        }}

        if (ensureOnnxLoaded(assets, filesDir) && segBoxes.isNotEmpty()) {{
            val onnxLines = ArrayList<String>()
            val onnxBilingual = ArrayList<String>()
            val onnxViet = ArrayList<String>()
            val onnxLineBoxes = ArrayList<Map<String, Any>>()
            var onnxConfSum = 0f
            var onnxGlyphs = 0
            val sortedLineHs = segBoxes.map {{ it.y1 - it.y0 + 1 }}.sorted()
            val medianMainLineH = if (sortedLineHs.isNotEmpty()) sortedLineHs[sortedLineHs.size * 6 / 10] else 28

            // Tiền phân loại cột tiếng Việt trong bảng nhiều cột (giúp nhận chuẩn cả ô ngắn không dấu như "Loi")
            val vietColumns = HashSet<Int>()
            if (isMultiColTable) {{
                for (cIdx in colRanges.indices) {{
                    val colBoxes = segBoxes.filter {{ it.colIdx == cIdx }}
                    if (colBoxes.size < 2) continue
                    var strongVietCells = 0
                    for (sb in colBoxes) {{
                        val lh = max(12, sb.y1 - sb.y0 + 1)
                        val words = mlWords.filter {{ mw ->
                            val b = mw.box
                            b.centerY() >= sb.y0 - lh * 0.25f && b.centerY() <= sb.y1 + lh * 0.25f &&
                                b.centerX() >= sb.x0 - 10 && b.centerX() <= sb.x1 + 10 &&
                                mw.text.trim().any {{ ch -> ch in 'A'..'Z' || ch in 'a'..'z' || ch.code in 0x00C0..0x1EF9 }}
                        }}
                        val txt = words.joinToString(" ") {{ it.text.trim() }}.trim()
                        val toks = txt.split(Regex("\\\\s+")).map {{ it.trim('.', ',', ':', ';', '!', '?', '(', ')') }}.filter {{ it.isNotEmpty() }}
                        val validCnt = toks.count {{ isValidVietLatinToken(it) }}
                        val ratio = if (toks.isNotEmpty()) validCnt.toFloat() / toks.size else 0f
                        if (hasVietnameseDiacritic(txt) && validCnt >= 1 && ratio >= 0.65f) {{
                            strongVietCells++
                        }}
                    }}
                    if (strongVietCells >= 2 && strongVietCells * 100 >= colBoxes.size * 48) {{
                        vietColumns.add(cIdx)
                    }}
                }}
            }}

            for (sb in segBoxes) {{
                val ly0 = sb.y0
                val ly1 = sb.y1
                val lineLh = max(12, ly1 - ly0 + 1)
                val lineSpanW = max(1, sb.x1 - sb.x0 + 1)
                val lineViet = mlWords.filter {{ mw ->
                    val b = mw.box
                    b.centerY() >= ly0 - lineLh * 0.25f && b.centerY() <= ly1 + lineLh * 0.25f &&
                        b.centerX() >= sb.x0 - 10 && b.centerX() <= sb.x1 + 10 &&
                        mw.text.trim().any {{ ch -> ch in 'A'..'Z' || ch in 'a'..'z' || ch in '0'..'9' || ch.code in 0x00C0..0x1EF9 }}
                }}.sortedBy {{ it.box.left }}
                val vietLineText = lineViet.joinToString(" ") {{ it.text.trim() }}.trim()
                val vietToks = vietLineText.split(Regex("\\\\s+")).map {{ it.trim('.', ',', ':', ';', '!', '?', '(', ')') }}.filter {{ it.isNotEmpty() }}
                val validVietCount = vietToks.count {{ isValidVietLatinToken(it) }}
                val vietTokenRatio = if (vietToks.isNotEmpty()) validVietCount.toFloat() / vietToks.size else 0f
                val vietCovRatio = if (vietLineText.isNotEmpty()) {{
                    var vietCovW = 0
                    for (mw in lineViet) vietCovW += max(0, mw.box.width())
                    vietCovW.toFloat() / lineSpanW.toFloat()
                }} else 0f
                val noisyPunctCnt = vietLineText.count {{ it == '(' || it == ')' || it == ';' || it == '|' || it == '[' || it == ']' }}
                val numCellRe = Regex("^(?:\\\\d+(?:[.,:/-]\\\\d+)*|[IVX]{{1,4}})[.):%]?$")
                val tableHeaderSet = setOf("TT", "STT", "NO", "NO.")
                val isPureNumericOrHeader = vietLineText.isNotEmpty() &&
                    vietToks.isNotEmpty() &&
                    vietToks.all {{ tok -> numCellRe.matches(tok) || tok.uppercase() in tableHeaderSet }} &&
                    vietCovRatio >= 0.38f
                val isCertainPureVietLine = vietLineText.isNotEmpty() &&
                    hasVietnameseDiacritic(vietLineText) &&
                    noisyPunctCnt < 3 &&
                    (validVietCount >= 2 || (validVietCount == 1 && vietToks.size == 1 && vietToks[0].length >= 3)) &&
                    vietTokenRatio >= 0.72f &&
                    vietCovRatio >= 0.65f
                val isTableVietCell = (sb.colIdx in vietColumns) &&
                    vietLineText.isNotEmpty() &&
                    noisyPunctCnt < 3 &&
                    vietToks.isNotEmpty() &&
                    (validVietCount >= 1 || (vietToks.size == 1 && vietToks[0].length >= 2 && vietToks[0].all {{ it.isLetterOrDigit() }})) &&
                    vietCovRatio >= 0.40f
                val isInterlinearVietGloss = !isMultiColTable &&
                    lineLh < (medianMainLineH * 0.62f).toInt() &&
                    vietLineText.length >= 4 &&
                    validVietCount >= 1 &&
                    vietTokenRatio >= 0.55f
                if (isPureNumericOrHeader || isCertainPureVietLine || isTableVietCell || isInterlinearVietGloss) {{
                    onnxViet.add(vietLineText)
                    onnxBilingual.add(vietLineText)
                    val vx0 = (lineViet.minOfOrNull {{ it.box.left }} ?: sb.x0).coerceIn(sb.x0, max(sb.x0, sb.x1))
                    val vx1 = (lineViet.maxOfOrNull {{ it.box.right }} ?: (sb.x1 + 1)).coerceIn(vx0 + 1, min(w, sb.x1 + 4))
                    onnxLineBoxes.add(mapOf(
                        "index" to onnxLineBoxes.size,
                        "x0" to (vx0.toDouble() / max(1, w)),
                        "y0" to (ly0.toDouble() / max(1, h)),
                        "x1" to (vx1.toDouble() / max(1, w)),
                        "y1" to ((ly1 + 1).toDouble() / max(1, h)),
                        "text" to vietLineText,
                        "isViet" to true,
                        "confidence" to 92
                    ))
                    continue
                }}
                // Nhận diện số thứ tự ở đầu dòng trước bằng ML Kit (VD: 1., 2., ..., 10.) rồi mới cắt phần chữ Thái bên phải cho ONNX
                val numLeadRe = Regex("^(?:\\\\d{{1,4}}|[IVX]{{1,4}})[.):]?$")
                val leadNumWord = mlWords.filter {{ mw ->
                    val b = mw.box
                    b.centerY() >= ly0 - lineLh * 0.25f &&
                        b.centerY() <= ly1 + lineLh * 0.25f &&
                        b.centerX() >= sb.x0 - 8 &&
                        b.centerX() <= sb.x1 + 8 &&
                        numLeadRe.matches(mw.text.trim()) &&
                        b.left <= sb.x0 + max(28, lineSpanW / 6) &&
                        b.right < sb.x0 + (lineSpanW * 0.35f).toInt()
                }}.minByOrNull {{ it.box.left }}
                val cropMinX = if (leadNumWord != null) max(sb.x0, leadNumWord.box.right + 2) else sb.x0
                val leadNumPrefix = if (leadNumWord != null) "${{leadNumWord.text.trim()}} " else ""

                val (rawOnnxTxt, lineConf) = runOnnxLine(bw, w, h, ly0, ly1, cropMinX, sb.x1)
                val cleanedOnnxTxt = rawOnnxTxt
                    .replace(Regex("[.·•_\\\\-]{{3,}}"), " ")
                    .replace(Regex("\\\\s+"), " ")
                    .trim()
                val lineTxt = (leadNumPrefix + cleanedOnnxTxt).trim()
                val baseCharCnt = cleanedOnnxTxt.count {{ ch ->
                    val cp = ch.code
                    (cp in 0xAA80..0xAAAF) || cp == 0xAADB || cp == 0xAADC || ch.isLetterOrDigit()
                }}
                val totalNonSpace = cleanedOnnxTxt.count {{ !it.isWhitespace() }}
                val isGridJunkLine = totalNonSpace == 0 || (baseCharCnt < 1) || (baseCharCnt < 2 && totalNonSpace >= 4) || (totalNonSpace >= 6 && baseCharCnt * 4 < totalNonSpace)
                if (lineTxt.isNotEmpty() && !isGridJunkLine) {{
                    onnxLines.add(lineTxt)
                    onnxBilingual.add(lineTxt)
                    onnxConfSum += lineConf
                    onnxGlyphs += lineTxt.replace(" ", "").length
                    val bx0 = sb.x0.coerceIn(0, max(0, w - 1))
                    val bx1 = (sb.x1 + 1).coerceIn(bx0 + 1, w)
                    onnxLineBoxes.add(mapOf(
                        "index" to onnxLineBoxes.size,
                        "x0" to (bx0.toDouble() / max(1, w)),
                        "y0" to (ly0.toDouble() / max(1, h)),
                        "x1" to (bx1.toDouble() / max(1, w)),
                        "y1" to ((ly1 + 1).toDouble() / max(1, h)),
                        "text" to lineTxt,
                        "isViet" to false,
                        "confidence" to (lineConf * 100f).toInt().coerceIn(50, 99)
                    ))
                }}
            }}
            if (onnxLines.isNotEmpty() || onnxViet.isNotEmpty()) {{
                val avgOnnx = if (onnxLines.isNotEmpty()) ((onnxConfSum / onnxLines.size) * 100f).toInt().coerceIn(50, 99) else 85
                return mapOf(
                    "taiScript" to onnxLines.joinToString("\\n"),
                    "vietnameseDetected" to onnxViet.joinToString("\\n"),
                    "bilingualScript" to onnxBilingual.joinToString("\\n"),
                    "numbersDetected" to "",
                    "glyphCount" to onnxGlyphs,
                    "lineCount" to max(onnxLines.size, onnxBilingual.size),
                    "confidence" to avgOnnx,
                    "engineMode" to "onnx_ctc",
                    "autoRotatedTurns" to autoRotatedTurns,
                    "lineBoxes" to onnxLineBoxes
                )
            }}
        }}

        // 4. Xử lý từng dòng: BFS tách nét -> tách dấu trên/dưới -> đối khớp 70 ký tự chữ Thái Sơn La
        val outLines = ArrayList<String>()
        val vietLines = ArrayList<String>()
        val bilingualLines = ArrayList<String>()
        val detectedNumbers = ArrayList<String>()
        var totalGlyphs = 0
        var totalScore = 0f
        val visited = ByteArray(w * h)
        val queue = IntArray(w * h)

        for (sb in segBoxes) {{
            val ly0 = sb.y0
            val ly1 = sb.y1
            val lh = ly1 - ly0 + 1
            val comps = ArrayList<Comp>()
            for (y in ly0..ly1) {{
                val off = y * w
                for (x in sb.x0..sb.x1) {{
                    val idx = off + x
                    if (bw[idx].toInt() == 1 && visited[idx].toInt() == 0) {{
                        var head = 0
                        var tail = 0
                        queue[tail++] = idx
                        visited[idx] = 1
                        var minX = x; var maxX = x; var minY = y; var maxY = y
                        val pix = ArrayList<Int>()
                        while (head < tail) {{
                            val cur = queue[head++]
                            pix.add(cur)
                            val cx = cur % w
                            val cy = cur / w
                            if (cx < minX) minX = cx
                            if (cx > maxX) maxX = cx
                            if (cy < minY) minY = cy
                            if (cy > maxY) maxY = cy
                            for (dy in -1..1) {{
                                val ny = cy + dy
                                if (ny < ly0 || ny > ly1) continue
                                val nOff = ny * w
                                for (dx in -1..1) {{
                                    val nx = cx + dx
                                    if (nx < 0 || nx >= w) continue
                                    val nIdx = nOff + nx
                                    if (bw[nIdx].toInt() == 1 && visited[nIdx].toInt() == 0) {{
                                        visited[nIdx] = 1
                                        queue[tail++] = nIdx
                                    }}
                                }}
                            }}
                        }}
                        val cw = maxX - minX + 1
                        val ch = maxY - minY + 1
                        val isThinGridDash = (ch <= 3 && cw >= 10) || (cw <= 3 && ch >= 10)
                        if (!isThinGridDash && pix.size >= 7 && cw < w * 0.35f && ch >= 4) {{
                            comps.add(Comp(minX, minY, maxX, maxY, pix.size, pix))
                        }}
                    }}
                }}
            }}
            if (comps.isEmpty()) continue

            // Tính chiều cao trung vị của ký tự chính trên dòng
            val heights = comps.map {{ it.h }}.sorted()
            val medH = max(12, heights[heights.size * 6 / 10])
            // Lọc bỏ hàng dấu chấm điền khuyết (............) trên trang bài tập để không nhận nhầm thành dấu thanh
            val tinyDots = comps.filter {{ it.w <= medH * 0.36f && it.h <= medH * 0.36f && it.area <= (medH * medH * 0.18f).toInt().coerceAtLeast(18) }}
                .sortedBy {{ it.x0 }}
            val dotNoise = HashSet<Comp>()
            var di = 0
            while (di < tinyDots.size) {{
                var dj = di + 1
                while (dj < tinyDots.size &&
                    tinyDots[dj].x0 - tinyDots[dj - 1].x1 <= medH * 0.95f &&
                    kotlin.math.abs(tinyDots[dj].cy - tinyDots[di].cy) <= medH * 0.30f
                ) {{
                    dj++
                }}
                if (dj - di >= 4) {{
                    for (dk in di until dj) dotNoise.add(tinyDots[dk])
                }}
                di = dj
            }}
            // Lọc thêm mẩu nét đứt ô ly siêu mảnh còn sót (ngang dài dẹt hoặc dọc siêu mảnh) để không nhận nhầm thành ꪹ
            val dashNoise = comps.filter {{ c ->
                val isFlatDash = c.h <= max(4, (medH * 0.10f).toInt()) && c.w >= c.h * 3.5f && c.area <= max(45, medH * 2)
                val isThinTick = c.w <= max(3, (medH * 0.08f).toInt()) && c.h <= medH * 0.65f && c.h >= c.w * 3.5f && c.area <= max(40, medH * 2)
                isFlatDash || isThinTick
            }}
            if (dotNoise.isNotEmpty()) {{
                comps.removeAll(dotNoise)
            }}
            if (dashNoise.isNotEmpty()) {{
                comps.removeAll(dashNoise.toSet())
            }}
            val baseComps = ArrayList<Comp>()
            val aboveMarks = ArrayList<Comp>()
            val belowMarks = ArrayList<Comp>()

            val coreMidY = comps.filter {{ it.h >= medH * 0.6f }}
                .map {{ it.cy }}
                .sorted()
                .let {{ if (it.isEmpty()) (ly0 + ly1) * 0.5f else it[it.size / 2] }}

            for (c in comps) {{
                val isSmall = c.h < medH * 0.55f && c.w < medH * 0.85f
                if (isSmall && c.cy < coreMidY - medH * 0.36f) {{
                    aboveMarks.add(c)
                }} else if (isSmall && c.cy > coreMidY + medH * 0.38f) {{
                    belowMarks.add(c)
                }} else if (c.h >= medH * 0.35f || c.area >= 24) {{
                    baseComps.add(c)
                }}
            }}
            if (baseComps.isEmpty()) continue

            baseComps.sortBy {{ it.x0 }}

            // Gộp các nét dọc song song rất sát nhau (như may ke ꪵ hoặc nét viết tay đứt)
            val merged = ArrayList<Comp>()
            for (c in baseComps) {{
                if (merged.isNotEmpty()) {{
                    val prev = merged.last()
                    val gap = c.x0 - prev.x1
                    val combW = max(prev.x1, c.x1) - min(prev.x0, c.x0) + 1
                    val yOverlap = min(prev.y1, c.y1) - max(prev.y0, c.y0)
                    if (gap <= max(4, (medH * 0.18f).toInt()) &&
                        combW <= (medH * 1.15f).toInt() &&
                        yOverlap > min(prev.h, c.h) * 0.35f &&
                        abs(prev.h - c.h) <= max(5, (medH * 0.25f).toInt()) &&
                        prev.w < medH * 0.42f && c.w < medH * 0.42f
                    ) {{
                        prev.x0 = min(prev.x0, c.x0)
                        prev.y0 = min(prev.y0, c.y0)
                        prev.x1 = max(prev.x1, c.x1)
                        prev.y1 = max(prev.y1, c.y1)
                        prev.area += c.area
                        prev.pixels.addAll(c.pixels)
                        continue
                    }}
                }}
                merged.add(c)
            }}

            // Tách đôi ký tự viết tay bị dính liền nhau theo thung lũng mật độ nét dọc
            val splitMerged = ArrayList<Comp>()
            for (c in merged) {{
                if (c.w > (medH * 1.42f).toInt() && c.w.toFloat() / max(1, c.h) > 1.35f) {{
                    val colHist = IntArray(c.w)
                    for (pIdx in c.pixels) {{
                        val lx = (pIdx % w) - c.x0
                        if (lx in 0 until c.w) colHist[lx]++
                    }}
                    val sFrom = (c.w * 0.30f).toInt().coerceAtLeast(2)
                    val sTo = (c.w * 0.70f).toInt().coerceAtMost(c.w - 3)
                    var bestX = -1
                    var minInk = Int.MAX_VALUE
                    for (lx in sFrom..sTo) {{
                        if (colHist[lx] < minInk) {{
                            minInk = colHist[lx]
                            bestX = lx
                        }}
                    }}
                    val avgInk = c.area.toFloat() / max(1, c.w)
                    if (bestX > 0 && minInk <= max(2, (avgInk * 0.40f).toInt())) {{
                        val cutX = c.x0 + bestX
                        val pLeft = ArrayList<Int>()
                        val pRight = ArrayList<Int>()
                        var lx0 = Int.MAX_VALUE; var lx1 = -1; var ly0 = Int.MAX_VALUE; var ly1 = -1
                        var rx0 = Int.MAX_VALUE; var rx1 = -1; var ry0 = Int.MAX_VALUE; var ry1 = -1
                        for (pIdx in c.pixels) {{
                            val px = pIdx % w
                            val py = pIdx / w
                            if (px < cutX) {{
                                pLeft.add(pIdx)
                                if (px < lx0) lx0 = px; if (px > lx1) lx1 = px
                                if (py < ly0) ly0 = py; if (py > ly1) ly1 = py
                            }} else if (px > cutX) {{
                                pRight.add(pIdx)
                                if (px < rx0) rx0 = px; if (px > rx1) rx1 = px
                                if (py < ry0) ry0 = py; if (py > ry1) ry1 = py
                            }}
                        }}
                        if (pLeft.size >= 14 && pRight.size >= 14) {{
                            splitMerged.add(Comp(lx0, ly0, lx1, ly1, pLeft.size, pLeft))
                            splitMerged.add(Comp(rx0, ry0, rx1, ry1, pRight.size, pRight))
                            continue
                        }}
                    }}
                }}
                splitMerged.add(c)
            }}
            merged.clear()
            merged.addAll(splitMerged)

            // Đo khoảng trống ngang tại vùng thân chữ chính (core band) để móc dài trên/dưới (ꪉ, ꪖ) không lấn dấu cách
            val bandY0 = (coreMidY - medH * 0.35f).toInt()
            val bandY1 = (coreMidY + medH * 0.35f).toInt()
            val coreLeft = IntArray(merged.size)
            val coreRight = IntArray(merged.size)
            for (i in merged.indices) {{
                val c = merged[i]
                var lx = Int.MAX_VALUE
                var rx = -1
                for (pIdx in c.pixels) {{
                    val py = pIdx / w
                    if (py in bandY0..bandY1) {{
                        val px = pIdx % w
                        if (px < lx) lx = px
                        if (px > rx) rx = px
                    }}
                }}
                coreLeft[i] = if (rx >= lx) lx else c.x0
                coreRight[i] = if (rx >= lx) rx else c.x1
            }}
            val coreGaps = IntArray(max(0, merged.size - 1))
            val posGaps = ArrayList<Int>()
            for (i in 1 until merged.size) {{
                val g = coreLeft[i] - coreRight[i - 1]
                coreGaps[i - 1] = g
                if (g > 0) posGaps.add(g)
            }}
            posGaps.sort()
            val p35Gap = if (posGaps.isEmpty()) (medH * 0.16f) else posGaps[(posGaps.size * 35) / 100].toFloat()
            var bimodalThresh = -1f
            var bestJumpScore = 0f
            for (k in 1 until posGaps.size) {{
                val prevG = max(medH * 0.10f, posGaps[k - 1].toFloat())
                val curG = posGaps[k].toFloat()
                val ratio = curG / prevG
                if (ratio >= 1.55f && curG >= medH * 0.44f) {{
                    val jumpScore = (curG - prevG) * ratio
                    if (jumpScore > bestJumpScore) {{
                        bestJumpScore = jumpScore
                        bimodalThresh = (posGaps[k - 1].toFloat() + curG) * 0.5f
                    }}
                }}
            }}
            val spaceThresh = if (bimodalThresh > 0f) {{
                bimodalThresh.coerceIn(medH * 0.44f, medH * 1.05f)
            }} else {{
                max(medH * 0.48f, min(medH * 0.78f, p35Gap * 2.50f))
            }}

            // Gán 1-1 mỗi dấu trên/dưới cho đúng 1 ký tự chính gần nhất (tránh lặp dấu thanh sang chữ bên cạnh)
            val assignedAbove = HashMap<Comp, MutableList<Comp>>()
            for (m in aboveMarks) {{
                var bestC: Comp? = null
                var bestD = Float.MAX_VALUE
                for (c in merged) {{
                    if (m.cx >= c.x0 - medH * 0.30f && m.cx <= c.x1 + medH * 0.34f) {{
                        val dx = if (m.cx >= c.x0 && m.cx <= c.x1) 0f else min(abs(m.cx - c.x0), abs(m.cx - c.x1))
                        val d = dx + abs(m.cx - c.cx) * 0.15f
                        if (d < bestD) {{
                            bestD = d
                            bestC = c
                        }}
                    }}
                }}
                if (bestC != null) {{
                    assignedAbove.getOrPut(bestC) {{ mutableListOf() }}.add(m)
                }}
            }}
            val assignedBelow = HashMap<Comp, MutableList<Comp>>()
            for (m in belowMarks) {{
                var bestC: Comp? = null
                var bestD = Float.MAX_VALUE
                for (c in merged) {{
                    if (m.cx >= c.x0 - medH * 0.30f && m.cx <= c.x1 + medH * 0.34f) {{
                        val dx = if (m.cx >= c.x0 && m.cx <= c.x1) 0f else min(abs(m.cx - c.x0), abs(m.cx - c.x1))
                        val d = dx + abs(m.cx - c.cx) * 0.15f
                        if (d < bestD) {{
                            bestD = d
                            bestC = c
                        }}
                    }}
                }}
                if (bestC != null) {{
                    assignedBelow.getOrPut(bestC) {{ mutableListOf() }}.add(m)
                }}
            }}

            // Nhóm các ký tự liên tiếp thành từng TỪ để phân biệt: Chữ Thái chữ Thái Sơn La | Chữ số (0-9) | Chữ tiếng Việt
            val words = ArrayList<MutableList<Comp>>()
            for (i in merged.indices) {{
                val c = merged[i]
                if (words.isEmpty() || coreGaps[i - 1] > spaceThresh) {{
                    words.add(mutableListOf(c))
                }} else {{
                    words.last().add(c)
                }}
            }}

            val taiLineSb = StringBuilder()
            val vietLineSb = StringBuilder()
            val bilingualLineSb = StringBuilder()

            // Kiểm tra ngữ cảnh tiếng Việt trên dòng này từ Google ML Kit ngoại tuyến
            val lineMlWords = mlWords.filter {{ mw ->
                val oy = min(ly1, mw.box.bottom) - max(ly0, mw.box.top)
                oy > 0 && oy >= (mw.box.height() * 0.35f)
            }}.sortedBy {{ it.box.left }}
            val lineVietAccentCount = lineMlWords.count {{ hasVietnameseDiacritic(it.text) }}
            val lineValidVietCount = lineMlWords.count {{ isValidVietLatinToken(it.text) }}
            val lineHasVietContext = lineVietAccentCount >= 1 || lineValidVietCount >= 3

            for (wIdx in words.indices) {{
                val wComps = words[wIdx]
                var wx0 = Int.MAX_VALUE; var wy0 = Int.MAX_VALUE; var wx1 = 0; var wy1 = 0
                for (c in wComps) {{
                    if (c.x0 < wx0) wx0 = c.x0; if (c.y0 < wy0) wy0 = c.y0
                    if (c.x1 > wx1) wx1 = c.x1; if (c.y1 > wy1) wy1 = c.y1
                }}
                val taiChars = ArrayList<String>()
                val taiScores = ArrayList<Float>()
                val digitChars = ArrayList<String>()
                val vietChars = ArrayList<String>()
                var sumTai = 0f
                var sumDigit = 0f
                var sumViet = 0f

                for (c in wComps) {{
                    val (chBase, scBase) = matchComp(c, w, templates, hwNn, setOf("base"))
                    var chT = chBase
                    var scT = scBase
                    // Ký tự đặc biệt (ꫛ, ꫜ, ꫞, ꫟) chỉ cho phép khi đứng độc lập 1 mình và vượt trội hẳn chữ thường
                    if (wComps.size == 1) {{
                        val (chSpec, scSpec) = matchComp(c, w, templates, hwNn, setOf("special"))
                        if (chSpec != null && scSpec >= 0.80f && scSpec > scBase + 0.15f) {{
                            chT = chSpec
                            scT = scSpec
                        }}
                    }}
                    val (chD, scD) = matchComp(c, w, templates, hwNn, setOf("digit"))
                    val (chV, scV) = matchComp(c, w, templates, null, setOf("viet"))
                    val minTaiScore = if (wComps.size == 1) 0.52f else 0.46f
                    taiChars.add(if (scT >= minTaiScore) (chT ?: "") else "")
                    taiScores.add(max(0f, scT))
                    digitChars.add(if (scD >= 0.50f) (chD ?: "") else "")
                    vietChars.add(if (scV >= 0.50f) (chV ?: "") else "")
                    sumTai += max(0f, scT)
                    sumDigit += max(0f, scD)
                    sumViet += max(0f, scV)
                }}

                val nC = max(1, wComps.size)
                val avgTai = sumTai / nC
                val avgDigit = sumDigit / nC
                val avgViet = sumViet / nC

                // Kiểm tra trùng khớp với từ tiếng Việt từ ML Kit (song ngữ Thái + Việt chuẩn xác)
                val matchedMl = lineMlWords.filter {{ mw ->
                    val ox = min(wx1, mw.box.right) - max(wx0, mw.box.left)
                    ox > 0 && ox >= min(wx1 - wx0 + 1, mw.box.width()) * 0.42f
                }}
                val mlHasAccent = matchedMl.any {{ hasVietnameseDiacritic(it.text) }}
                val mlValidViet = matchedMl.isNotEmpty() && matchedMl.all {{ isValidVietLatinToken(it.text) }}
                val hasTaiMarksOnWord = wComps.any {{ c ->
                    aboveMarks.any {{ m -> m.cx >= c.x0 - medH * 0.25f && m.cx <= c.x1 + medH * 0.28f }} ||
                        belowMarks.any {{ m -> m.cx >= c.x0 - medH * 0.25f && m.cx <= c.x1 + medH * 0.28f }}
                }}
                val isMlVietnamese = mlHasAccent ||
                    (mlValidViet && lineHasVietContext && avgTai < 0.55f && !hasTaiMarksOnWord)

                // Phân loại từ (chống nhận nhầm chữ Thái thành số 41/5 hoặc chuỗi vô nghĩa như ktr):
                // 1) Tiếng Việt từ ML Kit ngoại tuyến -> ưu tiên khi có dấu tiếng Việt thật hoặc ngữ cảnh Việt rõ ràng
                // 2) Số (0-9): chỉ nhận là số khi không có dấu chữ Thái và điểm số vượt trội rõ rệt
                // 3) Chữ tiếng Việt (fallback template): bắt buộc hợp lệ theo nguyên âm tiếng Việt
                val vCandidate = vietChars.joinToString("")
                val isNumber = !isMlVietnamese && !hasTaiMarksOnWord &&
                    avgDigit >= 0.72f && avgDigit > avgTai + 0.16f && avgDigit >= avgViet
                val isVietnamese = !isMlVietnamese && !isNumber && !hasTaiMarksOnWord &&
                    wComps.size >= 2 && isValidVietLatinToken(vCandidate) &&
                    avgViet >= 0.72f && avgViet > avgTai + 0.14f

                if (isMlVietnamese) {{
                    for (mw in matchedMl) {{
                        if (!mw.used) {{
                            mw.used = true
                            if (vietLineSb.isNotEmpty()) vietLineSb.append(' ')
                            vietLineSb.append(mw.text)
                            if (bilingualLineSb.isNotEmpty()) bilingualLineSb.append(' ')
                            bilingualLineSb.append(mw.text)
                        }}
                    }}
                }} else if (isNumber) {{
                    val numStr = digitChars.joinToString("")
                    if (numStr.isNotEmpty()) {{
                        if (taiLineSb.isNotEmpty()) taiLineSb.append(' ')
                        taiLineSb.append(numStr)
                        if (bilingualLineSb.isNotEmpty()) bilingualLineSb.append(' ')
                        bilingualLineSb.append(numStr)
                        detectedNumbers.add(numStr)
                        totalGlyphs += numStr.length
                        totalScore += sumDigit
                    }}
                }} else if (isVietnamese) {{
                    val vStr = vietChars.joinToString("")
                    if (vStr.isNotEmpty()) {{
                        if (vietLineSb.isNotEmpty()) vietLineSb.append(' ')
                        vietLineSb.append(vStr)
                        if (bilingualLineSb.isNotEmpty()) bilingualLineSb.append(' ')
                        bilingualLineSb.append(vStr)
                    }}
                }} else {{
                    // Chữ Thái cổ truyền Sơn La + tách dấu cách thông minh theo chính tả âm tiết chữ Thái Sơn La
                    val tokBases = ArrayList<String>()
                    val tokMarks = ArrayList<List<String>>()
                    var j = 0
                    while (j < wComps.size) {{
                        val c = wComps[j]
                        var chBase = taiChars[j]
                        if (chBase.isNotEmpty()) {{
                            // An toàn: hai nét ꪹ đứng sát nhau luôn là máy ke ꪵ (chữ Thái Sơn La không bao giờ có ꪹꪹ)
                            if (chBase == "\uAAB9" && j + 1 < wComps.size && taiChars[j + 1] == "\uAAB9") {{
                                chBase = "\uAAB5"
                                totalGlyphs++
                                totalScore += max(taiScores[j], taiScores[j + 1])
                                tokBases.add(chBase)
                                tokMarks.add(emptyList())
                                j += 2
                                continue
                            }}
                            totalGlyphs++
                            totalScore += taiScores[j]
                            val mList = ArrayList<String>()
                            // Dấu trên/dưới & thanh điệu dùng template chuẩn (tránh NN 80 lớp làm nhiễu dấu nhỏ)
                            val myAbove = (assignedAbove[c] ?: emptyList()).sortedByDescending {{ it.cy }}
                            for (m in myAbove) {{
                                val (chA, scA) = matchComp(m, w, templates, null, setOf("above", "tone"))
                                if (chA != null && scA >= 0.48f) {{
                                    mList.add(chA)
                                    totalGlyphs++
                                    totalScore += scA
                                }}
                            }}
                            val myBelow = assignedBelow[c] ?: emptyList()
                            if (myBelow.isNotEmpty()) {{
                                val (chB, scB) = matchComp(myBelow.first(), w, templates, null, setOf("below"))
                                if (chB != null && scB >= 0.45f) {{
                                    mList.add(chB)
                                    totalGlyphs++
                                    totalScore += scB
                                }}
                            }}
                            tokBases.add(chBase)
                            tokMarks.add(mList)
                        }}
                        j++
                    }}

                    // Tách từ theo cấu trúc âm tiết (đã kiểm chuẩn trên 25.167 âm tiết từ điển)
                    val preVowels = setOf("\uAAB5", "\uAAB6", "\uAAB9", "\uAABB", "\uAABC")
                    val closedPreVowels = setOf("\uAABB", "\uAABC")
                    val rightVowels = setOf("\uAAB1", "\uAABA", "\uAABD")
                    val closedRightVowels = setOf("\uAABD")
                    val aboveVowels = setOf("\uAAB0", "\uAAB2", "\uAAB3", "\uAAB4", "\uAAB7", "\uAAB8", "\uAABE")
                    val finalConsonants = setOf("\uAA80", "\uAA89", "\uAA92", "\uAA99", "\uAA9A", "\uAAA3", "\uAAA5", "\uAAAB")
                    val labialInitials = setOf(
                        "\uAA80", "\uAA81", "\uAA82", "\uAA83", "\uAA84", "\uAA85",
                        "\uAA86", "\uAA87", "\uAA88", "\uAA89", "\uAA8E", "\uAA8F",
                        "\uAA94", "\uAA95", "\uAA96", "\uAA97", "\uAA98", "\uAA99",
                        "\uAA9C", "\uAA9D", "\uAAAC", "\uAAAD"
                    )

                    // Chuyển dấu thanh/dấu nguyên âm bám nhầm lên nguyên âm đứng trước (ꪵ, ꪶ, ꪹ, ꪻ, ꪼ) sang phụ âm liền sau để tránh lỗi vòng tròn nét đứt ◌
                    for (ti in tokBases.indices) {{
                        val b = tokBases[ti]
                        val isCons = b.length == 1 && b[0].code in 0xAA80..0xAAAF
                        if (!isCons && tokMarks[ti].isNotEmpty()) {{
                            if (b in preVowels && ti + 1 < tokBases.size) {{
                                val nb = tokBases[ti + 1]
                                if (nb.length == 1 && nb[0].code in 0xAA80..0xAAAF) {{
                                    val merged = ArrayList<String>(tokMarks[ti + 1])
                                    for (mk in tokMarks[ti]) if (mk !in merged) merged.add(mk)
                                    tokMarks[ti + 1] = merged
                                }}
                            }}
                            tokMarks[ti] = emptyList()
                        }}
                    }}

                    val wordSb = StringBuilder()
                    var hasPre = false
                    var hasClosedPre = false
                    var hasInit = false
                    var hasVowel = false
                    var hasClosedRime = false
                    var hasCoda = false
                    var initCh = ""

                    for (ti in tokBases.indices) {{
                        var ch = tokBases[ti]
                        val marks = tokMarks[ti]
                        val hasMarkVowel = marks.any {{ it in aboveVowels }}
                        val hasClosedMark = marks.any {{ it == "\uAABE" }}
                        val nextCh = if (ti + 1 < tokBases.size) tokBases[ti + 1] else ""
                        val nextIsRightVowel = nextCh in rightVowels
                        val nextIsFinal = nextCh in finalConsonants

                        // Quy tắc 1.2 Trang 5 & Trang 8 chữ Thái Sơn La:
                        // 1) ꪮ (o) đứng sau phụ âm đầu khi chưa có nguyên âm/phụ âm cuối là nguyên âm 'o' (ꪙꪮꪉ, ꪚꪮꪀ) hoặc âm đệm trước ꪱ (ꪁꪮꪱꪉ -> ꪁꪫꪱꪉ)
                        val isOVowel = (ch == "\uAAAE" || ch == "\uAAAF") && hasInit && !hasVowel && !hasCoda && !hasClosedRime &&
                            (nextIsFinal || nextIsRightVowel || hasMarkVowel)
                        // 2) ꪫ (vŏ) làm âm đệm giữa -w- sau phụ âm đầu (ꪀꪫꪱꪉ, ꪂꪫꪱꪙ, ꪵꪀꪫ꪿ꪙ)
                        val isWMedial = (ch == "\uAAAB") && hasInit && !hasCoda && !hasClosedRime &&
                            initCh in labialInitials && ((!hasVowel && (nextIsRightVowel || hasMarkVowel)) || (hasPre && nextIsFinal))

                        if (ti > 0) {{
                            val prevCh = tokBases[ti - 1]
                            val forbidBreak = (prevCh in preVowels) || (ch in rightVowels) || isOVowel || isWMedial
                            var forceBreak = false
                            if (ch in preVowels) {{
                                forceBreak = true
                            }} else if (!forbidBreak) {{
                                if (hasClosedRime || hasCoda) {{
                                    forceBreak = true
                                }} else if (hasInit && ch !in rightVowels) {{
                                    if (ch !in finalConsonants) {{
                                        forceBreak = true
                                    }} else {{
                                        if (hasMarkVowel || nextIsRightVowel || hasClosedPre) {{
                                            forceBreak = true
                                        }}
                                    }}
                                }}
                            }}
                            if (forceBreak && !forbidBreak) {{
                                wordSb.append(' ')
                                hasPre = false
                                hasClosedPre = false
                                hasInit = false
                                hasVowel = false
                                hasClosedRime = false
                                hasCoda = false
                                initCh = ""
                            }}
                        }}

                        // Chuẩn hóa âm đệm khi OCR nhận nhầm ꪫ/ꪺ thành ꪮ/ꪯ ngay trước ꪱ sau phụ âm đầu (VD: ꪁꪮꪱꪉ -> ꪁꪫꪱꪉ)
                        if (isOVowel && nextIsRightVowel && initCh in labialInitials) {{
                            ch = "\uAAAB"
                        }}

                        wordSb.append(ch)
                        for (mk in marks) wordSb.append(mk)

                        if (ch in preVowels) {{
                            hasPre = true
                            if (ch in closedPreVowels) hasClosedPre = true
                        }} else if (ch in rightVowels) {{
                            hasVowel = true
                            if (ch in closedRightVowels) hasClosedRime = true
                        }} else if (isOVowel) {{
                            if (!nextIsRightVowel) hasVowel = true
                        }} else if (isWMedial) {{
                            if (hasMarkVowel) hasVowel = true
                        }} else {{
                            if (!hasInit) {{
                                hasInit = true
                                initCh = ch
                                if (hasMarkVowel) hasVowel = true
                                if (hasClosedMark || hasClosedPre) hasClosedRime = true
                            }} else {{
                                hasCoda = true
                            }}
                        }}
                    }}

                    val wOut = wordSb.toString()
                    if (wOut.isNotEmpty()) {{
                        val firstCp = wOut.codePointAt(0)
                        val startsWithFollowVowel = firstCp == 0xAAB1 || firstCp == 0xAABA || firstCp == 0xAABD ||
                            firstCp == 0xAAB0 || firstCp == 0xAAB2 || firstCp == 0xAAB3 || firstCp == 0xAAB4 ||
                            firstCp == 0xAAB7 || firstCp == 0xAAB8 || firstCp == 0xAABE ||
                            firstCp in 0xAABF..0xAAC2
                        val prevLastCp = if (taiLineSb.isNotEmpty()) taiLineSb.codePointBefore(taiLineSb.length) else -1
                        val prevEndsWithPreVowel = prevLastCp == 0xAAB5 || prevLastCp == 0xAAB6 ||
                            prevLastCp == 0xAAB9 || prevLastCp == 0xAABB || prevLastCp == 0xAABC
                        // Chặn dấu cách giả khi từ trước chỉ là 1 phụ âm đơn trần (VD: ꪁ) và từ sau bắt đầu bằng ꪮ/ꪫ + nguyên âm/phụ âm cuối (VD: ꪮꪱꪉ)
                        val prevToken = taiLineSb.toString().substringAfterLast(' ')
                        val prevIsBareSingleCons = prevToken.length == 1 && prevLastCp in 0xAA80..0xAAAD
                        val nextStartsWithOOrWMedial = (firstCp == 0xAAAE || firstCp == 0xAAAF || firstCp == 0xAAAB) &&
                            wOut.length >= 2 && wOut.codePointAt(1).let {{ cp2 ->
                                cp2 == 0xAAB1 || cp2 == 0xAABA || cp2 == 0xAABD ||
                                    cp2 in setOf(0xAA80, 0xAA89, 0xAA92, 0xAA99, 0xAA9A, 0xAAA3, 0xAAA5, 0xAAAB)
                            }}
                        val noSpace = startsWithFollowVowel || prevEndsWithPreVowel ||
                            (prevIsBareSingleCons && nextStartsWithOOrWMedial)
                        val wFinal = if (prevIsBareSingleCons && (firstCp == 0xAAAE || firstCp == 0xAAAF) &&
                            wOut.length >= 2 && wOut.codePointAt(1) == 0xAAB1
                        ) {{
                            "\uAAAB" + wOut.substring(1)
                        }} else wOut
                        if (taiLineSb.isNotEmpty() && !noSpace) taiLineSb.append(' ')
                        taiLineSb.append(wFinal)
                        if (bilingualLineSb.isNotEmpty() && !noSpace) bilingualLineSb.append(' ')
                        bilingualLineSb.append(wFinal)
                    }}
                }}
            }}

            val biStr = bilingualLineSb.toString().replace(Regex(" {2,}"), " ").trim()
            val taiStr = taiLineSb.toString().replace(Regex(" {2,}"), " ").trim()
            val isOrphanPreVowelOnly = taiStr.length == 1 && taiStr.codePointAt(0) in setOf(0xAAB5, 0xAAB6, 0xAAB9, 0xAABB, 0xAABC)
            if (biStr.isNotEmpty() && !isOrphanPreVowelOnly) bilingualLines.add(biStr)
            if (taiStr.isNotEmpty() && !isOrphanPreVowelOnly) {{
                outLines.add(taiStr)
            }}
            if (lineHasVietContext) {{
                for (mw in lineMlWords) {{
                    if (!mw.used && (hasVietnameseDiacritic(mw.text) || isValidVietLatinToken(mw.text))) {{
                        // Chỉ bổ sung nếu không trùng mạnh với vùng chữ Thái đã nhận
                        mw.used = true
                        if (vietLineSb.isNotEmpty()) vietLineSb.append(' ')
                        vietLineSb.append(mw.text)
                    }}
                }}
            }}
            val vietStr = vietLineSb.toString().trim()
            if (vietStr.isNotEmpty()) {{
                vietLines.add(vietStr)
            }}
        }}

        val avgConf = if (totalGlyphs > 0) ((totalScore / totalGlyphs) * 100f).toInt().coerceIn(0, 99) else 0
        return mapOf(
            "taiScript" to outLines.joinToString("\\n"),
            "vietnameseDetected" to vietLines.joinToString("\\n"),
            "bilingualScript" to bilingualLines.joinToString("\\n"),
            "numbersDetected" to detectedNumbers.joinToString(", "),
            "glyphCount" to totalGlyphs,
            "lineCount" to outLines.size,
            "confidence" to avgConf,
            "engineMode" to "classic_qd1428"
        )
    }}

    private fun matchComp(
        comp: Comp,
        imgW: Int,
        templates: List<GlyphTemplate>,
        hwNn: HwNnModel?,
        allowedRoles: Set<String>
    ): Pair<String?, Float> {{
        val cw = comp.w
        val ch = comp.h
        val aspect = cw.toFloat() / max(1, ch).toFloat()

        // Render component into 16x16 canvas (aspect-preserving, inner 14x14)
        val canvas = FloatArray(256)
        val scale = min(14f / max(1, cw), 14f / max(1, ch))
        val nw = max(1, (cw * scale + 0.5f).toInt())
        val nh = max(1, (ch * scale + 0.5f).toInt())
        val ox = (16 - nw) / 2
        val oy = (16 - nh) / 2

        val counts = FloatArray(256)
        for (pIdx in comp.pixels) {{
            val px = (pIdx % imgW) - comp.x0
            val py = (pIdx / imgW) - comp.y0
            val gx = (ox + (px * scale).toInt()).coerceIn(0, 15)
            val gy = (oy + (py * scale).toInt()).coerceIn(0, 15)
            counts[gy * 16 + gx] += 1f
        }}
        val maxC = counts.maxOrNull() ?: 1f
        val normScale = if (maxC > 0f) 1f / maxC else 1f
        // Tự động tăng độ đậm & làm dày nhẹ nét bút bi viết tay mảnh để khớp chuẩn với mẫu chữ & mạng nơ-ron
        val inkDensity = comp.area.toFloat() / max(1, cw * ch).toFloat()
        val isThinPen = inkDensity < 0.22f && cw >= 10 && ch >= 10
        val strokeGain = if (inkDensity < 0.24f && cw >= 8 && ch >= 8) 1.90f else 1.40f
        for (i in 0 until 256) {{
            canvas[i] = min(1f, counts[i] * normScale * strokeGain)
        }}
        if (isThinPen) {{
            val thickened = canvas.copyOf()
            for (y in 1 until 15) {{
                val off = y * 16
                for (x in 1 until 15) {{
                    val nbMax = max(
                        max(canvas[off + x - 1], canvas[off + x + 1]),
                        max(canvas[(y - 1) * 16 + x], canvas[(y + 1) * 16 + x])
                    )
                    thickened[off + x] = max(canvas[off + x], nbMax * 0.52f)
                }}
            }}
            System.arraycopy(thickened, 0, canvas, 0, 256)
        }}

        // 3x3 Gaussian-like blur
        val blur = FloatArray(256)
        for (y in 0 until 16) {{
            for (x in 0 until 16) {{
                var s = 0f
                var wt = 0f
                for (dy in -1..1) {{
                    val ny = y + dy
                    if (ny !in 0..15) continue
                    for (dx in -1..1) {{
                        val nx = x + dx
                        if (nx !in 0..15) continue
                        val k = (if (dx == 0) 2f else 1f) * (if (dy == 0) 2f else 1f)
                        s += canvas[ny * 16 + nx] * k
                        wt += k
                    }}
                }}
                blur[y * 16 + x] = s / wt
            }}
        }}

        // Hình chiếu ngang & dọc (16+16) cho mạng nơ-ron chữ viết tay
        val hProj = FloatArray(16)
        val vProj = FloatArray(16)
        var hpMax = 0f
        var vpMax = 0f
        for (y in 0 until 16) {{
            var rs = 0f
            for (x in 0 until 16) rs += blur[y * 16 + x]
            hProj[y] = rs / 16f
            if (hProj[y] > hpMax) hpMax = hProj[y]
        }}
        for (x in 0 until 16) {{
            var cs = 0f
            for (y in 0 until 16) cs += blur[y * 16 + x]
            vProj[x] = cs / 16f
            if (vProj[x] > vpMax) vpMax = vProj[x]
        }}
        if (hpMax > 1e-6f) for (i in 0 until 16) hProj[i] /= hpMax
        if (vpMax > 1e-6f) for (i in 0 until 16) vProj[i] /= vpMax

        // L2 normalize grid
        var gNorm = 0f
        for (v in blur) gNorm += v * v
        gNorm = sqrt(gNorm)
        if (gNorm > 1e-6f) {{
            for (i in 0 until 256) blur[i] /= gNorm
        }}

        // 4x4x4 HOG directional gradient histogram
        val hog = FloatArray(64)
        for (y in 1 until 15) {{
            for (x in 1 until 15) {{
                val gx = blur[y * 16 + (x + 1)] - blur[y * 16 + (x - 1)]
                val gy = blur[(y + 1) * 16 + x] - blur[(y - 1) * 16 + x]
                val mag = sqrt(gx * gx + gy * gy)
                if (mag > 1e-5f) {{
                    var ang = atan2(gy.toDouble(), gx.toDouble())
                    if (ang < 0.0) ang += Math.PI
                    if (ang >= Math.PI) ang -= Math.PI
                    val bin = floor(ang / (Math.PI / 4.0)).toInt().coerceIn(0, 3)
                    val cellIdx = ((y / 4) * 4 + (x / 4)) * 4 + bin
                    hog[cellIdx] += mag
                }}
            }}
        }}
        var hNorm = 0f
        for (v in hog) hNorm += v * v
        hNorm = sqrt(hNorm)
        if (hNorm > 1e-6f) {{
            for (i in 0 until 64) hog[i] /= hNorm
        }}

        var bestCh: String? = null
        var bestScore = -1f
        for (tpl in templates) {{
            if (tpl.role !in allowedRoles) continue
            for (v in tpl.variants) {{
                var sg = 0f
                for (i in 0 until 256) sg += blur[i] * v.grid[i]
                var sh = 0f
                for (i in 0 until 64) sh += hog[i] * v.hog[i]
                val arPen = abs(ln(((aspect + 0.05f) / (v.aspect + 0.05f)).toDouble())).toFloat()
                val score = 0.62f * sg + 0.38f * sh - 0.14f * arPen
                if (score > bestScore) {{
                    bestScore = score
                    bestCh = tpl.ch
                }}
            }}
        }}
        // Kết hợp (Ensemble) Mạng nơ-ron viết tay (THW1 int8) + Đối khớp HOG/lưới
        if (hwNn != null) {{
            val feat = FloatArray(354)
            System.arraycopy(blur, 0, feat, 0, 256)
            System.arraycopy(hog, 0, feat, 256, 64)
            System.arraycopy(hProj, 0, feat, 320, 16)
            System.arraycopy(vProj, 0, feat, 336, 16)
            feat[352] = aspect.coerceIn(0.2f, 3.0f) / 3.0f
            feat[353] = comp.area.toFloat() / max(1, cw * ch).toFloat()
            val (nnCh, nnProb) = predictHwNn(hwNn, feat, allowedRoles)
            if (nnCh != null) {{
                if (nnCh == bestCh) {{
                    return Pair(nnCh, (0.68f * nnProb + 0.32f * max(0f, bestScore)).coerceIn(0f, 0.99f))
                }} else if (nnProb >= 0.72f || (nnProb >= 0.45f && nnProb > bestScore - 0.02f)) {{
                    return Pair(nnCh, (0.78f * nnProb + 0.22f * max(0f, bestScore)).coerceIn(0f, 0.99f))
                }}
            }}
        }}
        return Pair(bestCh, bestScore)
    }}
}}
"""
    (pkg_dir / "OfflineTaiOcrEngine.kt").write_text(offline_ocr_kt, encoding="utf-8")

    font_watchdog_kt = f"""package {pkg}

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
class FontWatchdogReceiver : BroadcastReceiver() {{
    companion object {{
        private const val PREFS_NAME = "chu_thai_font_guard"
        private const val KEY_GUARD_ENABLED = "guard_enabled"
        private const val ACTION_CHECK = "com.dnt.thaisonla.ACTION_CHECK_SYSTEM_FONT"
        private const val CHANNEL_ID = "tai_sonla_font_guard"
        private const val NOTIF_ID = 7428

        private val CORE_TAI_GLYPHS = listOf(
            "\uAA80", // ko
            "\uAA82", // kho
            "\uAA9A", // bo
            "\uAAA3", // mo
            "\uAA99", // no
            "\uAAA9", // lo
            "\uAAB9", // mai kua
            "\uAAB1"  // mai ka
        )

        fun getSystemFontStatus(context: Context): Map<String, Any> {{
            val paint = Paint().apply {{
                typeface = Typeface.DEFAULT
                textSize = 36f
            }}
            var matched = 0
            for (g in CORE_TAI_GLYPHS) {{
                val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {{
                    paint.hasGlyph(g)
                }} else {{
                    paint.measureText(g) > 0f
                }}
                if (ok) matched++
            }}
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val guardEnabled = prefs.getBoolean(KEY_GUARD_ENABLED, false)
            val backupExists = try {{
                File(Environment.getExternalStorageDirectory(), "MIUI/backup/AllBackup/ChuThaiSonLa_Font/descript.xml").exists()
            }} catch (_: Exception) {{
                false
            }}
            return mapOf(
                "active" to (matched >= 6),
                "matchedGlyphs" to matched,
                "totalGlyphs" to CORE_TAI_GLYPHS.size,
                "guardEnabled" to guardEnabled,
                "backupExists" to backupExists
            )
        }}

        fun setGuardEnabled(context: Context, enabled: Boolean) {{
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().putBoolean(KEY_GUARD_ENABLED, enabled).apply()
            val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val pi = buildPendingIntent(context)
            am.cancel(pi)
            if (enabled) {{
                val sixHoursMs = 6L * 60L * 60L * 1000L
                am.setInexactRepeating(
                    AlarmManager.ELAPSED_REALTIME,
                    SystemClock.elapsedRealtime() + sixHoursMs,
                    sixHoursMs,
                    pi
                )
            }}
        }}

        private fun buildPendingIntent(context: Context): PendingIntent {{
            val intent = Intent(context, FontWatchdogReceiver::class.java).apply {{
                action = ACTION_CHECK
            }}
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            return PendingIntent.getBroadcast(context, 7428, intent, flags)
        }}
    }}

    override fun onReceive(context: Context, intent: Intent?) {{
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val guardEnabled = prefs.getBoolean(KEY_GUARD_ENABLED, false)
        if (!guardEnabled) return

        if (intent?.action == Intent.ACTION_BOOT_COMPLETED) {{
            setGuardEnabled(context, true)
        }}

        val st = getSystemFontStatus(context)
        val active = st["active"] as? Boolean ?: false
        if (!active) {{
            showResetAlert(context)
        }}
    }}

    private fun showResetAlert(context: Context) {{
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
            val ch = NotificationChannel(
                CHANNEL_ID,
                "Duy trì Font Chữ Thái Sơn La",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {{
                description = "Thông báo ngay khi HyperOS/MIUI đặt lại font hệ thống về mặc định"
            }}
            nm.createNotificationChannel(ch)
        }}
        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {{
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }}
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val contentPi = if (launchIntent != null) {{
            PendingIntent.getActivity(context, 7429, launchIntent, flags)
        }} else null

        val notif = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Font Chữ Thái Sơn La đã bị hệ thống đặt lại")
            .setContentText("Chạm để mở app và khôi phục lại font hiển thị trên Zalo / toàn máy.")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .apply {{ if (contentPi != null) setContentIntent(contentPi) }}
            .build()
        try {{
            nm.notify(NOTIF_ID, notif)
        }} catch (_: SecurityException) {{}}
    }}
}}
"""
    (pkg_dir / "FontWatchdogReceiver.kt").write_text(font_watchdog_kt, encoding="utf-8")

    tai_font_auto_kt = """package __PKG__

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
""".replace("__PKG__", pkg)
    (pkg_dir / "TaiFontAutoInstallerService.kt").write_text(tai_font_auto_kt, encoding="utf-8")
    live_camera_kt = r"""package __PKG__

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.SurfaceTexture
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.util.Size
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.OrientationEventListener
import android.view.ScaleGestureDetector
import android.view.Surface
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import org.json.JSONArray
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

class LiveCameraOcrActivity : Activity(), SensorEventListener {

    private enum class DisplayMode(val label: String) {
        BOTH("Cả 2"),
        VIET_ONLY("Dịch Việt"),
        ROMAN_ONLY("Phiên âm")
    }

    data class OverlayLine(
        val x0: Float,
        val y0: Float,
        val x1: Float,
        val y1: Float,
        val taiText: String,
        val roman: String,
        val viet: String,
        val isViet: Boolean,
        val bgColor: Int,
        val isLightBg: Boolean,
        val angleDeg: Float = 0f
    )

    private val reqCameraPerm = 9101
    private val mainHandler = Handler(Looper.getMainLooper())
    private val ocrExecutor = Executors.newSingleThreadExecutor()
    private val trackExecutor = Executors.newSingleThreadExecutor()
    private val isProcessing = AtomicBoolean(false)
    private val isTrackingFrame = AtomicBoolean(false)

    private lateinit var textureView: TextureView
    private lateinit var frozenImageView: ImageView
    private lateinit var overlayView: LiveOverlayView
    private lateinit var statusPill: TextView
    private lateinit var btnMode: TextView
    private lateinit var btnFlash: TextView
    private lateinit var btnPause: TextView
    private lateinit var btnCapture: TextView
    private lateinit var zoomBadge: TextView
    private val zoomPresetButtons = ArrayList<Pair<Float, TextView>>()

    private var cameraThread: HandlerThread? = null
    private var cameraHandler: Handler? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var previewRequestBuilder: CaptureRequest.Builder? = null
    private var previewSize: Size = Size(1280, 720)
    private var cameraId: String? = null
    private var hasFlash = false
    private var flashOn = false

    private var sensorActiveRect: Rect? = null
    private var minZoom: Float = 1.0f
    private var maxZoom: Float = 4.0f
    private var currentZoom: Float = 1.0f
    private lateinit var scaleDetector: ScaleGestureDetector
    private var isScalingGesture = false

    // Real-time AR Motion Tracking (60Hz Gyroscope + Optical Block Translation)
    private var sensorManager: SensorManager? = null
    private var gyroSensor: Sensor? = null
    private var lastGyroNs: Long = 0L
    private val motionLock = Any()
    private var trackDx: Float = 0f
    private var trackDy: Float = 0f
    private var trackDeg: Float = 0f
    private var prevLuma: IntArray? = null
    private var lastOpticalMs: Long = 0L
    private var emptyOcrStreak: Int = 0
    private var stableLines: List<OverlayLine> = emptyList()
    private var orientationListener: OrientationEventListener? = null
    @Volatile private var ocrRotateTurns: Int = 0

    @Volatile private var isPaused = false
    @Volatile private var isDestroyedFlag = false
    private var frozenBitmap: Bitmap? = null
    private var displayMode: DisplayMode = DisplayMode.BOTH

    private val scanLoopRunnable = object : Runnable {
        override fun run() {
            if (isDestroyedFlag) return
            if (!isPaused) {
                triggerOcrPass(forceSnapshot = false)
            }
            mainHandler.postDelayed(this, 900L)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        gyroSensor = sensorManager?.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
        orientationListener = object : OrientationEventListener(this) {
            override fun onOrientationChanged(orientation: Int) {
                if (orientation == ORIENTATION_UNKNOWN) return
                val nextTurns = when {
                    orientation in 235..305 -> 3 // Cầm ngang xoay trái (đầu máy sang trái, mép phải hướng lên)
                    orientation in 55..125 -> 1  // Cầm ngang xoay phải (đầu máy sang phải, mép trái hướng lên)
                    orientation >= 325 || orientation <= 35 -> 0 // Cầm dọc chuẩn
                    else -> ocrRotateTurns
                }
                if (nextTurns != ocrRotateTurns) {
                    ocrRotateTurns = nextTurns
                    mainHandler.post {
                        if (!isPaused && !isDestroyedFlag) {
                            stableLines = emptyList()
                            synchronized(motionLock) {
                                trackDx = 0f; trackDy = 0f; trackDeg = 0f
                            }
                            overlayView.setLinesAndMotion(emptyList(), 0f, 0f, 0f)
                        }
                    }
                }
            }
        }

        scaleDetector = ScaleGestureDetector(this, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
            override fun onScaleBegin(detector: ScaleGestureDetector): Boolean {
                isScalingGesture = true
                return true
            }

            override fun onScale(detector: ScaleGestureDetector): Boolean {
                if (!isPaused) {
                    val target = (currentZoom * detector.scaleFactor).coerceIn(minZoom, maxZoom)
                    applyCameraZoom(target)
                }
                return true
            }
        })
        buildUi()
        ocrExecutor.execute { LiveTaiTranslator.ensureLoaded(assets) }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onSensorChanged(event: SensorEvent?) {
        if (event == null || isPaused || isDestroyedFlag) return
        if (event.sensor.type != Sensor.TYPE_GYROSCOPE) return
        val ts = event.timestamp
        if (lastGyroNs == 0L) {
            lastGyroNs = ts
            return
        }
        val dt = ((ts - lastGyroNs) * 1e-9).toFloat()
        lastGyroNs = ts
        if (dt <= 0f || dt > 0.12f) return

        val wx = event.values[0] // pitch (tilt up/down)
        val wy = event.values[1] // yaw (pan left/right)
        val wz = event.values[2] // roll (rotate screen plane)
        if (abs(wx) < 0.004f && abs(wy) < 0.004f && abs(wz) < 0.004f) return

        val vh = max(1, textureView.height).toFloat()
        val focalPx = vh * 0.92f * currentZoom
        val dDx = wy * dt * focalPx
        val dDy = wx * dt * focalPx
        val dDeg = Math.toDegrees((wz * dt).toDouble()).toFloat()

        val nx: Float
        val ny: Float
        val nd: Float
        synchronized(motionLock) {
            trackDx = (trackDx + dDx).coerceIn(-vh * 0.55f, vh * 0.55f)
            trackDy = (trackDy + dDy).coerceIn(-vh * 0.55f, vh * 0.55f)
            trackDeg = (trackDeg + dDeg).coerceIn(-20f, 20f)
            nx = trackDx
            ny = trackDy
            nd = trackDeg
        }
        overlayView.setMotionTransform(nx, ny, nd)
    }

    private fun scheduleOpticalTrack() {
        if (isPaused || isDestroyedFlag || stableLines.isEmpty()) return
        val now = System.currentTimeMillis()
        if (now - lastOpticalMs < 85L) return
        if (!isTrackingFrame.compareAndSet(false, true)) return
        lastOpticalMs = now

        val tw = 64
        val th = 80
        val tiny = try {
            textureView.getBitmap(tw, th)
        } catch (_: Exception) {
            null
        }
        if (tiny == null) {
            isTrackingFrame.set(false)
            return
        }
        val vw = max(1, textureView.width).toFloat()
        val vh = max(1, textureView.height).toFloat()

        trackExecutor.execute {
            try {
                val px = IntArray(tw * th)
                tiny.getPixels(px, 0, tw, 0, 0, tw, th)
                tiny.recycle()
                val cur = IntArray(tw * th)
                for (i in px.indices) {
                    val c = px[i]
                    cur[i] = (((c shr 16) and 0xFF) * 77 + ((c shr 8) and 0xFF) * 150 + (c and 0xFF) * 29) shr 8
                }
                val prev = prevLuma
                prevLuma = cur
                if (prev != null && prev.size == cur.size) {
                    // Search central crop for pure translation (handles parallel hand shift where gyro is 0)
                    val margin = 8
                    val maxShift = 5
                    var bestSad = Long.MAX_VALUE
                    var zeroSad = 0L
                    var bestDx = 0
                    var bestDy = 0

                    for (sy in -maxShift..maxShift) {
                        for (sx in -maxShift..maxShift) {
                            var sad = 0L
                            var y = margin
                            while (y < th - margin) {
                                val rowCur = y * tw
                                val rowPrev = (y - sy) * tw
                                var x = margin
                                while (x < tw - margin) {
                                    sad += abs(cur[rowCur + x] - prev[rowPrev + x - sx])
                                    x += 2
                                }
                                y += 2
                            }
                            if (sx == 0 && sy == 0) zeroSad = sad
                            if (sad < bestSad) {
                                bestSad = sad
                                bestDx = sx
                                bestDy = sy
                            }
                        }
                    }

                    // Apply optical correction only when clearly better than zero shift and not huge jump
                    if ((bestDx != 0 || bestDy != 0) && bestSad * 100L < zeroSad * 88L) {
                        val shiftPxX = bestDx * (vw / tw) * 0.45f
                        val shiftPxY = bestDy * (vh / th) * 0.45f
                        val nx: Float
                        val ny: Float
                        val nd: Float
                        synchronized(motionLock) {
                            trackDx = (trackDx + shiftPxX).coerceIn(-vh * 0.55f, vh * 0.55f)
                            trackDy = (trackDy + shiftPxY).coerceIn(-vh * 0.55f, vh * 0.55f)
                            nx = trackDx
                            ny = trackDy
                            nd = trackDeg
                        }
                        mainHandler.post {
                            if (!isDestroyedFlag && !isPaused) {
                                overlayView.setMotionTransform(nx, ny, nd)
                            }
                        }
                    }
                }
            } catch (_: Exception) {
            } finally {
                isTrackingFrame.set(false)
            }
        }
    }

    private fun dp(v: Int): Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics).toInt()

    private fun dpF(v: Float): Float =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, resources.displayMetrics)

    private fun pillBg(fillColor: Int, strokeColor: Int = Color.TRANSPARENT, radiusDp: Int = 22): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(radiusDp).toFloat()
            setColor(fillColor)
            if (strokeColor != Color.TRANSPARENT) {
                setStroke(dp(1), strokeColor)
            }
        }
    }

    private fun makeTopButton(text: String, bgColor: Int = Color.parseColor("#B30F172A")): TextView {
        return TextView(this).apply {
            this.text = text
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(13), dp(7), dp(13), dp(7))
            background = pillBg(bgColor, Color.parseColor("#44FFFFFF"), 20)
        }
    }

    @SuppressLint("ClickableViewAccessibility")
    private fun buildUi() {
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        }

        textureView = TextureView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
            surfaceTextureListener = object : TextureView.SurfaceTextureListener {
                override fun onSurfaceTextureAvailable(st: SurfaceTexture, w: Int, h: Int) {
                    openCameraIfPermitted(w, h)
                }
                override fun onSurfaceTextureSizeChanged(st: SurfaceTexture, w: Int, h: Int) {
                    configureTransform(w, h)
                }
                override fun onSurfaceTextureDestroyed(st: SurfaceTexture): Boolean = true
                override fun onSurfaceTextureUpdated(st: SurfaceTexture) {
                    scheduleOpticalTrack()
                }
            }
            setOnTouchListener { _, event ->
                scaleDetector.onTouchEvent(event)
                when (event.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        isScalingGesture = false
                    }
                    MotionEvent.ACTION_UP -> {
                        if (!isScalingGesture && !isPaused) {
                            triggerOcrPass(forceSnapshot = false)
                        }
                        isScalingGesture = false
                    }
                }
                true
            }
        }
        root.addView(textureView)

        frozenImageView = ImageView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
            scaleType = ImageView.ScaleType.FIT_XY
            visibility = View.GONE
        }
        root.addView(frozenImageView)

        overlayView = LiveOverlayView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
            isClickable = false
        }
        root.addView(overlayView)

        // Top HUD bar
        val topContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(34), dp(12), dp(8))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.TOP
            )
        }

        val topRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        val btnClose = makeTopButton("✕  Đóng").apply {
            setOnClickListener {
                setResult(RESULT_CANCELED)
                finish()
            }
        }
        topRow.addView(btnClose)

        val spacer1 = View(this).apply {
            layoutParams = LinearLayout.LayoutParams(0, 1, 1f)
        }
        topRow.addView(spacer1)

        btnMode = makeTopButton("Hiện: Cả 2", Color.parseColor("#CC1E3A5F")).apply {
            setOnClickListener {
                displayMode = when (displayMode) {
                    DisplayMode.BOTH -> DisplayMode.VIET_ONLY
                    DisplayMode.VIET_ONLY -> DisplayMode.ROMAN_ONLY
                    DisplayMode.ROMAN_ONLY -> DisplayMode.BOTH
                }
                text = "Hiện: ${displayMode.label}"
                overlayView.setMode(displayMode)
            }
        }
        topRow.addView(btnMode)

        val gapTop = View(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(8), 1)
        }
        topRow.addView(gapTop)

        btnFlash = makeTopButton("⚡ Đèn", Color.parseColor("#B30F172A")).apply {
            setOnClickListener { toggleFlash() }
        }
        topRow.addView(btnFlash)
        topContainer.addView(topRow)

        statusPill = TextView(this).apply {
            text = "Đưa camera vào chữ Thái • Chụm 2 ngón để zoom"
            setTextColor(Color.parseColor("#F1F5F9"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
            gravity = Gravity.CENTER
            setPadding(dp(11), dp(4), dp(11), dp(4))
            background = pillBg(Color.parseColor("#880F172A"), Color.parseColor("#33FFFFFF"), 14)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                gravity = Gravity.CENTER_HORIZONTAL
                topMargin = dp(6)
            }
        }
        topContainer.addView(statusPill)
        root.addView(topContainer)

        // Bottom HUD: compact Zoom bar + Pause / Capture controls
        val bottomContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(14), dp(8), dp(14), dp(26))
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM
            )
        }

        val zoomBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(6), dp(4), dp(6), dp(4))
            background = pillBg(Color.parseColor("#AA0F172A"), Color.parseColor("#44FFFFFF"), 20)
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                bottomMargin = dp(10)
            }
        }

        val btnZoomOut = TextView(this).apply {
            text = "−"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(10), dp(2), dp(10), dp(2))
            setOnClickListener {
                if (!isPaused) applyCameraZoom((currentZoom - 0.5f).coerceIn(minZoom, maxZoom))
            }
        }
        zoomBar.addView(btnZoomOut)

        zoomPresetButtons.clear()
        for (preset in listOf(1.0f, 2.0f, 3.0f)) {
            val tv = TextView(this).apply {
                text = "${preset.toInt()}x"
                setTextColor(Color.WHITE)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
                setPadding(dp(10), dp(4), dp(10), dp(4))
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.WRAP_CONTENT,
                    LinearLayout.LayoutParams.WRAP_CONTENT
                ).apply {
                    marginStart = dp(2)
                    marginEnd = dp(2)
                }
                setOnClickListener {
                    if (!isPaused) applyCameraZoom(preset.coerceIn(minZoom, maxZoom))
                }
            }
            zoomPresetButtons.add(Pair(preset, tv))
            zoomBar.addView(tv)
        }

        val btnZoomIn = TextView(this).apply {
            text = "+"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(10), dp(2), dp(10), dp(2))
            setOnClickListener {
                if (!isPaused) applyCameraZoom((currentZoom + 0.5f).coerceIn(minZoom, maxZoom))
            }
        }
        zoomBar.addView(btnZoomIn)

        zoomBadge = TextView(this).apply {
            text = "1.0x"
            setTextColor(Color.parseColor("#FDE68A"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(dp(6), dp(2), dp(8), dp(2))
        }
        zoomBar.addView(zoomBadge)
        bottomContainer.addView(zoomBar)
        updateZoomUi()

        val controlsRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }

        btnPause = TextView(this).apply {
            text = "⏸  Tạm dừng"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14.5f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(18), dp(12), dp(18), dp(12))
            background = pillBg(Color.parseColor("#E61E293B"), Color.parseColor("#88CBD5E1"), 26)
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = dp(10)
            }
            setOnClickListener { togglePause() }
        }
        controlsRow.addView(btnPause)

        btnCapture = TextView(this).apply {
            text = "📷  Chụp vào app"
            setTextColor(Color.parseColor("#0B1726"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14.5f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(18), dp(12), dp(18), dp(12))
            background = pillBg(Color.parseColor("#F8FAFC"), Color.parseColor("#FF38BDF8"), 26)
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1.15f)
            setOnClickListener { captureAndReturnToApp() }
        }
        controlsRow.addView(btnCapture)

        bottomContainer.addView(controlsRow)
        root.addView(bottomContainer)

        setContentView(root)
    }

    private fun updateZoomUi() {
        zoomBadge.text = String.format("%.1fx", currentZoom)
        for ((preset, tv) in zoomPresetButtons) {
            val active = abs(currentZoom - preset) < 0.25f
            tv.background = if (active) {
                pillBg(Color.parseColor("#EE38BDF8"), Color.TRANSPARENT, 14)
            } else {
                null
            }
            tv.setTextColor(if (active) Color.parseColor("#0B1726") else Color.WHITE)
        }
    }

    private fun applyCameraZoom(targetZoom: Float) {
        val clamped = targetZoom.coerceIn(minZoom, maxZoom)
        currentZoom = clamped
        mainHandler.post { updateZoomUi() }
        try {
            val builder = previewRequestBuilder ?: return
            val session = captureSession ?: return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.set(CaptureRequest.CONTROL_ZOOM_RATIO, clamped)
            } else {
                val active = sensorActiveRect ?: return
                val cropW = (active.width() / clamped).roundToInt().coerceAtLeast(1)
                val cropH = (active.height() / clamped).roundToInt().coerceAtLeast(1)
                val left = ((active.width() - cropW) / 2).coerceAtLeast(0)
                val top = ((active.height() - cropH) / 2).coerceAtLeast(0)
                builder.set(CaptureRequest.SCALER_CROP_REGION, Rect(left, top, left + cropW, top + cropH))
            }
            session.setRepeatingRequest(builder.build(), null, cameraHandler)
        } catch (_: Exception) {}
    }

    private fun resetMotionTracking() {
        synchronized(motionLock) {
            trackDx = 0f
            trackDy = 0f
            trackDeg = 0f
        }
        prevLuma = null
        overlayView.setMotionTransform(0f, 0f, 0f)
    }

    private fun togglePause() {
        if (!isPaused) {
            isPaused = true
            resetMotionTracking()
            val snap = textureView.bitmap
            if (snap != null) {
                frozenBitmap?.recycle()
                frozenBitmap = snap
                frozenImageView.setImageBitmap(snap)
                frozenImageView.visibility = View.VISIBLE
                triggerOcrPass(forceSnapshot = true, explicitBitmap = snap)
            }
            btnPause.text = "▶  Tiếp tục"
            btnPause.background = pillBg(Color.parseColor("#E60E7C66"), Color.parseColor("#88A7F3D0"), 26)
            statusPill.text = "Đã dừng hình — Bấm Tiếp tục hoặc Chụp vào app"
        } else {
            isPaused = false
            resetMotionTracking()
            frozenImageView.setImageBitmap(null)
            frozenImageView.visibility = View.GONE
            frozenBitmap?.recycle()
            frozenBitmap = null
            btnPause.text = "⏸  Tạm dừng"
            btnPause.background = pillBg(Color.parseColor("#E61E293B"), Color.parseColor("#88CBD5E1"), 26)
            statusPill.text = "Đưa camera vào chữ Thái • Chụm 2 ngón để zoom"
            triggerOcrPass(forceSnapshot = false)
        }
    }

    private fun captureAndReturnToApp() {
        val bmp = frozenBitmap ?: textureView.bitmap
        if (bmp == null) {
            Toast.makeText(this, "Camera chưa sẵn sàng, vui lòng thử lại", Toast.LENGTH_SHORT).show()
            return
        }
        btnCapture.isEnabled = false
        statusPill.text = "Đang lưu ảnh chụp..."
        ocrExecutor.execute {
            try {
                val outFile = File(cacheDir, "live_cam_capture_${System.currentTimeMillis()}.png")
                FileOutputStream(outFile).use { fos ->
                    bmp.compress(Bitmap.CompressFormat.PNG, 100, fos)
                }
                if (bmp !== frozenBitmap) {
                    bmp.recycle()
                }
                mainHandler.post {
                    val data = Intent().putExtra("imagePath", outFile.absolutePath)
                    setResult(RESULT_OK, data)
                    finish()
                }
            } catch (e: Exception) {
                mainHandler.post {
                    btnCapture.isEnabled = true
                    statusPill.text = "Lỗi lưu ảnh: ${e.message}"
                }
            }
        }
    }

    private fun toggleFlash() {
        if (!hasFlash) {
            Toast.makeText(this, "Thiết bị không hỗ trợ đèn Flash", Toast.LENGTH_SHORT).show()
            return
        }
        flashOn = !flashOn
        btnFlash.text = if (flashOn) "⚡ Bật" else "⚡ Đèn"
        btnFlash.background = pillBg(
            if (flashOn) Color.parseColor("#DDD97706") else Color.parseColor("#B30F172A"),
            Color.parseColor("#44FFFFFF"),
            20
        )
        try {
            val builder = previewRequestBuilder ?: return
            val session = captureSession ?: return
            builder.set(
                CaptureRequest.FLASH_MODE,
                if (flashOn) CaptureRequest.FLASH_MODE_TORCH else CaptureRequest.FLASH_MODE_OFF
            )
            session.setRepeatingRequest(builder.build(), null, cameraHandler)
        } catch (_: Exception) {}
    }

    private fun samplePaperColor(bmp: Bitmap, x0: Float, y0: Float, x1: Float, y1: Float): Pair<Int, Boolean> {
        val w = bmp.width
        val h = bmp.height
        if (w <= 4 || h <= 4) return Pair(Color.argb(244, 245, 244, 240), true)

        val px0 = (x0 * w).toInt().coerceIn(0, w - 1)
        val px1 = (x1 * w).toInt().coerceIn(px0, w - 1)
        val pyTop = ((y0 * h).toInt() - 2).coerceIn(0, h - 1)
        val pyBot = ((y1 * h).toInt() + 2).coerceIn(0, h - 1)

        val samples = ArrayList<Int>(24)
        val steps = 8
        for (i in 0..steps) {
            val sx = px0 + ((px1 - px0) * i) / max(1, steps)
            samples.add(bmp.getPixel(sx.coerceIn(0, w - 1), pyTop))
            samples.add(bmp.getPixel(sx.coerceIn(0, w - 1), pyBot))
        }
        if (samples.isEmpty()) return Pair(Color.argb(244, 245, 244, 240), true)

        samples.sortBy { c ->
            (Color.red(c) * 299 + Color.green(c) * 587 + Color.blue(c) * 114)
        }
        val start = samples.size / 2
        var rSum = 0
        var gSum = 0
        var bSum = 0
        var cnt = 0
        for (i in start until samples.size) {
            val c = samples[i]
            rSum += Color.red(c)
            gSum += Color.green(c)
            bSum += Color.blue(c)
            cnt++
        }
        val r = (rSum / max(1, cnt)).coerceIn(0, 255)
        val g = (gSum / max(1, cnt)).coerceIn(0, 255)
        val b = (bSum / max(1, cnt)).coerceIn(0, 255)
        val lum = (r * 299 + g * 587 + b * 114) / 1000
        return Pair(Color.argb(244, r, g, b), lum >= 120)
    }

    private fun isNoisyLine(text: String): Boolean {
        val clean = text.replace(" ", "")
        if (clean.length < 2) return true
        // Filter repeated single-char OCR artifacts like "eeeeeeee" on page edges
        if (clean.length >= 5) {
            val maxRepeat = clean.groupingBy { it }.eachCount().values.maxOrNull() ?: 0
            if (maxRepeat.toFloat() / clean.length.toFloat() > 0.72f) return true
        }
        return false
    }

    private fun stabilizeLines(
        incoming: List<OverlayLine>,
        prev: List<OverlayLine>,
        shiftNormX: Float,
        shiftNormY: Float
    ): List<OverlayLine> {
        if (prev.isEmpty() || abs(shiftNormX) > 0.14f || abs(shiftNormY) > 0.14f) return incoming
        val out = ArrayList<OverlayLine>(incoming.size)
        for (ln in incoming) {
            var bestOld: OverlayLine? = null
            var bestOverlap = 0f
            for (old in prev) {
                if (abs(old.angleDeg - ln.angleDeg) > 1f) continue
                val iou = if (abs(ln.angleDeg) > 1f) {
                    val ox0 = old.x0 + shiftNormX
                    val ox1 = old.x1 + shiftNormX
                    val inter = min(ln.x1, ox1) - max(ln.x0, ox0)
                    val union = max(ln.x1, ox1) - min(ln.x0, ox0)
                    if (union > 0.001f) inter / union else 0f
                } else {
                    val oy0 = old.y0 + shiftNormY
                    val oy1 = old.y1 + shiftNormY
                    val inter = min(ln.y1, oy1) - max(ln.y0, oy0)
                    val union = max(ln.y1, oy1) - min(ln.y0, oy0)
                    if (union > 0.001f) inter / union else 0f
                }
                if (iou > bestOverlap) {
                    bestOverlap = iou
                    bestOld = old
                }
            }
            if (bestOld != null && bestOverlap >= 0.45f) {
                val alpha = 0.68f
                out.add(
                    ln.copy(
                        x0 = ln.x0 * alpha + (bestOld.x0 + shiftNormX) * (1f - alpha),
                        y0 = ln.y0 * alpha + (bestOld.y0 + shiftNormY) * (1f - alpha),
                        x1 = ln.x1 * alpha + (bestOld.x1 + shiftNormX) * (1f - alpha),
                        y1 = ln.y1 * alpha + (bestOld.y1 + shiftNormY) * (1f - alpha)
                    )
                )
            } else {
                out.add(ln)
            }
        }
        return out
    }

    private fun triggerOcrPass(forceSnapshot: Boolean, explicitBitmap: Bitmap? = null) {
        if (isDestroyedFlag) return
        if (!forceSnapshot && isPaused) return
        if (!isProcessing.compareAndSet(false, true)) return

        // Anchor motion snapshot at the EXACT instant the frame is grabbed
        val anchorDx: Float
        val anchorDy: Float
        val anchorDeg: Float
        synchronized(motionLock) {
            anchorDx = trackDx
            anchorDy = trackDy
            anchorDeg = trackDeg
        }

        val srcBmp = explicitBitmap ?: textureView.bitmap
        if (srcBmp == null) {
            isProcessing.set(false)
            return
        }
        val vw = max(1, textureView.width).toFloat()
        val vh = max(1, textureView.height).toFloat()
        val shouldRecycleSrc = (explicitBitmap == null)

        ocrExecutor.execute {
            var workBmp: Bitmap? = null
            try {
                LiveTaiTranslator.ensureLoaded(assets)
                val maxSide = if (forceSnapshot) 1400 else 1024
                val sw = srcBmp.width
                val sh = srcBmp.height
                workBmp = if (sw > maxSide || sh > maxSide) {
                    val sc = min(maxSide.toFloat() / sw, maxSide.toFloat() / sh)
                    Bitmap.createScaledBitmap(srcBmp, max(1, (sw * sc).toInt()), max(1, (sh * sc).toInt()), true)
                } else {
                    srcBmp
                }
                val manualTurns = ocrRotateTurns
                var ocrInputBmp: Bitmap = workBmp
                if (manualTurns != 0) {
                    val m = Matrix()
                    m.postRotate(manualTurns * 90f)
                    ocrInputBmp = Bitmap.createBitmap(workBmp, 0, 0, workBmp.width, workBmp.height, m, true)
                }
                val baos = ByteArrayOutputStream()
                ocrInputBmp.compress(Bitmap.CompressFormat.JPEG, 85, baos)
                val bytes = baos.toByteArray()
                if (ocrInputBmp !== workBmp && !ocrInputBmp.isRecycled) {
                    try { ocrInputBmp.recycle() } catch (_: Exception) {}
                }

                val res = OfflineTaiOcrEngine.recognize(assets, bytes, filesDir, autoOrient = (manualTurns == 0))
                val autoTurns = (res["autoRotatedTurns"] as? Number)?.toInt() ?: 0
                val totalTurns = (manualTurns + autoTurns) % 4
                val drawAngleDeg = when (totalTurns) {
                    3 -> 90f
                    1 -> -90f
                    else -> 0f
                }
                @Suppress("UNCHECKED_CAST")
                val rawBoxes = res["lineBoxes"] as? List<Map<String, Any>> ?: emptyList()
                val parsed = ArrayList<OverlayLine>(rawBoxes.size)
                for (box in rawBoxes) {
                    val txt = (box["text"] as? String)?.trim() ?: continue
                    if (txt.isEmpty()) continue
                    val rx0 = ((box["x0"] as? Number)?.toFloat() ?: 0f).coerceIn(0f, 1f)
                    val ry0 = ((box["y0"] as? Number)?.toFloat() ?: 0f).coerceIn(0f, 1f)
                    val rx1 = ((box["x1"] as? Number)?.toFloat() ?: 1f).coerceIn(0f, 1f)
                    val ry1 = ((box["y1"] as? Number)?.toFloat() ?: 1f).coerceIn(0f, 1f)
                    if ((ry1 - ry0) < 0.010f) continue
                    val sx0: Float; val sy0: Float; val sx1: Float; val sy1: Float
                    when (totalTurns) {
                        3 -> {
                            sx0 = (1f - ry1).coerceIn(0f, 1f)
                            sx1 = (1f - ry0).coerceIn(0f, 1f)
                            sy0 = rx0
                            sy1 = rx1
                        }
                        1 -> {
                            sx0 = ry0
                            sx1 = ry1
                            sy0 = (1f - rx1).coerceIn(0f, 1f)
                            sy1 = (1f - rx0).coerceIn(0f, 1f)
                        }
                        else -> {
                            sx0 = rx0; sy0 = ry0; sx1 = rx1; sy1 = ry1
                        }
                    }
                    val isViet = (box["isViet"] as? Boolean) == true
                    val tr = if (isViet) Pair(txt, txt) else LiveTaiTranslator.translateLine(txt)
                    if (!isViet && isNoisyLine(tr.first) && isNoisyLine(tr.second)) continue
                    val (bgCol, isLight) = samplePaperColor(workBmp, sx0, sy0, sx1, sy1)
                    parsed.add(
                        OverlayLine(
                            x0 = sx0,
                            y0 = sy0,
                            x1 = sx1,
                            y1 = sy1,
                            taiText = txt,
                            roman = tr.first,
                            viet = tr.second,
                            isViet = isViet,
                            bgColor = bgCol,
                            isLightBg = isLight,
                            angleDeg = drawAngleDeg
                        )
                    )
                }
                mainHandler.post {
                    if (isDestroyedFlag) return@post
                    if (!forceSnapshot && isPaused) return@post

                    // Preserve any hand motion that occurred WHILE OCR was running so text stays glued to paper!
                    val remDx: Float
                    val remDy: Float
                    val remDeg: Float
                    synchronized(motionLock) {
                        if (forceSnapshot) {
                            trackDx = 0f
                            trackDy = 0f
                            trackDeg = 0f
                        } else {
                            trackDx -= anchorDx
                            trackDy -= anchorDy
                            trackDeg -= anchorDeg
                        }
                        remDx = trackDx
                        remDy = trackDy
                        remDeg = trackDeg
                    }

                    if (parsed.isEmpty() && !forceSnapshot && stableLines.isNotEmpty() && emptyOcrStreak < 1) {
                        emptyOcrStreak++
                        overlayView.setMotionTransform(remDx, remDy, remDeg)
                    } else {
                        emptyOcrStreak = 0
                        val smoothed = if (forceSnapshot) {
                            parsed
                        } else {
                            stabilizeLines(parsed, stableLines, anchorDx / vw, anchorDy / vh)
                        }
                        stableLines = smoothed
                        overlayView.setLinesAndMotion(smoothed, remDx, remDy, remDeg)
                    }

                    if (!isPaused) {
                        statusPill.text = if (stableLines.isNotEmpty()) {
                            "Đang bám ${stableLines.size} dòng • Chụm 2 ngón để zoom"
                        } else {
                            "Đưa camera vào chữ Thái • Chụm 2 ngón để zoom"
                        }
                    }
                }
            } catch (_: Exception) {
            } finally {
                if (workBmp != null && workBmp !== srcBmp && !workBmp.isRecycled) {
                    try { workBmp.recycle() } catch (_: Exception) {}
                }
                if (shouldRecycleSrc && !srcBmp.isRecycled) {
                    try { srcBmp.recycle() } catch (_: Exception) {}
                }
                isProcessing.set(false)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        lastGyroNs = 0L
        gyroSensor?.let {
            sensorManager?.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
        }
        if (orientationListener?.canDetectOrientation() == true) {
            orientationListener?.enable()
        }
        startCameraThread()
        if (textureView.isAvailable) {
            openCameraIfPermitted(textureView.width, textureView.height)
        }
        mainHandler.removeCallbacks(scanLoopRunnable)
        mainHandler.postDelayed(scanLoopRunnable, 750L)
    }

    override fun onPause() {
        sensorManager?.unregisterListener(this)
        orientationListener?.disable()
        mainHandler.removeCallbacks(scanLoopRunnable)
        closeCamera()
        stopCameraThread()
        super.onPause()
    }

    override fun onDestroy() {
        isDestroyedFlag = true
        sensorManager?.unregisterListener(this)
        mainHandler.removeCallbacksAndMessages(null)
        frozenBitmap?.recycle()
        frozenBitmap = null
        ocrExecutor.shutdownNow()
        trackExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun startCameraThread() {
        if (cameraThread != null) return
        cameraThread = HandlerThread("TaiLiveCamThread").also { it.start() }
        cameraHandler = Handler(cameraThread!!.looper)
    }

    private fun stopCameraThread() {
        try {
            cameraThread?.quitSafely()
            cameraThread?.join(500)
        } catch (_: Exception) {}
        cameraThread = null
        cameraHandler = null
    }

    private fun openCameraIfPermitted(viewW: Int, viewH: Int) {
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), reqCameraPerm)
            return
        }
        openBackCamera(viewW, viewH)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == reqCameraPerm) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                if (textureView.isAvailable) {
                    openBackCamera(textureView.width, textureView.height)
                }
            } else {
                Toast.makeText(this, "Cần quyền Camera để quét dịch trực tiếp", Toast.LENGTH_LONG).show()
                setResult(RESULT_CANCELED)
                finish()
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun openBackCamera(viewW: Int, viewH: Int) {
        try {
            val manager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
            var chosenId: String? = null
            for (id in manager.cameraIdList) {
                val chars = manager.getCameraCharacteristics(id)
                val facing = chars.get(CameraCharacteristics.LENS_FACING)
                if (facing == CameraCharacteristics.LENS_FACING_BACK) {
                    chosenId = id
                    hasFlash = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
                    sensorActiveRect = chars.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
                    val digitalMax = chars.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 1.0f
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        val range = chars.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE)
                        minZoom = max(1.0f, range?.lower ?: 1.0f)
                        maxZoom = min(6.0f, max(digitalMax, range?.upper ?: digitalMax)).coerceAtLeast(1.0f)
                    } else {
                        minZoom = 1.0f
                        maxZoom = min(6.0f, digitalMax).coerceAtLeast(1.0f)
                    }
                    val map = chars.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
                    val choices = map?.getOutputSizes(SurfaceTexture::class.java) ?: emptyArray()
                    previewSize = chooseOptimalSize(choices, viewW, viewH)
                    break
                }
            }
            val cid = chosenId ?: manager.cameraIdList.firstOrNull() ?: return
            cameraId = cid
            configureTransform(viewW, viewH)
            manager.openCamera(cid, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    cameraDevice = camera
                    startPreviewSession()
                }
                override fun onDisconnected(camera: CameraDevice) {
                    camera.close()
                    cameraDevice = null
                }
                override fun onError(camera: CameraDevice, error: Int) {
                    camera.close()
                    cameraDevice = null
                }
            }, cameraHandler)
        } catch (e: Exception) {
            Toast.makeText(this, "Không mở được camera: ${e.message}", Toast.LENGTH_LONG).show()
        }
    }

    private fun chooseOptimalSize(choices: Array<Size>, viewW: Int, viewH: Int): Size {
        if (choices.isEmpty()) return Size(1280, 720)
        val targetRatio = if (viewW > 0 && viewH > 0) max(viewW, viewH).toDouble() / min(viewW, viewH).toDouble() else 16.0 / 9.0
        val filtered = choices.filter { it.width in 720..1920 && it.height in 480..1440 }
        val pool = if (filtered.isNotEmpty()) filtered else choices.toList()
        return pool.minByOrNull { sz ->
            val r = max(sz.width, sz.height).toDouble() / max(1, min(sz.width, sz.height)).toDouble()
            abs(r - targetRatio) * 1000.0 + abs(sz.width - 1280) * 0.05
        } ?: Size(1280, 720)
    }

    private fun configureTransform(viewW: Int, viewH: Int) {
        if (viewW <= 0 || viewH <= 0) return
        val bufW = previewSize.height.toFloat()
        val bufH = previewSize.width.toFloat()
        if (bufW <= 0f || bufH <= 0f) return
        val scaleX = viewW / bufW
        val scaleY = viewH / bufH
        val scale = max(scaleX, scaleY)
        val scaledW = bufW * scale
        val scaledH = bufH * scale
        val matrix = Matrix()
        matrix.setScale(scaledW / viewW, scaledH / viewH, viewW / 2f, viewH / 2f)
        mainHandler.post { textureView.setTransform(matrix) }
    }

    private fun startPreviewSession() {
        val device = cameraDevice ?: return
        val st = textureView.surfaceTexture ?: return
        st.setDefaultBufferSize(previewSize.width, previewSize.height)
        val surface = Surface(st)
        try {
            val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
            builder.addTarget(surface)
            builder.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
            builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
            if (flashOn && hasFlash) {
                builder.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_TORCH)
            }
            if (currentZoom > 1.01f) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    builder.set(CaptureRequest.CONTROL_ZOOM_RATIO, currentZoom)
                } else {
                    sensorActiveRect?.let { active ->
                        val cropW = (active.width() / currentZoom).roundToInt().coerceAtLeast(1)
                        val cropH = (active.height() / currentZoom).roundToInt().coerceAtLeast(1)
                        val left = ((active.width() - cropW) / 2).coerceAtLeast(0)
                        val top = ((active.height() - cropH) / 2).coerceAtLeast(0)
                        builder.set(CaptureRequest.SCALER_CROP_REGION, Rect(left, top, left + cropW, top + cropH))
                    }
                }
            }
            previewRequestBuilder = builder
            @Suppress("DEPRECATION")
            device.createCaptureSession(listOf(surface), object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    if (cameraDevice == null) return
                    captureSession = session
                    try {
                        session.setRepeatingRequest(builder.build(), null, cameraHandler)
                    } catch (_: Exception) {}
                }
                override fun onConfigureFailed(session: CameraCaptureSession) {}
            }, cameraHandler)
        } catch (_: Exception) {}
    }

    private fun closeCamera() {
        try { captureSession?.close() } catch (_: Exception) {}
        captureSession = null
        try { cameraDevice?.close() } catch (_: Exception) {}
        cameraDevice = null
    }

    /**
     * Google Translate AR style overlay with 60Hz real-time motion tracking & HUD safe-area clipping.
     */
    private inner class LiveOverlayView(ctx: Context) : View(ctx) {
        private var lines: List<OverlayLine> = emptyList()
        private var mode: DisplayMode = DisplayMode.BOTH
        private var motionDx: Float = 0f
        private var motionDy: Float = 0f
        private var motionDeg: Float = 0f

        private val paperPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
        }
        private val primaryTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
        }
        private val secondaryTextPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.NORMAL)
        }

        fun setLinesAndMotion(newLines: List<OverlayLine>, dx: Float, dy: Float, deg: Float) {
            lines = newLines
            motionDx = dx
            motionDy = dy
            motionDeg = deg
            invalidate()
        }

        fun setMotionTransform(dx: Float, dy: Float, deg: Float) {
            motionDx = dx
            motionDy = dy
            motionDeg = deg
            invalidate()
        }

        fun setMode(newMode: DisplayMode) {
            mode = newMode
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            if (lines.isEmpty() || width <= 0 || height <= 0) return
            val w = width.toFloat()
            val h = height.toFloat()
            val safeTop = dpF(108f)
            val safeBot = h - dpF(132f)
            if (safeBot <= safeTop) return

            val corner = dpF(3f)
            val padX = dpF(3f)
            val padY = dpF(1.5f)

            canvas.save()
            // Strictly clip inside safe reading viewport so text NEVER draws over top/bottom HUD buttons
            canvas.clipRect(0f, safeTop, w, safeBot)
            // Apply real-time 60Hz AR motion transform so translated lines stay glued to the paper
            canvas.translate(motionDx, motionDy)
            canvas.rotate(motionDeg, w * 0.5f, h * 0.5f)

            for (ln in lines) {
                if (ln.isViet) continue

                val rawTop = ln.y0 * h
                val rawBot = ln.y1 * h
                if (rawBot + motionDy < safeTop || rawTop + motionDy > safeBot) continue

                val mainStr = when (mode) {
                    DisplayMode.BOTH -> ln.viet
                    DisplayMode.VIET_ONLY -> ln.viet
                    DisplayMode.ROMAN_ONLY -> ln.roman
                }.trim()
                if (mainStr.isEmpty()) continue

                val subStr = if (mode == DisplayMode.BOTH && ln.roman.isNotEmpty() && ln.roman != mainStr) {
                    ln.roman.trim()
                } else ""

                val isRotated = abs(ln.angleDeg) > 1f
                val cx: Float
                val cy: Float
                val boxW: Float
                val boxH: Float
                if (isRotated) {
                    cx = (ln.x0 + ln.x1) * 0.5f * w
                    cy = (ln.y0 + ln.y1) * 0.5f * h
                    boxW = max(dpF(40f), (rawBot - rawTop) + padX * 2)
                    boxH = max(dpF(18f), (ln.x1 - ln.x0) * w)
                } else {
                    val rawLeft = (ln.x0 * w - padX).coerceAtLeast(dpF(4f))
                    val rawRight = (ln.x1 * w + padX).coerceAtMost(w - dpF(4f))
                    boxW = max(dpF(40f), rawRight - rawLeft)
                    boxH = max(dpF(18f), rawBot - rawTop)
                    cx = (rawLeft + rawRight) * 0.5f
                    cy = (rawTop + rawBot) * 0.5f
                }

                paperPaint.color = ln.bgColor
                primaryTextPaint.color = if (ln.isLightBg) Color.parseColor("#111827") else Color.WHITE
                secondaryTextPaint.color = if (ln.isLightBg) Color.parseColor("#0B5394") else Color.parseColor("#FDE68A")

                val availW = max(dpF(24f), boxW - padX * 2)
                val halfW = boxW * 0.5f

                canvas.save()
                canvas.translate(cx, cy)
                if (isRotated) canvas.rotate(ln.angleDeg)

                if (subStr.isEmpty()) {
                    var textSize = (boxH * 0.72f).coerceIn(dpF(10f), dpF(24f))
                    primaryTextPaint.textSize = textSize
                    val measured = primaryTextPaint.measureText(mainStr)
                    if (measured > availW && measured > 0f) {
                        textSize = (textSize * (availW / measured)).coerceAtLeast(dpF(9f))
                        primaryTextPaint.textSize = textSize
                    }
                    val drawText = ellipsizeToWidth(mainStr, primaryTextPaint, availW)
                    val fm = primaryTextPaint.fontMetrics
                    val textH = fm.descent - fm.ascent
                    val halfH = max(boxH * 0.5f, textH * 0.5f + padY)
                    val rect = RectF(-halfW, -halfH, halfW, halfH)
                    canvas.drawRoundRect(rect, corner, corner, paperPaint)

                    val baseY = -(fm.ascent + fm.descent) * 0.5f
                    canvas.drawText(drawText, -halfW + padX, baseY, primaryTextPaint)
                } else {
                    var pSize = (boxH * 0.48f).coerceIn(dpF(9.5f), dpF(16f))
                    primaryTextPaint.textSize = pSize
                    val m1 = primaryTextPaint.measureText(mainStr)
                    if (m1 > availW && m1 > 0f) {
                        pSize = (pSize * (availW / m1)).coerceAtLeast(dpF(8.5f))
                        primaryTextPaint.textSize = pSize
                    }

                    var sSize = (pSize * 0.82f).coerceIn(dpF(8.5f), dpF(13f))
                    secondaryTextPaint.textSize = sSize
                    val m2 = secondaryTextPaint.measureText(subStr)
                    if (m2 > availW && m2 > 0f) {
                        sSize = (sSize * (availW / m2)).coerceAtLeast(dpF(8f))
                        secondaryTextPaint.textSize = sSize
                    }

                    val drawMain = ellipsizeToWidth(mainStr, primaryTextPaint, availW)
                    val drawSub = ellipsizeToWidth(subStr, secondaryTextPaint, availW)

                    val fm1 = primaryTextPaint.fontMetrics
                    val fm2 = secondaryTextPaint.fontMetrics
                    val h1 = fm1.descent - fm1.ascent
                    val h2 = fm2.descent - fm2.ascent
                    val gap = dpF(1f)
                    val totalTextH = h1 + gap + h2
                    val halfH = max(boxH * 0.5f, totalTextH * 0.5f + padY)
                    val rect = RectF(-halfW, -halfH, halfW, halfH)
                    canvas.drawRoundRect(rect, corner, corner, paperPaint)

                    val topStart = -totalTextH * 0.5f
                    canvas.drawText(drawMain, -halfW + padX, topStart - fm1.ascent, primaryTextPaint)
                    canvas.drawText(drawSub, -halfW + padX, topStart + h1 + gap - fm2.ascent, secondaryTextPaint)
                }
                canvas.restore()
            }
            canvas.restore()
        }

        private fun ellipsizeToWidth(text: String, paint: Paint, maxW: Float): String {
            if (paint.measureText(text) <= maxW) return text
            var end = text.length
            while (end > 1 && paint.measureText(text.substring(0, end) + "…") > maxW) {
                end--
            }
            return text.substring(0, max(1, end)) + "…"
        }
    }
}

private object LiveTaiTranslator {
    @Volatile private var loaded = false
    private val dict = HashMap<String, Pair<String, String>>(16384)

    private val initialMap = mapOf(
        'ꪀ' to "c", 'ꪁ' to "c", 'ꪂ' to "kh", 'ꪃ' to "kh",
        'ꪄ' to "kh", 'ꪅ' to "kh", 'ꪆ' to "g", 'ꪇ' to "g",
        'ꪈ' to "ng", 'ꪉ' to "ng", 'ꪊ' to "ch", 'ꪋ' to "ch",
        'ꪌ' to "ch", 'ꪍ' to "ch", 'ꪎ' to "x", 'ꪏ' to "x",
        'ꪐ' to "nh", 'ꪑ' to "nh", 'ꪒ' to "đ", 'ꪓ' to "đ",
        'ꪔ' to "t", 'ꪕ' to "t", 'ꪖ' to "th", 'ꪗ' to "th",
        'ꪘ' to "n", 'ꪙ' to "n", 'ꪚ' to "b", 'ꪛ' to "b",
        'ꪜ' to "p", 'ꪝ' to "p", 'ꪞ' to "ph", 'ꪟ' to "ph",
        'ꪠ' to "ph", 'ꪡ' to "ph", 'ꪢ' to "m", 'ꪣ' to "m",
        'ꪤ' to "d", 'ꪥ' to "d", 'ꪦ' to "l", 'ꪧ' to "l",
        'ꪨ' to "l", 'ꪩ' to "l", 'ꪪ' to "v", 'ꪫ' to "v",
        'ꪬ' to "h", 'ꪭ' to "h", 'ꪮ' to "", 'ꪯ' to ""
    )

    private val vowelMap = mapOf(
        'ꪰ' to "ă", 'ꪱ' to "a", 'ꪲ' to "i", 'ꪳ' to "ư",
        'ꪴ' to "u", 'ꪵ' to "e", 'ꪶ' to "ô", 'ꪷ' to "o",
        'ꪸ' to "ia", 'ꪹ' to "ưa", 'ꪺ' to "ua", 'ꪻ' to "ơ",
        'ꪼ' to "ay", 'ꪽ' to "an", 'ꪾ' to "ăm", '꪿' to "",
        '꫁' to ""
    )

    private val finalMap = mapOf(
        'ꪀ' to "c", 'ꪁ' to "c", 'ꪈ' to "ng", 'ꪉ' to "ng",
        'ꪒ' to "t", 'ꪓ' to "t", 'ꪔ' to "t", 'ꪕ' to "t",
        'ꪘ' to "n", 'ꪙ' to "n", 'ꪚ' to "p", 'ꪛ' to "p",
        'ꪜ' to "p", 'ꪝ' to "p", 'ꪢ' to "m", 'ꪣ' to "m",
        'ꪤ' to "y", 'ꪥ' to "y", 'ꪪ' to "o", 'ꪫ' to "o"
    )

    fun ensureLoaded(assets: AssetManager) {
        if (loaded) return
        synchronized(this) {
            if (loaded) return
            try {
                val jsonText = assets.open("flutter_assets/assets/data/thai_sonla_dictionary.json")
                    .bufferedReader(Charsets.UTF_8).use { it.readText() }
                val arr = JSONArray(jsonText)
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val t = obj.optString("t").trim()
                    if (t.isEmpty()) continue
                    val r = obj.optString("r").trim()
                    val v = obj.optString("v").trim()
                    if (!dict.containsKey(t)) {
                        dict[t] = Pair(r, v)
                    }
                }
            } catch (_: Exception) {}
            loaded = true
        }
    }

    fun translateLine(line: String): Pair<String, String> {
        val tokens = line.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (tokens.isEmpty()) return Pair("", "")
        val romans = ArrayList<String>(tokens.size)
        val viets = ArrayList<String>(tokens.size)
        var i = 0
        while (i < tokens.size) {
            var matched = false
            if (i + 1 < tokens.size) {
                val two = "${tokens[i]} ${tokens[i + 1]}"
                val hit2 = dict[two]
                if (hit2 != null) {
                    romans.add(hit2.first.ifEmpty { fallbackRoman(two) })
                    viets.add(firstGloss(hit2.second).ifEmpty { hit2.first })
                    i += 2
                    matched = true
                }
            }
            if (!matched) {
                val tok = tokens[i]
                val hit = dict[tok]
                if (hit != null) {
                    val rm = hit.first.ifEmpty { fallbackRoman(tok) }
                    romans.add(rm)
                    viets.add(firstGloss(hit.second).ifEmpty { rm })
                } else {
                    val rm = fallbackRoman(tok)
                    romans.add(rm)
                    viets.add(rm)
                }
                i++
            }
        }
        return Pair(romans.joinToString(" "), viets.joinToString(" "))
    }

    private fun firstGloss(v: String): String {
        val clean = v.trim()
        if (clean.isEmpty()) return ""
        return clean.split(';', ',', '/').firstOrNull()?.trim() ?: clean
    }

    private fun fallbackRoman(token: String): String {
        if (token.none { it in '\uAA80'..'\uAADF' }) return token
        var preVowel = ""
        var initCons = ""
        var postVowel = ""
        var finalCons = ""
        var seenInit = false
        for (ch in token) {
            when {
                ch == 'ꪵ' || ch == 'ꪶ' || ch == 'ꪹ' || ch == 'ꪻ' || ch == 'ꪼ' -> {
                    preVowel += vowelMap[ch] ?: ""
                }
                ch in '\uAA80'..'\uAAAF' -> {
                    if (!seenInit) {
                        initCons = initialMap[ch] ?: ""
                        seenInit = true
                    } else {
                        finalCons = finalMap[ch] ?: ""
                    }
                }
                ch in '\uAAB0'..'\uAAC2' -> {
                    postVowel += vowelMap[ch] ?: ""
                }
                else -> {}
            }
        }
        val vowel = if (preVowel.isNotEmpty() || postVowel.isNotEmpty()) preVowel + postVowel else "o"
        val res = initCons + vowel + finalCons
        return res.ifEmpty { token }
    }
}
""".replace("__PKG__", pkg)
    (pkg_dir / "LiveCameraOcrActivity.kt").write_text(live_camera_kt, encoding="utf-8")
    update_job_kt = r"""package __PKG__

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
""".replace("__PKG__", pkg)
    (pkg_dir / "UpdateCheckJobService.kt").write_text(update_job_kt, encoding="utf-8")

    print("[OK] Wrote MainActivity.kt, FontWatchdogReceiver.kt, TaiFontAutoInstallerService.kt, TaiSonLaInputMethodService.kt, OfflineTaiOcrEngine.kt, and LiveCameraOcrActivity.kt")


def configure_app_icons():
    """Cài đặt biểu tượng ứng dụng Chữ Thái Sơn La - DNT (Adaptive Icon + mipmap đầy đủ)."""
    icons_dir = ROOT / "scripts/icons"
    res_dir = ROOT / "android/app/src/main/res"
    if not icons_dir.exists() or not res_dir.exists():
        print("[WARN] icons_dir or android res_dir not found, skipping app icons")
        return

    for density in ("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"):
        src_icon = icons_dir / f"ic_launcher_{density}.png"
        if not src_icon.exists():
            continue
        dst_dir = res_dir / f"mipmap-{density}"
        dst_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src_icon, dst_dir / "ic_launcher.png")
        shutil.copy2(src_icon, dst_dir / "ic_launcher_round.png")

    fg_src = icons_dir / "ic_launcher_foreground.png"
    if fg_src.exists():
        drawable_nodpi = res_dir / "drawable-nodpi"
        drawable_nodpi.mkdir(parents=True, exist_ok=True)
        shutil.copy2(fg_src, drawable_nodpi / "ic_launcher_foreground.png")

    bg_txt = icons_dir / "bg_color.txt"
    bg_hex = bg_txt.read_text(encoding="utf-8").strip() if bg_txt.exists() else "#1B3B5A"
    values_dir = res_dir / "values"
    values_dir.mkdir(parents=True, exist_ok=True)
    (values_dir / "ic_launcher_background.xml").write_text(
        f"""<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">{bg_hex}</color>
</resources>
""",
        encoding="utf-8",
    )

    anydpi = res_dir / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    adaptive_xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
</adaptive-icon>
"""
    (anydpi / "ic_launcher.xml").write_text(adaptive_xml, encoding="utf-8")
    (anydpi / "ic_launcher_round.xml").write_text(adaptive_xml, encoding="utf-8")

    manifest_path = ROOT / "android/app/src/main/AndroidManifest.xml"
    if manifest_path.exists():
        m_text = manifest_path.read_text(encoding="utf-8")
        if 'android:roundIcon=' not in m_text and 'android:icon="@mipmap/ic_launcher"' in m_text:
            m_text = m_text.replace(
                'android:icon="@mipmap/ic_launcher"',
                'android:icon="@mipmap/ic_launcher"\n        android:roundIcon="@mipmap/ic_launcher_round"',
                1,
            )
            manifest_path.write_text(m_text, encoding="utf-8")
    print("[OK] Installed app icons (mipmap + adaptive icon)")


if __name__ == "__main__":
    patch_pub_cache_proguard()
    configure_android()
    configure_android_signing()
    configure_kotlin_sources()
    configure_app_icons()
    print("[DONE] Native Android configuration completed.")
