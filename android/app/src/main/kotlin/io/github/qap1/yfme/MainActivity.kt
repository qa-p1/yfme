package io.github.qap1.yfme

import android.content.Context
import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

// Asking for the finger or the face needs a FragmentActivity.
class MainActivity : FlutterFragmentActivity() {
    override fun getCachedEngineId(): String = Yfme.ENGINE

    override fun onCreate(savedInstanceState: Bundle?) {
        Yfme.start(this)
        super.onCreate(savedInstanceState)
        open = this
        if (savedInstanceState == null) go(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        go(intent)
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
        takeBack()
    }

    /** Sharing from another app showed yfme there meanwhile. An activity that lost the engine gets it back only by a new start. */
    fun takeBack() {
        if (Yfme.host === this || isFinishing || isDestroyed) return
        // Without the link or the page it was once opened with, which would open again.
        intent = Intent(this, MainActivity::class.java)
        recreate()
    }

    override fun onResume() {
        super.onResume()
        Asking.back()
    }

    override fun onDestroy() {
        if (open === this) open = null
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        Asking.answered(requestCode)
    }

    @Deprecated("Flutter's own activity still uses it")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == Film.ASK) Film.answered(this, resultCode, data)
    }

    private fun go(intent: Intent?) {
        val route = intent?.getStringExtra(ROUTE) ?: return
        // Any app can start this activity, so only pages that do nothing by themselves.
        if (route in PAGES || THING.matches(route)) Yfme.tell(this, "open", mapOf("route" to route))
    }

    companion object {
        private const val ROUTE = "route"
        private val PAGES = setOf("/chat", "/clipboard", "/drop", "/note", "/remember", "/scan", "/search", "/voice")
        private val THING = Regex("/thing/[0-9a-zA-Z_-]{1,64}")

        /** The yfme that is open, in front or behind. */
        var open: MainActivity? = null
            private set

        fun at(context: Context, route: String): Intent = Intent(context, MainActivity::class.java)
            .setAction("io.github.qap1.yfme.$route")
            .putExtra(ROUTE, route)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
    }
}
