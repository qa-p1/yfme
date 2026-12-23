package io.github.qap1.yfme

import android.annotation.SuppressLint
import android.app.Activity
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaRecorder
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.IBinder
import android.util.DisplayMetrics
import android.view.WindowManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.max

/** Records the screen, for `lib/system/screen_recorder.dart`: `can`, `start {path}` and `stop`, and it tells `ended` by itself. */
@SuppressLint("StaticFieldLeak") // The application's context.
object Film : MethodChannel.MethodCallHandler {
    const val ASK = 4702
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private var path = ""
    private var started: MethodChannel.Result? = null
    private var stopped: MethodChannel.Result? = null

    fun attach(context: Context, channel: MethodChannel) {
        this.context = context
        this.channel = channel
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "can" -> result.success(true)
            "start" -> {
                val a = MainActivity.open
                if (a == null || FilmService.runs || started != null) return result.success(false)
                path = call.argument<String>("path") ?: return result.success(false)
                started = result
                // Android's own question. It comes each time.
                @Suppress("DEPRECATION")
                a.startActivityForResult(a.getSystemService(MediaProjectionManager::class.java).createScreenCaptureIntent(), ASK)
            }
            "stop" -> {
                if (!FilmService.runs || stopped != null) return result.success(null)
                stopped = result
                stop(context)
            }
            else -> result.notImplemented()
        }
    }

    fun answered(a: Activity, code: Int, data: Intent?) {
        if (code != Activity.RESULT_OK || data == null) return begun(false)
        val i = Intent(a, FilmService::class.java).putExtra("code", code).putExtra("data", data).putExtra("path", path)
        // The recording may begin only in a service that says so.
        if (!Notices.start(a, i)) begun(false)
    }

    fun begun(ok: Boolean) {
        started?.success(ok)
        started = null
    }

    fun stop(context: Context) {
        context.stopService(Intent(context, FilmService::class.java))
    }

    /** The film is whole. It may have been ended by the notification, or by Android's own button. */
    fun ended() {
        val asked = stopped
        stopped = null
        if (asked != null) asked.success(null) else channel.invokeMethod("ended", null)
    }
}

class FilmService : Service() {
    private var projection: MediaProjection? = null
    private var screen: VirtualDisplay? = null
    private var recorder: MediaRecorder? = null
    private var films = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Notices.channel(this, CHANNEL, R.string.film_channel, NotificationManager.IMPORTANCE_LOW)
        val n = Notices.quiet(this, CHANNEL, R.string.film_title, R.string.film_text, R.drawable.ic_stat_yfme, loud = true)
            .setUsesChronometer(true).setShowWhen(true)
            .addAction(Notices.button(this, R.string.stop, Notices.stop(this, Stops.FILM)))
            .build()
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION else 0
        val ok = Notices.stay(this, ID, n, type) && intent != null && begin(intent)
        Film.begun(ok)
        if (!ok) stopSelf()
        return START_NOT_STICKY
    }

    private fun begin(intent: Intent): Boolean {
        val data = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra("data", Intent::class.java)
        } else {
            @Suppress("DEPRECATION") intent.getParcelableExtra("data")
        } ?: return false
        val path = intent.getStringExtra("path") ?: return false
        return try {
            val p = getSystemService(MediaProjectionManager::class.java).getMediaProjection(intent.getIntExtra("code", 0), data) ?: return false
            projection = p
            // Android 14 wants somebody to listen. The person can end it in the status bar too.
            p.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() = stopSelf()
            }, Yfme.main)
            val (w, h, density) = size()
            val r = recorder(path, w, h)
            recorder = r
            screen = p.createVirtualDisplay("yfme", w, h, density, DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, r.surface, null, null)
            r.start()
            films = true
            runs = true
            true
        } catch (e: Exception) {
            Yfme.warn("recording the screen", e)
            false
        }
    }

    /** The screen as it is, but no more than any phone can write down while it goes on. Both sides are even. */
    private fun size(): Triple<Int, Int, Int> {
        val density = resources.configuration.densityDpi
        val windows = getSystemService(WindowManager::class.java)
        val (w, h) = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            windows.maximumWindowMetrics.bounds.let { it.width() to it.height() }
        } else {
            val m = DisplayMetrics()
            @Suppress("DEPRECATION") windows.defaultDisplay.getRealMetrics(m)
            m.widthPixels to m.heightPixels
        }
        val less = minOf(1f, 1920f / max(w, h))
        return Triple((w * less).toInt() / 2 * 2, (h * less).toInt() / 2 * 2, density)
    }

    private fun recorder(path: String, w: Int, h: Int): MediaRecorder {
        val r = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) MediaRecorder(this) else @Suppress("DEPRECATION") MediaRecorder()
        r.setVideoSource(MediaRecorder.VideoSource.SURFACE)
        r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
        r.setVideoEncoder(MediaRecorder.VideoEncoder.H264)
        r.setVideoSize(w, h)
        r.setVideoFrameRate(30)
        r.setVideoEncodingBitRate(8_000_000)
        r.setOutputFile(path)
        // The disk is full, or the picture did not come: end it, so that what is there can be played.
        r.setOnErrorListener { _, _, _ -> stopSelf() }
        r.prepare()
        return r
    }

    override fun onDestroy() {
        if (films) {
            try {
                recorder?.stop()
            } catch (e: RuntimeException) {
                // Ended in its first moment: there is no film.
                Yfme.warn("the film has no end", e)
            }
        }
        recorder?.release()
        screen?.release()
        projection?.stop()
        val was = films
        films = false
        runs = false
        super.onDestroy()
        if (was) Film.ended()
    }

    companion object {
        private const val ID = 73
        private const val CHANNEL = "film"
        var runs = false
            private set
    }
}
