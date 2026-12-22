package io.github.qap1.yfme

import android.content.Intent
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.widget.FrameLayout
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * The page Share, over the app that something is shared from. It borrows the engine from [MainActivity]. Until the page is there
 * it covers itself, so that nobody sees the page that yfme was left on.
 */
class ShareActivity : FlutterFragmentActivity() {
    private var cover: View? = null

    override fun getCachedEngineId(): String = Yfme.ENGINE

    override fun onCreate(savedInstanceState: Bundle?) {
        Yfme.start(this)
        super.onCreate(savedInstanceState)
        open = this
        val dark = getColor(R.color.night_page)
        cover = FrameLayout(this).apply {
            setBackgroundColor(dark)
            addView(
                Look.wordmark(context, getColor(R.color.night_ink), getColor(R.color.night_accent), 32f),
                FrameLayout.LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT, Gravity.CENTER),
            )
            // Nothing below may be touched before it can be seen.
            isClickable = true
        }.also { addContentView(it, LayoutParams(MATCH_PARENT, MATCH_PARENT)) }
        // A page that says why yfme does not start must be seen too.
        Yfme.main.postDelayed(::uncover, 6000)
        when {
            savedInstanceState == null -> take(intent)
            // Android ended yfme meanwhile, and with it what was shared.
            !Shares.waits -> finish()
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        take(intent)
    }

    private fun take(intent: Intent) = Yfme.work.execute {
        val all = try {
            Incoming.read(this, intent)
        } catch (e: Exception) {
            // An app may hand over anything.
            Yfme.warn("what was shared", e)
            null
        }
        Yfme.main.post { if (all == null) finish() else Shares.came(all) }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Yfme.shows(this)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        Yfme.leaves(this)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onStart() {
        super.onStart()
        // yfme itself was opened meanwhile and shows the page now.
        if (Yfme.host !== this) finish()
    }

    override fun onDestroy() {
        super.onDestroy()
        if (open === this) open = null
        // Only when yfme can be seen beside it, as on a tablet. Else it does this itself when it comes to the front.
        MainActivity.open?.let { if (it.lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) it.takeBack() }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        Asking.answered(requestCode)
    }

    fun uncover() {
        cover?.visibility = View.GONE
    }

    /** Back to the other app. */
    fun close() {
        cover?.visibility = View.VISIBLE
        finish()
    }

    companion object {
        var open: ShareActivity? = null
            private set
    }
}
