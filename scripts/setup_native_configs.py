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
        '<uses-permission android:name="android.permission.READ_MEDIA_IMAGES" />',
        '<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />',
        '<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="28" />',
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
    </application>"""
        content = content.replace("    </application>", components_xml, 1)

    if "android.intent.action.TTS_SERVICE" not in content:
        tts_query = (
            '    <queries>\n'
            '        <intent>\n'
            '            <action android:name="android.intent.action.TTS_SERVICE" />\n'
            '        </intent>\n'
            '        <package android:name="com.htetznaing.zfont2" />\n'
            '        <package android:name="com.android.thememanager" />\n'
            '    </queries>\n'
            '</manifest>'
        )
        content = content.replace("</manifest>", tts_query, 1)

    manifest_path.write_text(content, encoding="utf-8")
    print(f"[OK] Configured {manifest_path}")

    # Tạo res/xml/file_paths.xml và res/xml/tai_sonla_ime.xml
    xml_dir = ROOT / "android/app/src/main/res/xml"
    xml_dir.mkdir(parents=True, exist_ok=True)
    (xml_dir / "file_paths.xml").write_text(
        """<?xml version="1.0" encoding="utf-8"?>
<paths xmlns:android="http://schemas.android.com/apk/res/android">
    <cache-path name="shared_fonts" path="fonts/" />
    <external-path name="external_downloads" path="Download/" />
</paths>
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
        "-keep class com.dnt.thaisonla.** { *; }\n",
        encoding="utf-8",
    )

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

