package com.dnt.thaisonla.chu_thai_son_la_dnt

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
