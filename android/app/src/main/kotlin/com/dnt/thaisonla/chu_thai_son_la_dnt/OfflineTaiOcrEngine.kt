package com.dnt.thaisonla.chu_thai_son_la_dnt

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
object OfflineTaiOcrEngine {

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
    ) {
        val w: Int get() = x1 - x0 + 1
        val h: Int get() = y1 - y0 + 1
        val cx: Float get() = (x0 + x1) * 0.5f
        val cy: Float get() = (y0 + y1) * 0.5f
    }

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

    private fun loadHwNn(assets: AssetManager): HwNnModel? {
        cachedHwNn?.let { return it }
        synchronized(this) {
            cachedHwNn?.let { return it }
            return try {
                DataInputStream(BufferedInputStream(assets.open("flutter_assets/assets/ocr/tai_sonla_hw_nn.bin"))).use { dis ->
                    val m0 = dis.readByte().toInt()
                    val m1 = dis.readByte().toInt()
                    val m2 = dis.readByte().toInt()
                    val m3 = dis.readByte().toInt()
                    if (m0 != 'T'.code || m1 != 'H'.code || m2 != 'W'.code || m3 != '1'.code) return null
                    val dIn = dis.readInt()
                    val dHid = dis.readInt()
                    val dOut = dis.readInt()
                    val cps = IntArray(dOut) { dis.readInt() }
                    val roles = ByteArray(dOut)
                    dis.readFully(roles)
                    val sW1 = dis.readFloat()
                    val qW1 = ByteArray(dIn * dHid)
                    dis.readFully(qW1)
                    val b1 = FloatArray(dHid) { dis.readFloat() }
                    val sW2 = dis.readFloat()
                    val qW2 = ByteArray(dHid * dOut)
                    dis.readFully(qW2)
                    val b2 = FloatArray(dOut) { dis.readFloat() }
                    HwNnModel(dIn, dHid, dOut, cps, roles, sW1, sW2, b1, b2, qW1, qW2).also {
                        cachedHwNn = it
                    }
                }
            } catch (_: Exception) {
                null
            }
        }
    }

    private fun roleNameToCode(role: String): Int = when (role) {
        "base" -> 0
        "special" -> 1
        "above" -> 2
        "below" -> 3
        "tone" -> 4
        "digit" -> 5
        else -> -1
    }

    private fun predictHwNn(
        model: HwNnModel,
        feat: FloatArray,
        allowedRoles: Set<String>
    ): Pair<String?, Float> {
        if (feat.size != model.dIn) return Pair(null, 0f)
        val allowedCodes = BooleanArray(6)
        for (r in allowedRoles) {
            val c = roleNameToCode(r)
            if (c in 0..5) allowedCodes[c] = true
        }

        val dIn = model.dIn
        val dHid = model.dHid
        val dOut = model.dOut
        val hid = FloatArray(dHid)
        val qW1 = model.qW1
        val sW1 = model.sW1
        for (j in 0 until dHid) hid[j] = model.b1[j]
        for (i in 0 until dIn) {
            val xv = feat[i]
            if (xv == 0f) continue
            val scaledX = xv * sW1
            val rowOff = i * dHid
            for (j in 0 until dHid) {
                hid[j] += scaledX * qW1[rowOff + j]
            }
        }
        for (j in 0 until dHid) {
            if (hid[j] < 0f) hid[j] = 0f
        }

        val logits = FloatArray(dOut)
        val qW2 = model.qW2
        val sW2 = model.sW2
        for (k in 0 until dOut) logits[k] = model.b2[k]
        for (j in 0 until dHid) {
            val hv = hid[j]
            if (hv <= 0f) continue
            val scaledH = hv * sW2
            val rowOff = j * dOut
            for (k in 0 until dOut) {
                logits[k] += scaledH * qW2[rowOff + k]
            }
        }

        // GLOBAL softmax tren toan bo 80 lop de chu so (10 lop) KHONG the cuop xac suat cua chu Thai (70 lop)
        var globalMax = Float.NEGATIVE_INFINITY
        for (k in 0 until dOut) {
            if (logits[k] > globalMax) globalMax = logits[k]
        }
        var globalSumExp = 0.0
        for (k in 0 until dOut) {
            globalSumExp += exp((logits[k] - globalMax).toDouble())
        }

        var bestIdx = -1
        var bestLogit = Float.NEGATIVE_INFINITY
        for (k in 0 until dOut) {
            val rc = model.roles[k].toInt()
            if (rc in 0..5 && allowedCodes[rc]) {
                if (logits[k] > bestLogit) {
                    bestLogit = logits[k]
                    bestIdx = k
                }
            }
        }
        if (bestIdx < 0 || globalSumExp <= 1e-9) return Pair(null, 0f)
        val prob = (exp((bestLogit - globalMax).toDouble()) / globalSumExp).toFloat()
        val ch = String(Character.toChars(model.cps[bestIdx]))
        return Pair(ch, prob)
    }

    @Volatile
    private var cachedTemplates: List<GlyphTemplate>? = null

    private fun loadTemplates(assets: AssetManager): List<GlyphTemplate> {
        cachedTemplates?.let { return it }
        synchronized(this) {
            cachedTemplates?.let { return it }
            val jsonStr = assets.open("flutter_assets/assets/ocr/tai_sonla_templates.json")
                .bufferedReader(Charsets.UTF_8)
                .use { it.readText() }
            val root = JSONObject(jsonStr)
            val arr = root.getJSONArray("templates")
            val list = ArrayList<GlyphTemplate>(arr.length())
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                val cp = obj.getInt("cp")
                val ch = obj.getString("ch")
                val role = obj.getString("role")
                val vArr = obj.getJSONArray("v")
                val vars = ArrayList<Proto>(vArr.length())
                for (j in 0 until vArr.length()) {
                    val vo = vArr.getJSONObject(j)
                    val gJson = vo.getJSONArray("g")
                    val hJson = vo.getJSONArray("h")
                    val gArr = FloatArray(gJson.length()) { idx -> gJson.getInt(idx) / 1000f }
                    val hArr = FloatArray(hJson.length()) { idx -> hJson.getInt(idx) / 1000f }
                    val ar = vo.getDouble("a").toFloat()
                    vars.add(Proto(gArr, hArr, ar))
                }
                list.add(GlyphTemplate(cp, ch, role, vars))
            }
            cachedTemplates = list
            return list
        }
    }

    /**
     * Giải mã ảnh có chuẩn hóa hướng EXIF (khắc phục lỗi ảnh chụp camera dọc bị xoay ngang 90°
     * giữa Flutter Image.memory và Android BitmapFactory.decodeByteArray).
     */
    private fun decodeExifAwareBitmap(imageBytes: ByteArray): Bitmap? {
        val raw = BitmapFactory.decodeByteArray(imageBytes, 0, imageBytes.size) ?: return null
        if (Build.VERSION.SDK_INT < 24) return raw
        val orientation = try {
            ExifInterface(ByteArrayInputStream(imageBytes)).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL
            )
        } catch (_: Exception) {
            ExifInterface.ORIENTATION_NORMAL
        }
        val m = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> m.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> m.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> m.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> m.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> { m.postRotate(90f); m.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_TRANSVERSE -> { m.postRotate(270f); m.postScale(-1f, 1f) }
            else -> return raw
        }
        val out = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
        if (out != raw) raw.recycle()
        return out
    }

    private fun rotateBitmap(src: Bitmap, quarterTurns: Int): Bitmap {
        val q = ((quarterTurns % 4) + 4) % 4
        if (q == 0) return src
        val m = Matrix()
        m.postRotate(q * 90f)
        val out = Bitmap.createBitmap(src, 0, 0, src.width, src.height, m, true)
        if (out != src) src.recycle()
        return out
    }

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
    private fun morph1D(src: FloatArray, len: Int, k: Int, isMax: Boolean, out: FloatArray) {
        if (len <= 0) return
        val half = k / 2
        val dq = IntArray(len + k + 2)
        var head = 0
        var tail = 0
        for (i in 0 until len + half) {
            val idx = i.coerceIn(0, len - 1)
            val v = src[idx]
            if (isMax) {
                while (tail > head && src[dq[tail - 1]] <= v) tail--
            } else {
                while (tail > head && src[dq[tail - 1]] >= v) tail--
            }
            dq[tail++] = idx
            val outPos = i - half
            if (outPos >= 0) {
                val minValid = max(0, outPos - half)
                while (head < tail && dq[head] < minValid && i < len) head++
                out[outPos] = src[dq[head]]
            }
        }
    }

    private fun morphH(src: FloatArray, w: Int, h: Int, k: Int, isMax: Boolean): FloatArray {
        val out = FloatArray(w * h)
        val rowIn = FloatArray(w)
        val rowOut = FloatArray(w)
        for (y in 0 until h) {
            val off = y * w
            System.arraycopy(src, off, rowIn, 0, w)
            morph1D(rowIn, w, k, isMax, rowOut)
            System.arraycopy(rowOut, 0, out, off, w)
        }
        return out
    }

    private fun morphV(src: FloatArray, w: Int, h: Int, k: Int, isMax: Boolean): FloatArray {
        val out = FloatArray(w * h)
        val colIn = FloatArray(h)
        val colOut = FloatArray(h)
        for (x in 0 until w) {
            for (y in 0 until h) colIn[y] = src[y * w + x]
            morph1D(colIn, h, k, isMax, colOut)
            for (y in 0 until h) out[y * w + x] = colOut[y]
        }
        return out
    }

    /**
     * Bộ tiền xử lý tự động kiểu CamScanner:
     * 1) Chuẩn hóa ánh sáng (chia nền box-blur 2D O(1)/pixel -> giấy trắng đều, mất bóng đổ)
     * 2) Tự động phát hiện & xóa đường kẻ ô ly ngang/dọc (cả xanh lẫn xám, chịu nghiêng ±3°)
     *    nhưng giữ nguyên nét mực viết tay tại điểm giao cắt và không ảnh hưởng ảnh in sạch.
     * 3) Ngưỡng mực thích nghi theo phân vị p90 loại sạch chấm nhiễu ô ly mờ.
     */
    private fun cleanNotebookPaper(pixels: IntArray, w: Int, h: Int): CleanedPaper {
        val n = w * h
        val gray = FloatArray(n)
        val integ = DoubleArray((w + 1) * (h + 1))
        for (y in 0 until h) {
            var rowSum = 0.0
            val yOff = y * w
            val iyOff = (y + 1) * (w + 1)
            val iyPrev = y * (w + 1)
            for (x in 0 until w) {
                val p = pixels[yOff + x]
                val r = (p shr 16) and 0xFF
                val g = (p shr 8) and 0xFF
                val b = p and 0xFF
                val lum = 0.299f * r + 0.587f * g + 0.114f * b
                gray[yOff + x] = lum
                rowSum += lum.toDouble()
                integ[iyOff + x + 1] = integ[iyPrev + x + 1] + rowSum
            }
        }

        // Ước lượng nền cục bộ bằng morphological closing (dilate + erode) cỡ vừa để khử sạch nền highlight xám từng dòng
        val kBg = (min(w, h) / 22).coerceIn(19, 39) or 1
        val dilatedBg = morphV(morphH(gray, w, h, kBg, true), w, h, kBg, true)
        val bg = morphV(morphH(dilatedBg, w, h, kBg, false), w, h, kBg, false)
        val bgHist = IntArray(256)
        for (i in 0 until n) {
            if (bg[i] < 1f) bg[i] = 1f
            bgHist[bg[i].toInt().coerceIn(0, 255)]++
        }

        // Ước lượng độ sáng nền giấy (phân vị 85% của bg) và khóa sàn nền để chữ in đậm KHÔNG bị rỗng ruột
        var accBg = 0
        val targetBg = (n * 0.85).toInt()
        var paperBg = 220f
        for (v in 0..255) {
            accBg += bgHist[v]
            if (accBg >= targetBg) {
                paperBg = v.toFloat()
                break
            }
        }
        // Tính lại paperBg trên vùng giữa trang (10%..90%) để không bị mép bàn đen làm lệch nền giấy
        val intBgHist = IntArray(256)
        var intBgCnt = 0
        for (y in (h / 10) until (h * 9 / 10)) {
            val off = y * w
            for (x in (w / 10) until (w * 9 / 10)) {
                intBgHist[bg[off + x].toInt().coerceIn(0, 255)]++
                intBgCnt++
            }
        }
        if (intBgCnt > 100) {
            var accI = 0
            val tgtI = (intBgCnt * 0.85).toInt()
            for (v in 0..255) {
                accI += intBgHist[v]
                if (accI >= tgtI) {
                    paperBg = v.toFloat()
                    break
                }
            }
        }
        val safeBgFloor = max(60f, paperBg * 0.72f)
        val nonPaperFloor = paperBg * 0.62f

        // Phát hiện trang IN MỰC ĐEN có ghi chú tiếng Việt BÚT BI XANH xen giữa các dòng (như tờ Bài 4)
        // Chỉ lọc mực xanh khi mực in đen trung tính áp đảo rõ rệt -> tuyệt đối KHÔNG xóa vở viết tay bút xanh!
        var blackPrintCnt = 0
        var brightBlueCnt = 0
        for (i in 0 until n) {
            if (bg[i] < nonPaperFloor) continue
            val p = pixels[i]
            val r = (p shr 16) and 0xFF
            val g = (p shr 8) and 0xFF
            val b = p and 0xFF
            val lum = gray[i]
            if (lum < 95f && abs(b - r) <= 12) {
                blackPrintCnt++
            } else if ((b - r) > 20 && (b - g) > 5 && lum > 65f && (bg[i] - lum) > 25f) {
                brightBlueCnt++
            }
        }
        val suppressBlueGloss = blackPrintCnt > 8000 && brightBlueCnt > 1500 && blackPrintCnt > (brightBlueCnt * 1.5f).toInt()

        val inv = FloatArray(n)
        for (i in 0 until n) {
            // Loại bỏ vùng nền tối ngoài trang giấy (mép bàn đen, gáy vở đậm) để không làm dính toàn bộ các dòng
            if (bg[i] < nonPaperFloor) {
                inv[i] = 0f
                continue
            }
            val p = pixels[i]
            val r = (p shr 16) and 0xFF
            val g = (p shr 8) and 0xFF
            val b = p and 0xFF
            val lum = gray[i]
            val isPaleBlueGrid = (lum > 138f && (paperBg - lum) < 42f && (b - r) > 8) || (lum > 158f && (paperBg - lum) < 26f && abs(b - r) <= 10)
            val isBlueGloss = suppressBlueGloss && (b - r) > 10 && (b - g) > 2 && lum > 45f
            if (isPaleBlueGrid || isBlueGloss) {
                inv[i] = 0f
            } else {
                // Tăng tương phản chữ mực đỏ trên slide/máy chiếu để không bị mờ khi nhị phân hóa
                val isRedInk = (r - g) > 28 && (r - b) > 25
                val effLum = if (isRedInk) min(lum, (g + b) * 0.5f) else lum
                val safeBg = max(bg[i], safeBgFloor)
                val norm = ((effLum / safeBg) * 255f).coerceIn(0f, 255f)
                inv[i] = 255f - norm
            }
        }

        // Ước lượng độ đậm p90 của nét mực thật trước khi lọc ô ly để TUYỆT ĐỐI không nối/xóa chữ in đen mảnh
        val rawInkHist = IntArray(256)
        var rawInkCnt = 0
        for (i in 0 until n) {
            val iv = inv[i]
            if (iv > 35f) {
                rawInkHist[iv.toInt().coerceIn(0, 255)]++
                rawInkCnt++
            }
        }
        var rawP90 = 180f
        if (rawInkCnt > 40) {
            var acc = 0
            val tgt = (rawInkCnt * 0.90).toInt()
            for (v in 0..255) {
                acc += rawInkHist[v]
                if (acc >= tgt) {
                    rawP90 = v.toFloat()
                    break
                }
            }
        }
        val faintGridCeiling = (rawP90 * 0.64f).coerceIn(75f, 155f)

        // Tách riêng 2 lớp đường kẻ:
        // (A) Đường kẻ liền nét (khung Word, dòng kẻ liền): mở trực tiếp KHÔNG nối ngang/dọc 27px -> không bao giờ dính chữ in
        // (B) Đường kẻ ô ly nét đứt mờ (vở học sinh): CHỈ nối 27px trên pixel xám mờ (inv <= faintGridCeiling) -> chữ in đen 100% miễn nhiễm
        val hGrid: FloatArray
        val vGrid: FloatArray
        val detectedVDividers = ArrayList<Int>()
        val detectedHRules = ArrayList<Int>()
        val kThin = (min(w, h) / 220).coerceIn(5, 9) or 1
        if (w >= 180 && h >= 180) {
            val erodeV = morphV(inv, w, h, kThin, false)
            val erodeH = morphH(inv, w, h, kThin, false)
            val thinH = FloatArray(n)
            val thinV = FloatArray(n)
            val faintH = FloatArray(n)
            val faintV = FloatArray(n)
            for (i in 0 until n) {
                val th = max(0f, inv[i] - erodeV[i])
                val tv = max(0f, inv[i] - erodeH[i])
                thinH[i] = th
                thinV[i] = tv
                if (inv[i] <= faintGridCeiling) {
                    faintH[i] = th
                    faintV[i] = tv
                }
            }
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
            for (x in vMinX..vMaxX) {
                var cnt = 0
                for (y in 0 until h) {
                    if (solidV[y * w + x] >= ruleSignalThr) cnt++
                }
                vScore[x] = cnt
            }
            val vMergeGap = max(10, w / 55)
            var vx = vMinX
            while (vx <= vMaxX) {
                if (vScore[vx] >= vMinSpan) {
                    var vEnd = vx
                    var sumW = 0L
                    var sumPos = 0L
                    var cur = vx
                    while (cur <= vMaxX && cur <= vEnd + vMergeGap) {
                        if (vScore[cur] >= vMinSpan) {
                            vEnd = cur
                            sumW += vScore[cur].toLong()
                            sumPos += cur.toLong() * vScore[cur].toLong()
                        }
                        cur++
                    }
                    if (sumW > 0L) {
                        detectedVDividers.add((sumPos / sumW).toInt())
                    }
                    vx = vEnd + vMergeGap + 1
                } else {
                    vx++
                }
            }

            val hMinY = (h * 0.015f).toInt()
            val hMaxY = (h * 0.985f).toInt()
            val hScore = IntArray(h)
            val hMinSpan = (w * 0.26f).toInt()
            for (y in hMinY..hMaxY) {
                val off = y * w
                var cnt = 0
                for (x in 0 until w) {
                    if (solidH[off + x] >= ruleSignalThr) cnt++
                }
                hScore[y] = cnt
            }
            val hMergeGap = max(8, h / 110)
            var hy = hMinY
            while (hy <= hMaxY) {
                if (hScore[hy] >= hMinSpan) {
                    var hEnd = hy
                    var sumW = 0L
                    var sumPos = 0L
                    var cur = hy
                    while (cur <= hMaxY && cur <= hEnd + hMergeGap) {
                        if (hScore[cur] >= hMinSpan) {
                            hEnd = cur
                            sumW += hScore[cur].toLong()
                            sumPos += cur.toLong() * hScore[cur].toLong()
                        }
                        cur++
                    }
                    if (sumW > 0L) {
                        detectedHRules.add((sumPos / sumW).toInt())
                    }
                    hy = hEnd + hMergeGap + 1
                } else {
                    hy++
                }
            }

            hGrid = FloatArray(n) { i -> min(max(solidH[i], dashH[i]), thinH[i]) }
            vGrid = FloatArray(n) { i -> min(max(solidV[i], dashV[i]), thinV[i]) }
        } else {
            hGrid = FloatArray(n)
            vGrid = FloatArray(n)
        }

        val cleanInv = FloatArray(n)
        val inkHist = IntArray(256)
        var inkCount = 0
        val yA = (h * 0.08f).toInt()
        val yB = (h * 0.92f).toInt()
        val xA = (w * 0.08f).toInt()
        val xB = (w * 0.92f).toInt()

        for (y in 0 until h) {
            val off = y * w
            val inCenterY = y in yA until yB
            for (x in 0 until w) {
                val i = off + x
                val iv = inv[i]
                val g = max(hGrid[i], vGrid[i])
                val ci = if (iv > g * 1.40f + 16f) {
                    max(0f, iv - g * 0.45f)
                } else {
                    max(0f, iv - g * 1.50f)
                }
                cleanInv[i] = ci
                if (inCenterY && x in xA until xB && ci > 25f) {
                    inkHist[ci.toInt().coerceIn(0, 255)]++
                    inkCount++
                }
            }
        }

        // Ngưỡng sàn mực thích nghi theo p90 của nét mực thật
        var p90 = 105f
        if (inkCount > 40) {
            var acc = 0
            val target90 = (inkCount * 0.90).toInt()
            for (v in 0..255) {
                acc += inkHist[v]
                if (acc >= target90) {
                    p90 = v.toFloat()
                    break
                }
            }
        }
        val floorT = (p90 * 0.34f).coerceIn(36f, 72f)
        val bw = ByteArray(n)
        for (i in 0 until n) {
            if (cleanInv[i] >= floorT) {
                bw[i] = 1
            } else {
                cleanInv[i] = 0f
            }
        }
        // Cắt sạch dải mép dọc đen ở rìa trái/phải (gáy vở, mép bàn) để không làm dính các dòng khi chiếu ngang
        if (w >= 200 && h >= 120) {
            val colCnt = IntArray(w)
            for (y in 0 until h) {
                val off = y * w
                for (x in 0 until w) {
                    if (bw[off + x].toInt() == 1) colCnt[x]++
                }
            }
            val denseColThr = (h * 0.55f).toInt()
            var xSafe0 = 0
            while (xSafe0 < (w * 14 / 100) && colCnt[xSafe0] > denseColThr) {
                xSafe0++
            }
            var xSafe1 = w
            while (xSafe1 > (w * 82 / 100) && colCnt[xSafe1 - 1] > denseColThr) {
                xSafe1--
            }
            if (xSafe0 > 0 || xSafe1 < w) {
                for (y in 0 until h) {
                    val off = y * w
                    for (x in 0 until xSafe0) {
                        bw[off + x] = 0
                        cleanInv[off + x] = 0f
                    }
                    for (x in xSafe1 until w) {
                        bw[off + x] = 0
                        cleanInv[off + x] = 0f
                    }
                }
            }
            // Xóa thêm đường viền khung mảnh (TextBox Word, đường kẻ bảng, gạch chân dài) dày <= 3px trải dài >= 28% trang
            val hRuleThr = (w * 0.28f).toInt()
            for (y in 2 until h - 2) {
                val off = y * w
                var thinCnt = 0
                for (x in 0 until w) {
                    if (bw[off + x].toInt() == 1 && (bw[(y - 2) * w + x].toInt() == 0 || bw[(y + 2) * w + x].toInt() == 0)) {
                        thinCnt++
                    }
                }
                if (thinCnt >= hRuleThr) {
                    for (x in 0 until w) {
                        if (bw[off + x].toInt() == 1 && bw[(y - 2) * w + x].toInt() == 0 && bw[(y + 2) * w + x].toInt() == 0) {
                            bw[off + x] = 0
                            cleanInv[off + x] = 0f
                        }
                    }
                }
            }
            val vRuleThr = (h * 0.28f).toInt()
            for (x in 2 until w - 2) {
                var thinCnt = 0
                for (y in 0 until h) {
                    val off = y * w
                    if (bw[off + x].toInt() == 1 && (bw[off + x - 2].toInt() == 0 || bw[off + x + 2].toInt() == 0)) {
                        thinCnt++
                    }
                }
                if (thinCnt >= vRuleThr) {
                    for (y in 0 until h) {
                        val off = y * w
                        if (bw[off + x].toInt() == 1 && bw[off + x - 2].toInt() == 0 && bw[off + x + 2].toInt() == 0) {
                            bw[off + x] = 0
                            cleanInv[off + x] = 0f
                        }
                    }
                }
            }
        }
        // Xóa chấm nhiễu li ti (<=3px) và đường viền khung cắt mảnh kéo dài dọc/ngang (>45% trang)
        val visited = ByteArray(n)
        val queue = IntArray(n)
        val compPts = IntArray(n)
        for (startIdx in 0 until n) {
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
            while (qh < qt) {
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
                for (ny in y0n..y1n) {
                    val nOff = ny * w
                    for (nx in x0n..x1n) {
                        val ni = nOff + nx
                        if (bw[ni].toInt() == 1 && visited[ni].toInt() == 0) {
                            visited[ni] = 1
                            queue[qt++] = ni
                        }
                    }
                }
            }
            val cw = maxX - minX + 1
            val ch = maxY - minY + 1
            val isBorderLine = (ch > h * 0.45f && cw <= 16) || (cw > w * 0.45f && ch <= 16)
            if (cCnt <= 3 || isBorderLine) {
                for (k in 0 until cCnt) {
                    val pi = compPts[k]
                    bw[pi] = 0
                    cleanInv[pi] = 0f
                }
            }
        }
        // Xóa sạch phần dư đường kẻ bảng ngang/dọc đã phát hiện (chỉ xóa nét mảnh <= kThin+2, giữ nguyên nét chữ cắt ngang)
        val maxRuleThick = max(5, kThin + 2)
        for (yRule in detectedHRules) {
            val yA0 = max(0, yRule - 4)
            val yB0 = min(h - 1, yRule + 4)
            for (x in 0 until w) {
                var anyInk = false
                for (yy in yA0..yB0) {
                    if (bw[yy * w + x].toInt() == 1) {
                        anyInk = true
                        break
                    }
                }
                if (!anyInk) continue
                // Đo bề dày nét mực theo phương dọc tại vị trí yRule
                var topY = yRule.coerceIn(0, h - 1)
                while (topY > 0 && bw[topY * w + x].toInt() == 0 && topY > yA0) topY--
                if (bw[topY * w + x].toInt() == 0) {
                    topY = yA0
                    while (topY <= yB0 && bw[topY * w + x].toInt() == 0) topY++
                }
                if (topY > yB0) continue
                var rUp = topY
                while (rUp > 0 && bw[(rUp - 1) * w + x].toInt() == 1 && (topY - rUp) <= maxRuleThick + 2) rUp--
                var rDn = topY
                while (rDn < h - 1 && bw[(rDn + 1) * w + x].toInt() == 1 && (rDn - topY) <= maxRuleThick + 2) rDn++
                if (rDn - rUp + 1 <= maxRuleThick) {
                    for (yy in rUp..rDn) {
                        bw[yy * w + x] = 0
                        cleanInv[yy * w + x] = 0f
                    }
                }
            }
        }
        for (xDiv in detectedVDividers) {
            val xA0 = max(0, xDiv - 4)
            val xB0 = min(w - 1, xDiv + 4)
            for (y in 0 until h) {
                val off = y * w
                var hitX = -1
                for (xx in xA0..xB0) {
                    if (bw[off + xx].toInt() == 1) {
                        hitX = xx
                        break
                    }
                }
                if (hitX < 0) continue
                var rL = hitX
                while (rL > 0 && bw[off + rL - 1].toInt() == 1 && (hitX - rL) <= maxRuleThick + 2) rL--
                var rR = hitX
                while (rR < w - 1 && bw[off + rR + 1].toInt() == 1 && (rR - hitX) <= maxRuleThick + 2) rR++
                if (rR - rL + 1 <= maxRuleThick) {
                    for (xx in rL..rR) {
                        bw[off + xx] = 0
                        cleanInv[off + xx] = 0f
                    }
                }
            }
        }
        return CleanedPaper(cleanInv, bg, bw, floorT, paperBg, detectedVDividers, detectedHRules)
    }

    /**
     * Xây dựng mặt nạ vùng trang giấy (tách nền bàn/tay/viền tối xung quanh trang vở)
     * bằng độ sáng + độ bão hòa thấp (giấy trắng/kem ít màu) + đóng hình thái học.
     * Trả về null nếu toàn khung ảnh đã là trang giấy/ảnh chụp gần (>88% khung).
     */
    private fun buildPaperMask(px: IntArray, w: Int, h: Int): ByteArray? {
        val n = w * h
        val score = IntArray(n)
        val hist = IntArray(256)
        for (i in 0 until n) {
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
        }

        // Ngưỡng Otsu trên điểm giấy (độ sáng + ít bão hòa màu)
        var sumAll = 0.0
        for (t in 0..255) sumAll += t * hist[t]
        var sumB = 0.0
        var wB = 0
        var maxVar = -1.0
        var thresh = 145
        for (t in 0..255) {
            wB += hist[t]
            if (wB == 0) continue
            val wF = n - wB
            if (wF == 0) break
            sumB += t * hist[t]
            val mB = sumB / wB
            val mF = (sumAll - sumB) / wF
            val v = wB.toDouble() * wF.toDouble() * (mB - mF) * (mB - mF)
            if (v > maxVar) {
                maxVar = v
                thresh = t
            }
        }
        val paperT = thresh.coerceIn(105, 205)
        val rawMask = FloatArray(n)
        for (i in 0 until n) {
            if (score[i] >= paperT) rawMask[i] = 1f
        }

        // Đóng hình thái học bán kính 5px để lấp kín các nét chữ tối nằm bên trong trang giấy
        val closed = FloatArray(n)
        val tmp1 = FloatArray(n)
        val rowIn = FloatArray(max(w, h))
        val rowOut = FloatArray(max(w, h))
        val kClose = max(5, (min(w, h) / 70) or 1)
        // Dilation H -> V
        for (y in 0 until h) {
            val off = y * w
            for (x in 0 until w) rowIn[x] = rawMask[off + x]
            morph1D(rowIn, w, kClose, true, rowOut)
            for (x in 0 until w) tmp1[off + x] = rowOut[x]
        }
        for (x in 0 until w) {
            for (y in 0 until h) rowIn[y] = tmp1[y * w + x]
            morph1D(rowIn, h, kClose, true, rowOut)
            for (y in 0 until h) closed[y * w + x] = rowOut[y]
        }
        // Erosion H -> V
        for (y in 0 until h) {
            val off = y * w
            for (x in 0 until w) rowIn[x] = closed[off + x]
            morph1D(rowIn, w, kClose, false, rowOut)
            for (x in 0 until w) tmp1[off + x] = rowOut[x]
        }
        for (x in 0 until w) {
            for (y in 0 until h) rowIn[y] = tmp1[y * w + x]
            morph1D(rowIn, h, kClose, false, rowOut)
            for (y in 0 until h) closed[y * w + x] = rowOut[y]
        }

        val visited = ByteArray(n)
        val queue = IntArray(n)
        val tmpPts = IntArray(n)
        var bestPts = IntArray(0)
        var bestCount = 0
        var bestScore = -1.0
        for (y in 0 until h step 2) {
            for (x in 0 until w step 2) {
                val start = y * w + x
                if (closed[start] > 0.5f && visited[start].toInt() == 0) {
                    var head = 0; var tail = 0; var cnt = 0
                    queue[tail++] = start
                    visited[start] = 1
                    var sx = 0.0; var sy = 0.0
                    while (head < tail) {
                        val cur = queue[head++]
                        tmpPts[cnt++] = cur
                        val cx = cur % w; val cy = cur / w
                        sx += cx; sy += cy
                        if (cx + 1 < w && closed[cur + 1] > 0.5f && visited[cur + 1].toInt() == 0) { visited[cur + 1] = 1; queue[tail++] = cur + 1 }
                        if (cx - 1 >= 0 && closed[cur - 1] > 0.5f && visited[cur - 1].toInt() == 0) { visited[cur - 1] = 1; queue[tail++] = cur - 1 }
                        if (cy + 1 < h && closed[cur + w] > 0.5f && visited[cur + w].toInt() == 0) { visited[cur + w] = 1; queue[tail++] = cur + w }
                        if (cy - 1 >= 0 && closed[cur - w] > 0.5f && visited[cur - w].toInt() == 0) { visited[cur - w] = 1; queue[tail++] = cur - w }
                    }
                    if (cnt < n * 0.10) continue
                    val mx = sx / cnt; val my = sy / cnt
                    val dx = (mx - w * 0.5) / (w * 0.5)
                    val dy = (my - h * 0.5) / (h * 0.5)
                    val sc = cnt * (1.30 - 0.50 * (dx * dx + dy * dy))
                    if (sc > bestScore) {
                        bestScore = sc
                        bestCount = cnt
                        bestPts = tmpPts.copyOf(cnt)
                    }
                }
            }
        }

        val ratio = bestCount.toDouble() / max(1, n)
        if (ratio < 0.10 || ratio > 0.89) return null
        val mask = ByteArray(n)
        for (i in 0 until bestCount) mask[bestPts[i]] = 1
        return mask
    }

    /**
     * Sắp xếp 4 điểm thành đúng thứ tự chuẩn [TL, TR, BR, BL] và kiểm tra tứ giác lồi hợp lệ.
     */
    private fun orderQuadPoints(pts: List<Pair<Double, Double>>): List<Pair<Double, Double>> {
        if (pts.size != 4) return pts
        val cx = pts.sumOf { it.first } / 4.0
        val cy = pts.sumOf { it.second } / 4.0
        val sorted = pts.sortedBy { atan2(it.second - cy, it.first - cx) }
        // Tìm đỉnh góc trên-trái (min x + y) rồi xoay vòng theo chiều kim đồng hồ
        var tlIdx = 0
        var minSum = Double.POSITIVE_INFINITY
        for (i in 0 until 4) {
            val s = sorted[i].first + sorted[i].second
            if (s < minSum) {
                minSum = s
                tlIdx = i
            }
        }
        val ordered = List(4) { sorted[(tlIdx + it) % 4] }
        // Đảm bảo chiều kim đồng hồ (diện tích có hướng dương trong hệ trục ảnh Y hướng xuống)
        var area2 = 0.0
        for (i in 0 until 4) {
            val a = ordered[i]
            val b = ordered[(i + 1) % 4]
            area2 += (b.first - a.first) * (b.second + a.second)
        }
        return if (area2 > 0) listOf(ordered[0], ordered[3], ordered[2], ordered[1]) else ordered
    }

    private fun isConvexQuad(pts: List<Pair<Double, Double>>): Boolean {
        if (pts.size != 4) return false
        var sign = 0
        for (i in 0 until 4) {
            val a = pts[i]
            val b = pts[(i + 1) % 4]
            val c = pts[(i + 2) % 4]
            val cross = (b.first - a.first) * (c.second - b.second) - (b.second - a.second) * (c.first - b.first)
            if (abs(cross) < 1e-6) return false
            val s = if (cross > 0) 1 else -1
            if (sign == 0) sign = s else if (sign != s) return false
        }
        return true
    }

    /**
     * Tự động tìm vùng chữ thông minh (mode="text") hoặc 4 góc trang giấy kiểu CamScanner (mode="page").
     * Nâng cấp v1.0.45:
     * - Chuẩn hóa EXIF orientation (khớp 100% ảnh chụp camera dọc)
     * - Độ phân giải phân tích 720px giữ sắc nét nét chữ viết tay mảnh
     * - Tách nền bàn/viền tối bằng mặt nạ giấy trước khi gom cụm chữ
     * - Gom ĐA CỤM (multi-paragraph) không bao giờ cắt mất dòng đầu/cuối hay đoạn cách dòng rộng
     * - Ước lượng góc nghiêng dòng chữ & chiếu 4 góc bám phối cảnh + đệm an toàn cho dấu Mai xiêng
     */
    fun detectTextQuad(imageBytes: ByteArray, quarterTurns: Int, mode: String = "text"): List<Double> {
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

        if (mode == "page") {
            return detectPageQuad(px, sw, sh)
        }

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

        for (y in my until sh - my) {
            val off = y * sw
            for (x in mx until sw - mx) {
                val idx = off + x
                if (bw[idx].toInt() == 1 && visited[idx].toInt() == 0) {
                    var head = 0; var tail = 0
                    queue[tail++] = idx
                    visited[idx] = 1
                    var x0 = x; var x1 = x; var y0 = y; var y1 = y
                    var cnt = 0
                    var bgSum = 0f
                    var inPaperCnt = 0
                    while (head < tail) {
                        val cur = queue[head++]
                        val cx = cur % sw
                        val cy = cur / sw
                        cnt++
                        bgSum += bg[cur]
                        if (paperMask == null || paperMask[cur].toInt() == 1) inPaperCnt++
                        if (cx < x0) x0 = cx; if (cx > x1) x1 = cx
                        if (cy < y0) y0 = cy; if (cy > y1) y1 = cy
                        for (dy in -1..1) {
                            val ny = cy + dy
                            if (ny < 0 || ny >= sh) continue
                            val nOff = ny * sw
                            for (dx in -1..1) {
                                val nx = cx + dx
                                if (nx < 0 || nx >= sw) continue
                                val nIdx = nOff + nx
                                if (bw[nIdx].toInt() == 1 && visited[nIdx].toInt() == 0) {
                                    visited[nIdx] = 1
                                    queue[tail++] = nIdx
                                }
                            }
                        }
                    }
                    // Bỏ nét nằm ngoài trang giấy (mép bàn, ngón tay, viền máy)
                    if (paperMask != null && inPaperCnt < cnt * 0.60f) continue
                    val cw = x1 - x0 + 1
                    val ch = y1 - y0 + 1
                    // Bỏ khối dài xuyên suốt viền ảnh (mép bàn / gáy vở / thanh điều hướng)
                    if ((x0 <= mx && x1 >= sw - mx - 1) || (y0 <= my && y1 >= sh - my - 1)) continue
                    if (x0 <= mx || x1 >= sw - mx - 1 || y0 <= my || y1 >= sh - my - 1) {
                        if (cw > sw * 0.16f || ch > sh * 0.16f) continue
                    }
                    if (bgSum / max(1, cnt) < paperFloor) continue
                    if (cnt < 8 || ch < 4 || cw < 2 || cw > sw * 0.55f || ch > sh * 0.55f) continue
                    val ar = cw.toFloat() / max(1, ch)
                    if (ar > 5.0f || ar < 0.12f) continue
                    chars.add(Box(x0, y0, x1, y1, (x0 + x1) * 0.5f, (y0 + y1) * 0.5f, cw * ch))
                }
            }
        }

        if (chars.size < 2) {
            return detectPageQuad(px, sw, sh)
        }

        // 3. Gom cụm đa đoạn (multi-cluster) thích nghi theo chiều cao chữ trung vị
        val sortedCh = chars.map { it.y1 - it.y0 + 1 }.sorted()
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
        for (i in 0 until nC) {
            if (seen[i]) continue
            var hq = 0; var tq = 0
            cQueue[tq++] = i
            seen[i] = true
            val cl = ArrayList<Box>()
            var areaSum = 0.0
            var cx0 = sw; var cx1 = 0; var cy0 = sh; var cy1 = 0
            var sx = 0.0; var sy = 0.0
            while (hq < tq) {
                val u = cQueue[hq++]
                val bu = chars[u]
                cl.add(bu)
                areaSum += bu.area.toDouble()
                sx += bu.cx; sy += bu.cy
                if (bu.x0 < cx0) cx0 = bu.x0; if (bu.x1 > cx1) cx1 = bu.x1
                if (bu.y0 < cy0) cy0 = bu.y0; if (bu.y1 > cy1) cy1 = bu.y1
                for (v in 0 until nC) {
                    if (!seen[v]) {
                        val bv = chars[v]
                        if (abs(bu.cx - bv.cx) <= linkX && abs(bu.cy - bv.cy) <= linkY) {
                            seen[v] = true
                            cQueue[tq++] = v
                        }
                    }
                }
            }
            val mxC = (sx / cl.size - sw * 0.5) / (sw * 0.5)
            val myC = (sy / cl.size - sh * 0.5) / (sh * 0.5)
            val centerW = (1.20 - 0.30 * (mxC * mxC + myC * myC)).coerceIn(0.65, 1.20)
            val clScore = areaSum * (cl.size + 2.0) * centerW
            val hs = cl.map { it.y1 - it.y0 + 1 }.sorted()
            val clMedH = hs[hs.size / 2].toFloat()
            clusters.add(Cluster(cl, clScore, clMedH, cx0, cy0, cx1, cy1))
        }

        if (clusters.isEmpty()) {
            return detectPageQuad(px, sw, sh)
        }

        clusters.sortByDescending { it.score }
        val primary = clusters[0]
        if (primary.boxes.size < 2 && clusters.size < 2) {
            return detectPageQuad(px, sw, sh)
        }

        // Giữ cụm chính + TẤT CẢ các đoạn/dòng chữ hợp lệ khác (không cắt mất đoạn cách dòng rộng)
        val kept = ArrayList<Box>(primary.boxes)
        var mainX0 = primary.x0
        var mainX1 = primary.x1
        for (ci in 1 until clusters.size) {
            val c = clusters[ci]
            val sameScale = c.medH in (primary.medH * 0.38f)..(primary.medH * 2.5f)
            val horizOverlap = c.x1 >= mainX0 - sw * 0.14f && c.x0 <= mainX1 + sw * 0.14f
            val strongCluster = c.boxes.size >= 3 && c.score >= primary.score * 0.045
            val alignedLine = c.boxes.size >= 2 && sameScale && horizOverlap
            if (strongCluster || alignedLine) {
                kept.addAll(c.boxes)
                if (c.x0 < mainX0) mainX0 = c.x0
                if (c.x1 > mainX1) mainX1 = c.x1
            }
        }

        // 4. Ước lượng góc nghiêng dòng chữ chủ đạo bằng trung vị độ dốc các cặp chữ kề nhau
        val slopes = ArrayList<Double>()
        val sortedByX = kept.sortedBy { it.cx }
        for (i in sortedByX.indices) {
            val a = sortedByX[i]
            var found = 0
            for (j in i + 1 until sortedByX.size) {
                val b = sortedByX[j]
                val dx = b.cx - a.cx
                if (dx > medCharH * 6.0f) break
                if (dx < medCharH * 0.8f) continue
                val dy = b.cy - a.cy
                if (abs(dy) <= dx * 0.25f && abs(dy) <= medCharH * 0.75f) {
                    slopes.add((dy / dx).toDouble())
                    found++
                    if (found >= 2) break
                }
            }
        }
        val angleRad = if (slopes.size >= 6) {
            slopes.sort()
            val medSlope = slopes[slopes.size / 2].coerceIn(-0.21, 0.21) // giới hạn ±12°
            val a = atan2(medSlope, 1.0)
            if (abs(a) < Math.toRadians(0.8)) 0.0 else a
        } else 0.0

        val cosA = cos(angleRad)
        val sinA = sin(angleRad)
        val cxAll = kept.sumOf { it.cx.toDouble() } / kept.size
        val cyAll = kept.sumOf { it.cy.toDouble() } / kept.size

        // Chiếu toàn bộ các hộp chữ sang hệ trục (u, v) bám theo góc nghiêng dòng chữ
        val uMins = ArrayList<Double>(kept.size)
        val uMaxs = ArrayList<Double>(kept.size)
        val vMins = ArrayList<Double>(kept.size)
        val vMaxs = ArrayList<Double>(kept.size)
        for (b in kept) {
            val bx = doubleArrayOf(b.x0.toDouble(), b.x1.toDouble(), b.x1.toDouble(), b.x0.toDouble())
            val by = doubleArrayOf(b.y0.toDouble(), b.y0.toDouble(), b.y1.toDouble(), b.y1.toDouble())
            var bu0 = Double.POSITIVE_INFINITY; var bu1 = Double.NEGATIVE_INFINITY
            var bv0 = Double.POSITIVE_INFINITY; var bv1 = Double.NEGATIVE_INFINITY
            for (k in 0..3) {
                val dx = bx[k] - cxAll
                val dy = by[k] - cyAll
                val u = dx * cosA + dy * sinA
                val v = -dx * sinA + dy * cosA
                if (u < bu0) bu0 = u; if (u > bu1) bu1 = u
                if (v < bv0) bv0 = v; if (v > bv1) bv1 = v
            }
            uMins.add(bu0); uMaxs.add(bu1); vMins.add(bv0); vMaxs.add(bv1)
        }
        uMins.sort(); uMaxs.sort(); vMins.sort(); vMaxs.sort()

        // Lọc 1 chấm nhiễu cô lập cực xa mép nếu có >= 25 nét chữ
        fun robustMin(arr: List<Double>, gapThr: Double): Double {
            if (arr.size >= 25 && (arr[1] - arr[0]) > gapThr) return arr[1]
            return arr[0]
        }
        fun robustMax(arr: List<Double>, gapThr: Double): Double {
            val last = arr.size - 1
            if (arr.size >= 25 && (arr[last] - arr[last - 1]) > gapThr) return arr[last - 1]
            return arr[last]
        }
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
        if (rU1 - rU0 < sw * 0.08) {
            val mid = (rU0 + rU1) * 0.5
            rU0 = mid - sw * 0.04; rU1 = mid + sw * 0.04
        }
        if (rV1 - rV0 < sh * 0.08) {
            val mid = (rV0 + rV1) * 0.5
            rV0 = mid - sh * 0.04; rV1 = mid + sh * 0.04
        }

        fun toImgNorm(u: Double, v: Double): Pair<Double, Double> {
            val x = cxAll + u * cosA - v * sinA
            val y = cyAll + u * sinA + v * cosA
            return Pair((x / sw).coerceIn(0.005, 0.995), (y / sh).coerceIn(0.005, 0.995))
        }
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
    }

    /**
     * Phát hiện 4 góc trang giấy kiểu CamScanner (v1.0.45):
     * Mặt nạ giấy theo độ sáng + ít bão hòa màu + đóng hình thái học -> Bao lồi Andrew's Monotone Chain
     * -> Rút gọn đa giác về đúng 4 đỉnh tối ưu (loại đỉnh có diện tích tam giác nhỏ nhất).
     */
    private fun detectPageQuad(px: IntArray, w: Int, h: Int): List<Double> {
        val mask = buildPaperMask(px, w, h)
            ?: return listOf(0.03, 0.03, 0.97, 0.03, 0.97, 0.97, 0.03, 0.97)

        // Thu thập các điểm biên của vùng giấy
        val boundary = ArrayList<Pair<Int, Int>>()
        for (y in 0 until h) {
            val off = y * w
            var firstX = -1
            var lastX = -1
            for (x in 0 until w) {
                if (mask[off + x].toInt() == 1) {
                    if (firstX < 0) firstX = x
                    lastX = x
                }
            }
            if (firstX >= 0) {
                boundary.add(Pair(firstX, y))
                if (lastX != firstX) boundary.add(Pair(lastX, y))
            }
        }
        if (boundary.size < 4) {
            return listOf(0.04, 0.05, 0.96, 0.05, 0.96, 0.95, 0.04, 0.95)
        }

        // Bao lồi 2D (Andrew's monotone chain)
        boundary.sortWith(compareBy<Pair<Int, Int>> { it.first }.thenBy { it.second })
        fun cross(o: Pair<Int, Int>, a: Pair<Int, Int>, b: Pair<Int, Int>): Long {
            return (a.first - o.first).toLong() * (b.second - o.second).toLong() -
                (a.second - o.second).toLong() * (b.first - o.first).toLong()
        }
        val lower = ArrayList<Pair<Int, Int>>()
        for (p in boundary) {
            while (lower.size >= 2 && cross(lower[lower.size - 2], lower[lower.size - 1], p) <= 0L) {
                lower.removeAt(lower.size - 1)
            }
            lower.add(p)
        }
        val upper = ArrayList<Pair<Int, Int>>()
        for (i in boundary.indices.reversed()) {
            val p = boundary[i]
            while (upper.size >= 2 && cross(upper[upper.size - 2], upper[upper.size - 1], p) <= 0L) {
                upper.removeAt(upper.size - 1)
            }
            upper.add(p)
        }
        lower.removeAt(lower.size - 1)
        upper.removeAt(upper.size - 1)
        val hull = ArrayList<Pair<Double, Double>>(lower.size + upper.size)
        for (p in lower) hull.add(Pair(p.first.toDouble(), p.second.toDouble()))
        for (p in upper) hull.add(Pair(p.first.toDouble(), p.second.toDouble()))

        if (hull.size < 4) {
            return listOf(0.04, 0.05, 0.96, 0.05, 0.96, 0.95, 0.04, 0.95)
        }

        // Rút gọn bao lồi về đúng 4 góc trang giấy bằng cách loại dần đỉnh có diện tích tam giác nhỏ nhất
        while (hull.size > 4) {
            var minArea = Double.POSITIVE_INFINITY
            var removeIdx = 0
            val m = hull.size
            for (i in 0 until m) {
                val prev = hull[(i + m - 1) % m]
                val curr = hull[i]
                val next = hull[(i + 1) % m]
                val triArea = abs(
                    (curr.first - prev.first) * (next.second - prev.second) -
                    (curr.second - prev.second) * (next.first - prev.first)
                )
                if (triArea < minArea) {
                    minArea = triArea
                    removeIdx = i
                }
            }
            hull.removeAt(removeIdx)
        }

        val normPts = orderQuadPoints(hull.map { Pair(it.first / w, it.second / h) })
        if (!isConvexQuad(normPts)) {
            return listOf(0.04, 0.05, 0.96, 0.05, 0.96, 0.95, 0.04, 0.95)
        }

        // Co nhẹ 1% vào trong để cắt bỏ viền mép giấy rách/bóng
        val cx = normPts.sumOf { it.first } / 4.0
        val cy = normPts.sumOf { it.second } / 4.0
        val inset = 0.012
        val pulled = normPts.map { (pxv, pyv) ->
            Pair(
                (pxv + (cx - pxv) * inset).coerceIn(0.005, 0.995),
                (pyv + (cy - pyv) * inset).coerceIn(0.005, 0.995)
            )
        }
        return listOf(
            pulled[0].first, pulled[0].second,
            pulled[1].first, pulled[1].second,
            pulled[2].first, pulled[2].second,
            pulled[3].first, pulled[3].second
        )
    }

    /**
     * Duỗi thẳng phối cảnh 4 góc (Matrix.setPolyToPoly) chuẩn hóa EXIF + cân thẳng góc nghiêng nhẹ
     * + làm phẳng ánh sáng nền giấy nhẹ nhàng (KHÔNG cắt ngưỡng nhị phân sớm để giữ 100% nét viết tay mảnh cho bước OCR).
     */
    fun warpAndEnhanceDocument(
        imageBytes: ByteArray,
        quarterTurns: Int,
        corners: List<Double>,
        enhance: Boolean
    ): ByteArray {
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
        val validPts = orderQuadPoints(rawPts).let { ord ->
            if (isConvexQuad(ord)) ord else {
                val minX = rawPts.minOf { it.first }
                val maxX = rawPts.maxOf { it.first }
                val minY = rawPts.minOf { it.second }
                val maxY = rawPts.maxOf { it.second }
                listOf(Pair(minX, minY), Pair(maxX, minY), Pair(maxX, maxY), Pair(minX, maxY))
            }
        }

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
        if (outW > maxSide || outH > maxSide) {
            val s = min(maxSide.toFloat() / outW, maxSide.toFloat() / outH)
            outW = max(64, (outW * s).toInt())
            outH = max(64, (outH * s).toInt())
        }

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

        if (enhance) {
            // Làm phẳng bóng đổ & sáng nền giấy KHÔNG phá hủy nét viết tay mảnh (giữ sắc độ xám mượt cho OCR)
            val px = IntArray(fw * fh)
            warped.getPixels(px, 0, fw, 0, 0, fw, fh)
            val n = fw * fh
            val lum = FloatArray(n)
            for (i in 0 until n) {
                val p = px[i]
                lum[i] = 0.299f * ((p shr 16) and 0xFF) + 0.587f * ((p shr 8) and 0xFF) + 0.114f * (p and 0xFF)
            }
            // Ước lượng nền sáng cục bộ bằng sliding-window max bán kính lớn (không bị ảnh hưởng bởi chữ)
            val bgK = (min(fw, fh) / 14).coerceIn(25, 111) or 1
            val bgTmp = FloatArray(n)
            val bg = FloatArray(n)
            val lineIn = FloatArray(max(fw, fh))
            val lineOut = FloatArray(max(fw, fh))
            for (y in 0 until fh) {
                val off = y * fw
                for (x in 0 until fw) lineIn[x] = lum[off + x]
                morph1D(lineIn, fw, bgK, true, lineOut)
                for (x in 0 until fw) bgTmp[off + x] = lineOut[x]
            }
            for (x in 0 until fw) {
                for (y in 0 until fh) lineIn[y] = bgTmp[y * fw + x]
                morph1D(lineIn, fh, bgK, true, lineOut)
                for (y in 0 until fh) bg[y * fw + x] = lineOut[y]
            }
            for (i in 0 until n) {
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
                if (isPaleGridOrTint) {
                    px[i] = Color.WHITE
                } else {
                    val stretched = ((ratio - 0.10f) / 0.785f * 255f).coerceIn(0f, 255f)
                    val gain = stretched / max(1f, lum[i])
                    val nr = (r * gain).toInt().coerceIn(0, 255)
                    val ng = (g * gain).toInt().coerceIn(0, 255)
                    val nb = (b * gain).toInt().coerceIn(0, 255)
                    px[i] = Color.rgb(nr, ng, nb)
                }
            }
            warped.setPixels(px, 0, fw, 0, 0, fw, fh)
        }

        val upright = autoOrientHorizontal(warped)
        if (upright !== warped) warped.recycle()
        val baos = ByteArrayOutputStream()
        upright.compress(Bitmap.CompressFormat.PNG, 95, baos)
        upright.recycle()
        return baos.toByteArray()
    }

    /**
     * Tự động phát hiện trang chữ bị chụp ngang (dòng chữ chạy dọc) dựa trên phương sai hình chiếu ngang/dọc
     * và tự xoay ngược 90° về nằm ngang trước khi nhận diện OCR.
     */
    private fun autoOrientHorizontal(src: Bitmap): Bitmap {
        val maxDim = 320
        val scale = min(1f, maxDim.toFloat() / max(src.width, src.height).toFloat())
        val sw = max(32, (src.width * scale).toInt())
        val sh = max(32, (src.height * scale).toInt())
        val small = if (sw < src.width || sh < src.height) {
            Bitmap.createScaledBitmap(src, sw, sh, true)
        } else src
        val px = IntArray(sw * sh)
        small.getPixels(px, 0, sw, 0, 0, sw, sh)
        if (small !== src) small.recycle()

        val hProj = FloatArray(sh)
        val vProj = FloatArray(sw)
        var totalInk = 0
        for (y in 0 until sh) {
            val off = y * sw
            for (x in 0 until sw) {
                val c = px[off + x]
                val lum = (((c shr 16) and 0xFF) * 77 + ((c shr 8) and 0xFF) * 150 + (c and 0xFF) * 29) shr 8
                if (lum < 175) {
                    hProj[y] += 1f
                    vProj[x] += 1f
                    totalInk++
                }
            }
        }
        if (totalInk < 80) return src

        fun profileScore(arr: FloatArray): Float {
            var sum = 0f
            for (v in arr) sum += v
            val mean = sum / max(1, arr.size)
            if (mean <= 0.1f) return 0f
            var varSum = 0f
            for (v in arr) {
                val d = v - mean
                varSum += d * d
            }
            return (varSum / arr.size) / (mean * mean)
        }

        val hScore = profileScore(hProj)
        val vScore = profileScore(vProj)
        // Khi ảnh xoay 90° (dòng chữ chạy dọc), phương sai hình chiếu dọc vượt trội rõ rệt so với ngang
        return if (vScore > hScore * 1.32f) {
            rotateBitmap(src, 3)
        } else {
            src
        }
    }

    fun rotateImageBytes(imageBytes: ByteArray, quarterTurns: Int): ByteArray {
        val raw = BitmapFactory.decodeByteArray(imageBytes, 0, imageBytes.size) ?: return imageBytes
        val rot = rotateBitmap(raw, quarterTurns)
        if (rot !== raw) raw.recycle()
        val baos = ByteArrayOutputStream()
        rot.compress(Bitmap.CompressFormat.PNG, 95, baos)
        rot.recycle()
        return baos.toByteArray()
    }

    private data class MlWord(val text: String, val box: Rect, var used: Boolean = false)

    private fun hasVietnameseDiacritic(s: String): Boolean {
        for (ch in s) {
            val c = ch.code
            if (c in 0x00C0..0x024F || c in 0x1E00..0x1EFF) return true
        }
        return false
    }

    private fun isValidVietLatinToken(s: String): Boolean {
        val t = s.trim()
        if (t.isEmpty()) return false
        var letters = 0
        var vowels = 0
        var digits = 0
        for (ch in t) {
            val lc = ch.lowercaseChar()
            if (ch.isLetter()) {
                letters++
                if (lc in "aeiouyăâêôơưàáảãạằắẳẵặầấẩẫậèéẻẽẹềếểễệìíỉĩịòóỏõọồốổỗộờớởỡợùúủũụừứửữựỳýỷỹỵ") {
                    vowels++
                }
            } else if (ch.isDigit()) {
                digits++
            }
        }
        if (letters == 0) return digits > 0
        if (hasVietnameseDiacritic(t)) return true
        // Từ Latin/Việt không dấu hợp lệ cần có nguyên âm (loại chuỗi vô nghĩa như "XOU", "UOH", "VNH" từ ML Kit đọc nhầm chữ Thái)
        if (letters == 1) return t.lowercase() in setOf("a", "o", "i", "u", "e", "y")
        return vowels > 0 && letters >= (t.length * 0.6f).toInt()
    }

    private fun runMlKitVietnamese(bmp: Bitmap): List<MlWord> {
        val out = ArrayList<MlWord>()
        try {
            val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            val visionText = Tasks.await(recognizer.process(InputImage.fromBitmap(bmp, 0)), 8, TimeUnit.SECONDS)
            for (block in visionText.textBlocks) {
                for (line in block.lines) {
                    for (el in line.elements) {
                        val box = el.boundingBox ?: continue
                        val txt = el.text.trim()
                        if (txt.isNotEmpty()) {
                            out.add(MlWord(txt, box))
                        }
                    }
                }
            }
            try { recognizer.close() } catch (_: Exception) {}
        } catch (_: Exception) {}
        return out
    }

    /**
     * Tự động cân thẳng góc nghiêng nhẹ (±1.5° đến ±6°) cho ảnh chụp vở/tài liệu bị nghiêng tay
     * bằng phương sai hình chiếu ngang (Horizontal Projection Variance) trên ảnh thu nhỏ (<20ms).
     * Chỉ xoay khi cải thiện phương sai >= 12% để tuyệt đối không làm lệch ảnh thẳng.
     */
    private fun autoDeskewBitmap(src: Bitmap): Bitmap {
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
        for (y in 0 until ph) {
            var rowSum = 0.0
            val off = y * pw
            val iyOff = (y + 1) * (pw + 1)
            val iyPrev = y * (pw + 1)
            for (x in 0 until pw) {
                val p = px[off + x]
                val v = 0.299f * ((p shr 16) and 0xFF) + 0.587f * ((p shr 8) and 0xFF) + 0.114f * (p and 0xFF)
                lum[off + x] = v
                rowSum += v.toDouble()
                integ[iyOff + x + 1] = integ[iyPrev + x + 1] + rowSum
            }
        }
        val rad = max(8, min(pw, ph) / 18)
        val diff = FloatArray(pw * ph)
        val diffHist = IntArray(256)
        for (y in 0 until ph) {
            val y1 = max(0, y - rad)
            val y2 = min(ph - 1, y + rad)
            val off = y * pw
            for (x in 0 until pw) {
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
            }
        }
        var acc = 0
        val tgt92 = ((pw * ph) * 0.92).toInt()
        var p92 = 30f
        for (v in 0..255) {
            acc += diffHist[v]
            if (acc >= tgt92) {
                p92 = v.toFloat()
                break
            }
        }
        val thr = max(14f, p92 * 0.45f)
        val inkX = IntArray(pw * ph)
        val inkY = IntArray(pw * ph)
        var inkCount = 0
        for (y in 2 until ph - 2) {
            val off = y * pw
            for (x in 2 until pw - 2) {
                if (diff[off + x] > thr) {
                    inkX[inkCount] = x
                    inkY[inkCount] = y
                    inkCount++
                }
            }
        }
        if (inkCount < 60) return src

        val cx = pw * 0.5
        val cy = ph * 0.5
        val padHist = max(40, pw / 3)
        val hist = IntArray(ph + padHist * 2)

        fun scoreAngle(deg: Float): Double {
            val radA = Math.toRadians(deg.toDouble())
            val sinA = kotlin.math.sin(radA)
            val cosA = kotlin.math.cos(radA)
            hist.fill(0)
            for (i in 0 until inkCount) {
                val dx = inkX[i] - cx
                val dy = inkY[i] - cy
                val ny = (dx * sinA + dy * cosA + cy).toInt() + padHist
                if (ny in hist.indices) hist[ny]++
            }
            var sumSq = 0.0
            for (v in hist) {
                if (v > 0) sumSq += v.toDouble() * v.toDouble()
            }
            return sumSq
        }

        val baseScore = scoreAngle(0f)
        var bestAngle = 0f
        var bestScore = baseScore
        var a = -18f
        while (a <= 18.01f) {
            val s = scoreAngle(a)
            if (s > bestScore) {
                bestScore = s
                bestAngle = a
            }
            a += 1.5f
        }
        var fa = bestAngle - 1.5f
        val faEnd = bestAngle + 1.51f
        while (fa <= faEnd) {
            val s = scoreAngle(fa)
            if (s > bestScore) {
                bestScore = s
                bestAngle = fa
            }
            fa += 0.25f
        }
        if (kotlin.math.abs(bestAngle) < 0.4f || bestScore < baseScore * 1.04) {
            return src
        }

        val out = Bitmap.createBitmap(src.width, src.height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        canvas.drawColor(Color.WHITE)
        val matrix = Matrix()
        matrix.postRotate(bestAngle, src.width * 0.5f, src.height * 0.5f)
        canvas.drawBitmap(src, matrix, Paint(Paint.FILTER_BITMAP_FLAG))
        src.recycle()
        return out
    }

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

    fun resetOnnxSession() {
        try { ortSession?.close() } catch (_: Exception) {}
        ortSession = null
        onnxVocab = null
        onnxSource = "none"
    }

    private fun ensureDictSets(assets: AssetManager) {
        if (dictSylsExact != null) return
        val qdExact = HashSet<String>()
        val qdNoTone = HashSet<String>()
        val exact = HashSet<String>()
        val noTone = HashSet<String>()
        val bigrams = HashSet<String>()
        try {
            val raw = assets.open("flutter_assets/assets/data/thai_sonla_dictionary.json").bufferedReader().use { it.readText() }
            val trimmed = raw.trim()
            val arr = if (trimmed.startsWith("{")) JSONObject(trimmed).getJSONArray("entries") else JSONArray(trimmed)
            val vowelRegex = Regex("[aăâeêioôơuưyàáảãạằắẳẵặầấẩẫậèéẻẽẹềếểễệìíỉĩịòóỏõọồốổỗộờớởỡợùúủũụừứửữựỳýỷỹỵ]", RegexOption.IGNORE_CASE)
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                val t = obj.optString("t", "").trim()
                if (t.isEmpty()) continue
                val isQd = obj.optString("s", "") == "chữ Thái Sơn La" || obj.optString("d", "") == "SL"
                val r = obj.optString("r", "").trim()
                val rToks = if (r.isNotEmpty()) r.split(Regex("\\s+")) else emptyList()
                val tToks = t.split(Regex("\\s+"))
                for (idx in tToks.indices) {
                    val tok = tToks[idx]
                    if (tok.isEmpty()) continue
                    // Tuyệt đối không nạp phụ âm/ký tự đơn 1 chữ cái vào từ điển chấm điểm CTC
                    // (tránh lỗi beam search chèn dấu cách cắt vụn âm tiết như "ꪚꪱ ꪙ" thay vì "ꪚꪱꪙ")
                    if (tok.length == 1 && tok != "ꫛ" && tok != "ꫜ") continue
                    if (!isQd && idx < rToks.size && !vowelRegex.containsMatchIn(rToks[idx])) continue
                    val stripped = tok.replace("꪿", "").replace("꫁", "")
                    if (isQd) {
                        qdExact.add(tok)
                        qdNoTone.add(stripped)
                    }
                    exact.add(tok)
                    noTone.add(stripped)
                    if (idx > 0 && tToks[idx - 1].length >= 2) {
                        bigrams.add("${tToks[idx - 1]} $tok")
                    }
                }
            }
        } catch (_: Exception) {}
        dictQdExact = qdExact
        dictQdNoTone = qdNoTone
        dictSylsExact = exact
        dictSylsNoTone = noTone
        dictQdByLen = qdExact.filter { isValidQd1428Syllable(it) }.groupBy { it.length }
        dictAllByLen = exact.filter { isValidQd1428Syllable(it) }.groupBy { it.length }
        dictBigrams = bigrams
    }

    private fun ensureOnnxLoaded(assets: AssetManager, filesDir: File?): Boolean {
        if (ortSession != null && onnxVocab != null) return true
        return try {
            var modelBytes: ByteArray? = null
            var vocabJson: String? = null
            var srcLabel = "none"
            if (filesDir != null) {
                val mDir = File(filesDir, "ocr_models")
                val mf = File(mDir, "tai_ocr_ctc.onnx")
                val vf = File(mDir, "tai_ocr_vocab.json")
                if (mf.exists() && vf.exists()) {
                    modelBytes = mf.readBytes()
                    vocabJson = vf.readText(Charsets.UTF_8)
                    srcLabel = "imported"
                }
            }
            if (modelBytes == null) {
                try {
                    modelBytes = assets.open("flutter_assets/assets/ocr/tai_ocr_ctc.onnx").use { it.readBytes() }
                    vocabJson = assets.open("flutter_assets/assets/ocr/tai_ocr_vocab.json").bufferedReader().use { it.readText() }
                    srcLabel = "bundled"
                } catch (_: Exception) {}
            }
            if (modelBytes == null || vocabJson == null) return false
            val vArr = JSONObject(vocabJson).getJSONArray("vocab")
            val vList = ArrayList<String>(vArr.length())
            for (i in 0 until vArr.length()) vList.add(vArr.getString(i))
            val env = ortEnv ?: OrtEnvironment.getEnvironment().also { ortEnv = it }
            ortSession = env.createSession(modelBytes, OrtSession.SessionOptions())
            onnxVocab = vList
            onnxSource = srcLabel
            ensureDictSets(assets)
            true
        } catch (_: Exception) {
            resetOnnxSession()
            false
        }
    }

    fun getOnnxSource(assets: AssetManager, filesDir: File?): String {
        ensureOnnxLoaded(assets, filesDir)
        return onnxSource
    }

    private fun logSumExp(a: Float, b: Float): Float {
        if (a == Float.NEGATIVE_INFINITY) return b
        if (b == Float.NEGATIVE_INFINITY) return a
        val m = max(a, b)
        return m + ln(1f + exp(-abs(a - b)))
    }

    private fun scoreTaiWord(tok: String): Float {
        if (tok.isEmpty()) return 0f
        val qdExact = dictQdExact
        val qdNoTone = dictQdNoTone
        val exact = dictSylsExact ?: return 0f
        val noTone = dictSylsNoTone ?: return 0f
        val firstCp = tok.codePointAt(0)
        if (firstCp == 0xAAB1 || firstCp == 0xAABA || firstCp == 0xAABD ||
            firstCp == 0xAAB0 || firstCp == 0xAAB2 || firstCp == 0xAAB3 ||
            firstCp == 0xAAB4 || firstCp == 0xAAB7 || firstCp == 0xAAB8 ||
            firstCp == 0xAABE || firstCp == 0xAABF || firstCp == 0xAAC1) {
            return -2.5f
        }
        if (tok.length == 1) {
            return if (tok == "ꫛ" || tok == "ꫜ") 0.25f else -1.4f
        }
        val stripped = tok.replace("꪿", "").replace("꫁", "")
        // Luôn kèm phạt ranh giới khoảng trắng (-0.70f) để không bao giờ thưởng cho việc tách vụn 1 âm tiết thành 2 mảnh
        return when {
            qdExact?.contains(tok) == true -> 0.25f
            exact.contains(tok) -> 0.10f
            qdNoTone?.contains(stripped) == true -> -0.05f
            noTone.contains(stripped) -> -0.20f
            else -> -0.70f
        }
    }

    private fun isTaiToneChar(s: String): Boolean {
        return s == "꪿" || s == "꫁"
    }

    private fun isTaiCombiningChar(s: String): Boolean {
        if (s.isEmpty()) return false
        val cp = s.codePointAt(0)
        return cp == 0xAAB0 || cp == 0xAAB2 || cp == 0xAAB3 ||
            cp == 0xAAB4 || cp == 0xAAB7 || cp == 0xAAB8 ||
            cp == 0xAABE || cp == 0xAABF || cp == 0xAAC1
    }

    private fun isCombiningAnchor(s: String): Boolean {
        if (s.isEmpty()) return false
        val cp = s.codePointAt(0)
        return cp in 0xAA80..0xAAAF || cp == 0xAAB1 || cp == 0xAAB5 ||
            cp == 0xAAB6 || cp == 0xAAB9 || cp == 0xAABA || cp == 0xAABB ||
            cp == 0xAABC || cp == 0xAABD || cp == 0xAAC0 || cp == 0xAAC2 ||
            isTaiCombiningChar(s)
    }

    private fun stripOrphanCombiningMarks(raw: String): String {
        if (raw.isEmpty()) return raw
        val sb = StringBuilder(raw.length)
        var prevCanAttach = false
        var i = 0
        while (i < raw.length) {
            val cp = raw.codePointAt(i)
            val step = Character.charCount(cp)
            val chStr = raw.substring(i, i + step)
            val isComb = isTaiCombiningChar(chStr)
            if (isComb && !prevCanAttach) {
                i += step
                continue
            }
            sb.append(chStr)
            prevCanAttach = isCombiningAnchor(chStr)
            i += step
        }
        return sb.toString()
    }

    private fun repairSplitTaiSyllables(line: String): String {
        val toks = line.split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (toks.size < 2) return line
        val qdExact = dictQdExact ?: emptySet()
        val qdNoTone = dictQdNoTone ?: emptySet()
        val exact = dictSylsExact ?: emptySet()
        val out = ArrayList<String>(toks.size)
        var i = 0
        while (i < toks.size) {
            var merged = false
            for (k in 3 downTo 2) {
                if (i + k <= toks.size) {
                    val slice = toks.subList(i, i + k)
                    val hasFrag = slice.any { (it.length == 1 && it != "ꫛ" && it != "ꫜ") || !exact.contains(it) }
                    if (hasFrag) {
                        val cand = slice.joinToString("")
                        val candNt = cand.replace("꪿", "").replace("꫁", "")
                        if (qdExact.contains(cand) || exact.contains(cand) || qdNoTone.contains(candNt)) {
                            out.add(cand)
                            i += k
                            merged = true
                            break
                        }
                    }
                }
            }
            if (!merged) {
                out.add(toks[i])
                i++
            }
        }
        return out.joinToString(" ")
    }

    private val taiPreVowels = setOf('ꪵ', 'ꪶ', 'ꪹ', 'ꪻ', 'ꪼ')
    private val taiLegalFinals = setOf('ꪀ', 'ꪉ', 'ꪒ', 'ꪙ', 'ꪚ', 'ꪣ', 'ꪥ', 'ꪫ')
    private val taiToneChars = setOf('꪿', '꫁')
    private val taiPostVowels = setOf('ꪰ', 'ꪱ', 'ꪲ', 'ꪳ', 'ꪴ', 'ꪷ', 'ꪸ', 'ꪺ', 'ꪽ', 'ꪾ')

    private val strokeConfusionPairs: HashSet<Int> by lazy {
        val pairs = arrayOf(
            'ꪀ' to 'ꪁ', 'ꪂ' to 'ꪃ', 'ꪉ' to 'ꪊ', 'ꪊ' to 'ꪋ',
            'ꪎ' to 'ꪏ', 'ꪒ' to 'ꪓ', 'ꪔ' to 'ꪕ', 'ꪖ' to 'ꪗ',
            'ꪘ' to 'ꪙ', 'ꪚ' to 'ꪛ', 'ꪜ' to 'ꪝ', 'ꪠ' to 'ꪡ',
            'ꪢ' to 'ꪣ', 'ꪤ' to 'ꪥ', 'ꪨ' to 'ꪩ', 'ꪬ' to 'ꪭ',
            'ꪮ' to 'ꪯ', 'ꪚ' to 'ꪜ', 'ꪒ' to 'ꪔ', 'ꪉ' to 'ꪫ',
            'ꪹ' to 'ꪵ', 'ꪻ' to 'ꪼ', 'ꪱ' to 'ꪽ', 'ꪲ' to 'ꪳ',
            '꪿' to '꫁', 'ꪷ' to 'ꪸ', 'ꪰ' to 'ꪷ', 'ꪁ' to 'ꪏ',
            'ꪂ' to 'ꪁ', 'ꪊ' to 'ꪙ', 'ꪨ' to 'ꪥ', 'ꪖ' to 'ꪕ',
            'ꪠ' to 'ꪜ', 'ꪐ' to 'ꪑ', 'ꪤ' to 'ꪨ'
        )
        val set = HashSet<Int>(pairs.size * 2)
        for ((a, b) in pairs) {
            set.add((a.code shl 16) or b.code)
            set.add((b.code shl 16) or a.code)
        }
        set
    }

    /// Kiểm định cấu trúc âm tiết:
    /// [Nguyên âm trước?] + Phụ âm đầu + [Đệm ꪫ?] + [Nguyên âm trên/dưới/sau + tối đa 1 dấu thanh] + [1 trong 8 âm cuối hợp lệ?]
    private fun isValidQd1428Syllable(tok: String): Boolean {
        if (tok.isEmpty()) return false
        if (tok == "ꫛ" || tok == "ꫜ" || tok == "ꫝ") return true
        val core = tok.trimEnd('.', ',', ';', ':', '!', '?')
        if (core.isEmpty()) return false
        var i = 0
        val n = core.length
        if (i < n && core[i] in taiPreVowels) i++
        if (i >= n || core[i].code !in 0xAA80..0xAAAF) return false
        i++
        if (i < n && core[i] == 'ꪫ' && i + 1 < n && core[i + 1] in taiPostVowels) i++
        var toneCnt = 0
        var seenVowelsMask = 0
        var hasNasalVowel = false
        while (i < n && (core[i] in taiPostVowels || core[i] in taiToneChars)) {
            val ch = core[i]
            if (ch in taiToneChars) {
                toneCnt++
                if (toneCnt > 1) return false
            } else {
                val bit = 1 shl (ch.code - 0xAAB0)
                if ((seenVowelsMask and bit) != 0) return false
                seenVowelsMask = seenVowelsMask or bit
                if (ch == 'ꪽ' || ch == 'ꪾ') hasNasalVowel = true
            }
            i++
        }
        if (i < n) {
            if (core[i] in taiLegalFinals && !hasNasalVowel) {
                i++
                while (i < n && core[i] in taiToneChars) {
                    toneCnt++
                    if (toneCnt > 1) return false
                    i++
                }
            } else {
                return false
            }
        }
        return i == n
    }

    private fun strokeWeightedDist(a: String, b: String, limit: Float): Float {
        val la = a.length
        val lb = b.length
        if (abs(la - lb) > 1) return 9.9f
        var prev = FloatArray(lb + 1) { it * 0.65f }
        var cur = FloatArray(lb + 1)
        for (i in 1..la) {
            val ca = a[i - 1]
            cur[0] = i * 0.65f
            var rowMin = cur[0]
            val insDelA = if (ca in taiToneChars) 0.45f else 0.70f
            for (j in 1..lb) {
                val cb = b[j - 1]
                val sub = when {
                    ca == cb -> 0f
                    strokeConfusionPairs.contains((ca.code shl 16) or cb.code) -> 0.35f
                    else -> 1.0f
                }
                val insDelB = if (cb in taiToneChars) 0.45f else 0.70f
                val v = min(prev[j - 1] + sub, min(prev[j] + insDelA, cur[j - 1] + insDelB))
                cur[j] = v
                if (v < rowMin) rowMin = v
            }
            if (rowMin > limit) return 9.9f
            val tmp = prev
            prev = cur
            cur = tmp
        }
        return prev[lb]
    }

    /// Tầng 4.5: Kiểm định cấu trúc âm tiết chữ Thái Sơn La + sửa nhầm nét gần giống theo từ điển Sơn La
    private fun validateAndRepairTaiLine(line: String): String {
        val toks = line.split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (toks.isEmpty()) return line
        val qdExact = dictQdExact ?: return line
        val exact = dictSylsExact ?: return line
        val qdByLen = dictQdByLen ?: return line
        val allByLen = dictAllByLen ?: return line
        val bigrams = dictBigrams ?: emptySet()
        val out = ArrayList<String>(toks.size)
        for (tok in toks) {
            var core = tok
            var punct = ""
            while (core.isNotEmpty() && core.last() in ".,;:!?") {
                punct = core.last() + punct
                core = core.dropLast(1)
            }
            if (core.isEmpty() || qdExact.contains(core)) {
                out.add(tok)
                continue
            }
            val validStruct = isValidQd1428Syllable(core)
            if (exact.contains(core) && validStruct) {
                out.add(tok)
                continue
            }
            val prevWord = if (out.isNotEmpty()) out.last().trimEnd('.', ',', ';', ':', '!', '?') else ""
            var bestW: String? = null
            var bestD = (if (validStruct) 0.75f else 1.05f) + 0.01f
            val len = core.length
            for (l in intArrayOf(len, len - 1, len + 1)) {
                val cands = qdByLen[l] ?: continue
                for (cand in cands) {
                    val rawD = strokeWeightedDist(core, cand, bestD + 0.36f)
                    if (rawD > bestD + 0.36f) continue
                    val ctxBonus = if (prevWord.isNotEmpty() && bigrams.contains("$prevWord $cand")) 0.35f else 0f
                    val d = max(0f, rawD - ctxBonus)
                    if (d < bestD) {
                        bestD = d
                        bestW = cand
                    }
                }
            }
            if (bestW == null && !validStruct) {
                for (l in intArrayOf(len, len - 1, len + 1)) {
                    val cands = allByLen[l] ?: continue
                    for (cand in cands) {
                        val rawD = strokeWeightedDist(core, cand, bestD + 0.36f)
                        if (rawD > bestD + 0.36f) continue
                        val ctxBonus = if (prevWord.isNotEmpty() && bigrams.contains("$prevWord $cand")) 0.35f else 0f
                        val d = max(0f, rawD - ctxBonus)
                        if (d < bestD) {
                            bestD = d
                            bestW = cand
                        }
                    }
                }
            }
            out.add((bestW ?: core) + punct)
        }
        return out.joinToString(" ")
    }

    private fun runOnnxLine(
        bw: ByteArray,
        imgW: Int,
        imgH: Int,
        ly0: Int,
        ly1: Int,
        minX: Int = 0,
        maxX: Int = imgW - 1
    ): Pair<String, Float> {
        val sess = ortSession ?: return Pair("", 0f)
        val env = ortEnv ?: return Pair("", 0f)
        val vocab = onnxVocab ?: return Pair("", 0f)
        val startX = minX.coerceIn(0, max(0, imgW - 1))
        val endX = maxX.coerceIn(startX, max(0, imgW - 1))
        var x0 = endX
        var x1 = startX - 1
        for (y in ly0..ly1) {
            val off = y * imgW
            for (x in startX..endX) {
                if (bw[off + x].toInt() == 1) {
                    if (x < x0) x0 = x
                    if (x > x1) x1 = x
                }
            }
        }
        if (x1 <= x0) return Pair("", 0f)
        // Cắt đúng vùng mực của dòng hiện tại + chèn lề trắng sạch (không đọc lấn sang dòng trên/dưới)
        val cropW = x1 - x0 + 1
        val cropH = ly1 - ly0 + 1
        val cropBw = ByteArray(cropW * cropH)
        for (yy in 0 until cropH) {
            val srcOff = (ly0 + yy) * imgW + x0
            val dstOff = yy * cropW
            System.arraycopy(bw, srcOff, cropBw, dstOff, cropW)
        }

        // Khử mẩu nét đuôi/dấu bị cắt ngang lấn từ dòng trên (chạm y=0 và nối tiếp lên ly0-1) hoặc dòng dưới (chạm y=cropH-1 và nối xuống ly1+1)
        if (cropH >= 14) {
            val visited = BooleanArray(cropW * cropH)
            val qx = IntArray(cropW * cropH)
            val qy = IntArray(cropW * cropH)
            val topLimit = max(3, (cropH * 0.30f).toInt())
            val botLimit = min(cropH - 4, (cropH * 0.70f).toInt())
            fun cleanBoundaryBleed(isTop: Boolean) {
                val edgeY = if (isTop) 0 else cropH - 1
                val outsideY = if (isTop) ly0 - 1 else ly1 + 1
                if (outsideY < 0 || outsideY >= imgH) return
                val outOff = outsideY * imgW
                for (sx in 0 until cropW) {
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
                    while (head < tail) {
                        val cx = qx[head]
                        val cy = qy[head]
                        head++
                        if (cy < minY) minY = cy
                        if (cy > maxY) maxY = cy
                        for (dy in -1..1) {
                            val ny = cy + dy
                            if (ny < 0 || ny >= cropH) continue
                            val nOff = ny * cropW
                            for (dx in -1..1) {
                                if (dx == 0 && dy == 0) continue
                                val nx = cx + dx
                                if (nx < 0 || nx >= cropW) continue
                                val nIdx = nOff + nx
                                if (cropBw[nIdx].toInt() == 1 && !visited[nIdx]) {
                                    visited[nIdx] = true
                                    qx[tail] = nx
                                    qy[tail] = ny
                                    tail++
                                }
                            }
                        }
                    }
                    val isBleedTip = if (isTop) (maxY <= topLimit) else (minY >= botLimit)
                    if (isBleedTip) {
                        for (k in 0 until tail) {
                            cropBw[qy[k] * cropW + qx[k]] = 0
                        }
                    }
                }
            }
            cleanBoundaryBleed(true)
            cleanBoundaryBleed(false)
        }

        // Khử nét gạch chân ngang mảnh (underline trong Word/Docs/sách) nằm sát dưới đáy dòng
        if (cropH >= 16 && cropW >= 20) {
            val ulStartY = (cropH * 0.72f).toInt().coerceAtLeast(1)
            val maxThick = max(3, (cropH * 0.09f).toInt()).coerceAtMost(6)
            val minRunLen = max(12, (cropH * 0.36f).toInt())
            val ulMask = BooleanArray(cropW * cropH)
            for (y in ulStartY until cropH) {
                var x = 0
                val rowOff = y * cropW
                while (x < cropW) {
                    if (cropBw[rowOff + x].toInt() == 1) {
                        val xStart = x
                        while (x < cropW && cropBw[rowOff + x].toInt() == 1) x++
                        val runLen = x - xStart
                        if (runLen >= minRunLen) {
                            // Kiểm tra đây là nét gạch mảnh nằm ngang (không phải thân chữ dày)
                            var thinCols = 0
                            for (rx in xStart until x) {
                                var up = 0
                                while (y - 1 - up >= 0 && up <= maxThick && cropBw[(y - 1 - up) * cropW + rx].toInt() == 1) up++
                                var dn = 0
                                while (y + 1 + dn < cropH && dn <= maxThick && cropBw[(y + 1 + dn) * cropW + rx].toInt() == 1) dn++
                                if (up + dn + 1 <= maxThick) thinCols++
                            }
                            if (thinCols * 100 >= runLen * 72) {
                                for (rx in xStart until x) {
                                    var up = 0
                                    while (y - 1 - up >= 0 && up <= maxThick && cropBw[(y - 1 - up) * cropW + rx].toInt() == 1) up++
                                    var dn = 0
                                    while (y + 1 + dn < cropH && dn <= maxThick && cropBw[(y + 1 + dn) * cropW + rx].toInt() == 1) dn++
                                    if (up + dn + 1 <= maxThick) {
                                        for (ry in (y - up)..(y + dn)) {
                                            ulMask[ry * cropW + rx] = true
                                        }
                                    }
                                }
                            }
                        }
                    } else {
                        x++
                    }
                }
            }
            for (idx in ulMask.indices) {
                if (ulMask[idx]) cropBw[idx] = 0
            }
        }

        // Co chặt lại biên dọc & ngang sau khi khử gạch chân + bỏ chấm nhiễu lẻ trôi xa trên/dưới dòng
        var tightY0 = 0
        var tightY1 = cropH - 1
        val rowCounts = IntArray(cropH)
        for (yy in 0 until cropH) {
            var c = 0
            val off = yy * cropW
            for (xx in 0 until cropW) {
                if (cropBw[off + xx].toInt() == 1) c++
            }
            rowCounts[yy] = c
        }
        while (tightY0 < tightY1 && rowCounts[tightY0] == 0) tightY0++
        while (tightY1 > tightY0 && rowCounts[tightY1] == 0) tightY1--
        // Nếu ở mép trên cùng có 1 cụm chấm nhiễu siêu nhỏ tách rời thân chữ bằng khe trắng rộng, bỏ qua để không làm bẹp chữ
        val curSpanH = tightY1 - tightY0 + 1
        if (curSpanH >= 24) {
            val minGap = max(5, (curSpanH * 0.14f).toInt())
            var scanY = tightY0
            var topDotPx = 0
            var topDotRows = 0
            while (scanY < tightY0 + curSpanH / 3 && rowCounts[scanY] > 0) {
                topDotPx += rowCounts[scanY]
                topDotRows++
                scanY++
            }
            var gapRows = 0
            while (scanY < tightY1 && rowCounts[scanY] == 0) {
                gapRows++
                scanY++
            }
            if (gapRows >= minGap && topDotRows <= 6 && topDotPx <= max(28, cropW / 18)) {
                tightY0 = scanY
            }
        }
        val finalH = (tightY1 - tightY0 + 1).coerceAtLeast(1)
        val padX = 6
        val padY = 5
        val cw = cropW + padX * 2
        val ch = finalH + padY * 2
        val paddedBw = ByteArray(cw * ch)
        for (yy in 0 until finalH) {
            System.arraycopy(cropBw, (tightY0 + yy) * cropW, paddedBw, (yy + padY) * cw + padX, cropW)
        }

        val inputName = sess.inputNames.firstOrNull() ?: "input"
        val inShape = (sess.inputInfo[inputName]?.info as? ai.onnxruntime.TensorInfo)?.shape
        val inChannels = if (inShape != null && inShape.size >= 4 && inShape[1] == 3L) 3 else 1
        val targetH = if (inShape != null && inShape.size >= 4 && inShape[2] > 0L) {
            inShape[2].toInt().coerceIn(32, 256)
        } else 64
        val fixedW = if (inShape != null && inShape.size >= 4 && inShape[3] > 0L) inShape[3].toInt() else -1
        val maxW = if (fixedW > 0) fixedW else 1600
        val rawW = max(16, (cw * (targetH.toFloat() / ch)).toInt()).coerceAtMost(maxW)
        val targetW = if (fixedW > 0) fixedW else ((rawW + 3) / 4) * 4
        val planeSize = targetH * targetW
        val plane = FloatArray(planeSize)
        val scaleY = ch.toFloat() / targetH.toFloat()
        val scaleX = cw.toFloat() / rawW.toFloat()
        var pi = 0
        for (y in 0 until targetH) {
            val fy = (y + 0.5f) * scaleY - 0.5f
            val y0i = fy.toInt().coerceIn(0, ch - 1)
            val y1i = (y0i + 1).coerceIn(0, ch - 1)
            val wy = (fy - y0i).coerceIn(0f, 1f)
            val off0 = y0i * cw
            val off1 = y1i * cw
            for (x in 0 until targetW) {
                if (x >= rawW) {
                    plane[pi++] = 0.95f
                } else {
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
                }
            }
        }
        val buf = FloatBuffer.allocate(inChannels * planeSize)
        for (chIdx in 0 until inChannels) {
            buf.put(plane)
        }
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

        for (t in 0 until tSteps) {
            val row = if (batchFirst) logits3d[0][t] else logits3d[t][0]
            var maxV = Float.NEGATIVE_INFINITY
            for (v in row) if (v > maxV) maxV = v
            var sumE = 0f
            val logP = FloatArray(numC)
            for (c in 0 until min(numC, row.size)) sumE += exp(row[c] - maxV)
            val logZ = maxV + ln(max(1e-9f, sumE))
            for (c in 0 until min(numC, row.size)) logP[c] = row[c] - logZ

            val topIdx = (1 until min(numC, row.size)).sortedByDescending { logP[it] }.take(6)
            val next = HashMap<String, Pair<Float, Float>>()
            for ((prefix, scores) in beams) {
                val pb = scores.first
                val pnb = scores.second
                val pTotal = logSumExp(pb, pnb)
                val curBlank = next[prefix] ?: Pair(Float.NEGATIVE_INFINITY, Float.NEGATIVE_INFINITY)
                next[prefix] = Pair(logSumExp(curBlank.first, pTotal + logP[0]), curBlank.second)

                for (c in topIdx) {
                    val chStr = vocab[c]
                    if (isTaiToneChar(chStr) && prefix.isNotEmpty() && isTaiToneChar(prefix.takeLast(1))) {
                        continue
                    }
                    if (isTaiCombiningChar(chStr)) {
                        if (prefix.isEmpty() || !isCombiningAnchor(prefix.takeLast(1))) {
                            continue
                        }
                    }
                    if (prefix.isNotEmpty() && chStr.length == 1) {
                        val ch0 = chStr[0]
                        val prev0 = prefix.last()
                        // Quy tắc chính tả chữ Thái Sơn La trong Beam Search:
                        // 1) Cấm 2 nguyên âm đứng trước liên tiếp (ꪵ, ꪶ, ꪹ, ꪻ, ꪼ)
                        if (ch0 in taiPreVowels && prev0 in taiPreVowels) continue
                        // 2) Sau nguyên âm đứng trước bắt buộc là phụ âm đầu, cấm nguyên âm sau / dấu thanh
                        if (prev0 in taiPreVowels && (ch0 in taiPostVowels || ch0 in taiToneChars)) continue
                        // 3) Cấm lặp 2 nguyên âm giống hệt nhau liền kề (ꪱꪱ, ꪲꪲ, ꪴꪴ...)
                        if (ch0 == prev0 && (ch0 in taiPostVowels || ch0 in taiPreVowels)) continue
                    }
                    val pChar = logP[c]
                    val endsWithSame = prefix.isNotEmpty() && prefix.endsWith(chStr)
                    if (endsWithSame) {
                        val cStay = next[prefix] ?: Pair(Float.NEGATIVE_INFINITY, Float.NEGATIVE_INFINITY)
                        next[prefix] = Pair(cStay.first, logSumExp(cStay.second, pnb + pChar))
                    }
                    val np = prefix + chStr
                    var wordBonus = 0f
                    if (chStr == " " && prefix.isNotEmpty() && !prefix.endsWith(" ")) {
                        val lastTok = prefix.substringAfterLast(' ')
                        wordBonus = scoreTaiWord(lastTok)
                    }
                    val baseScore = (if (endsWithSame) pb + pChar else pTotal + pChar) + wordBonus
                    val cNew = next[np] ?: Pair(Float.NEGATIVE_INFINITY, Float.NEGATIVE_INFINITY)
                    next[np] = Pair(cNew.first, logSumExp(cNew.second, baseScore))
                }
            }
            beams = HashMap(
                next.entries.sortedByDescending { logSumExp(it.value.first, it.value.second) }
                    .take(beamWidth)
                    .associate { it.key to it.value }
            )
        }
        val best = beams.entries.maxByOrNull {
            val lastTok = it.key.substringAfterLast(' ')
            logSumExp(it.value.first, it.value.second) + scoreTaiWord(lastTok)
        }
        val rawText = best?.key?.trim()?.replace(Regex("\\s+"), " ") ?: ""
        val cleanedText = stripOrphanCombiningMarks(rawText).trim().replace(Regex("\\s+"), " ")
        val text = validateAndRepairTaiLine(repairSplitTaiSyllables(cleanedText))
        return Pair(text, if (text.isNotEmpty()) 0.92f else 0f)
    }

    fun recognize(assets: AssetManager, imageBytes: ByteArray, filesDir: File? = null, autoOrient: Boolean = true): Map<String, Any> {
        val templates = loadTemplates(assets)
        val hwNn = loadHwNn(assets)
        val rawBmp = decodeExifAwareBitmap(imageBytes)
            ?: throw IllegalArgumentException("Không giải mã được dữ liệu ảnh")

        val maxDim = 2400
        val scaledBmp = if (rawBmp.width > maxDim || rawBmp.height > maxDim) {
            val sc = min(maxDim.toFloat() / rawBmp.width, maxDim.toFloat() / rawBmp.height)
            val nw = max(1, (rawBmp.width * sc).toInt())
            val nh = max(1, (rawBmp.height * sc).toInt())
            Bitmap.createScaledBitmap(rawBmp, nw, nh, true).also {
                if (it != rawBmp) rawBmp.recycle()
            }
        } else {
            rawBmp
        }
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
        for (y in 1 until h - 1) {
            val off = y * w
            val up = (y - 1) * w
            val dn = (y + 1) * w
            for (x in 1 until w - 1) {
                if (bw[off + x].toInt() == 0) {
                    val nb = bw[up + x - 1].toInt() + bw[up + x].toInt() + bw[up + x + 1].toInt() +
                        bw[off + x - 1].toInt() + bw[off + x + 1].toInt() +
                        bw[dn + x - 1].toInt() + bw[dn + x].toInt() + bw[dn + x + 1].toInt()
                    if (nb >= 6) bridged[off + x] = 1
                }
            }
        }
        System.arraycopy(bridged, 0, bw, 0, bw.size)

        // 3. Ước lượng chiều cao ký tự thực (p75 thành phần liên thông) và phát hiện bố cục bảng / 2 cột
        val charHeights = ArrayList<Int>()
        run {
            val vis = ByteArray(w * h)
            val q = IntArray(w * h)
            val maxCharH = max(24, (h * 0.25f).toInt())
            for (idx in 0 until w * h) {
                if (bw[idx].toInt() != 1 || vis[idx].toInt() != 0) continue
                var qh = 0
                var qt = 0
                q[qt++] = idx
                vis[idx] = 1
                var minY = idx / w
                var maxY = minY
                while (qh < qt) {
                    val cur = q[qh++]
                    val cx = cur % w
                    val cy = cur / w
                    if (cy < minY) minY = cy
                    if (cy > maxY) maxY = cy
                    val y0n = max(0, cy - 1)
                    val y1n = min(h - 1, cy + 1)
                    val x0n = max(0, cx - 1)
                    val x1n = min(w - 1, cx + 1)
                    for (ny in y0n..y1n) {
                        val nOff = ny * w
                        for (nx in x0n..x1n) {
                            val ni = nOff + nx
                            if (bw[ni].toInt() == 1 && vis[ni].toInt() == 0) {
                                vis[ni] = 1
                                q[qt++] = ni
                            }
                        }
                    }
                }
                val ch = maxY - minY + 1
                if (qt >= 12 && ch in 8..maxCharH) charHeights.add(ch)
            }
        }
        charHeights.sort()
        val estCharH = if (charHeights.size >= 5) charHeights[(charHeights.size * 3) / 4].toFloat() else 34f

        // 3a. Xác định các cột (colRanges) từ đường kẻ dọc bảng hoặc rãnh trắng bảng song ngữ 2 cột
        val minColW = max(22, (w * 0.045f).toInt())
        val validVDivs = ArrayList<Int>()
        for (xDiv in cleaned.vDividers) {
            var leftInk = 0
            var rightInk = 0
            val l0 = max(0, xDiv - (w / 3))
            val l1 = max(0, xDiv - 5)
            val r0 = min(w - 1, xDiv + 5)
            val r1 = min(w - 1, xDiv + (w / 3))
            for (y in 0 until h step 2) {
                val off = y * w
                for (x in l0..l1) if (bw[off + x].toInt() == 1) leftInk++
                for (x in r0..r1) if (bw[off + x].toInt() == 1) rightInk++
            }
            if (leftInk >= 20 && rightInk >= 20) {
                validVDivs.add(xDiv)
            }
        }
        val colRanges = ArrayList<Pair<Int, Int>>()
        if (validVDivs.isNotEmpty()) {
            var curX = 0
            for (xd in validVDivs) {
                val cEnd = max(curX, xd - 4)
                if (cEnd - curX + 1 >= minColW) colRanges.add(Pair(curX, cEnd))
                curX = min(w - 1, xd + 4)
            }
            if (w - 1 - curX + 1 >= minColW) colRanges.add(Pair(curX, w - 1))
        }
        // Dự phòng: bảng song ngữ 2 cột KHÔNG có đường kẻ dọc nhưng có rãnh trắng tách cột Việt bên phải
        if (colRanges.size <= 1 && mlWords.size >= 4) {
            val vietAnchorWords = mlWords.filter { mw ->
                hasVietnameseDiacritic(mw.text) && isValidVietLatinToken(mw.text.trim('.', ',', ':', ';', '!', '?', '(', ')'))
            }
            val rightViet = vietAnchorWords.filter { it.box.left >= (w * 0.36f).toInt() }
            if (rightViet.size >= 3 && rightViet.size >= (vietAnchorWords.size * 0.72f).toInt()) {
                val leftEdge = rightViet.minOf { it.box.left }
                val gSearchA = max((w * 0.25f).toInt(), leftEdge - (w * 0.10f).toInt())
                val gSearchB = min((w * 0.78f).toInt(), leftEdge - 2)
                if (gSearchB > gSearchA + 6) {
                    var bestGutterX = -1
                    var bestGutterInk = Int.MAX_VALUE
                    for (gx in gSearchA..gSearchB) {
                        var gInk = 0
                        for (y in 0 until h step 2) {
                            val off = y * w
                            for (dx in -3..3) {
                                val xx = (gx + dx).coerceIn(0, w - 1)
                                if (bw[off + xx].toInt() == 1) gInk++
                            }
                        }
                        if (gInk < bestGutterInk) {
                            bestGutterInk = gInk
                            bestGutterX = gx
                        }
                    }
                    if (bestGutterX > 0 && bestGutterInk <= max(10, h / 30)) {
                        var lInk = 0
                        for (y in 0 until h step 2) {
                            val off = y * w
                            for (x in 0 until bestGutterX - 4) if (bw[off + x].toInt() == 1) lInk++
                        }
                        if (lInk >= 120) {
                            colRanges.clear()
                            colRanges.add(Pair(0, bestGutterX - 3))
                            colRanges.add(Pair(bestGutterX + 3, w - 1))
                        }
                    }
                }
            }
        }
        if (colRanges.isEmpty()) {
            colRanges.add(Pair(0, w - 1))
        }
        val isMultiColTable = colRanges.size >= 2

        // 3b. Xác định các băng hàng (rowBands) từ đường kẻ ngang bảng nếu có
        val rowBands = ArrayList<Pair<Int, Int>>()
        if (cleaned.hRules.size >= 2 && (isMultiColTable || cleaned.hRules.size >= 3)) {
            var prevY = 0
            for (yr in cleaned.hRules) {
                val rEnd = max(prevY, yr - 2)
                if (rEnd - prevY + 1 >= 10) rowBands.add(Pair(prevY, rEnd))
                prevY = min(h - 1, yr + 2)
            }
            if (h - 1 - prevY + 1 >= 10) rowBands.add(Pair(prevY, h - 1))
        } else {
            rowBands.add(Pair(0, h - 1))
        }

        // Hàm tách dòng theo hình chiếu ngang bên trong một vùng (rx0..rx1, ry0..ry1)
        fun segmentLinesInRegion(rx0: Int, ry0: Int, rx1: Int, ry1: Int): List<Pair<Int, Int>> {
            val rw = rx1 - rx0 + 1
            val rh = ry1 - ry0 + 1
            if (rw < 6 || rh < 8) return emptyList()
            val rInk = IntArray(rh)
            for (dy in 0 until rh) {
                val off = (ry0 + dy) * w
                var ink = 0
                for (x in rx0..rx1) if (bw[off + x].toInt() == 1) ink++
                rInk[dy] = ink
            }
            val raw = ArrayList<Pair<Int, Int>>()
            var inL = false
            var lStart = 0
            var emptyS = 0
            val minInk = max(2, rw / 160)
            val gapNeed = if (isMultiColTable || rowBands.size > 1) 3 else 4
            for (dy in 0 until rh) {
                if (rInk[dy] >= minInk) {
                    if (!inL) {
                        inL = true
                        lStart = dy
                    }
                    emptyS = 0
                } else if (inL) {
                    emptyS++
                    if (emptyS >= gapNeed) {
                        val lEnd = dy - emptyS
                        if (lEnd - lStart >= 4) raw.add(Pair(ry0 + lStart, ry0 + lEnd))
                        inL = false
                        emptyS = 0
                    }
                }
            }
            if (inL && (rh - 1 - lStart) >= 4) raw.add(Pair(ry0 + lStart, ry0 + rh - 1))
            if (raw.isEmpty()) return emptyList()

            val sm = FloatArray(rh)
            for (dy in 0 until rh) {
                val up = if (dy > 0) rInk[dy - 1] else rInk[dy]
                val dn = if (dy + 1 < rh) rInk[dy + 1] else rInk[dy]
                sm[dy] = 0.25f * up + 0.50f * rInk[dy] + 0.25f * dn
            }
            val smallHs = raw.map { it.second - it.first + 1 }.filter { it in 20..95 }.sorted()
            val expLH = if (smallHs.size >= 2) {
                max(26f, smallHs[smallHs.size / 2].toFloat())
            } else {
                max(26f, estCharH * 1.50f)
            }
            val splitOut = ArrayList<Pair<Int, Int>>()
            for ((y0, y1) in raw) {
                val lh = y1 - y0 + 1
                if (lh > (expLH * 1.70f).toInt()) {
                    var curStart = y0
                    while (y1 - curStart + 1 > (expLH * 1.50f).toInt()) {
                        val searchA = curStart + (expLH * 0.58f).toInt()
                        val searchB = min(y1 - (expLH * 0.42f).toInt(), curStart + (expLH * 1.45f).toInt())
                        if (searchB <= searchA) break
                        var bestY = -1
                        var minV = Float.MAX_VALUE
                        for (yy in searchA..searchB) {
                            val v = sm[yy - ry0]
                            if (v < minV) {
                                minV = v
                                bestY = yy
                            }
                        }
                        var peakAbove = 1f
                        for (yy in curStart until bestY) {
                            val v = sm[yy - ry0]
                            if (v > peakAbove) peakAbove = v
                        }
                        var peakBelow = 1f
                        val belowEnd = min(y1, bestY + expLH.toInt())
                        for (yy in (bestY + 1)..belowEnd) {
                            val v = sm[yy - ry0]
                            if (v > peakBelow) peakBelow = v
                        }
                        val minPeak = min(peakAbove, peakBelow)
                        val valleyRatio = if (y1 - curStart + 1 > (expLH * 2.35f).toInt()) 0.78f else 0.64f
                        if (bestY > curStart + 10 && minV <= minPeak * valleyRatio) {
                            splitOut.add(Pair(curStart, bestY))
                            curStart = bestY + 1
                        } else break
                    }
                    if (y1 - curStart >= 7) splitOut.add(Pair(curStart, y1))
                } else {
                    splitOut.add(Pair(y0, y1))
                }
            }
            // Gộp dải dấu thanh / nguyên âm mảnh trôi lơ lửng vào dòng chính liền kề
            val merged = ArrayList<Pair<Int, Int>>()
            if (splitOut.size >= 2) {
                val hAll = splitOut.map { it.second - it.first + 1 }.sorted()
                val mainH = max(22, hAll[hAll.size * 7 / 10])
                var idxL = 0
                while (idxL < splitOut.size) {
                    val cur = splitOut[idxL]
                    val curH = cur.second - cur.first + 1
                    if (curH < (mainH * 0.48f).toInt()) {
                        if (idxL + 1 < splitOut.size && (splitOut[idxL + 1].first - cur.second) <= (mainH * 0.55f).toInt()) {
                            val nxt = splitOut[idxL + 1]
                            merged.add(Pair(cur.first, nxt.second))
                            idxL += 2
                            continue
                        }
                        if (merged.isNotEmpty() && (cur.first - merged.last().second) <= (mainH * 0.45f).toInt()) {
                            val prv = merged.removeAt(merged.size - 1)
                            merged.add(Pair(prv.first, cur.second))
                            idxL++
                            continue
                        }
                    }
                    merged.add(cur)
                    idxL++
                }
            } else {
                merged.addAll(splitOut)
            }
            val minLineH = max(8, (estCharH * 0.30f).toInt()).coerceAtMost(14)
            return merged.filter { (it.second - it.first + 1) >= minLineH }
        }

        data class SegBox(val x0: Int, val y0: Int, val x1: Int, val y1: Int, val colIdx: Int, val rowIdx: Int)
        val segBoxes = ArrayList<SegBox>()
        for ((rIdx, band) in rowBands.withIndex()) {
            val (ry0, ry1) = band
            for ((cIdx, col) in colRanges.withIndex()) {
                val (cx0, cx1) = col
                val subLines = segmentLinesInRegion(cx0, ry0, cx1, ry1)
                for ((ly0, ly1) in subLines) {
                    var ix0 = cx1
                    var ix1 = cx0
                    var iy0 = ly1
                    var iy1 = ly0
                    var inkPx = 0
                    for (yy in ly0..ly1) {
                        val off = yy * w
                        for (xx in cx0..cx1) {
                            if (bw[off + xx].toInt() == 1) {
                                inkPx++
                                if (xx < ix0) ix0 = xx
                                if (xx > ix1) ix1 = xx
                                if (yy < iy0) iy0 = yy
                                if (yy > iy1) iy1 = yy
                            }
                        }
                    }
                    val bwSpan = ix1 - ix0 + 1
                    val bhSpan = iy1 - iy0 + 1
                    // Bỏ qua vệt kẻ ngang mảnh còn sót lại sau lọc lưới
                    val isResidualThinRule = (bhSpan <= 5 && bwSpan >= bhSpan * 6) || inkPx < 14
                    if (!isResidualThinRule && bwSpan >= 5 && bhSpan >= 7) {
                        segBoxes.add(SegBox(ix0, iy0, ix1, iy1, cIdx, rIdx))
                    }
                }
            }
        }
        if (isMultiColTable && rowBands.size == 1 && segBoxes.size >= 2) {
            val bucketH = max(18, (estCharH * 1.25f).toInt())
            segBoxes.sortWith(compareBy<SegBox>({ (it.y0 + it.y1) / (2 * bucketH) }, { it.colIdx }, { it.y0 }))
        } else {
            segBoxes.sortWith(compareBy<SegBox>({ it.rowIdx }, { it.colIdx }, { it.y0 }))
        }

        // Gộp tự động các dải dấu mũ/dấu thanh mỏng bị tách riêng vào dòng chữ Thái chính ngay sát dưới/trên
        if (segBoxes.size >= 2) {
            val hs = segBoxes.map { it.y1 - it.y0 + 1 }.sorted()
            val refMainH = hs[(hs.size * 65 / 100).coerceIn(0, hs.size - 1)].coerceAtLeast(16)
            val thinMaxH = max(12, (refMainH * 0.48f).toInt())
            val maxGapBelow = max(10, (refMainH * 0.44f).toInt())
            val maxGapAbove = max(8, (refMainH * 0.30f).toInt())
            val maxMergedH = (refMainH * 1.68f).toInt()
            val consumed = BooleanArray(segBoxes.size)
            val mergedSegs = ArrayList<SegBox>()
            for (i in segBoxes.indices) {
                if (consumed[i]) continue
                var cur = segBoxes[i]
                val curH = cur.y1 - cur.y0 + 1
                if (curH <= thinMaxH) {
                    // Ưu tiên gộp xuống dòng chính bên dưới (dấu thanh/mũ chữ Thái nằm phía trên thân chữ)
                    var targetIdx = -1
                    for (j in (i + 1) until segBoxes.size) {
                        if (consumed[j]) continue
                        val cand = segBoxes[j]
                        if (cand.rowIdx != cur.rowIdx || cand.colIdx != cur.colIdx) continue
                        val gap = cand.y0 - cur.y1
                        if (gap > maxGapBelow) break
                        val xOverlap = min(cur.x1, cand.x1) - max(cur.x0, cand.x0)
                        val candH = cand.y1 - cand.y0 + 1
                        val newH = max(cur.y1, cand.y1) - min(cur.y0, cand.y0) + 1
                        if (gap >= -8 && xOverlap >= -16 && candH > thinMaxH && newH <= maxMergedH) {
                            targetIdx = j
                            break
                        }
                    }
                    if (targetIdx >= 0) {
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
                    }
                    // Dự phòng: gộp lên dòng chính ngay phía trên nếu là mẩu đuôi chữ rơi xuống dưới
                    if (mergedSegs.isNotEmpty()) {
                        val prev = mergedSegs.last()
                        val gap = cur.y0 - prev.y1
                        val xOverlap = min(cur.x1, prev.x1) - max(cur.x0, prev.x0)
                        val newH = max(cur.y1, prev.y1) - min(cur.y0, prev.y0) + 1
                        if (prev.rowIdx == cur.rowIdx && prev.colIdx == cur.colIdx &&
                            gap in -8..maxGapAbove && xOverlap >= -16 && newH <= maxMergedH
                        ) {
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
                        }
                    }
                }
                mergedSegs.add(cur)
            }
            if (mergedSegs.size != segBoxes.size) {
                segBoxes.clear()
                segBoxes.addAll(mergedSegs)
            }
        }

        if (ensureOnnxLoaded(assets, filesDir) && segBoxes.isNotEmpty()) {
            val onnxLines = ArrayList<String>()
            val onnxBilingual = ArrayList<String>()
            val onnxViet = ArrayList<String>()
            val onnxLineBoxes = ArrayList<Map<String, Any>>()
            var onnxConfSum = 0f
            var onnxGlyphs = 0
            val sortedLineHs = segBoxes.map { it.y1 - it.y0 + 1 }.sorted()
            val medianMainLineH = if (sortedLineHs.isNotEmpty()) sortedLineHs[sortedLineHs.size * 6 / 10] else 28

            // Tiền phân loại cột tiếng Việt trong bảng nhiều cột (giúp nhận chuẩn cả ô ngắn không dấu như "Loi")
            val vietColumns = HashSet<Int>()
            if (isMultiColTable) {
                for (cIdx in colRanges.indices) {
                    val colBoxes = segBoxes.filter { it.colIdx == cIdx }
                    if (colBoxes.size < 2) continue
                    var strongVietCells = 0
                    for (sb in colBoxes) {
                        val lh = max(12, sb.y1 - sb.y0 + 1)
                        val words = mlWords.filter { mw ->
                            val b = mw.box
                            b.centerY() >= sb.y0 - lh * 0.25f && b.centerY() <= sb.y1 + lh * 0.25f &&
                                b.centerX() >= sb.x0 - 10 && b.centerX() <= sb.x1 + 10 &&
                                mw.text.trim().any { ch -> ch in 'A'..'Z' || ch in 'a'..'z' || ch.code in 0x00C0..0x1EF9 }
                        }
                        val txt = words.joinToString(" ") { it.text.trim() }.trim()
                        val toks = txt.split(Regex("\\s+")).map { it.trim('.', ',', ':', ';', '!', '?', '(', ')') }.filter { it.isNotEmpty() }
                        val validCnt = toks.count { isValidVietLatinToken(it) }
                        val ratio = if (toks.isNotEmpty()) validCnt.toFloat() / toks.size else 0f
                        if (hasVietnameseDiacritic(txt) && validCnt >= 1 && ratio >= 0.65f) {
                            strongVietCells++
                        }
                    }
                    if (strongVietCells >= 2 && strongVietCells * 100 >= colBoxes.size * 48) {
                        vietColumns.add(cIdx)
                    }
                }
            }

            for (sb in segBoxes) {
                val ly0 = sb.y0
                val ly1 = sb.y1
                val lineLh = max(12, ly1 - ly0 + 1)
                val lineSpanW = max(1, sb.x1 - sb.x0 + 1)
                val lineViet = mlWords.filter { mw ->
                    val b = mw.box
                    b.centerY() >= ly0 - lineLh * 0.25f && b.centerY() <= ly1 + lineLh * 0.25f &&
                        b.centerX() >= sb.x0 - 10 && b.centerX() <= sb.x1 + 10 &&
                        mw.text.trim().any { ch -> ch in 'A'..'Z' || ch in 'a'..'z' || ch in '0'..'9' || ch.code in 0x00C0..0x1EF9 }
                }.sortedBy { it.box.left }
                val vietLineText = lineViet.joinToString(" ") { it.text.trim() }.trim()
                val vietToks = vietLineText.split(Regex("\\s+")).map { it.trim('.', ',', ':', ';', '!', '?', '(', ')') }.filter { it.isNotEmpty() }
                val validVietCount = vietToks.count { isValidVietLatinToken(it) }
                val vietTokenRatio = if (vietToks.isNotEmpty()) validVietCount.toFloat() / vietToks.size else 0f
                val vietCovRatio = if (vietLineText.isNotEmpty()) {
                    var vietCovW = 0
                    for (mw in lineViet) vietCovW += max(0, mw.box.width())
                    vietCovW.toFloat() / lineSpanW.toFloat()
                } else 0f
                val noisyPunctCnt = vietLineText.count { it == '(' || it == ')' || it == ';' || it == '|' || it == '[' || it == ']' }
                val numCellRe = Regex("^(?:\\d+(?:[.,:/-]\\d+)*|[IVX]{1,4})[.):%]?$")
                val tableHeaderSet = setOf("TT", "STT", "NO", "NO.")
                val isPureNumericOrHeader = vietLineText.isNotEmpty() &&
                    vietToks.isNotEmpty() &&
                    vietToks.all { tok -> numCellRe.matches(tok) || tok.uppercase() in tableHeaderSet } &&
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
                    (validVietCount >= 1 || (vietToks.size == 1 && vietToks[0].length >= 2 && vietToks[0].all { it.isLetterOrDigit() })) &&
                    vietCovRatio >= 0.40f
                val isInterlinearVietGloss = !isMultiColTable &&
                    lineLh < (medianMainLineH * 0.62f).toInt() &&
                    vietLineText.length >= 4 &&
                    validVietCount >= 1 &&
                    vietTokenRatio >= 0.55f
                if (isPureNumericOrHeader || isCertainPureVietLine || isTableVietCell || isInterlinearVietGloss) {
                    onnxViet.add(vietLineText)
                    onnxBilingual.add(vietLineText)
                    val vx0 = (lineViet.minOfOrNull { it.box.left } ?: sb.x0).coerceIn(sb.x0, max(sb.x0, sb.x1))
                    val vx1 = (lineViet.maxOfOrNull { it.box.right } ?: (sb.x1 + 1)).coerceIn(vx0 + 1, min(w, sb.x1 + 4))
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
                }
                // Nhận diện số thứ tự ở đầu dòng trước bằng ML Kit (VD: 1., 2., ..., 10.) rồi mới cắt phần chữ Thái bên phải cho ONNX
                val numLeadRe = Regex("^(?:\\d{1,4}|[IVX]{1,4})[.):]?$")
                val leadNumWord = mlWords.filter { mw ->
                    val b = mw.box
                    b.centerY() >= ly0 - lineLh * 0.25f &&
                        b.centerY() <= ly1 + lineLh * 0.25f &&
                        b.centerX() >= sb.x0 - 8 &&
                        b.centerX() <= sb.x1 + 8 &&
                        numLeadRe.matches(mw.text.trim()) &&
                        b.left <= sb.x0 + max(28, lineSpanW / 6) &&
                        b.right < sb.x0 + (lineSpanW * 0.35f).toInt()
                }.minByOrNull { it.box.left }
                val cropMinX = if (leadNumWord != null) max(sb.x0, leadNumWord.box.right + 2) else sb.x0
                val leadNumPrefix = if (leadNumWord != null) "${leadNumWord.text.trim()} " else ""

                val (rawOnnxTxt, lineConf) = runOnnxLine(bw, w, h, ly0, ly1, cropMinX, sb.x1)
                val cleanedOnnxTxt = rawOnnxTxt
                    .replace(Regex("[.·•_\\-]{3,}"), " ")
                    .replace(Regex("\\s+"), " ")
                    .trim()
                val lineTxt = (leadNumPrefix + cleanedOnnxTxt).trim()
                val baseCharCnt = cleanedOnnxTxt.count { ch ->
                    val cp = ch.code
                    (cp in 0xAA80..0xAAAF) || cp == 0xAADB || cp == 0xAADC || ch.isLetterOrDigit()
                }
                val totalNonSpace = cleanedOnnxTxt.count { !it.isWhitespace() }
                val isGridJunkLine = totalNonSpace == 0 || (baseCharCnt < 1) || (baseCharCnt < 2 && totalNonSpace >= 4) || (totalNonSpace >= 6 && baseCharCnt * 4 < totalNonSpace)
                if (lineTxt.isNotEmpty() && !isGridJunkLine) {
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
                }
            }
            if (onnxLines.isNotEmpty() || onnxViet.isNotEmpty()) {
                val avgOnnx = if (onnxLines.isNotEmpty()) ((onnxConfSum / onnxLines.size) * 100f).toInt().coerceIn(50, 99) else 85
                return mapOf(
                    "taiScript" to onnxLines.joinToString("\n"),
                    "vietnameseDetected" to onnxViet.joinToString("\n"),
                    "bilingualScript" to onnxBilingual.joinToString("\n"),
                    "numbersDetected" to "",
                    "glyphCount" to onnxGlyphs,
                    "lineCount" to max(onnxLines.size, onnxBilingual.size),
                    "confidence" to avgOnnx,
                    "engineMode" to "onnx_ctc",
                    "autoRotatedTurns" to autoRotatedTurns,
                    "lineBoxes" to onnxLineBoxes
                )
            }
        }

        // 4. Xử lý từng dòng: BFS tách nét -> tách dấu trên/dưới -> đối khớp 70 ký tự chữ Thái Sơn La
        val outLines = ArrayList<String>()
        val vietLines = ArrayList<String>()
        val bilingualLines = ArrayList<String>()
        val detectedNumbers = ArrayList<String>()
        var totalGlyphs = 0
        var totalScore = 0f
        val visited = ByteArray(w * h)
        val queue = IntArray(w * h)

        for (sb in segBoxes) {
            val ly0 = sb.y0
            val ly1 = sb.y1
            val lh = ly1 - ly0 + 1
            val comps = ArrayList<Comp>()
            for (y in ly0..ly1) {
                val off = y * w
                for (x in sb.x0..sb.x1) {
                    val idx = off + x
                    if (bw[idx].toInt() == 1 && visited[idx].toInt() == 0) {
                        var head = 0
                        var tail = 0
                        queue[tail++] = idx
                        visited[idx] = 1
                        var minX = x; var maxX = x; var minY = y; var maxY = y
                        val pix = ArrayList<Int>()
                        while (head < tail) {
                            val cur = queue[head++]
                            pix.add(cur)
                            val cx = cur % w
                            val cy = cur / w
                            if (cx < minX) minX = cx
                            if (cx > maxX) maxX = cx
                            if (cy < minY) minY = cy
                            if (cy > maxY) maxY = cy
                            for (dy in -1..1) {
                                val ny = cy + dy
                                if (ny < ly0 || ny > ly1) continue
                                val nOff = ny * w
                                for (dx in -1..1) {
                                    val nx = cx + dx
                                    if (nx < 0 || nx >= w) continue
                                    val nIdx = nOff + nx
                                    if (bw[nIdx].toInt() == 1 && visited[nIdx].toInt() == 0) {
                                        visited[nIdx] = 1
                                        queue[tail++] = nIdx
                                    }
                                }
                            }
                        }
                        val cw = maxX - minX + 1
                        val ch = maxY - minY + 1
                        val isThinGridDash = (ch <= 3 && cw >= 10) || (cw <= 3 && ch >= 10)
                        if (!isThinGridDash && pix.size >= 7 && cw < w * 0.35f && ch >= 4) {
                            comps.add(Comp(minX, minY, maxX, maxY, pix.size, pix))
                        }
                    }
                }
            }
            if (comps.isEmpty()) continue

            // Tính chiều cao trung vị của ký tự chính trên dòng
            val heights = comps.map { it.h }.sorted()
            val medH = max(12, heights[heights.size * 6 / 10])
            // Lọc bỏ hàng dấu chấm điền khuyết (............) trên trang bài tập để không nhận nhầm thành dấu thanh
            val tinyDots = comps.filter { it.w <= medH * 0.36f && it.h <= medH * 0.36f && it.area <= (medH * medH * 0.18f).toInt().coerceAtLeast(18) }
                .sortedBy { it.x0 }
            val dotNoise = HashSet<Comp>()
            var di = 0
            while (di < tinyDots.size) {
                var dj = di + 1
                while (dj < tinyDots.size &&
                    tinyDots[dj].x0 - tinyDots[dj - 1].x1 <= medH * 0.95f &&
                    kotlin.math.abs(tinyDots[dj].cy - tinyDots[di].cy) <= medH * 0.30f
                ) {
                    dj++
                }
                if (dj - di >= 4) {
                    for (dk in di until dj) dotNoise.add(tinyDots[dk])
                }
                di = dj
            }
            // Lọc thêm mẩu nét đứt ô ly siêu mảnh còn sót (ngang dài dẹt hoặc dọc siêu mảnh) để không nhận nhầm thành ꪹ
            val dashNoise = comps.filter { c ->
                val isFlatDash = c.h <= max(4, (medH * 0.10f).toInt()) && c.w >= c.h * 3.5f && c.area <= max(45, medH * 2)
                val isThinTick = c.w <= max(3, (medH * 0.08f).toInt()) && c.h <= medH * 0.65f && c.h >= c.w * 3.5f && c.area <= max(40, medH * 2)
                isFlatDash || isThinTick
            }
            if (dotNoise.isNotEmpty()) {
                comps.removeAll(dotNoise)
            }
            if (dashNoise.isNotEmpty()) {
                comps.removeAll(dashNoise.toSet())
            }
            val baseComps = ArrayList<Comp>()
            val aboveMarks = ArrayList<Comp>()
            val belowMarks = ArrayList<Comp>()

            val coreMidY = comps.filter { it.h >= medH * 0.6f }
                .map { it.cy }
                .sorted()
                .let { if (it.isEmpty()) (ly0 + ly1) * 0.5f else it[it.size / 2] }

            for (c in comps) {
                val isSmall = c.h < medH * 0.55f && c.w < medH * 0.85f
                if (isSmall && c.cy < coreMidY - medH * 0.36f) {
                    aboveMarks.add(c)
                } else if (isSmall && c.cy > coreMidY + medH * 0.38f) {
                    belowMarks.add(c)
                } else if (c.h >= medH * 0.35f || c.area >= 24) {
                    baseComps.add(c)
                }
            }
            if (baseComps.isEmpty()) continue

            baseComps.sortBy { it.x0 }

            // Gộp các nét dọc song song rất sát nhau (như may ke ꪵ hoặc nét viết tay đứt)
            val merged = ArrayList<Comp>()
            for (c in baseComps) {
                if (merged.isNotEmpty()) {
                    val prev = merged.last()
                    val gap = c.x0 - prev.x1
                    val combW = max(prev.x1, c.x1) - min(prev.x0, c.x0) + 1
                    val yOverlap = min(prev.y1, c.y1) - max(prev.y0, c.y0)
                    if (gap <= max(4, (medH * 0.18f).toInt()) &&
                        combW <= (medH * 1.15f).toInt() &&
                        yOverlap > min(prev.h, c.h) * 0.35f &&
                        abs(prev.h - c.h) <= max(5, (medH * 0.25f).toInt()) &&
                        prev.w < medH * 0.42f && c.w < medH * 0.42f
                    ) {
                        prev.x0 = min(prev.x0, c.x0)
                        prev.y0 = min(prev.y0, c.y0)
                        prev.x1 = max(prev.x1, c.x1)
                        prev.y1 = max(prev.y1, c.y1)
                        prev.area += c.area
                        prev.pixels.addAll(c.pixels)
                        continue
                    }
                }
                merged.add(c)
            }

            // Tách đôi ký tự viết tay bị dính liền nhau theo thung lũng mật độ nét dọc
            val splitMerged = ArrayList<Comp>()
            for (c in merged) {
                if (c.w > (medH * 1.42f).toInt() && c.w.toFloat() / max(1, c.h) > 1.35f) {
                    val colHist = IntArray(c.w)
                    for (pIdx in c.pixels) {
                        val lx = (pIdx % w) - c.x0
                        if (lx in 0 until c.w) colHist[lx]++
                    }
                    val sFrom = (c.w * 0.30f).toInt().coerceAtLeast(2)
                    val sTo = (c.w * 0.70f).toInt().coerceAtMost(c.w - 3)
                    var bestX = -1
                    var minInk = Int.MAX_VALUE
                    for (lx in sFrom..sTo) {
                        if (colHist[lx] < minInk) {
                            minInk = colHist[lx]
                            bestX = lx
                        }
                    }
                    val avgInk = c.area.toFloat() / max(1, c.w)
                    if (bestX > 0 && minInk <= max(2, (avgInk * 0.40f).toInt())) {
                        val cutX = c.x0 + bestX
                        val pLeft = ArrayList<Int>()
                        val pRight = ArrayList<Int>()
                        var lx0 = Int.MAX_VALUE; var lx1 = -1; var ly0 = Int.MAX_VALUE; var ly1 = -1
                        var rx0 = Int.MAX_VALUE; var rx1 = -1; var ry0 = Int.MAX_VALUE; var ry1 = -1
                        for (pIdx in c.pixels) {
                            val px = pIdx % w
                            val py = pIdx / w
                            if (px < cutX) {
                                pLeft.add(pIdx)
                                if (px < lx0) lx0 = px; if (px > lx1) lx1 = px
                                if (py < ly0) ly0 = py; if (py > ly1) ly1 = py
                            } else if (px > cutX) {
                                pRight.add(pIdx)
                                if (px < rx0) rx0 = px; if (px > rx1) rx1 = px
                                if (py < ry0) ry0 = py; if (py > ry1) ry1 = py
                            }
                        }
                        if (pLeft.size >= 14 && pRight.size >= 14) {
                            splitMerged.add(Comp(lx0, ly0, lx1, ly1, pLeft.size, pLeft))
                            splitMerged.add(Comp(rx0, ry0, rx1, ry1, pRight.size, pRight))
                            continue
                        }
                    }
                }
                splitMerged.add(c)
            }
            merged.clear()
            merged.addAll(splitMerged)

            // Đo khoảng trống ngang tại vùng thân chữ chính (core band) để móc dài trên/dưới (ꪉ, ꪖ) không lấn dấu cách
            val bandY0 = (coreMidY - medH * 0.35f).toInt()
            val bandY1 = (coreMidY + medH * 0.35f).toInt()
            val coreLeft = IntArray(merged.size)
            val coreRight = IntArray(merged.size)
            for (i in merged.indices) {
                val c = merged[i]
                var lx = Int.MAX_VALUE
                var rx = -1
                for (pIdx in c.pixels) {
                    val py = pIdx / w
                    if (py in bandY0..bandY1) {
                        val px = pIdx % w
                        if (px < lx) lx = px
                        if (px > rx) rx = px
                    }
                }
                coreLeft[i] = if (rx >= lx) lx else c.x0
                coreRight[i] = if (rx >= lx) rx else c.x1
            }
            val coreGaps = IntArray(max(0, merged.size - 1))
            val posGaps = ArrayList<Int>()
            for (i in 1 until merged.size) {
                val g = coreLeft[i] - coreRight[i - 1]
                coreGaps[i - 1] = g
                if (g > 0) posGaps.add(g)
            }
            posGaps.sort()
            val p35Gap = if (posGaps.isEmpty()) (medH * 0.16f) else posGaps[(posGaps.size * 35) / 100].toFloat()
            var bimodalThresh = -1f
            var bestJumpScore = 0f
            for (k in 1 until posGaps.size) {
                val prevG = max(medH * 0.10f, posGaps[k - 1].toFloat())
                val curG = posGaps[k].toFloat()
                val ratio = curG / prevG
                if (ratio >= 1.55f && curG >= medH * 0.44f) {
                    val jumpScore = (curG - prevG) * ratio
                    if (jumpScore > bestJumpScore) {
                        bestJumpScore = jumpScore
                        bimodalThresh = (posGaps[k - 1].toFloat() + curG) * 0.5f
                    }
                }
            }
            val spaceThresh = if (bimodalThresh > 0f) {
                bimodalThresh.coerceIn(medH * 0.44f, medH * 1.05f)
            } else {
                max(medH * 0.48f, min(medH * 0.78f, p35Gap * 2.50f))
            }

            // Gán 1-1 mỗi dấu trên/dưới cho đúng 1 ký tự chính gần nhất (tránh lặp dấu thanh sang chữ bên cạnh)
            val assignedAbove = HashMap<Comp, MutableList<Comp>>()
            for (m in aboveMarks) {
                var bestC: Comp? = null
                var bestD = Float.MAX_VALUE
                for (c in merged) {
                    if (m.cx >= c.x0 - medH * 0.30f && m.cx <= c.x1 + medH * 0.34f) {
                        val dx = if (m.cx >= c.x0 && m.cx <= c.x1) 0f else min(abs(m.cx - c.x0), abs(m.cx - c.x1))
                        val d = dx + abs(m.cx - c.cx) * 0.15f
                        if (d < bestD) {
                            bestD = d
                            bestC = c
                        }
                    }
                }
                if (bestC != null) {
                    assignedAbove.getOrPut(bestC) { mutableListOf() }.add(m)
                }
            }
            val assignedBelow = HashMap<Comp, MutableList<Comp>>()
            for (m in belowMarks) {
                var bestC: Comp? = null
                var bestD = Float.MAX_VALUE
                for (c in merged) {
                    if (m.cx >= c.x0 - medH * 0.30f && m.cx <= c.x1 + medH * 0.34f) {
                        val dx = if (m.cx >= c.x0 && m.cx <= c.x1) 0f else min(abs(m.cx - c.x0), abs(m.cx - c.x1))
                        val d = dx + abs(m.cx - c.cx) * 0.15f
                        if (d < bestD) {
                            bestD = d
                            bestC = c
                        }
                    }
                }
                if (bestC != null) {
                    assignedBelow.getOrPut(bestC) { mutableListOf() }.add(m)
                }
            }

            // Nhóm các ký tự liên tiếp thành từng TỪ để phân biệt: Chữ Thái chữ Thái Sơn La | Chữ số (0-9) | Chữ tiếng Việt
            val words = ArrayList<MutableList<Comp>>()
            for (i in merged.indices) {
                val c = merged[i]
                if (words.isEmpty() || coreGaps[i - 1] > spaceThresh) {
                    words.add(mutableListOf(c))
                } else {
                    words.last().add(c)
                }
            }

            val taiLineSb = StringBuilder()
            val vietLineSb = StringBuilder()
            val bilingualLineSb = StringBuilder()

            // Kiểm tra ngữ cảnh tiếng Việt trên dòng này từ Google ML Kit ngoại tuyến
            val lineMlWords = mlWords.filter { mw ->
                val oy = min(ly1, mw.box.bottom) - max(ly0, mw.box.top)
                oy > 0 && oy >= (mw.box.height() * 0.35f)
            }.sortedBy { it.box.left }
            val lineVietAccentCount = lineMlWords.count { hasVietnameseDiacritic(it.text) }
            val lineValidVietCount = lineMlWords.count { isValidVietLatinToken(it.text) }
            val lineHasVietContext = lineVietAccentCount >= 1 || lineValidVietCount >= 3

            for (wIdx in words.indices) {
                val wComps = words[wIdx]
                var wx0 = Int.MAX_VALUE; var wy0 = Int.MAX_VALUE; var wx1 = 0; var wy1 = 0
                for (c in wComps) {
                    if (c.x0 < wx0) wx0 = c.x0; if (c.y0 < wy0) wy0 = c.y0
                    if (c.x1 > wx1) wx1 = c.x1; if (c.y1 > wy1) wy1 = c.y1
                }
                val taiChars = ArrayList<String>()
                val taiScores = ArrayList<Float>()
                val digitChars = ArrayList<String>()
                val vietChars = ArrayList<String>()
                var sumTai = 0f
                var sumDigit = 0f
                var sumViet = 0f

                for (c in wComps) {
                    val (chBase, scBase) = matchComp(c, w, templates, hwNn, setOf("base"))
                    var chT = chBase
                    var scT = scBase
                    // Ký tự đặc biệt (ꫛ, ꫜ, ꫞, ꫟) chỉ cho phép khi đứng độc lập 1 mình và vượt trội hẳn chữ thường
                    if (wComps.size == 1) {
                        val (chSpec, scSpec) = matchComp(c, w, templates, hwNn, setOf("special"))
                        if (chSpec != null && scSpec >= 0.80f && scSpec > scBase + 0.15f) {
                            chT = chSpec
                            scT = scSpec
                        }
                    }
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
                }

                val nC = max(1, wComps.size)
                val avgTai = sumTai / nC
                val avgDigit = sumDigit / nC
                val avgViet = sumViet / nC

                // Kiểm tra trùng khớp với từ tiếng Việt từ ML Kit (song ngữ Thái + Việt chuẩn xác)
                val matchedMl = lineMlWords.filter { mw ->
                    val ox = min(wx1, mw.box.right) - max(wx0, mw.box.left)
                    ox > 0 && ox >= min(wx1 - wx0 + 1, mw.box.width()) * 0.42f
                }
                val mlHasAccent = matchedMl.any { hasVietnameseDiacritic(it.text) }
                val mlValidViet = matchedMl.isNotEmpty() && matchedMl.all { isValidVietLatinToken(it.text) }
                val hasTaiMarksOnWord = wComps.any { c ->
                    aboveMarks.any { m -> m.cx >= c.x0 - medH * 0.25f && m.cx <= c.x1 + medH * 0.28f } ||
                        belowMarks.any { m -> m.cx >= c.x0 - medH * 0.25f && m.cx <= c.x1 + medH * 0.28f }
                }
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

                if (isMlVietnamese) {
                    for (mw in matchedMl) {
                        if (!mw.used) {
                            mw.used = true
                            if (vietLineSb.isNotEmpty()) vietLineSb.append(' ')
                            vietLineSb.append(mw.text)
                            if (bilingualLineSb.isNotEmpty()) bilingualLineSb.append(' ')
                            bilingualLineSb.append(mw.text)
                        }
                    }
                } else if (isNumber) {
                    val numStr = digitChars.joinToString("")
                    if (numStr.isNotEmpty()) {
                        if (taiLineSb.isNotEmpty()) taiLineSb.append(' ')
                        taiLineSb.append(numStr)
                        if (bilingualLineSb.isNotEmpty()) bilingualLineSb.append(' ')
                        bilingualLineSb.append(numStr)
                        detectedNumbers.add(numStr)
                        totalGlyphs += numStr.length
                        totalScore += sumDigit
                    }
                } else if (isVietnamese) {
                    val vStr = vietChars.joinToString("")
                    if (vStr.isNotEmpty()) {
                        if (vietLineSb.isNotEmpty()) vietLineSb.append(' ')
                        vietLineSb.append(vStr)
                        if (bilingualLineSb.isNotEmpty()) bilingualLineSb.append(' ')
                        bilingualLineSb.append(vStr)
                    }
                } else {
                    // Chữ Thái cổ truyền Sơn La + tách dấu cách thông minh theo chính tả âm tiết chữ Thái Sơn La
                    val tokBases = ArrayList<String>()
                    val tokMarks = ArrayList<List<String>>()
                    var j = 0
                    while (j < wComps.size) {
                        val c = wComps[j]
                        var chBase = taiChars[j]
                        if (chBase.isNotEmpty()) {
                            // An toàn: hai nét ꪹ đứng sát nhau luôn là máy ke ꪵ (chữ Thái Sơn La không bao giờ có ꪹꪹ)
                            if (chBase == "ꪹ" && j + 1 < wComps.size && taiChars[j + 1] == "ꪹ") {
                                chBase = "ꪵ"
                                totalGlyphs++
                                totalScore += max(taiScores[j], taiScores[j + 1])
                                tokBases.add(chBase)
                                tokMarks.add(emptyList())
                                j += 2
                                continue
                            }
                            totalGlyphs++
                            totalScore += taiScores[j]
                            val mList = ArrayList<String>()
                            // Dấu trên/dưới & thanh điệu dùng template chuẩn (tránh NN 80 lớp làm nhiễu dấu nhỏ)
                            val myAbove = (assignedAbove[c] ?: emptyList()).sortedByDescending { it.cy }
                            for (m in myAbove) {
                                val (chA, scA) = matchComp(m, w, templates, null, setOf("above", "tone"))
                                if (chA != null && scA >= 0.48f) {
                                    mList.add(chA)
                                    totalGlyphs++
                                    totalScore += scA
                                }
                            }
                            val myBelow = assignedBelow[c] ?: emptyList()
                            if (myBelow.isNotEmpty()) {
                                val (chB, scB) = matchComp(myBelow.first(), w, templates, null, setOf("below"))
                                if (chB != null && scB >= 0.45f) {
                                    mList.add(chB)
                                    totalGlyphs++
                                    totalScore += scB
                                }
                            }
                            tokBases.add(chBase)
                            tokMarks.add(mList)
                        }
                        j++
                    }

                    // Tách từ theo cấu trúc âm tiết (đã kiểm chuẩn trên 25.167 âm tiết từ điển)
                    val preVowels = setOf("ꪵ", "ꪶ", "ꪹ", "ꪻ", "ꪼ")
                    val closedPreVowels = setOf("ꪻ", "ꪼ")
                    val rightVowels = setOf("ꪱ", "ꪺ", "ꪽ")
                    val closedRightVowels = setOf("ꪽ")
                    val aboveVowels = setOf("ꪰ", "ꪲ", "ꪳ", "ꪴ", "ꪷ", "ꪸ", "ꪾ")
                    val finalConsonants = setOf("ꪀ", "ꪉ", "ꪒ", "ꪙ", "ꪚ", "ꪣ", "ꪥ", "ꪫ")
                    val labialInitials = setOf(
                        "ꪀ", "ꪁ", "ꪂ", "ꪃ", "ꪄ", "ꪅ",
                        "ꪆ", "ꪇ", "ꪈ", "ꪉ", "ꪎ", "ꪏ",
                        "ꪔ", "ꪕ", "ꪖ", "ꪗ", "ꪘ", "ꪙ",
                        "ꪜ", "ꪝ", "ꪬ", "ꪭ"
                    )

                    // Chuyển dấu thanh/dấu nguyên âm bám nhầm lên nguyên âm đứng trước (ꪵ, ꪶ, ꪹ, ꪻ, ꪼ) sang phụ âm liền sau để tránh lỗi vòng tròn nét đứt ◌
                    for (ti in tokBases.indices) {
                        val b = tokBases[ti]
                        val isCons = b.length == 1 && b[0].code in 0xAA80..0xAAAF
                        if (!isCons && tokMarks[ti].isNotEmpty()) {
                            if (b in preVowels && ti + 1 < tokBases.size) {
                                val nb = tokBases[ti + 1]
                                if (nb.length == 1 && nb[0].code in 0xAA80..0xAAAF) {
                                    val merged = ArrayList<String>(tokMarks[ti + 1])
                                    for (mk in tokMarks[ti]) if (mk !in merged) merged.add(mk)
                                    tokMarks[ti + 1] = merged
                                }
                            }
                            tokMarks[ti] = emptyList()
                        }
                    }

                    val wordSb = StringBuilder()
                    var hasPre = false
                    var hasClosedPre = false
                    var hasInit = false
                    var hasVowel = false
                    var hasClosedRime = false
                    var hasCoda = false
                    var initCh = ""

                    for (ti in tokBases.indices) {
                        var ch = tokBases[ti]
                        val marks = tokMarks[ti]
                        val hasMarkVowel = marks.any { it in aboveVowels }
                        val hasClosedMark = marks.any { it == "ꪾ" }
                        val nextCh = if (ti + 1 < tokBases.size) tokBases[ti + 1] else ""
                        val nextIsRightVowel = nextCh in rightVowels
                        val nextIsFinal = nextCh in finalConsonants

                        // Quy tắc 1.2 Trang 5 & Trang 8 chữ Thái Sơn La:
                        // 1) ꪮ (o) đứng sau phụ âm đầu khi chưa có nguyên âm/phụ âm cuối là nguyên âm 'o' (ꪙꪮꪉ, ꪚꪮꪀ) hoặc âm đệm trước ꪱ (ꪁꪮꪱꪉ -> ꪁꪫꪱꪉ)
                        val isOVowel = (ch == "ꪮ" || ch == "ꪯ") && hasInit && !hasVowel && !hasCoda && !hasClosedRime &&
                            (nextIsFinal || nextIsRightVowel || hasMarkVowel)
                        // 2) ꪫ (vŏ) làm âm đệm giữa -w- sau phụ âm đầu (ꪀꪫꪱꪉ, ꪂꪫꪱꪙ, ꪵꪀꪫ꪿ꪙ)
                        val isWMedial = (ch == "ꪫ") && hasInit && !hasCoda && !hasClosedRime &&
                            initCh in labialInitials && ((!hasVowel && (nextIsRightVowel || hasMarkVowel)) || (hasPre && nextIsFinal))

                        if (ti > 0) {
                            val prevCh = tokBases[ti - 1]
                            val forbidBreak = (prevCh in preVowels) || (ch in rightVowels) || isOVowel || isWMedial
                            var forceBreak = false
                            if (ch in preVowels) {
                                forceBreak = true
                            } else if (!forbidBreak) {
                                if (hasClosedRime || hasCoda) {
                                    forceBreak = true
                                } else if (hasInit && ch !in rightVowels) {
                                    if (ch !in finalConsonants) {
                                        forceBreak = true
                                    } else {
                                        if (hasMarkVowel || nextIsRightVowel || hasClosedPre) {
                                            forceBreak = true
                                        }
                                    }
                                }
                            }
                            if (forceBreak && !forbidBreak) {
                                wordSb.append(' ')
                                hasPre = false
                                hasClosedPre = false
                                hasInit = false
                                hasVowel = false
                                hasClosedRime = false
                                hasCoda = false
                                initCh = ""
                            }
                        }

                        // Chuẩn hóa âm đệm khi OCR nhận nhầm ꪫ/ꪺ thành ꪮ/ꪯ ngay trước ꪱ sau phụ âm đầu (VD: ꪁꪮꪱꪉ -> ꪁꪫꪱꪉ)
                        if (isOVowel && nextIsRightVowel && initCh in labialInitials) {
                            ch = "ꪫ"
                        }

                        wordSb.append(ch)
                        for (mk in marks) wordSb.append(mk)

                        if (ch in preVowels) {
                            hasPre = true
                            if (ch in closedPreVowels) hasClosedPre = true
                        } else if (ch in rightVowels) {
                            hasVowel = true
                            if (ch in closedRightVowels) hasClosedRime = true
                        } else if (isOVowel) {
                            if (!nextIsRightVowel) hasVowel = true
                        } else if (isWMedial) {
                            if (hasMarkVowel) hasVowel = true
                        } else {
                            if (!hasInit) {
                                hasInit = true
                                initCh = ch
                                if (hasMarkVowel) hasVowel = true
                                if (hasClosedMark || hasClosedPre) hasClosedRime = true
                            } else {
                                hasCoda = true
                            }
                        }
                    }

                    val wOut = wordSb.toString()
                    if (wOut.isNotEmpty()) {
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
                            wOut.length >= 2 && wOut.codePointAt(1).let { cp2 ->
                                cp2 == 0xAAB1 || cp2 == 0xAABA || cp2 == 0xAABD ||
                                    cp2 in setOf(0xAA80, 0xAA89, 0xAA92, 0xAA99, 0xAA9A, 0xAAA3, 0xAAA5, 0xAAAB)
                            }
                        val noSpace = startsWithFollowVowel || prevEndsWithPreVowel ||
                            (prevIsBareSingleCons && nextStartsWithOOrWMedial)
                        val wFinal = if (prevIsBareSingleCons && (firstCp == 0xAAAE || firstCp == 0xAAAF) &&
                            wOut.length >= 2 && wOut.codePointAt(1) == 0xAAB1
                        ) {
                            "ꪫ" + wOut.substring(1)
                        } else wOut
                        if (taiLineSb.isNotEmpty() && !noSpace) taiLineSb.append(' ')
                        taiLineSb.append(wFinal)
                        if (bilingualLineSb.isNotEmpty() && !noSpace) bilingualLineSb.append(' ')
                        bilingualLineSb.append(wFinal)
                    }
                }
            }

            val biStr = bilingualLineSb.toString().replace(Regex(" (2,)"), " ").trim()
            val taiStr = taiLineSb.toString().replace(Regex(" (2,)"), " ").trim()
            val isOrphanPreVowelOnly = taiStr.length == 1 && taiStr.codePointAt(0) in setOf(0xAAB5, 0xAAB6, 0xAAB9, 0xAABB, 0xAABC)
            if (biStr.isNotEmpty() && !isOrphanPreVowelOnly) bilingualLines.add(biStr)
            if (taiStr.isNotEmpty() && !isOrphanPreVowelOnly) {
                outLines.add(taiStr)
            }
            if (lineHasVietContext) {
                for (mw in lineMlWords) {
                    if (!mw.used && (hasVietnameseDiacritic(mw.text) || isValidVietLatinToken(mw.text))) {
                        // Chỉ bổ sung nếu không trùng mạnh với vùng chữ Thái đã nhận
                        mw.used = true
                        if (vietLineSb.isNotEmpty()) vietLineSb.append(' ')
                        vietLineSb.append(mw.text)
                    }
                }
            }
            val vietStr = vietLineSb.toString().trim()
            if (vietStr.isNotEmpty()) {
                vietLines.add(vietStr)
            }
        }

        val avgConf = if (totalGlyphs > 0) ((totalScore / totalGlyphs) * 100f).toInt().coerceIn(0, 99) else 0
        return mapOf(
            "taiScript" to outLines.joinToString("\n"),
            "vietnameseDetected" to vietLines.joinToString("\n"),
            "bilingualScript" to bilingualLines.joinToString("\n"),
            "numbersDetected" to detectedNumbers.joinToString(", "),
            "glyphCount" to totalGlyphs,
            "lineCount" to outLines.size,
            "confidence" to avgConf,
            "engineMode" to "classic_qd1428"
        )
    }

    private fun matchComp(
        comp: Comp,
        imgW: Int,
        templates: List<GlyphTemplate>,
        hwNn: HwNnModel?,
        allowedRoles: Set<String>
    ): Pair<String?, Float> {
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
        for (pIdx in comp.pixels) {
            val px = (pIdx % imgW) - comp.x0
            val py = (pIdx / imgW) - comp.y0
            val gx = (ox + (px * scale).toInt()).coerceIn(0, 15)
            val gy = (oy + (py * scale).toInt()).coerceIn(0, 15)
            counts[gy * 16 + gx] += 1f
        }
        val maxC = counts.maxOrNull() ?: 1f
        val normScale = if (maxC > 0f) 1f / maxC else 1f
        // Tự động tăng độ đậm & làm dày nhẹ nét bút bi viết tay mảnh để khớp chuẩn với mẫu chữ & mạng nơ-ron
        val inkDensity = comp.area.toFloat() / max(1, cw * ch).toFloat()
        val isThinPen = inkDensity < 0.22f && cw >= 10 && ch >= 10
        val strokeGain = if (inkDensity < 0.24f && cw >= 8 && ch >= 8) 1.90f else 1.40f
        for (i in 0 until 256) {
            canvas[i] = min(1f, counts[i] * normScale * strokeGain)
        }
        if (isThinPen) {
            val thickened = canvas.copyOf()
            for (y in 1 until 15) {
                val off = y * 16
                for (x in 1 until 15) {
                    val nbMax = max(
                        max(canvas[off + x - 1], canvas[off + x + 1]),
                        max(canvas[(y - 1) * 16 + x], canvas[(y + 1) * 16 + x])
                    )
                    thickened[off + x] = max(canvas[off + x], nbMax * 0.52f)
                }
            }
            System.arraycopy(thickened, 0, canvas, 0, 256)
        }

        // 3x3 Gaussian-like blur
        val blur = FloatArray(256)
        for (y in 0 until 16) {
            for (x in 0 until 16) {
                var s = 0f
                var wt = 0f
                for (dy in -1..1) {
                    val ny = y + dy
                    if (ny !in 0..15) continue
                    for (dx in -1..1) {
                        val nx = x + dx
                        if (nx !in 0..15) continue
                        val k = (if (dx == 0) 2f else 1f) * (if (dy == 0) 2f else 1f)
                        s += canvas[ny * 16 + nx] * k
                        wt += k
                    }
                }
                blur[y * 16 + x] = s / wt
            }
        }

        // Hình chiếu ngang & dọc (16+16) cho mạng nơ-ron chữ viết tay
        val hProj = FloatArray(16)
        val vProj = FloatArray(16)
        var hpMax = 0f
        var vpMax = 0f
        for (y in 0 until 16) {
            var rs = 0f
            for (x in 0 until 16) rs += blur[y * 16 + x]
            hProj[y] = rs / 16f
            if (hProj[y] > hpMax) hpMax = hProj[y]
        }
        for (x in 0 until 16) {
            var cs = 0f
            for (y in 0 until 16) cs += blur[y * 16 + x]
            vProj[x] = cs / 16f
            if (vProj[x] > vpMax) vpMax = vProj[x]
        }
        if (hpMax > 1e-6f) for (i in 0 until 16) hProj[i] /= hpMax
        if (vpMax > 1e-6f) for (i in 0 until 16) vProj[i] /= vpMax

        // L2 normalize grid
        var gNorm = 0f
        for (v in blur) gNorm += v * v
        gNorm = sqrt(gNorm)
        if (gNorm > 1e-6f) {
            for (i in 0 until 256) blur[i] /= gNorm
        }

        // 4x4x4 HOG directional gradient histogram
        val hog = FloatArray(64)
        for (y in 1 until 15) {
            for (x in 1 until 15) {
                val gx = blur[y * 16 + (x + 1)] - blur[y * 16 + (x - 1)]
                val gy = blur[(y + 1) * 16 + x] - blur[(y - 1) * 16 + x]
                val mag = sqrt(gx * gx + gy * gy)
                if (mag > 1e-5f) {
                    var ang = atan2(gy.toDouble(), gx.toDouble())
                    if (ang < 0.0) ang += Math.PI
                    if (ang >= Math.PI) ang -= Math.PI
                    val bin = floor(ang / (Math.PI / 4.0)).toInt().coerceIn(0, 3)
                    val cellIdx = ((y / 4) * 4 + (x / 4)) * 4 + bin
                    hog[cellIdx] += mag
                }
            }
        }
        var hNorm = 0f
        for (v in hog) hNorm += v * v
        hNorm = sqrt(hNorm)
        if (hNorm > 1e-6f) {
            for (i in 0 until 64) hog[i] /= hNorm
        }

        var bestCh: String? = null
        var bestScore = -1f
        for (tpl in templates) {
            if (tpl.role !in allowedRoles) continue
            for (v in tpl.variants) {
                var sg = 0f
                for (i in 0 until 256) sg += blur[i] * v.grid[i]
                var sh = 0f
                for (i in 0 until 64) sh += hog[i] * v.hog[i]
                val arPen = abs(ln(((aspect + 0.05f) / (v.aspect + 0.05f)).toDouble())).toFloat()
                val score = 0.62f * sg + 0.38f * sh - 0.14f * arPen
                if (score > bestScore) {
                    bestScore = score
                    bestCh = tpl.ch
                }
            }
        }
        // Kết hợp (Ensemble) Mạng nơ-ron viết tay (THW1 int8) + Đối khớp HOG/lưới
        if (hwNn != null) {
            val feat = FloatArray(354)
            System.arraycopy(blur, 0, feat, 0, 256)
            System.arraycopy(hog, 0, feat, 256, 64)
            System.arraycopy(hProj, 0, feat, 320, 16)
            System.arraycopy(vProj, 0, feat, 336, 16)
            feat[352] = aspect.coerceIn(0.2f, 3.0f) / 3.0f
            feat[353] = comp.area.toFloat() / max(1, cw * ch).toFloat()
            val (nnCh, nnProb) = predictHwNn(hwNn, feat, allowedRoles)
            if (nnCh != null) {
                if (nnCh == bestCh) {
                    return Pair(nnCh, (0.68f * nnProb + 0.32f * max(0f, bestScore)).coerceIn(0f, 0.99f))
                } else if (nnProb >= 0.72f || (nnProb >= 0.45f && nnProb > bestScore - 0.02f)) {
                    return Pair(nnCh, (0.78f * nnProb + 0.22f * max(0f, bestScore)).coerceIn(0f, 0.99f))
                }
            }
        }
        return Pair(bestCh, bestScore)
    }
}