import android.content.ContentValues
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
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import kotlin.math.exp
import java.io.File
import java.io.FileOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class MainActivity : FlutterActivity() {{
    private val channelName = "com.dnt.thaisonla/native"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler {{ call, result ->
                when (call.method) {{
                    "runOfflineOcr" -> {{
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        if (imageBytes == null || imageBytes.isEmpty()) {{
                            result.error("OCR_EMPTY", "Dữ liệu ảnh trống", null)
                        }} else {{
                            Thread {{
                                try {{
                                    val ocrMap = OfflineTaiOcrEngine.recognize(assets, imageBytes)
                                    runOnUiThread {{ result.success(ocrMap) }}
                                }} catch (e: Exception) {{
                                    runOnUiThread {{ result.error("OCR_ERR", e.message ?: "Lỗi OCR ngoại tuyến", null) }}
                                }}
                            }}.start()
                        }}
                    }}
                    "detectTextQuad" -> {{
                        val imageBytes = call.argument<ByteArray>("imageBytes")
                        val quarterTurns = call.argument<Int>("quarterTurns") ?: 0
                        if (imageBytes == null || imageBytes.isEmpty()) {{
                            result.success(listOf(0.06, 0.08, 0.94, 0.08, 0.94, 0.92, 0.06, 0.92))
                        }} else {{
                            Thread {{
                                try {{
                                    val quad = OfflineTaiOcrEngine.detectTextQuad(imageBytes, quarterTurns)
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
                    "getDeviceBrandInfo" -> {{
                        val info = hashMapOf<String, Any>(
                            "manufacturer" to (Build.MANUFACTURER ?: ""),
                            "brand" to (Build.BRAND ?: ""),
                            "model" to (Build.MODEL ?: ""),
                            "sdkInt" to Build.VERSION.SDK_INT,
                            "hasZFont" to isPackageInstalled("com.htetznaing.zfont2"),
                            "hasXiaomiThemes" to isPackageInstalled("com.android.thememanager")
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
                    else -> result.notImplemented()
                }}
            }}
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
            appendLine("    <title>Chu Thai Son La QD 1428 - DNT</title>")
            appendLine("    <designer>DNT</designer>")
            appendLine("    <author>DNT</author>")
            appendLine("    <version>1.0.12</version>")
            appendLine("    <uiVersion>14</uiVersion>")
            appendLine("    <description>Font Chu Thai Son La QD 1428/2013 + Tieng Viet co dau + So 0-9</description>")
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
            appendLine("name=Chu Thai Son La QD 1428 - DNT")
            appendLine("version=v1.0.12")
            appendLine("versionCode=13")
            appendLine("author=DNT")
            appendLine("description=Font Chu Thai Son La QD 1428/2013 + Tieng Viet + So 0-9 toan he thong")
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
                putExtra(Intent.EXTRA_SUBJECT, "Magisk Font Module — Chữ Thái Sơn La QĐ 1428")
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
            putExtra(Intent.EXTRA_SUBJECT, "Font Chữ Thái Sơn La QĐ 1428 ($fileName)")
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
 * Bàn phím hệ thống Android cho Bộ chữ Thái cổ truyền Sơn La (QĐ 1428/2013).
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
        Pair("\uAA82\uAAB9\uAAB1", "khảu"),
        Pair("\uAA9C\uAAB1", "pa"),
        Pair("\uAA9C\uAAB0\uAA92", "pắt"),
        Pair("\uAA80\uAAB2\uAA99", "kin"),
        Pair("\uAA9C\uAABC", "pây"),
        Pair("\uAAAC\uAAB9\uAAB1", "hau"),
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
import java.io.ByteArrayOutputStream
import org.json.JSONObject
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Bộ máy nhận dạng chữ Thái Sơn La QĐ 1428/2013 chạy 100% NGOẠI TUYẾN trên Android.
 * Không cần Internet, không cần API Key.
 * - Khử nhiễu bóng tối (Adaptive Bradley Threshold) và lọc đường kẻ ô ly vở viết tay
 * - Tách dòng theo hình chiếu ngang, tách nét liên thông (BFS), ghép dấu nguyên âm/thanh điệu
 * - Đối khớp đặc trưng 16x16 + HOG 4 hướng trực tiếp với 70x3 mẫu ký tự gốc QĐ 1428/2013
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
                    val cps = IntArray(dOut)
                    val roles = ByteArray(dOut)
                    for (i in 0 until dOut) {{
                        cps[i] = dis.readInt()
                        roles[i] = dis.readByte()
                    }}
                    val sW1 = dis.readFloat()
                    val sW2 = dis.readFloat()
                    val b1 = FloatArray(dHid) {{ dis.readFloat() }}
                    val b2 = FloatArray(dOut) {{ dis.readFloat() }}
                    val qW1 = ByteArray(dIn * dHid)
                    dis.readFully(qW1)
                    val qW2 = ByteArray(dHid * dOut)
                    dis.readFully(qW2)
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

        var maxLogit = Float.NEGATIVE_INFINITY
        var bestIdx = -1
        for (k in 0 until dOut) {{
            val rc = model.roles[k].toInt()
            if (rc in 0..5 && allowedCodes[rc]) {{
                if (logits[k] > maxLogit) {{
                    maxLogit = logits[k]
                    bestIdx = k
                }}
            }}
        }}
        if (bestIdx < 0) return Pair(null, 0f)

        var sumExp = 0.0
        for (k in 0 until dOut) {{
            val rc = model.roles[k].toInt()
            if (rc in 0..5 && allowedCodes[rc]) {{
                sumExp += exp((logits[k] - maxLogit).toDouble())
            }}
        }}
        val prob = if (sumExp > 1e-9) (1.0 / sumExp).toFloat() else 0f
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

    private fun rotateBitmap(src: Bitmap, quarterTurns: Int): Bitmap {{
        val q = ((quarterTurns % 4) + 4) % 4
        if (q == 0) return src
        val m = Matrix()
        m.postRotate(q * 90f)
        val out = Bitmap.createBitmap(src, 0, 0, src.width, src.height, m, true)
        if (out != src) src.recycle()
        return out
    }}

    /**
     * Tự động tìm vùng chứa chữ viết/in trong ảnh (bỏ lề bàn, bỏ đường kẻ ô ly xanh nhạt)
     * Trả về 8 tọa độ chuẩn hóa [tlX, tlY, trX, trY, brX, brY, blX, blY].
     */
    fun detectTextQuad(imageBytes: ByteArray, quarterTurns: Int): List<Double> {{
        val raw = BitmapFactory.decodeByteArray(imageBytes, 0, imageBytes.size)
            ?: return listOf(0.06, 0.08, 0.94, 0.08, 0.94, 0.92, 0.06, 0.92)
        val rot = rotateBitmap(raw, quarterTurns)
        val targetMax = 380
        val sc = min(1f, min(targetMax.toFloat() / max(1, rot.width), targetMax.toFloat() / max(1, rot.height)))
        val sw = max(24, (rot.width * sc).toInt())
        val sh = max(24, (rot.height * sc).toInt())
        val small = Bitmap.createScaledBitmap(rot, sw, sh, true)
        if (small != rot) rot.recycle()

        val px = IntArray(sw * sh)
        small.getPixels(px, 0, sw, 0, 0, sw, sh)
        small.recycle()

        val gray = IntArray(sw * sh)
        val integ = LongArray((sw + 1) * (sh + 1))
        for (y in 0 until sh) {{
            var rowSum = 0L
            val yOff = y * sw
            val iyOff = (y + 1) * (sw + 1)
            val iyPrev = y * (sw + 1)
            for (x in 0 until sw) {{
                val p = px[yOff + x]
                val r = (p shr 16) and 0xFF
                val g = (p shr 8) and 0xFF
                val b = p and 0xFF
                val lum = (299 * r + 587 * g + 114 * b) / 1000
                gray[yOff + x] = lum
                rowSum += lum
                integ[iyOff + x + 1] = integ[iyPrev + x + 1] + rowSum
            }}
        }}

        val rowInk = IntArray(sh)
        val colInk = IntArray(sw)
        val rad = max(8, min(sw, sh) / 20)
        // Bỏ qua 3% viền mép ngoài dễ dính bóng bàn / viền ảnh chụp
        val mx = max(2, (sw * 0.03f).toInt())
        val my = max(2, (sh * 0.03f).toInt())
        for (y in my until sh - my) {{
            val y1 = max(0, y - rad)
            val y2 = min(sh - 1, y + rad)
            val yOff = y * sw
            for (x in mx until sw - mx) {{
                val p = px[yOff + x]
                val r = (p shr 16) and 0xFF
                val b = p and 0xFF
                val lum = gray[yOff + x]
                // Bỏ qua đường kẻ ô ly xanh nhạt của vở học sinh
                if (lum > 130 && (b - r) > 12) continue
                val x1 = max(0, x - rad)
                val x2 = min(sw - 1, x + rad)
                val cnt = (x2 - x1 + 1) * (y2 - y1 + 1)
                val sum = integ[(y2 + 1) * (sw + 1) + (x2 + 1)] -
                    integ[y1 * (sw + 1) + (x2 + 1)] -
                    integ[(y2 + 1) * (sw + 1) + x1] +
                    integ[y1 * (sw + 1) + x1]
                val localMean = sum.toFloat() / cnt
                if (lum < localMean * 0.83f && (localMean - lum) >= 18f && lum < 185) {{
                    rowInk[y]++
                    colInk[x]++
                }}
            }}
        }}

        val rowThresh = max(3, (sw * 0.012f).toInt())
        val colThresh = max(3, (sh * 0.012f).toInt())
        var topY = my
        var botY = sh - my - 1
        var leftX = mx
        var rightX = sw - mx - 1

        while (topY < botY && rowInk[topY] < rowThresh) topY++
        while (botY > topY && rowInk[botY] < rowThresh) botY--
        while (leftX < rightX && colInk[leftX] < colThresh) leftX++
        while (rightX > leftX && colInk[rightX] < colThresh) rightX--

        if ((rightX - leftX) < sw * 0.15f || (botY - topY) < sh * 0.08f) {{
            return listOf(0.06, 0.08, 0.94, 0.08, 0.94, 0.92, 0.06, 0.92)
        }}

        val padX = 0.035
        val padY = 0.035
        val l = (leftX.toDouble() / sw - padX).coerceIn(0.01, 0.45)
        val r = (rightX.toDouble() / sw + padX).coerceIn(0.55, 0.99)
        val t = (topY.toDouble() / sh - padY).coerceIn(0.01, 0.45)
        val b = (botY.toDouble() / sh + padY).coerceIn(0.55, 0.99)
        return listOf(l, t, r, t, r, b, l, b)
    }}

    /**
     * Duỗi thẳng phối cảnh 4 góc (Matrix.setPolyToPoly) + tăng tương phản & xóa nền ô ly nhạt.
     */
    fun warpAndEnhanceDocument(
        imageBytes: ByteArray,
        quarterTurns: Int,
        corners: List<Double>,
        enhance: Boolean
    ): ByteArray {{
        val raw = BitmapFactory.decodeByteArray(imageBytes, 0, imageBytes.size)
            ?: return imageBytes
        val rot = rotateBitmap(raw, quarterTurns)
        val rw = rot.width.toFloat()
        val rh = rot.height.toFloat()

        val x0 = (corners[0].toFloat() * rw).coerceIn(0f, rw)
        val y0 = (corners[1].toFloat() * rh).coerceIn(0f, rh)
        val x1 = (corners[2].toFloat() * rw).coerceIn(0f, rw)
        val y1 = (corners[3].toFloat() * rh).coerceIn(0f, rh)
        val x2 = (corners[4].toFloat() * rw).coerceIn(0f, rw)
        val y2 = (corners[5].toFloat() * rh).coerceIn(0f, rh)
        val x3 = (corners[6].toFloat() * rw).coerceIn(0f, rw)
        val y3 = (corners[7].toFloat() * rh).coerceIn(0f, rh)

        val topW = sqrt(((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0)).toDouble()).toFloat()
        val botW = sqrt(((x2 - x3) * (x2 - x3) + (y2 - y3) * (y2 - y3)).toDouble()).toFloat()
        val leftH = sqrt(((x3 - x0) * (x3 - x0) + (y3 - y0) * (y3 - y0)).toDouble()).toFloat()
        val rightH = sqrt(((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1)).toDouble()).toFloat()

        var outW = max(64, max(topW, botW).toInt())
        var outH = max(64, max(leftH, rightH).toInt())
        val maxSide = 1400
        if (outW > maxSide || outH > maxSide) {{
            val s = min(maxSide.toFloat() / outW, maxSide.toFloat() / outH)
            outW = max(64, (outW * s).toInt())
            outH = max(64, (outH * s).toInt())
        }}

        val srcPts = floatArrayOf(x0, y0, x1, y1, x2, y2, x3, y3)
        val dstPts = floatArrayOf(0f, 0f, outW.toFloat(), 0f, outW.toFloat(), outH.toFloat(), 0f, outH.toFloat())
        val matrix = Matrix()
        matrix.setPolyToPoly(srcPts, 0, dstPts, 0, 4)

        val warped = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(warped)
        canvas.drawColor(Color.WHITE)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        canvas.drawBitmap(rot, matrix, paint)
        rot.recycle()

        if (enhance) {{
            val px = IntArray(outW * outH)
            warped.getPixels(px, 0, outW, 0, 0, outW, outH)
            val gray = IntArray(outW * outH)
            val integ = LongArray((outW + 1) * (outH + 1))
            for (y in 0 until outH) {{
                var rowSum = 0L
                val yOff = y * outW
                val iyOff = (y + 1) * (outW + 1)
                val iyPrev = y * (outW + 1)
                for (x in 0 until outW) {{
                    val p = px[yOff + x]
                    val r = (p shr 16) and 0xFF
                    val g = (p shr 8) and 0xFF
                    val b = p and 0xFF
                    val lum = (299 * r + 587 * g + 114 * b) / 1000
                    gray[yOff + x] = lum
                    rowSum += lum
                    integ[iyOff + x + 1] = integ[iyPrev + x + 1] + rowSum
                }}
            }}
            val rad = max(14, min(outW, outH) / 24)
            for (y in 0 until outH) {{
                val y1b = max(0, y - rad)
                val y2b = min(outH - 1, y + rad)
                val yOff = y * outW
                for (x in 0 until outW) {{
                    val p = px[yOff + x]
                    val r = (p shr 16) and 0xFF
                    val b = p and 0xFF
                    val lum = gray[yOff + x]
                    // Xóa đường kẻ ô ly xanh nhạt trên vở
                    if (lum > 130 && (b - r) > 12) {{
                        px[yOff + x] = Color.WHITE
                        continue
                    }}
                    val x1b = max(0, x - rad)
                    val x2b = min(outW - 1, x + rad)
                    val cnt = (x2b - x1b + 1) * (y2b - y1b + 1)
                    val sum = integ[(y2b + 1) * (outW + 1) + (x2b + 1)] -
                        integ[y1b * (outW + 1) + (x2b + 1)] -
                        integ[(y2b + 1) * (outW + 1) + x1b] +
                        integ[y1b * (outW + 1) + x1b]
                    val localMean = max(1f, sum.toFloat() / cnt)
                    val norm = ((lum / localMean) * 255f).toInt().coerceIn(0, 255)
                    // Nền giấy sáng -> trắng tinh; nét chữ tối -> tăng độ sắc nét
                    val outV = when {{
                        norm >= 218 -> 255
                        norm <= 135 -> (norm * 0.45f).toInt().coerceIn(0, 255)
                        else -> ((norm - 135) * 255 / 83).coerceIn(0, 255)
                    }}
                    px[yOff + x] = Color.rgb(outV, outV, outV)
                }}
            }}
            warped.setPixels(px, 0, outW, 0, 0, outW, outH)
        }}

        val baos = ByteArrayOutputStream()
        warped.compress(Bitmap.CompressFormat.PNG, 95, baos)
        warped.recycle()
        return baos.toByteArray()
    }}

    fun recognize(assets: AssetManager, imageBytes: ByteArray): Map<String, Any> {{
        val templates = loadTemplates(assets)
        val hwNn = loadHwNn(assets)
        val rawBmp = BitmapFactory.decodeByteArray(imageBytes, 0, imageBytes.size)
            ?: throw IllegalArgumentException("Không giải mã được dữ liệu ảnh")

        val maxDim = 1200
        val bmp = if (rawBmp.width > maxDim || rawBmp.height > maxDim) {{
            val sc = min(maxDim.toFloat() / rawBmp.width, maxDim.toFloat() / rawBmp.height)
            val nw = max(1, (rawBmp.width * sc).toInt())
            val nh = max(1, (rawBmp.height * sc).toInt())
            Bitmap.createScaledBitmap(rawBmp, nw, nh, true).also {{
                if (it != rawBmp) rawBmp.recycle()
            }}
        }} else {{
            rawBmp
        }}

        val w = bmp.width
        val h = bmp.height
        val pixels = IntArray(w * h)
        bmp.getPixels(pixels, 0, w, 0, 0, w, h)
        bmp.recycle()

        // 1. Grayscale & Integral Image (Bradley Adaptive Threshold)
        val gray = IntArray(w * h)
        val integ = LongArray((w + 1) * (h + 1))
        for (y in 0 until h) {{
            var rowSum = 0L
            val yOff = y * w
            val iyOff = (y + 1) * (w + 1)
            val iyPrev = y * (w + 1)
            for (x in 0 until w) {{
                val p = pixels[yOff + x]
                val r = (p shr 16) and 0xFF
                val g = (p shr 8) and 0xFF
                val b = p and 0xFF
                val lum = (299 * r + 587 * g + 114 * b) / 1000
                gray[yOff + x] = lum
                rowSum += lum
                integ[iyOff + x + 1] = integ[iyPrev + x + 1] + rowSum
            }}
        }}

        val bw = ByteArray(w * h)
        val rad = max(12, min(w, h) / 26)
        val tFactor = 0.83f
        for (y in 0 until h) {{
            val y1 = max(0, y - rad)
            val y2 = min(h - 1, y + rad)
            val yOff = y * w
            for (x in 0 until w) {{
                val p = pixels[yOff + x]
                val r = (p shr 16) and 0xFF
                val b = p and 0xFF
                val lum = gray[yOff + x]
                if (lum > 130 && (b - r) > 12) continue
                val x1 = max(0, x - rad)
                val x2 = min(w - 1, x + rad)
                val cnt = (x2 - x1 + 1) * (y2 - y1 + 1)
                val sum = integ[(y2 + 1) * (w + 1) + (x2 + 1)] -
                    integ[y1 * (w + 1) + (x2 + 1)] -
                    integ[(y2 + 1) * (w + 1) + x1] +
                    integ[y1 * (w + 1) + x1]
                val localMean = sum.toFloat() / cnt
                // Chỉ giữ nét mực tối rõ hơn nền cục bộ & bỏ đường kẻ ô ly mờ
                if (lum < localMean * tFactor && (localMean - lum) >= 18f && lum < 185) {{
                    bw[yOff + x] = 1
                }}
            }}
        }}

        // 2. Khử đường kẻ ngang/dọc mỏng của vở ô ly (chỉ xóa nét mảnh 1-2px kéo dài >45%)
        val rowCounts = IntArray(h)
        val colCounts = IntArray(w)
        for (y in 0 until h) {{
            var c = 0
            val off = y * w
            for (x in 0 until w) {{
                if (bw[off + x].toInt() == 1) {{
                    c++
                    colCounts[x]++
                }}
            }}
            rowCounts[y] = c
        }}
        val hLineThresh = (w * 0.45f).toInt()
        for (y in 1 until h - 1) {{
            if (rowCounts[y] > hLineThresh) {{
                val off = y * w
                for (x in 0 until w) {{
                    if (bw[off + x].toInt() == 1) {{
                        val above = bw[(y - 1) * w + x].toInt()
                        val below = bw[(y + 1) * w + x].toInt()
                        if (above == 0 || below == 0) {{
                            bw[off + x] = 0
                        }}
                    }}
                }}
            }}
        }}
        val vLineThresh = (h * 0.45f).toInt()
        for (x in 1 until w - 1) {{
            if (colCounts[x] > vLineThresh) {{
                for (y in 0 until h) {{
                    val idx = y * w + x
                    if (bw[idx].toInt() == 1) {{
                        val left = bw[idx - 1].toInt()
                        val right = bw[idx + 1].toInt()
                        if (left == 0 || right == 0) {{
                            bw[idx] = 0
                        }}
                    }}
                }}
            }}
        }}

        // 2b. Nối liền nét bút bi bị đứt 1px do đường kẻ ô ly (1px morphological closing)
        val bridged = bw.copyOf()
        for (y in 1 until h - 1) {{
            val off = y * w
            for (x in 1 until w - 1) {{
                if (bw[off + x].toInt() == 0) {{
                    val lr = bw[off + x - 1].toInt() == 1 && bw[off + x + 1].toInt() == 1
                    val tb = bw[(y - 1) * w + x].toInt() == 1 && bw[(y + 1) * w + x].toInt() == 1
                    if (lr || tb) bridged[off + x] = 1
                }}
            }}
        }}
        System.arraycopy(bridged, 0, bw, 0, bw.size)

        // 3. Tách dòng văn bản theo hình chiếu ngang
        val lineRanges = ArrayList<Pair<Int, Int>>()
        var inLine = false
        var lineStart = 0
        var emptyStreak = 0
        for (y in 0 until h) {{
            var ink = 0
            val off = y * w
            for (x in 0 until w) {{
                if (bw[off + x].toInt() == 1) ink++
            }}
            val hasInk = ink >= max(3, w / 250)
            if (hasInk) {{
                if (!inLine) {{
                    inLine = true
                    lineStart = y
                }}
                emptyStreak = 0
            }} else if (inLine) {{
                emptyStreak++
                if (emptyStreak >= 4) {{
                    val lineEnd = y - emptyStreak
                    if (lineEnd - lineStart >= 10) {{
                        lineRanges.add(Pair(lineStart, lineEnd))
                    }}
                    inLine = false
                    emptyStreak = 0
                }}
            }}
        }}
        if (inLine && (h - 1 - lineStart) >= 10) {{
            lineRanges.add(Pair(lineStart, h - 1))
        }}

        // 4. Xử lý từng dòng: BFS tách nét -> tách dấu trên/dưới -> đối khớp 70 ký tự QĐ 1428
        val outLines = ArrayList<String>()
        val vietLines = ArrayList<String>()
        val detectedNumbers = ArrayList<String>()
        var totalGlyphs = 0
        var totalScore = 0f
        val visited = ByteArray(w * h)
        val queue = IntArray(w * h)

        for ((ly0, ly1) in lineRanges) {{
            val lh = ly1 - ly0 + 1
            val comps = ArrayList<Comp>()
            for (y in ly0..ly1) {{
                val off = y * w
                for (x in 0 until w) {{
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
                        if (pix.size >= 16 && cw < w * 0.35f && ch >= 5) {{
                            comps.add(Comp(minX, minY, maxX, maxY, pix.size, pix))
                        }}
                    }}
                }}
            }}
            if (comps.isEmpty()) continue

            // Tính chiều cao trung vị của ký tự chính trên dòng
            val heights = comps.map {{ it.h }}.sorted()
            val medH = max(12, heights[heights.size * 6 / 10])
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
                    if (gap <= max(2, (medH * 0.08f).toInt()) &&
                        combW <= (medH * 1.15f).toInt() &&
                        yOverlap > min(prev.h, c.h) * 0.35f &&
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

            // Tính khoảng cách từ để chèn dấu cách chính xác
            val gaps = ArrayList<Int>()
            for (i in 1 until merged.size) {{
                val g = merged[i].x0 - merged[i - 1].x1
                if (g > 0) gaps.add(g)
            }}
            gaps.sort()
            val medGap = if (gaps.isEmpty()) (medH * 0.25f) else gaps[gaps.size / 2].toFloat()
            val spaceThresh = max(medH * 0.42f, medGap * 1.85f)

            // Nhóm các ký tự liên tiếp thành từng TỪ để phân biệt: Chữ Thái QĐ 1428 | Chữ số (0-9) | Chữ tiếng Việt
            val words = ArrayList<MutableList<Comp>>()
            for (i in merged.indices) {{
                val c = merged[i]
                if (words.isEmpty() || (c.x0 - merged[i - 1].x1) > spaceThresh) {{
                    words.add(mutableListOf(c))
                }} else {{
                    words.last().add(c)
                }}
            }}

            val taiLineSb = StringBuilder()
            val vietLineSb = StringBuilder()

            for (wIdx in words.indices) {{
                val wComps = words[wIdx]
                val taiChars = ArrayList<String>()
                val taiScores = ArrayList<Float>()
                val digitChars = ArrayList<String>()
                val vietChars = ArrayList<String>()
                var sumTai = 0f
                var sumDigit = 0f
                var sumViet = 0f

                for (c in wComps) {{
                    val (chT, scT) = matchComp(c, w, templates, hwNn, setOf("base", "special"))
                    val (chD, scD) = matchComp(c, w, templates, hwNn, setOf("digit"))
                    val (chV, scV) = matchComp(c, w, templates, null, setOf("viet"))
                    taiChars.add(if (scT >= 0.46f) (chT ?: "") else "")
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

                // Phân loại từ:
                // 1) Số (0-9): ưu tiên nếu điểm digit cao nhất và đủ rõ (>= 0.60)
                val isNumber = avgDigit >= 0.60f && avgDigit >= avgTai - 0.01f && avgDigit >= avgViet - 0.01f
                // 2) Chữ tiếng Việt: từ >= 2 ký tự có điểm tiếng Việt cao hơn chữ Thái rõ rệt (+0.045)
                val isVietnamese = !isNumber && wComps.size >= 2 && avgViet >= 0.60f && avgViet > avgTai + 0.045f

                if (isNumber) {{
                    val numStr = digitChars.joinToString("")
                    if (numStr.isNotEmpty()) {{
                        if (taiLineSb.isNotEmpty()) taiLineSb.append(' ')
                        taiLineSb.append(numStr)
                        detectedNumbers.add(numStr)
                        totalGlyphs += numStr.length
                        totalScore += sumDigit
                    }}
                }} else if (isVietnamese) {{
                    val vStr = vietChars.joinToString("")
                    if (vStr.isNotEmpty()) {{
                        if (vietLineSb.isNotEmpty()) vietLineSb.append(' ')
                        vietLineSb.append(vStr)
                    }}
                }} else {{
                    // Chữ Thái cổ truyền Sơn La (QĐ 1428/2013) + gắn dấu nguyên âm/thanh điệu trên & dưới
                    val wordSb = StringBuilder()
                    for (j in wComps.indices) {{
                        val c = wComps[j]
                        val chBase = taiChars[j]
                        if (chBase.isNotEmpty()) {{
                            wordSb.append(chBase)
                            totalGlyphs++
                            totalScore += taiScores[j]

                            val myAbove = aboveMarks.filter {{ m ->
                                m.cx >= c.x0 - medH * 0.30f && m.cx <= c.x1 + medH * 0.34f
                            }}.sortedByDescending {{ it.cy }}
                            for (m in myAbove) {{
                                val (chA, scA) = matchComp(m, w, templates, hwNn, setOf("above", "tone"))
                                if (chA != null && scA >= 0.48f) {{
                                    wordSb.append(chA)
                                    totalGlyphs++
                                    totalScore += scA
                                }}
                            }}

                            val myBelow = belowMarks.filter {{ m ->
                                m.cx >= c.x0 - medH * 0.30f && m.cx <= c.x1 + medH * 0.34f
                            }}
                            if (myBelow.isNotEmpty()) {{
                                val (chB, scB) = matchComp(myBelow.first(), w, templates, hwNn, setOf("below"))
                                if (chB != null && scB >= 0.45f) {{
                                    wordSb.append(chB)
                                    totalGlyphs++
                                    totalScore += scB
                                }}
                            }}
                        }}
                    }}
                    val wOut = wordSb.toString()
                    if (wOut.isNotEmpty()) {{
                        if (taiLineSb.isNotEmpty()) taiLineSb.append(' ')
                        taiLineSb.append(wOut)
                    }}
                }}
            }}

            val taiStr = taiLineSb.toString().trim()
            if (taiStr.isNotEmpty()) {{
                outLines.add(taiStr)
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
            "numbersDetected" to detectedNumbers.joinToString(", "),
            "glyphCount" to totalGlyphs,
            "lineCount" to outLines.size,
            "confidence" to avgConf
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
        for (i in 0 until 256) {{
            canvas[i] = min(1f, counts[i] * normScale * 1.4f)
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
                    return Pair(nnCh, (0.60f * nnProb + 0.40f * max(0f, bestScore)).coerceIn(0f, 0.99f))
                }} else if (nnProb >= 0.58f && nnProb > bestScore + 0.06f) {{
                    return Pair(nnCh, (0.72f * nnProb + 0.28f * max(0f, bestScore)).coerceIn(0f, 0.99f))
                }}
            }}
        }}
        return Pair(bestCh, bestScore)
    }}
}}
"""
    (pkg_dir / "OfflineTaiOcrEngine.kt").write_text(offline_ocr_kt, encoding="utf-8")
    print("[OK] Wrote MainActivity.kt, TaiSonLaInputMethodService.kt, and OfflineTaiOcrEngine.kt")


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
