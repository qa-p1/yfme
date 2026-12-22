package io.github.qap1.yfme

import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileNotFoundException

/** The channel of `lib/system/share_in.dart`, where its contract is written. */
@SuppressLint("StaticFieldLeak") // The application's context.
object Shares : MethodChannel.MethodCallHandler {
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private var first: Map<String, Any?>? = null
    private var listening = false

    /** Something is still to be shown. */
    var waits = false
        private set

    fun attach(context: Context, channel: MethodChannel) {
        this.context = context
        this.channel = channel
        channel.setMethodCallHandler(this)
        Yfme.work.execute { Incoming.tidy(context) }
    }

    fun came(all: Map<String, Any?>) {
        waits = true
        if (listening) channel.invokeMethod("came", all) else first = all
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "first" -> {
                listening = true
                result.success(first)
                first = null
            }
            // Only iPhones have one.
            "inbox" -> result.success(null)
            "shown" -> {
                ShareActivity.open?.uncover()
                result.success(null)
            }
            "open" -> {
                val uri = Uri.parse(call.argument<String>("uri") ?: "")
                Yfme.work.execute {
                    val answer = try {
                        Result.success(Incoming.copy(context, uri))
                    } catch (e: Exception) {
                        Yfme.warn("a shared file", e)
                        Result.failure(e)
                    }
                    Yfme.main.post {
                        answer.fold(result::success) { result.error(if (it is Full) "disk_full" else "not_found", null, null) }
                    }
                }
            }
            "close" -> {
                val path = call.argument<String>("path")
                Yfme.work.execute { if (path != null) Incoming.remove(context, File(path)) }
                result.success(null)
            }
            "done" -> {
                waits = false
                if (call.argument<Boolean>("kept") != true) Yfme.work.execute(Incoming::forget)
                val a = ShareActivity.open
                val over = a != null && Yfme.host === a
                if (over) a.close()
                result.success(over)
            }
            else -> result.notImplemented()
        }
    }
}

class Full : Exception("disk_full")

class Gone(why: String) : FileNotFoundException(why)
