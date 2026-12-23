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

    fun attach(context: Context, channel: MethodChannel) {
        this.context = context
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val service = Intent(context, VoiceService::class.java)
        when (call.method) {
            "on" -> result.success(Notices.start(context, service))
            "off" -> {
                context.stopService(service)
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
        if (!Notices.stay(this, ID, n, type)) stopSelf()
        return START_NOT_STICKY
    }

    /** yfme was swiped away, and the recording with it. */
    override fun onTaskRemoved(rootIntent: Intent?) = stopSelf()

    private companion object {
        const val ID = 75
        const val CHANNEL = "voice"
    }
}
