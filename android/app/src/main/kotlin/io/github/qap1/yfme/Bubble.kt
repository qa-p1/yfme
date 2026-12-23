package io.github.qap1.yfme

import android.annotation.SuppressLint
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.abs

/** The round thing over other apps. A tap opens its three rows, and what another device copied shows beside it for a moment. */
class Bubble : Service() {
    private lateinit var windows: WindowManager
    private var ball: View? = null
    private var beside: View? = null
    private val at = place(WindowManager.LayoutParams.WRAP_CONTENT).apply { gravity = Gravity.TOP or Gravity.START }
    private val less = Runnable(::close)

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        here = this
        windows = getSystemService(WindowManager::class.java)
        // Android 15 lets it go on from behind only when the bubble is there already.
        val there = draw()
        Notices.channel(this, CHANNEL, R.string.bubble_channel, NotificationManager.IMPORTANCE_MIN)
        val n = Notices.quiet(this, CHANNEL, R.string.bubble_title, R.string.bubble_text, R.drawable.ic_stat_yfme)
            .setContentIntent(Notices.page(this, "/chat"))
            .addAction(Notices.button(this, R.string.bubble_send, Notices.send(this)))
            .addAction(Notices.button(this, R.string.bubble_hide, Notices.stop(this, Stops.BUBBLE)))
            .build()
        val stays = Notices.stay(this, ID, n, Notices.special)
        // It may have been switched off again before it was there.
        if (!there || !stays || !Yfme.kept(this).getBoolean("bubble", false)) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    private fun place(width: Int) = WindowManager.LayoutParams(
        width,
        WindowManager.LayoutParams.WRAP_CONTENT,
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
        },
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or
            WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH,
        PixelFormat.TRANSLUCENT,
    )

    private fun size(): Pair<Int, Int> {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val b = windows.currentWindowMetrics.bounds
            return b.width() to b.height()
        }
        return resources.displayMetrics.let { it.widthPixels to it.heightPixels }
    }

    private fun draw(): Boolean {
        if (ball != null) return true
        if (!Settings.canDrawOverlays(this)) return false
        val side = Look.px(this, SIZE)
        val v = Look.icon(this, R.drawable.ph_bubble, getColor(R.color.night_accent), getString(R.string.bubble_label), 28f).apply {
            val pad = (side - Look.px(context, 28f)) / 2
            setPadding(pad, pad, pad, pad)
            background = Look.box(getColor(R.color.icon_tile), side / 2f)
            elevation = Look.px(context, 6f).toFloat()
            layoutParams = FrameLayout.LayoutParams(side, side)
        }
        val (w, h) = size()
        val kept = Yfme.kept(this)
        at.width = side
        at.height = side
        at.x = if (kept.getBoolean("bubble_left", false)) edge() else w - side - edge()
        at.y = (h * kept.getFloat("bubble_y", .62f)).toInt()
        move(v)
        v.setOnClickListener { if (beside == null || beside?.tag == SAID) menu() else close() }
        return try {
            windows.addView(v, at)
            ball = v
            true
        } catch (e: Exception) {
            Yfme.warn("the bubble", e)
            false
        }
    }

    private fun edge() = Look.px(this, 8f)

    @SuppressLint("ClickableViewAccessibility") // A touch that did not move is given on as a click.
    private fun move(v: View) {
        val far = ViewConfiguration.get(this).scaledTouchSlop
        var x = 0f
        var y = 0f
        var fromX = 0
        var fromY = 0
        var moves = false
        v.setOnTouchListener { _, e ->
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    x = e.rawX
                    y = e.rawY
                    fromX = at.x
                    fromY = at.y
                    moves = false
                }
                MotionEvent.ACTION_MOVE -> {
                    if (!moves && abs(e.rawX - x) < far && abs(e.rawY - y) < far) return@setOnTouchListener true
                    if (!moves) close()
                    moves = true
                    at.x = fromX + (e.rawX - x).toInt()
                    at.y = fromY + (e.rawY - y).toInt()
                    update(v)
                }
                MotionEvent.ACTION_UP -> if (moves) settle(v) else v.performClick()
                MotionEvent.ACTION_CANCEL -> if (moves) settle(v)
            }
            true
        }
    }

    /** To the nearer side, and never off the screen. */
    private fun settle(v: View) {
        val (w, h) = size()
        val side = Look.px(this, SIZE)
        val left = at.x + side / 2 < w / 2
        at.x = if (left) edge() else w - side - edge()
        at.y = at.y.coerceIn(Look.px(this, 32f), maxOf(h - side - Look.px(this, 48f), Look.px(this, 32f)))
        update(v)
        Yfme.kept(this).edit().putBoolean("bubble_left", left).putFloat("bubble_y", at.y / h.toFloat()).apply()
    }

    private fun update(v: View) = try {
        windows.updateViewLayout(v, at)
    } catch (e: IllegalArgumentException) {
        Yfme.warn("the bubble is gone", e)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        close()
        val (w, h) = size()
        val kept = Yfme.kept(this)
        at.x = if (kept.getBoolean("bubble_left", false)) edge() else w - Look.px(this, SIZE) - edge()
        at.y = (h * kept.getFloat("bubble_y", .62f)).toInt()
        ball?.let(::update)
    }

    private fun card() = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = Look.box(getColor(R.color.surface), Look.px(context, 22f).toFloat())
        elevation = Look.px(context, 6f).toFloat()
        clipToOutline = true
        // A touch anywhere else closes it.
        setOnTouchListener { _, e ->
            if (e.actionMasked == MotionEvent.ACTION_OUTSIDE) close()
            false
        }
    }

    private fun words(text: String, weight: Int, lines: Int): TextView = Look.text(this, 15f, getColor(R.color.ink), weight, lines).apply {
        this.text = text
        gravity = Gravity.CENTER_VERTICAL
        minHeight = Look.px(context, 48f)
        setPadding(Look.px(context, 16f), Look.px(context, 8f), Look.px(context, 16f), Look.px(context, 8f))
        background = Look.pressable(getColor(R.color.surface), 0f, getColor(R.color.line))
    }

    private fun menu() {
        val card = card()
        fun row(text: Int, does: () -> Unit) = card.addView(words(getString(text), 600, 2).apply {
            setOnClickListener {
                close()
                does()
            }
        })
        row(R.string.bubble_send) { startActivity(ClipActivity.intent(this)) }
        row(R.string.bubble_drop) { startActivity(MainActivity.at(this, "/drop")) }
        row(R.string.bubble_hide) {
            Yfme.kept(this).edit().putBoolean("bubble", false).apply()
            hide(this)
        }
        show(card, 8000)
    }

    /** "Desk PC copied “pinecone-742”". It lies on this clipboard already. */
    private fun said(text: String) {
        val card = card()
        card.tag = SAID
        card.addView(words(text, 600, 3).apply {
            setOnClickListener { close() }
        })
        show(card, 4000)
    }

    private fun show(card: View, wait: Long) {
        close()
        val side = Look.px(this, SIZE)
        val gap = Look.px(this, 10f)
        val (w, h) = size()
        val width = minOf(w - side - 2 * edge() - 2 * gap, Look.px(this, 250f))
        val left = at.x + side / 2 < w / 2
        val p = place(width).apply {
            gravity = Gravity.TOP or Gravity.START
            x = if (left) at.x + side + gap else at.x - gap - width
        }
        card.measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY), View.MeasureSpec.UNSPECIFIED)
        p.y = (at.y + side / 2 - card.measuredHeight / 2).coerceIn(gap, maxOf(h - card.measuredHeight - gap, gap))
        try {
            windows.addView(card, p)
            beside = card
            Yfme.main.postDelayed(less, wait)
        } catch (e: Exception) {
            Yfme.warn("beside the bubble", e)
        }
    }

    private fun close() {
        Yfme.main.removeCallbacks(less)
        beside?.let(::take)
        beside = null
    }

    private fun take(v: View) = try {
        windows.removeView(v)
    } catch (e: IllegalArgumentException) {
        Yfme.warn("the bubble was gone already", e)
    }

    override fun onDestroy() {
        close()
        ball?.let(::take)
        ball = null
        if (here === this) here = null
        super.onDestroy()
    }

    companion object {
        private const val ID = 72
        private const val CHANNEL = "bubble"
        private const val SIZE = 60f
        private const val SAID = "said"

        @SuppressLint("StaticFieldLeak") // Taken away in `onDestroy`.
        private var here: Bubble? = null

        fun show(context: Context) {
            if (Settings.canDrawOverlays(context)) Notices.start(context, Intent(context, Bubble::class.java))
        }

        /** After "bubble" is written down as off. One that is not there yet ends itself: Android ends the app when it is stopped earlier. */
        fun hide(context: Context) {
            if (here != null) context.stopService(Intent(context, Bubble::class.java))
        }

        /** Something from another device is on the clipboard now. */
        fun say(text: String) {
            here?.said(text)
        }
    }
}
