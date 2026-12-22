package io.github.qap1.yfme

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Typeface
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.os.Build
import android.util.TypedValue
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.View
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView

/** yfme's look for the few things that Android draws without Flutter: the keyboard, the bubble, the cover of Share. */
object Look {
    private const val FONT = "flutter_assets/packages/yf_kit/fonts/BricolageGrotesque.ttf"
    private val fonts = HashMap<Pair<Int, Int>, Typeface>()

    fun px(context: Context, dp: Float): Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, dp, context.resources.displayMetrics).toInt()

    /** The app's own font. Before Android 8 a font has only one weight, and there the system's bold helps out. */
    fun font(context: Context, weight: Int, width: Int = 100): Typeface = fonts.getOrPut(weight to width) {
        val plain = if (weight >= 600) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return@getOrPut plain
        try {
            Typeface.Builder(context.assets, FONT).setFontVariationSettings("'wght' $weight, 'wdth' $width").build() ?: plain
        } catch (_: RuntimeException) {
            plain
        }
    }

    fun text(context: Context, size: Float, colour: Int, weight: Int, lines: Int = 1): TextView = TextView(context).apply {
        setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        setTextColor(colour)
        typeface = font(context, weight)
        maxLines = lines
        ellipsize = android.text.TextUtils.TruncateAt.END
        includeFontPadding = false
    }

    fun wordmark(context: Context, ink: Int, dot: Int, size: Float): View = LinearLayout(context).apply {
        gravity = Gravity.BOTTOM
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        addView(text(context, size, ink, 780).apply {
            text = "yfme"
            typeface = font(context, 780, 76)
            letterSpacing = -.03f
        })
        val d = px(context, size * .39f)
        addView(View(context).apply { background = box(dot, d / 2f) }, LinearLayout.LayoutParams(d, d).apply {
            marginStart = px(context, 2f)
            bottomMargin = px(context, size * .2f)
        })
    }

    fun box(colour: Int, corner: Float): GradientDrawable = GradientDrawable().apply {
        setColor(colour)
        cornerRadius = corner
    }

    fun pressable(colour: Int, corner: Float, wave: Int): Drawable =
        RippleDrawable(ColorStateList.valueOf(wave), box(colour, corner), box(-1, corner))

    fun icon(context: Context, what: Int, colour: Int, label: String, size: Float = 19f): ImageView = ImageView(context).apply {
        setImageResource(what)
        imageTintList = ColorStateList.valueOf(colour)
        contentDescription = label
        scaleType = ImageView.ScaleType.CENTER
        minimumWidth = px(context, 40f)
        minimumHeight = px(context, 40f)
        adjustViewBounds = false
        // The drawings are 24 wide by themselves.
        scaleType = ImageView.ScaleType.FIT_CENTER
        val pad = px(context, (40f - size) / 2)
        setPadding(pad, pad, pad, pad)
    }

    fun tick(v: View) {
        v.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
    }
}
