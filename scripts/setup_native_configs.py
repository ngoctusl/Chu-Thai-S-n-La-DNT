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
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.view.inputmethod.InputMethodManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {{
    private val channelName = "com.dnt.thaisonla/native"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler {{ call, result ->
                when (call.method) {{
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

    private fun openFlutterAsset(assetPath: String) =
        assets.open("flutter_assets/$assetPath")

    private fun saveFontToDownloads(assetPath: String, fileName: String): String {{
        val inputBytes = openFlutterAsset(assetPath).use {{ it.readBytes() }}
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {{
            val resolver = contentResolver
            val values = ContentValues().apply {{
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, "font/ttf")
                put(MediaStore.Downloads.RELATIVE_PATH, "${{Environment.DIRECTORY_DOWNLOADS}}/ThaiSonLa_Fonts")
            }}
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Không tạo được tệp trong thư mục Download")
            resolver.openOutputStream(uri)?.use {{ out ->
                out.write(inputBytes)
            }}
            "Đã lưu font vào Download/ThaiSonLa_Fonts/$fileName"
        }} else {{
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                "ThaiSonLa_Fonts"
            )
            if (!dir.exists()) dir.mkdirs()
            val outFile = File(dir, fileName)
            FileOutputStream(outFile).use {{ it.write(inputBytes) }}
            "Đã lưu font vào ${{outFile.absolutePath}}"
        }}
    }}

    private fun shareFontFile(assetPath: String, fileName: String) {{
        val fontsDir = File(cacheDir, "fonts")
        if (!fontsDir.exists()) fontsDir.mkdirs()
        val outFile = File(fontsDir, fileName)
        openFlutterAsset(assetPath).use {{ input ->
            FileOutputStream(outFile).use {{ output ->
                input.copyTo(output)
            }}
        }}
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
import android.widget.LinearLayout

/**
 * Bàn phím hệ thống Android cho Bộ chữ Thái cổ truyền Sơn La (QĐ 1428/2013).
 * Tự nạp font TaiHeritagePro-Regular.ttf từ flutter_assets để hiển thị sắc nét trên mọi máy Android.
 */
class TaiSonLaInputMethodService : InputMethodService() {{
    private var taiTypeface: Typeface = Typeface.DEFAULT
    private var currentLayer: Int = 0 // 0: Tổ thấp, 1: Tổ cao, 2: Nguyên âm & Thanh, 3: Số & Dấu câu
    private lateinit var rootLayout: LinearLayout
    private lateinit var gridContainer: LinearLayout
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
            Typeface.createFromAsset(assets, "flutter_assets/assets/fonts/TaiHeritagePro-Regular.ttf")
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
    print("[OK] Wrote MainActivity.kt and TaiSonLaInputMethodService.kt")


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
