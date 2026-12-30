#!/usr/bin/env python3
"""
Script gọn nhẹ (~190 dòng) cấu hình Gradle & ký số cho Chữ Thái Sơn La - DNT.
Toàn bộ mã nguồn Kotlin (7 tệp), AndroidManifest.xml, XML tài nguyên, icon mipmap/adaptive,
keystore và gradle.properties đã được tách sẵn trực tiếp trong thư mục android/.
Script này chỉ:
  1. Vá proguard-android.txt cũ trong pub-cache cho AGP 9+.
  2. Bảo đảm android/gradle.properties giữ đủ cờ Turbo Gradle.
  3. Vá idempotent android/build.gradle(.kts) & android/app/build.gradle(.kts):
     - Google Maven Central mirror
     - ML Kit + ONNX Runtime dependencies
     - Ký số release cố định (đọc từ android/key.properties)
     - Tắt R8 minify/shrinkResources và Android Lint khi build Release.
"""
import os
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

TURBO_GRADLE_PROPS = """org.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=1G -XX:+HeapDumpOnOutOfMemoryError -XX:+UseParallelGC
org.gradle.daemon=true
org.gradle.parallel=true
org.gradle.caching=true
org.gradle.configureondemand=true
org.gradle.vfs.watch=false
kotlin.incremental=true
kotlin.compiler.execution.strategy=in-process
android.useAndroidX=true
android.enableJetifier=true
android.enableDexingArtifactTransform=true
"""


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
            gradle_file.write_text(
                text.replace("proguard-android.txt", "proguard-android-optimize.txt"),
                encoding="utf-8",
            )
            patched += 1
            print(f"[OK] Patched proguard-android.txt in {gradle_file}")
    if patched == 0:
        print("[INFO] No legacy proguard-android.txt found in pub-cache")


def ensure_turbo_gradle_properties():
    """Đảm bảo android/gradle.properties luôn có đầy đủ cờ tăng tốc build."""
    gp = ROOT / "android/gradle.properties"
    if not gp.parent.exists():
        return
    if not gp.exists() or "kotlin.compiler.execution.strategy=in-process" not in gp.read_text(
        encoding="utf-8", errors="ignore"
    ):
        gp.write_text(TURBO_GRADLE_PROPS, encoding="utf-8")
        print(f"[OK] Wrote turbo {gp}")
    else:
        print(f"[INFO] Turbo {gp} already up to date")


def configure_root_gradle():
    """Thêm Google Maven Central mirror để tránh timeout khi tải artifact."""
    for name in ("android/build.gradle.kts", "android/build.gradle"):
        p = ROOT / name
        if not p.exists():
            continue
        text = p.read_text(encoding="utf-8")
        if "maven-central.storage-download.googleapis.com" in text:
            continue
        mirror = (
            'maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2/") }'
            if name.endswith(".kts")
            else "maven { url 'https://maven-central.storage-download.googleapis.com/maven2/' }"
        )
        if "mavenCentral()" in text:
            text = text.replace("mavenCentral()", f"{mirror}\n        mavenCentral()")
            p.write_text(text, encoding="utf-8")
            print(f"[OK] Added Google Maven mirror to {p}")


