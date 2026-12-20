package com.dnt.thaisonla.chu_thai_son_la_dnt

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
class TaiSonLaInputMethodService : InputMethodService() {
    private var taiTypeface: Typeface = Typeface.DEFAULT
    private var currentLayer: Int = 0 // 0: Tổ thấp, 1: Tổ cao, 2: Nguyên âm & Thanh, 3: Số & Dấu câu
    private lateinit var rootLayout: LinearLayout
    private lateinit var gridContainer: LinearLayout
    private lateinit var suggestionRow: LinearLayout
    private var currentPrefix: String = ""

    private val commonWords = listOf(
        Pair("ꪚꪱꪙ", "bản"),
        Pair("ꪹꪣꪉ", "mương"),
        Pair("ꪙꪾ", "nặm"),
        Pair("ꪚꪮꪀ", "bóc"),
        Pair("ꪼꪕ", "Táy"),
        Pair("ꪒꪾ", "Đăm"),
        Pair("ꪹꪎꪷꪙ", "Sơn"),
        Pair("ꪩꪱ", "La"),
        Pair("ꪹꪂꪱ", "khảu"),
        Pair("ꪜꪱ", "pa"),
        Pair("ꪜꪰꪒ", "pắt"),
        Pair("ꪀꪲꪙ", "kin"),
        Pair("ꪼꪜ", "pây"),
        Pair("ꪹꪬꪱ", "hau"),
        Pair("ꪹꪬꪙ", "hươn"),
        Pair("ꪒꪲ", "đi"),
        Pair("ꪉꪱꪣ", "ngam"),
        Pair("ꪂꪮꪚ", "khọp"),
        Pair("ꪻꪊ", "chơ"),
        Pair("ꪶꪀꪙ", "côn"),
        Pair("ꪹꪚꪙ", "bươn"),
        Pair("ꪫꪽ", "văn")
    )
    private val tabButtons = mutableListOf<Button>()

    private val lowConsonants = listOf(
        Pair("\uAA9A", "bo"), Pair("\uAA80", "co"), Pair("\uAAA4", "do"), Pair("\uAA92", "đo"),
        Pair("\uAAAC", "ho"), Pair("\uAAA8", "lo"), Pair("\uAAA2", "mo"), Pair("\uAA98", "no"),
        Pair("\uAA9C", "po"), Pair("\uAA88", "ngo"), Pair("\uAA8E", "xo"), Pair("\uAA94", "to"),
        Pair("\uAA96", "tho"), Pair("\uAAAA", "vo"), Pair("\uAAA0", "pho"), Pair("\uAA8A", "cho"),
        Pair("\uAA90", "nho"), Pair("\uAA82", "kho"), Pair("\uAAAE", "o"), Pair("\uAA84", "khho"),
        Pair("\uAA8C", "Tro"), Pair("\uAA9E", "phho"), Pair("\uAA86", "Go"), Pair("\uAAA6", "Ro")
    )

    private val highConsonants = listOf(
        Pair("\uAA9B", "bŏ"), Pair("\uAA81", "cŏ"), Pair("\uAAA5", "dŏ"), Pair("\uAA93", "đŏ"),
        Pair("\uAAAD", "hŏ"), Pair("\uAAA9", "lŏ"), Pair("\uAAA3", "mŏ"), Pair("\uAA99", "nŏ"),
        Pair("\uAA9D", "pŏ"), Pair("\uAA89", "ngŏ"), Pair("\uAA8F", "xŏ"), Pair("\uAA95", "tŏ"),
        Pair("\uAA97", "thŏ"), Pair("\uAAAB", "vŏ"), Pair("\uAAA1", "phŏ"), Pair("\uAA8B", "chŏ"),
        Pair("\uAA91", "nhŏ"), Pair("\uAA83", "khŏ"), Pair("\uAAAF", "ŏ"), Pair("\uAA85", "khhŏ"),
        Pair("\uAA8D", "Trŏ"), Pair("\uAA9F", "phhŏ"), Pair("\uAA87", "gŏ"), Pair("\uAAA7", "Rŏ")
    )

