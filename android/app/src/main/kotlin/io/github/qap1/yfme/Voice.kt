package io.github.qap1.yfme

import android.annotation.SuppressLint
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Lets a voice note go on when the screen goes off, for `lib/system/recorder.dart`. yfme records itself. Without this service Android
 * gives an app that nobody sees nothing but silence.
 */
@SuppressLint("StaticFieldLeak") // The application's context.
object Voice : MethodChannel.MethodCallHandler {
    private lateinit var context: Context

    /** It records now. The service looks at it when it starts, which is a moment after it was asked for. */
    var on = false
        private set

    fun attach(context: Context, channel: MethodChannel) {
        this.context = context
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val service = Intent(context, VoiceService::class.java)
        when (call.method) {
            "on" -> {
                on = true
                result.success(Notices.start(context, service))
            }
            "off" -> {
                on = false
                // Android ends the whole app when a service goes before it has shown its notification. One that is not there yet ends itself.
                if (VoiceService.up) {
                    VoiceService.up = false
                    context.stopService(service)
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}

class VoiceService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Notices.channel(this, CHANNEL, R.string.voice_channel, NotificationManager.IMPORTANCE_LOW)
        val n = Notices.quiet(this, CHANNEL, R.string.voice_title, R.string.voice_text, R.drawable.ic_stat_yfme, loud = true)
            .setUsesChronometer(true).setShowWhen(true)
            .setContentIntent(Notices.app(this))
            .build()
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE else 0
        // The note is recorded without it too, as long as yfme is seen.
        up = Notices.stay(this, ID, n, type) && Voice.on
        if (!up) stopSelf(startId)
        return START_NOT_STICKY
    }

    // Swiping yfme away does not end it: the engine goes on without a page, and with it the note. The notification leads back to it.

    override fun onDestroy() {
        up = false
        super.onDestroy()
    }

    companion object {
        private const val ID = 75
        private const val CHANNEL = "voice"

        /** Its notification is there, so it may be stopped. */
        var up = false
    }
}
