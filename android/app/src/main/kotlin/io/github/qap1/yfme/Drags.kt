package io.github.qap1.yfme

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ClipData
import android.content.Context
import android.graphics.Canvas
import android.graphics.Point
import android.view.DragEvent
import android.view.View
import android.view.View.MeasureSpec
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Dragging to other apps beside yfme, and from them, for `lib/system/drag_out.dart`, where the contract is written. */
@SuppressLint("StaticFieldLeak") // Only while the activity shows yfme: Yfme.host.
object Drags : MethodChannel.MethodCallHandler, View.OnDragListener {
    private lateinit var channel: MethodChannel

    fun attach(channel: MethodChannel) {
        this.channel = channel
        channel.setMethodCallHandler(this)
    }

    /**
     * Whatever is dropped anywhere on this window. The package `desktop_drop` puts a listener of its own on the same view when the engine
     * comes to the activity, and there can be only one. `Yfme.shows` is called after that, so this one stays.
     */
    fun on(a: Activity) {
        a.findViewById<View>(android.R.id.content)?.setOnDragListener(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "start") return result.notImplemented()
        val a = Yfme.host ?: return result.success(false)
        val view = a.findViewById<View>(android.R.id.content) ?: return result.success(false)
        val clip = try {
            clip(a, call.argument<List<String>>("files").orEmpty(), call.argument<String>("text"))
        } catch (e: IllegalArgumentException) {
            Yfme.warn("a file that cannot be handed on", e)
            null
        } ?: return result.success(false)
        // The app it is dropped on may read these files, and no other.
        val flags = View.DRAG_FLAG_GLOBAL or View.DRAG_FLAG_GLOBAL_URI_READ
        val ok = try {
            view.startDragAndDrop(clip, Shadow(a, call.argument<String>("title").orEmpty()), this, flags)
        } catch (e: Exception) {
            // More than a megabyte of text does not go through.
            Yfme.warn("dragging", e)
            false
        }
        result.success(ok)
    }

    private fun clip(a: Activity, files: List<String>, text: String?): ClipData? =
        if (files.isEmpty()) text?.let { ClipData.newPlainText("yfme", it) } else Clip.of(a, files)

    override fun onDrag(v: View, e: DragEvent): Boolean {
        // yfme does not take in what is its own.
        val own = e.localState === this
        when (e.action) {
            DragEvent.ACTION_DROP -> return !own && drop(e)
            DragEvent.ACTION_DRAG_ENDED -> if (own) channel.invokeMethod("over", null)
        }
        // Its own is listened to all the same, to hear when it ends.
        return true
    }

    private fun drop(e: DragEvent): Boolean {
        val a = Yfme.host ?: return false
        val clip = e.clipData ?: return false
        // The files can be read only as long as this is held, or once they are open.
        val may = a.requestDragAndDropPermissions(e)
        Yfme.work.execute {
            val all = try {
                Incoming.dropped(a.applicationContext, clip)
            } catch (x: Exception) {
                Yfme.warn("what was dropped", x)
                null
            }
            Yfme.main.post {
                may?.release()
                if (all != null) Shares.came(all)
            }
        }
        return true
    }

    /** A small card with the name of it, because Flutter's own picture cannot be drawn into another window. */
    private class Shadow(context: Context, title: String) : View.DragShadowBuilder() {
        private val card = Look.text(context, 15f, context.getColor(R.color.night_ink), 600).apply {
            text = title.take(80)
            val x = Look.px(context, 16f)
            val y = Look.px(context, 12f)
            setPadding(x, y, x, y)
            background = Look.box(context.getColor(R.color.night_page), Look.px(context, 14f).toFloat())
            val most = MeasureSpec.makeMeasureSpec(Look.px(context, 260f), MeasureSpec.AT_MOST)
            measure(most, MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED))
            layout(0, 0, measuredWidth, measuredHeight)
        }

        override fun onProvideShadowMetrics(size: Point, touch: Point) {
            size.set(card.measuredWidth.coerceAtLeast(1), card.measuredHeight.coerceAtLeast(1))
            // Above the finger, so that it can be read.
            touch.set(size.x / 2, size.y)
        }

        override fun onDrawShadow(canvas: Canvas) = card.draw(canvas)
    }
}