    private val vowelsAndSpecial = listOf(
        Pair("\uAAB1", "a"), Pair("\uAABA", "ua"), Pair("\uAAAE", "o"), Pair("\uAAB9", "ưa"),
        Pair("\uAAB5", "e"), Pair("\uAABC", "ay"), Pair("\uAAB6", "ô"), Pair("\uAABB", "aư"),
        Pair("\uAAB2", "i"), Pair("\uAAB8", "ia"), Pair("\uAABE", "ăm"), Pair("\uAAB3", "ư"),
        Pair("\uAAB7", "khít"), Pair("\uAAB4", "u"), Pair("\uAABD", "ăn"), Pair("\uAAB0", "ă"),
        Pair("\uAABF", "S1"), Pair("\uAAC1", "S2"), Pair("\uAADB", "côn"), Pair("\uAADC", "nưng"),
        Pair("\uAADD", "xặm"), Pair("\uAADE", "mở"), Pair("\uAADF", "kết"), Pair("\uAAAB", "-w")
    )

    private val digitsAndPunct = listOf(
        Pair("1", ""), Pair("2", ""), Pair("3", ""), Pair("4", ""),
        Pair("5", ""), Pair("6", ""), Pair("7", ""), Pair("8", ""),
        Pair("9", ""), Pair("0", ""), Pair(",", ""), Pair(".", ""),
        Pair("?", ""), Pair("!", ""), Pair(":", ""), Pair("-", ""),
        Pair("(", ""), Pair(")", ""), Pair("/", ""), Pair("\"", ""),
        Pair("'", ""), Pair(";", ""), Pair("+", ""), Pair("=", "")
    )

    override fun onCreate() {
        super.onCreate()
        taiTypeface = try {
            Typeface.createFromAsset(assets, "flutter_assets/assets/fonts/TaiSonLaQD1428-Regular.ttf")
        } catch (_: Exception) {
            Typeface.DEFAULT
        }
    }

    override fun onCreateInputView(): View {
        val dp = resources.displayMetrics.density
        rootLayout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#E6EAF0"))
            setPadding((6 * dp).toInt(), (6 * dp).toInt(), (6 * dp).toInt(), (10 * dp).toInt())
        }

