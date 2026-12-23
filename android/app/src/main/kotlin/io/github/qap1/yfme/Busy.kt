package io.github.qap1.yfme

import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import java.util.concurrent.atomic.AtomicInteger

/** While something large is copied in, so that Android does not end yfme in the middle after the page Share has closed. */
class Busy : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Notices.channel(this, CHANNEL, R.string.busy_channel, NotificationManager.IMPORTANCE_LOW)
        val n = Notices.quiet(this, CHANNEL, R.string.busy_title, 0, R.drawable.ic_stat_yfme)
            .setProgress(0, 0, true).setContentIntent(Notices.page(this, "/chat")).build()
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC else 0
        // Android wants to see the notification in any case, also when all is copied already.
        Notices.stay(this, ID, n, type)
        up = running.get() > 0
        if (!up) stopSelf(startId)
        return START_NOT_STICKY
    }

    /** Android 15 gives six hours a day. The copying goes on without it. */
    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    companion object {
        private const val ID = 74
        private const val CHANNEL = "busy"
        private const val LARGE = 20L * 1024 * 1024
        private val running = AtomicInteger()

        fun <T> during(context: Context, bytes: Long, copy: () -> T): T {
            // A size below zero is one that nobody knows.
            if (bytes in 0 until LARGE) return copy()
            if (running.incrementAndGet() == 1) Yfme.main.post { Notices.start(context, Intent(context, Busy::class.java)) }
            try {
                return copy()
            } finally {
                if (running.decrementAndGet() == 0) Yfme.main.post { if (running.get() == 0) stop(context) }
            }
        }

        /** Asked for, but not yet there, it ends itself in `onStartCommand`. Stopping it before that would end the whole app. */
        private fun stop(context: Context) {
            if (!up) return
            up = false
            context.stopService(Intent(context, Busy::class.java))
        }

        private var up = false
    }

    override fun onDestroy() {
        up = false
        super.onDestroy()
    }
}
