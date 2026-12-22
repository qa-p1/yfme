package io.github.qap1.yfme

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build

/** The system's own questions, one at a time. */
object Asking {
    private const val CODE = 4701
    private var then: (() -> Unit)? = null
    private var page = false
    private var away = false

    /** The older way, which knows no other answer than the last one. */
    fun may(context: Context, right: String): Boolean =
        context.checkSelfPermission(right) == PackageManager.PERMISSION_GRANTED

    /** Android 13 asks before an app may show notifications. */
    fun mayTell(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || may(context, android.Manifest.permission.POST_NOTIFICATIONS)

    /** Asks for a permission. Without a page to ask on, nothing changes. */
    fun right(a: Activity?, right: String, then: () -> Unit) {
        if (a == null || may(a, right)) return then()
        begin(then, page = false)
        a.requestPermissions(arrayOf(right), CODE)
    }

    /** Opens a page of the settings and goes on when the person is back. */
    fun page(a: Activity?, intent: Intent, then: () -> Unit) {
        if (a == null) return then()
        begin(then, page = true)
        try {
            a.startActivity(intent)
        } catch (e: Exception) {
            Yfme.warn("a page of the settings", e)
            end()
        }
    }

    private fun begin(next: () -> Unit, page: Boolean) {
        end()
        then = next
        this.page = page
        away = false
        // The page of yfme is still in front for a moment.
        if (page) Yfme.main.postDelayed({ away = true }, 400)
    }

    private fun end() {
        val now = then
        then = null
        now?.invoke()
    }

    fun answered(code: Int) {
        if (code == CODE && !page) end()
    }

    fun back() {
        if (page && away) end()
    }
}
