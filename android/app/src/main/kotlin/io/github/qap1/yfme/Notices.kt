package io.github.qap1.yfme

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build

/** The quiet notifications that Android wants for what goes on while yfme is not in front. */
object Notices {
    fun quiet(context: Context, channel: String, title: Int, text: Int, icon: Int, loud: Boolean = false): Notification.Builder {
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(if (loud) Notification.PRIORITY_LOW else Notification.PRIORITY_MIN)
        }
        b.setSmallIcon(icon).setContentTitle(context.getString(title)).setOngoing(true).setOnlyAlertOnce(true).setShowWhen(false)
        if (text != 0) b.setContentText(context.getString(text))
        // Else Android waits ten seconds before it shows it.
        if (loud && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return b
    }

    fun channel(context: Context, id: String, name: Int, importance: Int) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        context.getSystemService(NotificationManager::class.java)
            .createNotificationChannel(NotificationChannel(id, context.getString(name), importance).apply { setShowBadge(false) })
    }

    fun show(context: Context, id: Int, n: Notification) = try {
        context.getSystemService(NotificationManager::class.java).notify(id, n)
    } catch (e: Exception) {
        Yfme.warn("a notification", e)
    }

    /** False when Android does not let the service go on now. */
    fun stay(s: Service, id: Int, n: Notification, type: Int): Boolean = try {
        if (type != 0 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) s.startForeground(id, n, type) else s.startForeground(id, n)
        true
    } catch (e: Exception) {
        Yfme.warn("a service may not go on", e)
        false
    }

    /** New in Android 14. Before that nothing has to be said about it. */
    val special get() = if (Build.VERSION.SDK_INT >= 34) ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else 0

    fun start(context: Context, i: Intent): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(i) else context.startService(i)
        true
    } catch (e: Exception) {
        Yfme.warn("a service may not start", e)
        false
    }

    fun button(context: Context, text: Int, does: PendingIntent): Notification.Action =
        Notification.Action.Builder(null as Icon?, context.getString(text), does).build()

    private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

    fun page(context: Context, route: String): PendingIntent = PendingIntent.getActivity(context, 0, MainActivity.at(context, route), FLAGS)

    /** yfme as it was left. */
    fun app(context: Context): PendingIntent = PendingIntent.getActivity(
        context,
        2,
        Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        FLAGS,
    )

    fun send(context: Context): PendingIntent = PendingIntent.getActivity(context, 1, ClipActivity.intent(context), FLAGS)

    fun stop(context: Context, what: String): PendingIntent =
        PendingIntent.getBroadcast(context, 0, Intent(context, Stops::class.java).setAction(what), FLAGS)
}

/** The buttons that end something. */
class Stops : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            STAYING -> Staying.stop(context)
            BUBBLE -> {
                Yfme.kept(context).edit().putBoolean("bubble", false).apply()
                Bubble.hide(context)
            }
            FILM -> Film.stop(context)
        }
    }

    companion object {
        const val STAYING = "io.github.qap1.yfme.STOP_STAYING"
        const val BUBBLE = "io.github.qap1.yfme.HIDE_BUBBLE"
        const val FILM = "io.github.qap1.yfme.STOP_FILM"
    }
}

/** The phone started, or yfme was updated: what is switched on goes on. */
class Boot : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED && intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        Places.again(context)
        if (Yfme.kept(context).getBoolean("bubble", false)) Bubble.show(context)
    }
}