def _patch_app_gradle_kts(kts_path: Path):
    g = kts_path.read_text(encoding="utf-8")
    g = g.replace("proguard-android.txt", "proguard-android-optimize.txt")

    # 1. Import Properties/FileInputStream & đọc android/key.properties
    if "import java.util.Properties" not in g:
        g = "import java.util.Properties\nimport java.io.FileInputStream\n\n" + g

    # 2. Signing config release cố định
    if 'create("release")' not in g:
        signing_block = """    signingConfigs {
        create("release") {
            val kpFile = rootProject.file("key.properties")
            val kp = Properties()
            if (kpFile.exists()) {
                kp.load(FileInputStream(kpFile))
            }
            storeFile = file(kp.getProperty("storeFile", "thai_sonla_dnt_upload_key.jks"))
            storePassword = kp.getProperty("storePassword", "dnt_thaisonla_2026")
            keyAlias = kp.getProperty("keyAlias", "thai_sonla_dnt_key")
            keyPassword = kp.getProperty("keyPassword", "dnt_thaisonla_2026")
        }
    }

    buildTypes {"""
        g = g.replace("    buildTypes {", signing_block, 1)

    # 3. Release buildType: ký release + tắt R8 minify & shrinkResources
    g = g.replace(
        'signingConfig = signingConfigs.getByName("debug")',
        'signingConfig = signingConfigs.getByName("release")',
    )
    if "isMinifyEnabled" not in g:
        g = g.replace(
            'signingConfig = signingConfigs.getByName("release")',
            'signingConfig = signingConfigs.getByName("release")\n            isMinifyEnabled = false\n            isShrinkResources = false',
            1,
        )
    else:
        g = re.sub(r"isMinifyEnabled\s*=\s*true", "isMinifyEnabled = false", g)
        g = re.sub(r"isShrinkResources\s*=\s*true", "isShrinkResources = false", g)

    # 4. Tắt Android Lint khi build Release
    if "checkReleaseBuilds = false" not in g:
        lint_block = """    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }

    buildTypes {"""
        g = g.replace("    buildTypes {", lint_block, 1)

    # 5. Native dependencies (ML Kit + ONNX Runtime)
    if "dependencies {" not in g:
        g += "\ndependencies {\n}\n"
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
    print(f"[OK] Configured turbo release & signing in {kts_path}")


def _patch_app_gradle_groovy(groovy_path: Path):
    g = groovy_path.read_text(encoding="utf-8")
    g = g.replace("proguard-android.txt", "proguard-android-optimize.txt")

    if "signingConfigs {" not in g:
        signing_block = """    signingConfigs {
        release {
            storeFile file("thai_sonla_dnt_upload_key.jks")
            storePassword "dnt_thaisonla_2026"
            keyAlias "thai_sonla_dnt_key"
            keyPassword "dnt_thaisonla_2026"
        }
    }

    buildTypes {"""
        g = g.replace("    buildTypes {", signing_block, 1)

    g = g.replace("signingConfig signingConfigs.debug", "signingConfig signingConfigs.release")
    if "minifyEnabled" not in g:
        g = g.replace(
            "signingConfig signingConfigs.release",
            "signingConfig signingConfigs.release\n            minifyEnabled false\n            shrinkResources false",
            1,
        )
    if "checkReleaseBuilds false" not in g:
        g = g.replace(
            "    buildTypes {",
            "    lint {\n        checkReleaseBuilds false\n        abortOnError false\n    }\n\n    buildTypes {",
            1,
        )
    if "dependencies {" not in g:
        g += "\ndependencies {\n}\n"
    if "com.google.mlkit:text-recognition" not in g:
        g = g.replace(
            "dependencies {",
            "dependencies {\n    implementation 'com.google.mlkit:text-recognition:16.0.1'",
            1,
        )
    if "com.microsoft.onnxruntime:onnxruntime-android" not in g:
        g = g.replace(
            "dependencies {",
            "dependencies {\n    implementation 'com.microsoft.onnxruntime:onnxruntime-android:1.20.0'",
            1,
        )

    groovy_path.write_text(g, encoding="utf-8")
    print(f"[OK] Configured turbo release & signing in {groovy_path}")


def configure_app_gradle():
    kts = ROOT / "android/app/build.gradle.kts"
    groovy = ROOT / "android/app/build.gradle"
    if kts.exists():
        _patch_app_gradle_kts(kts)
    if groovy.exists():
        _patch_app_gradle_groovy(groovy)


if __name__ == "__main__":
    patch_pub_cache_proguard()
    ensure_turbo_gradle_properties()
    configure_root_gradle()
    configure_app_gradle()
    print("[DONE] Turbo native Android Gradle configuration completed.")