        // Thanh gợi ý từ Thái Sơn La thông minh
        val suggScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                (36 * dp).toInt()
            ).apply { bottomMargin = (4 * dp).toInt() }
        }
        suggestionRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        suggScroll.addView(suggestionRow)
        rootLayout.addView(suggScroll)

        // Hàng tab chọn tầng phím
        val tabRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = (5 * dp).toInt() }
        }

        tabButtons.clear()
        val tabLabels = listOf("Tổ thấp", "Tổ cao", "May & Thanh", "123")
        tabLabels.forEachIndexed { idx, label ->
            val btn = Button(this).apply {
                text = label
                isAllCaps = false
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                setPadding(4, 6, 4, 6)
                layoutParams = LinearLayout.LayoutParams(0, (36 * dp).toInt(), 1f).apply {
                    marginEnd = if (idx < tabLabels.lastIndex) (4 * dp).toInt() else 0
                }
                setOnClickListener {
                    currentLayer = idx
                    refreshLayer()
                }
            }
            tabButtons.add(btn)
            tabRow.addView(btn)
        }
        rootLayout.addView(tabRow)

        gridContainer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        }
        rootLayout.addView(gridContainer)

        // Hàng phím điều khiển cuối
        val bottomRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                (42 * dp).toInt()
            ).apply { topMargin = (5 * dp).toInt() }
        }

        bottomRow.addView(makeActionBtn("🌐", 1.1f) {
            val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
            imm.showInputMethodPicker()
        })
        bottomRow.addView(makeActionBtn("Cách (Thái Sơn La)", 3.2f, primary = true) {
            currentInputConnection?.commitText(" ", 1)
        })
        bottomRow.addView(makeActionBtn("⌫", 1.3f) {
            currentInputConnection?.deleteSurroundingText(1, 0)
        })
        bottomRow.addView(makeActionBtn("↵", 1.2f) {
            currentInputConnection?.commitText("\n", 1)
        })
        rootLayout.addView(bottomRow)

        refreshLayer()
        refreshSuggestions()
        return rootLayout
    }

    private fun refreshLayer() {
        val dp = resources.displayMetrics.density
        tabButtons.forEachIndexed { idx, btn ->
            val active = idx == currentLayer
            btn.background = makeRoundedBg(
                if (active) Color.parseColor("#1B3B5A") else Color.WHITE,
                (8 * dp)
            )
            btn.setTextColor(if (active) Color.WHITE else Color.parseColor("#1C2430"))
        }

        gridContainer.removeAllViews()
        val items = when (currentLayer) {
            0 -> lowConsonants
            1 -> highConsonants
            2 -> vowelsAndSpecial
            else -> digitsAndPunct
        }

        val cols = 6
        val rows = (items.size + cols - 1) / cols
        for (r in 0 until rows) {
            val rowLayout = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                layoutParams = LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT,
                    (46 * dp).toInt()
                ).apply { bottomMargin = (4 * dp).toInt() }
            }
            for (c in 0 until cols) {
                val pos = r * cols + c
                if (pos >= items.size) break
                val (glyph, hint) = items[pos]
                val keyBtn = Button(this).apply {
                    text = if (hint.isNotEmpty()) "$glyph\n$hint" else glyph
                    isAllCaps = false
                    typeface = if (currentLayer == 3) Typeface.DEFAULT_BOLD else taiTypeface
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, if (currentLayer == 3) 15f else 15.5f)
                    setLineSpacing(0f, 0.85f)
                    gravity = Gravity.CENTER
                    setPadding(2, 2, 2, 2)
                    setTextColor(Color.parseColor("#1C2430"))
                    background = makeRoundedBg(Color.WHITE, 7 * dp)
                    layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f).apply {
                        marginEnd = if (c < cols - 1) (4 * dp).toInt() else 0
                    }
                    setOnClickListener {
                        currentInputConnection?.commitText(glyph, 1)
                        if (currentLayer != 3) {
                            currentPrefix += glyph
                            refreshSuggestions()
                        }
                    }
                }
                rowLayout.addView(keyBtn)
            }
            gridContainer.addView(rowLayout)
        }
    }

    private fun makeActionBtn(label: String, weight: Float, primary: Boolean = false, onClick: () -> Unit): Button {
        val dp = resources.displayMetrics.density
        return Button(this).apply {
            text = label
            isAllCaps = false
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            setTextColor(if (primary) Color.WHITE else Color.parseColor("#1C2430"))
            background = makeRoundedBg(
                if (primary) Color.parseColor("#1B3B5A") else Color.WHITE,
                8 * dp
            )
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, weight).apply {
                marginEnd = (4 * dp).toInt()
            }
            setOnClickListener { onClick() }
        }
    }

    private fun refreshSuggestions() {
        val dp = resources.displayMetrics.density
        suggestionRow.removeAllViews()
        val matches = if (currentPrefix.isEmpty()) {
            commonWords.take(8)
        } else {
            val filtered = commonWords.filter { it.first.startsWith(currentPrefix) }
            if (filtered.isNotEmpty()) filtered.take(8) else commonWords.take(6)
        }
        for ((wordTai, roman) in matches) {
            val chip = Button(this).apply {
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
                ).apply { marginEnd = (5 * dp).toInt() }
                setOnClickListener {
                    if (currentPrefix.isNotEmpty() && wordTai.startsWith(currentPrefix)) {
                        val rest = wordTai.substring(currentPrefix.length)
                        currentInputConnection?.commitText("$rest ", 1)
                    } else {
                        currentInputConnection?.commitText("$wordTai ", 1)
                    }
                    currentPrefix = ""
                    refreshSuggestions()
                }
            }
            suggestionRow.addView(chip)
        }
    }

    private fun makeRoundedBg(color: Int, radius: Float): GradientDrawable {
        return GradientDrawable().apply {
            setColor(color)
            cornerRadius = radius
            setStroke(1, Color.parseColor("#CFD6DF"))
        }
    }
}
