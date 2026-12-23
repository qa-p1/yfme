package io.github.qap1.yfme

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.SharedPreferences
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * The one yfme of this process. Its engine shows itself in [MainActivity] or, over another app, in [ShareActivity], and goes on
 * without either. So sharing opens at once, and there is never a second one that saves the same link again.
 */
@SuppressLint("StaticFieldLeak") // It lives as long as the process does, with the application's context.
object Yfme {
    const val ENGINE = "yfme"
    private const val TAG = "yfme"

    val main = Handler(Looper.getMainLooper())

    /** Reading and copying, away from the screen. */
    val work: ExecutorService = Executors.newCachedThreadPool()

    private var engine: FlutterEngine? = null
    private var phone: MethodChannel? = null

    /** What the phone tells before Dart listens. */
    private val waiting = ArrayDeque<Pair<String, Map<String, Any?>>>()
    private var listening = false

    /** The activity that shows the engine now. */
    var host: Activity? = null
        private set

    /** No screenshots, and nothing in the list of apps. */
    var secure = false
        set(on) {
            field = on
            host?.let(::cover)
        }

    /** The engine, started when there is none. Only on the main thread. */
    fun start(context: Context): FlutterEngine {
        engine?.let { return it }
        val app = context.applicationContext
        val e = FlutterEngine(app)
        val messages = e.dartExecutor.binaryMessenger
        phone = MethodChannel(messages, "yfme/phone").also { it.setMethodCallHandler(Phone(app)) }
        Shares.attach(app, MethodChannel(messages, "io.github.qap1.yfme/share"))
        Voice.attach(app, MethodChannel(messages, "io.github.qap1.yfme/microphone"))
        Drags.attach(MethodChannel(messages, "io.github.qap1.yfme/drag"))
        Film.attach(app, MethodChannel(messages, "io.github.qap1.yfme/screen"))
        e.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        FlutterEngineCache.getInstance().put(ENGINE, e)
        engine = e
        return e
    }

    val runs get() = engine != null

    /** Tells Dart something. It starts yfme for it when it does not run. */
    fun tell(context: Context, what: String, about: Map<String, Any?> = emptyMap()) {
        val app = context.applicationContext
        main.post {
            start(app)
            if (listening) {
                phone?.invokeMethod(what, about)
            } else if (waiting.size < 50) {
                waiting.add(what to about)
            }
        }
    }

    /** Asks Dart for something. [then] gets null when yfme does not run or does not know. */
    fun ask(what: String, about: Map<String, Any?>, then: (Any?) -> Unit) = main.post {
        val to = phone
        if (to == null || !listening) return@post then(null)
        to.invokeMethod(what, about, object : MethodChannel.Result {
            override fun success(result: Any?) = then(result)
            override fun error(code: String, message: String?, details: Any?) = then(null)
            override fun notImplemented() = then(null)
        })
    }

    /** Dart listens from now on. */
    fun listens() {
        listening = true
        // After the answer to `state`, during which this is called.
        main.post {
            while (waiting.isNotEmpty()) {
                val (what, about) = waiting.removeFirst()
                phone?.invokeMethod(what, about)
            }
        }
    }

    fun shows(a: Activity) {
        host = a
        cover(a)
        Drags.on(a)
    }

    fun leaves(a: Activity) {
        if (host === a) host = null
    }

    private fun cover(a: Activity) {
        val flag = WindowManager.LayoutParams.FLAG_SECURE
        if (secure) a.window.addFlags(flag) else a.window.clearFlags(flag)
    }

    /** What is switched on, for after a restart of the phone. */
    fun kept(context: Context): SharedPreferences = context.getSharedPreferences("phone", Context.MODE_PRIVATE)

    /** Never with what a person kept: only what did not work, and the kind of the problem. */
    fun warn(what: String, e: Throwable? = null) {
        Log.w(TAG, if (e == null) what else "$what: ${e.javaClass.simpleName}")
    }
}
