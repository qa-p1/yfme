package io.github.qap1.yfme

import android.annotation.SuppressLint
import android.content.Context
import android.text.format.DateUtils
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import java.text.Normalizer

/** The keyboard as in `prototype/screens/Keyboard.png`: the row of buttons, the list in two columns, and the keys below. */
@SuppressLint("ViewConstructor") // Made only by the keyboard itself.
class KeysView(context: Context, private val does: Does) : LinearLayout(context) {
    interface Does {
        fun paste(line: CopyLine)
        fun type(text: String)
        fun delete()
        fun enter()

        /** Back to the usual keyboard. */
        fun usual()

        /** Android's list of keyboards. */
        fun choose()
    }

    private enum class Part(val icon: Int, val label: Int) {
        COPIES(R.drawable.ph_clipboard, R.string.key_copies),
        PINS(R.drawable.ph_star, R.string.key_pins),
        REELS(R.drawable.ph_film, R.string.key_reels),
        SEARCH(R.drawable.ph_search, R.string.key_search),
        LETTERS(R.drawable.ph_keyboard, R.string.key_letters),
    }

    private val ink = context.getColor(R.color.ink)
    private val soft = context.getColor(R.color.ink_soft)
    private val surface = context.getColor(R.color.surface)
    private val raised = context.getColor(R.color.raised)
    private val line = context.getColor(R.color.line)

    private var part = Part.COPIES
    private var copies = emptyList<CopyLine>()
    private var reels = emptyList<CopyLine>()
    private var sought = ""
    private var capitals = false
    private var signs = false

    private val tabs = Part.entries.associateWith(::tab)
    private val field = Look.text(context, 15f, ink, 430).apply {
        gravity = Gravity.CENTER_VERTICAL
        background = Look.box(surface, dp(16f).toFloat())
        setPadding(dp(14f), 0, dp(14f), 0)
        minHeight = dp(40f)
    }
    private val list = LinearLayout(context).apply { orientation = VERTICAL }
    private val lists = ScrollView(context).apply {
        isVerticalScrollBarEnabled = false
        addView(list, LayoutParams(MATCH_PARENT, WRAP_CONTENT))
    }
    private val letters = LinearLayout(context).apply { orientation = VERTICAL }
    private val last = LinearLayout(context)

