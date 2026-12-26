package io.github.qap1.yfme

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.ActivityManager
import android.app.StatusBarManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.provider.Settings
import android.telephony.TelephonyManager
import android.view.inputmethod.InputMethodManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** The switches under Phone extras, and the other things Dart asks for. The contract is in `lib/system/phone_extras.dart`. */
class Phone(private val context: Context) : MethodChannel.MethodCallHandler {
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val on = call.argument<Any?>("on") == true
        val what = call.argument<Any?>("what") as? String ?: ""
        when (call.method) {
            "state" -> {
                result.success(state())
                Yfme.listens()
            }
            "turn" -> turn(what, on) { result.success(it) }
            "settings" -> {
                settings(what)
                result.success(null)
            }
            "put" -> {
                val copy = call.arguments as? Map<*, *> ?: emptyMap<String, Any?>()
                Yfme.work.execute {
                    val ok = Clip.put(context, copy)
                    Yfme.main.post {
                        result.success(ok)
                        val say = copy["say"] as? String
                        if (ok && !say.isNullOrEmpty()) Bubble.say(say)
                    }
                }
            }
            "read" -> Yfme.work.execute {
                val got = try {
                    (Clip.read(context, own = true) as? Clip.Found.Copy)?.about
                } catch (e: Exception) {
                    Yfme.warn("the clipboard", e)
                    null
                }
                Yfme.main.post { result.success(got) }
            }
            "watch" -> {
                Yfme.kept(context).edit().putBoolean("watch", on).apply()
                result.success(null)
            }
            "view" -> result.success(Clip.view(context, call.argument<Any?>("path") as? String ?: ""))
            "outside" -> result.success(outside())
            // Only iPhones keep a second copy of them.
            "lists" -> result.success(null)
            "secure" -> {
                Yfme.secure = on
                result.success(null)
            }
            "places" -> {
                val all = (call.argument<Any?>("places") as? List<*> ?: emptyList<Any?>()).filterIsInstance<Map<*, *>>()
                result.success(Places.set(context, all))
            }
            else -> result.notImplemented()
        }
    }

    /** The folder of the phone that stays when an app is deleted, and how much of it yfme may use now. */
    private fun outside(): Map<String, Any?> {
        val folder = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS)
        val new = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
        val all = if (new) {
            Environment.isExternalStorageManager()
        } else {
            context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
        }
        // From Android 11 on an app may always write its own files there. What an earlier yfme wrote belongs to nobody, and reading
        // that needs the right to all files.
        return mapOf("folder" to folder.path, "sees" to all, "writes" to (all || new))
    }

    private fun one(on: Boolean, missing: String? = null) = mapOf("on" to on, "missing" to missing)

    private fun state(): Map<String, Any?> = listOf("bubble", "tile", "codes", "background", "keyboard").associateWith(::now)

    private fun now(what: String): Map<String, Any?> {
        val kept = Yfme.kept(context).getBoolean(what, false)
        return when (what) {
            "bubble" -> {
                val may = Settings.canDrawOverlays(context)
                // The right was taken away in the settings: say what helps.
                one(kept && may, if (kept && !may) "overlay" else null)
            }
            "tile" -> {
                val on = isOn(PasteTile::class.java)
                one(on, if (on && !Yfme.kept(context).getBoolean(PasteTile.IN, false)) "tile_by_hand" else null)
            }
            "codes" -> {
                val may = Asking.may(context, Manifest.permission.RECEIVE_SMS)
                one(isOn(CodesReceiver::class.java) && may, if (!hasTexts()) "no_sim" else if (kept && !may) "sms" else null)
            }
            "background" -> {
                val on = Staying.runs(context)
                one(on, if (!on) null else if (!Asking.mayTell(context)) "notifications" else if (!unsaved()) "battery" else null)
            }
            else -> one(hasKeyboard())
        }
    }

    private fun turn(what: String, on: Boolean, done: (Map<String, Any?>) -> Unit) {
        val a: Activity? = MainActivity.open
        fun keep(v: Boolean) = Yfme.kept(context).edit().putBoolean(what, v).apply()
        when (what) {
            "bubble" -> {
                if (!on) {
                    keep(false)
                    Bubble.hide(context)
                    return done(one(false))
                }
                val go = {
                    val may = Settings.canDrawOverlays(context)
                    keep(may)
                    if (may) Bubble.show(context)
                    done(one(may, if (may) null else "overlay"))
                }
                if (Settings.canDrawOverlays(context)) go() else Asking.page(a, overlayPage(), go)
            }
            "tile" -> {
                enable(PasteTile::class.java, on)
                if (!on) {
                    Yfme.kept(context).edit().remove(PasteTile.IN).apply()
                    return done(one(false))
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && a != null) addTile(a, done) else done(now(what))
            }
            "codes" -> {
                if (!on) {
                    keep(false)
                    enable(CodesReceiver::class.java, false)
                    return done(one(false))
                }
                if (!hasTexts()) return done(one(false, "no_sim"))
                Asking.right(a, Manifest.permission.RECEIVE_SMS) {
                    val may = Asking.may(context, Manifest.permission.RECEIVE_SMS)
                    keep(may)
                    enable(CodesReceiver::class.java, may)
                    done(one(may, if (may) null else "sms"))
                }
            }
            // Dart starts and stops the service itself, with the setting of the same name.
            "background" -> {
                if (!on) return done(one(false))
                val then = {
                    if (!Asking.mayTell(context)) {
                        done(one(false, "notifications"))
                    } else if (unsaved()) {
                        done(one(true))
                    } else {
                        Asking.page(a, batteryPage()) { done(one(true, if (unsaved()) null else "battery")) }
                    }
                }
                if (Asking.mayTell(context)) then() else Asking.right(a, Manifest.permission.POST_NOTIFICATIONS) { then() }
            }
            else -> done(now(what))
        }
    }

    private fun addTile(a: Activity, done: (Map<String, Any?>) -> Unit) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return done(now("tile"))
        val bar = context.getSystemService(StatusBarManager::class.java)
        try {
            bar.requestAddTileService(
                ComponentName(context, PasteTile::class.java),
                context.getString(R.string.tile_name),
                Icon.createWithResource(context, R.drawable.ph_clipboard),
                a.mainExecutor,
            ) { answer ->
                val added = answer == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED ||
                    answer == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED
                Yfme.kept(context).edit().putBoolean(PasteTile.IN, added).apply()
                done(now("tile"))
            }
        } catch (e: Exception) {
            Yfme.warn("the tile", e)
            done(now("tile"))
        }
    }

    private fun enable(what: Class<*>, on: Boolean) = context.packageManager.setComponentEnabledSetting(
        ComponentName(context, what),
        if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DEFAULT,
        PackageManager.DONT_KILL_APP,
    )

    /** Both are off in the manifest. */
    private fun isOn(what: Class<*>) = context.packageManager.getComponentEnabledSetting(ComponentName(context, what)) ==
        PackageManager.COMPONENT_ENABLED_STATE_ENABLED

    private fun hasTexts(): Boolean {
        if (!context.packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)) return false
        val sim = context.getSystemService(TelephonyManager::class.java)?.simState
        return sim != TelephonyManager.SIM_STATE_ABSENT
    }

    /** Android leaves yfme alone when it saves power. */
    private fun unsaved() = context.getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(context.packageName)

    private fun hasKeyboard() = context.getSystemService(InputMethodManager::class.java).enabledInputMethodList
        .any { it.packageName == context.packageName }

    private val self get() = Uri.fromParts("package", context.packageName, null)
    private fun overlayPage() = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, self)

    @SuppressLint("BatteryLife") // yfme is not in Google's store, and keeping devices in step is what it is for.
    private fun batteryPage() = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, self)
    private fun appPage() = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, self)

    private fun settings(what: String) {
        val page = when (what) {
            "keyboard" -> Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)
            "overlay" -> overlayPage()
            "battery" -> batteryPage()
            "notifications" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            } else {
                appPage()
            }
            else -> appPage()
        }
        for (i in listOf(page, appPage())) {
            try {
                context.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return
            } catch (e: Exception) {
                Yfme.warn("settings", e)
            }
        }
    }
}