    init {
        orientation = VERTICAL
        setBackgroundColor(line)
        setPadding(dp(10f), dp(10f), dp(10f), dp(10f))
        // Below lie the system's own keys, or its line for swiping.
        setOnApplyWindowInsetsListener { _, i ->
            @Suppress("DEPRECATION") val below = i.systemWindowInsetBottom
            setPadding(dp(10f), dp(10f), dp(10f), dp(10f) + below)
            i
        }
        addView(LinearLayout(context).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8f), 0, dp(8f), 0)
            addView(Look.wordmark(context, ink, context.getColor(R.color.accent), 18f))
            addView(View(context), LayoutParams(0, 1, 1f))
            for (t in tabs.values) addView(t, LayoutParams(dp(40f), dp(40f)))
        }, LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        addView(field, LayoutParams(MATCH_PARENT, dp(40f)).apply { topMargin = dp(8f) })
        addView(lists, LayoutParams(MATCH_PARENT, dp(LIST)).apply { topMargin = dp(8f) })
        addView(letters, LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { topMargin = dp(8f) })
        addView(last, LayoutParams(MATCH_PARENT, dp(44f)).apply { topMargin = dp(8f) })
        keys()
        draw()
    }

    private fun dp(v: Float) = Look.px(context, v)

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        requestApplyInsets()
    }

    private fun tab(p: Part): ImageView = Look.icon(context, p.icon, ink, context.getString(p.label)).apply {
        setOnClickListener {
            Look.tick(it)
            // The second tap on the glass or the letters closes them.
            part = if (part == p && (p == Part.SEARCH || p == Part.LETTERS)) Part.COPIES else p
            sought = ""
            draw()
        }
    }


    /** Put away: nothing that was looked for stays. */
    fun rest() {
        sought = ""
        part = Part.COPIES
        capitals = false
        signs = false
        draw()
    }

    fun fill(copies: List<CopyLine>, reels: List<CopyLine>) {
        this.copies = copies
        this.reels = reels
        drawList()
    }

    private fun draw() {
        for ((p, t) in tabs) {
            t.isSelected = p == part
            t.background = if (p == part) Look.pressable(raised, dp(20f).toFloat(), surface) else Look.pressable(0, dp(20f).toFloat(), surface)
        }
        val writes = part == Part.SEARCH || part == Part.LETTERS
        field.visibility = if (part == Part.SEARCH) VISIBLE else GONE
        lists.visibility = if (part == Part.LETTERS) GONE else VISIBLE
        lists.layoutParams = (lists.layoutParams as LayoutParams).apply { height = dp(if (part == Part.SEARCH) 74f else LIST) }
        letters.visibility = if (writes) VISIBLE else GONE
        if (writes) drawLetters()
        drawList()
    }

    // ---- the list ----

    private fun drawList() {
        field.text = sought.ifEmpty { context.getString(R.string.key_search) }
        field.setTextColor(if (sought.isEmpty()) soft else ink)
        // Pinned ones come first in the file. The last copy is what most people want.
        val newest = copies.sortedByDescending { it.at }
        val (lines, empty) = when (part) {
            Part.PINS -> copies.filter { it.pinned } to R.string.keys_no_pins
            Part.REELS -> reels to R.string.keys_no_reels
            Part.SEARCH -> (if (sought.isEmpty()) newest else (newest + reels).filter { fits(it, sought) }) to R.string.keys_not_found
            else -> (newest.take(1) + newest.drop(1).sortedByDescending { it.pinned }) to R.string.keys_empty
        }
        list.removeAllViews()
        if (lines.isEmpty()) {
            list.addView(Look.text(context, 14f, soft, 430, 4).apply {
                text = context.getString(if (part == Part.SEARCH && sought.isEmpty()) R.string.keys_empty else empty)
                setPadding(dp(8f), dp(12f), dp(8f), dp(12f))
            })
            return
        }
        for ((i, two) in lines.chunked(2).withIndex()) {
            val row = LinearLayout(context)
            row.addView(tile(two[0]), LayoutParams(0, dp(TILE), 1f))
            val second = two.getOrNull(1)?.let(::tile) ?: View(context)
            row.addView(second, LayoutParams(0, dp(TILE), 1f).apply { marginStart = dp(8f) })
            list.addView(row, LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { if (i > 0) topMargin = dp(8f) })
        }
    }

    /** Every word from its start, without accents, as the search in yfme does. */
    private fun fits(l: CopyLine, words: String): Boolean {
        val all = plain("${l.title} ${l.text.take(1000)} ${l.by}").split(SPLIT)
        return plain(words).split(SPLIT).filter { it.isNotEmpty() }.all { w -> all.any { it.startsWith(w) } }
    }

    private fun plain(s: String) = Normalizer.normalize(s, Normalizer.Form.NFD).replace(ACCENTS, "").lowercase()

    private fun tile(l: CopyLine): View = LinearLayout(context).apply {
        orientation = VERTICAL
        background = Look.pressable(surface, dp(16f).toFloat(), line)
        setPadding(dp(12f), dp(10f), dp(12f), dp(10f))
        isClickable = true
        addView(Look.text(context, 14f, ink, 600, 2).apply { text = l.title }, LayoutParams(MATCH_PARENT, 0, 1f))
        val about = if (l.pinned) {
            context.getString(R.string.keys_pinned)
        } else if (l.by.isEmpty()) {
            ago(l.at)
        } else {
            context.getString(R.string.by_when, l.by, ago(l.at))
        }
        addView(Look.text(context, 12f, soft, 560).apply { text = about })
        contentDescription = "${l.title}, $about"
        setOnClickListener {
            Look.tick(it)
            does.paste(l)
        }
    }

    private fun ago(at: Long): String {
        val gone = (System.currentTimeMillis() - at).coerceAtLeast(0)
        return when {
            gone < DateUtils.MINUTE_IN_MILLIS -> context.getString(R.string.now)
            gone < DateUtils.HOUR_IN_MILLIS -> context.getString(R.string.minutes, (gone / DateUtils.MINUTE_IN_MILLIS).toInt())
            gone < DateUtils.DAY_IN_MILLIS -> context.getString(R.string.hours, (gone / DateUtils.HOUR_IN_MILLIS).toInt())
            else -> context.getString(R.string.days, (gone / DateUtils.DAY_IN_MILLIS).toInt())
        }
    }

    // ---- the keys ----

    private fun key(v: View, back: Int, wide: Float, first: Boolean = false, tap: () -> Unit) {
        v.background = Look.pressable(back, dp(9f).toFloat(), line)
        v.setOnClickListener {
            Look.tick(it)
            tap()
        }
        last.addView(v, LayoutParams(0, MATCH_PARENT, wide).apply { if (!first) marginStart = dp(6f) })
    }

    private fun word(text: Int, label: Int) = Look.text(context, 18f, ink, 430).apply {
        setText(text)
        gravity = Gravity.CENTER
        contentDescription = context.getString(label)
    }

    private fun keys() {
        key(word(R.string.key_abc, R.string.key_usual).apply {
            setOnLongClickListener {
                does.choose()
                true
            }
        }, raised, 1.4f, first = true) { does.usual() }
        key(word(R.string.key_space, R.string.key_space), surface, 5f) { write(" ") }
        val back = Look.icon(context, R.drawable.ph_backspace, ink, context.getString(R.string.key_delete), 22f)
        key(back, raised, 1.4f) { less() }
        again(back)
        val e = Look.icon(context, R.drawable.ph_enter, ink, context.getString(R.string.key_enter), 22f)
        key(e, raised, 1.4f) { if (part == Part.SEARCH) found() else does.enter() }
    }

    /** Held down it goes on, faster than a finger could. */
    @SuppressLint("ClickableViewAccessibility") // The click itself stays as it is.
    private fun again(v: View) {
        val more = object : Runnable {
            override fun run() {
                less()
                Yfme.main.postDelayed(this, 60)
            }
        }
        v.setOnTouchListener { _, e ->
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> Yfme.main.postDelayed(more, 450)
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> Yfme.main.removeCallbacks(more)
            }
            false
        }
        v.addOnAttachStateChangeListener(object : OnAttachStateChangeListener {
            override fun onViewAttachedToWindow(v: View) = Unit
            override fun onViewDetachedFromWindow(v: View) = Yfme.main.removeCallbacks(more)
        })
    }

    /** Into the field of the other app, or into the search. */
    private fun write(s: String) {
        if (part == Part.SEARCH) {
            sought += s
            drawList()
        } else {
            does.type(s)
        }
        if (capitals) {
            capitals = false
            drawLetters()
        }
    }

    private fun less() {
        if (part != Part.SEARCH) return does.delete()
        if (sought.isEmpty()) return
        sought = sought.substring(0, sought.offsetByCodePoints(sought.length, -1))
        drawList()
    }

    /** Enter takes the first one that was found. */
    private fun found() {
        val newest = (copies.sortedByDescending { it.at } + reels).firstOrNull { sought.isNotEmpty() && fits(it, sought) } ?: return
        does.paste(newest)
    }

    private fun drawLetters() {
        letters.removeAllViews()
        val rows = if (signs) SIGNS else LETTERS
        for ((n, r) in rows.withIndex()) {
            val row = LinearLayout(context).apply { gravity = Gravity.CENTER }
            if (n == 2) row.addView(small(if (signs) "=" else null) { if (signs) write("=") else turn() }, side(false))
            for (c in r) {
                val s = if (capitals) c.uppercase() else "$c"
                row.addView(Look.text(context, 20f, ink, 430).apply {
                    text = s
                    gravity = Gravity.CENTER
                    background = Look.pressable(surface, dp(8f).toFloat(), line)
                    setOnClickListener {
                        Look.tick(it)
                        write(s)
                    }
                }, LayoutParams(0, dp(42f), 1f).apply { marginStart = dp(2.5f); marginEnd = dp(2.5f) })
            }
            if (n == 2) {
                row.addView(small(if (signs) "abc" else "?1") {
                    signs = !signs
                    drawLetters()
                }, side(true))
            }
            // The middle row is shorter, as people know it.
            if (n == 1 && !signs) row.setPadding(dp(16f), 0, dp(16f), 0)
            letters.addView(row, LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { if (n > 0) topMargin = dp(6f) })
        }
    }

    private fun side(end: Boolean) = LayoutParams(0, dp(42f), 1.5f).apply { if (end) marginStart = dp(6f) else marginEnd = dp(6f) }

    private fun turn() {
        capitals = !capitals
        drawLetters()
    }

    /** A key beside the letters. Without [text] it is the one for capitals. */
    private fun small(text: String?, tap: () -> Unit): View {
        val v = if (text == null) {
            Look.icon(context, R.drawable.ph_send, ink, context.getString(R.string.key_capitals), 20f).apply { isSelected = capitals }
        } else {
            Look.text(context, 16f, ink, 430).apply {
                this.text = text
                gravity = Gravity.CENTER
            }
        }
        v.background = Look.pressable(if (text == null && capitals) surface else raised, dp(8f).toFloat(), surface)
        v.setOnClickListener {
            Look.tick(it)
            tap()
        }
        return v
    }

    private companion object {
        const val TILE = 74f

        /** Two rows of the list and the space between them. */
        const val LIST = 2 * TILE + 8f
        val LETTERS = listOf("qwertyuiop", "asdfghjkl", "zxcvbnm")
        val SIGNS = listOf("1234567890", "@#€_&-+()/", "*\"':;!?.,")
        val SPLIT = Regex("[^\\p{L}\\p{N}]+")
        val ACCENTS = Regex("\\p{M}+")
    }
}