/** The quiet notification of `flutter_foreground_task`, which Dart starts. */
object Staying {
    /** As in `lib/system/background.dart`. */
    private const val ID = 71
    private const val CHANNEL = "staying"
    private const val SERVICE = "com.pravera.flutter_foreground_task.service.ForegroundService"

    @Suppress("DEPRECATION") // It still gives an app its own services.
    fun runs(context: Context): Boolean = context.getSystemService(ActivityManager::class.java)
        .getRunningServices(Int.MAX_VALUE).any { it.service.className == SERVICE && it.service.packageName == context.packageName }

    /** Gives it two buttons that need Android's own code: one opens the clipboard for a moment, the other ends it. */
    fun dress(context: Context) {
        Yfme.main.postDelayed({
            if (!runs(context) || !Asking.mayTell(context)) return@postDelayed
            val n = Notices.quiet(context, CHANNEL, R.string.stay_title, R.string.stay_text, R.drawable.ic_stat_yfme)
                .setContentIntent(Notices.page(context, "/chat"))
                .addAction(Notices.button(context, R.string.bubble_send, Notices.send(context)))
                .addAction(Notices.button(context, R.string.stop, Notices.stop(context, Stops.STAYING)))
                .build()
            Notices.show(context, ID, n)
        }, 1500)
    }

    fun stop(context: Context) {
        // Dart has the setting, and stops the service with it.
        Yfme.tell(context, "stay", mapOf("on" to false))
    }
}
