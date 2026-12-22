package io.github.qap1.yfdm

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.webkit.CookieManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Hands links shared to yfdm (share sheet, selected text) to the Flutter side. */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var initial: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        initial = textFrom(intent)
        if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), 7)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yfdm/intake").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "initial" -> {
                        result.success(initial)
                        initial = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yfdm/background").setMethodCallHandler { call, result ->
            if (call.method == "active") {
                val count = call.argument<Int>("count") ?: 0
                DownloadService.update(this, count, call.argument<String>("text") ?: "Downloading")
                if (count > 0 && Build.VERSION.SDK_INT >= 33 &&
                    checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                ) {
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 8)
                }
                result.success(null)
            } else result.notImplemented()
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "yfdm/cookies").setMethodCallHandler { call, result ->
            val url = call.argument<String>("url")
            if (call.method == "get" && url != null) result.success(cookiesFor(url)) else result.notImplemented()
        }
    }

    /** Cookies the in-app sign-in browser holds for a site, for the extractor. */
    private fun cookiesFor(url: String): List<Map<String, Any?>> {
        val cm = CookieManager.getInstance()
        cm.flush()
        val host = Uri.parse(url).host ?: return emptyList()
        val labels = host.split('.')
        val site = if (labels.size > 2) labels.takeLast(2).joinToString(".") else host
        val out = linkedMapOf<String, Map<String, Any?>>()
        for (u in linkedSetOf(url, "https://$host/", "https://$site/", "https://www.$site/", "https://m.$site/")) {
            cm.getCookie(u)?.split(';')?.forEach { kv ->
                val i = kv.indexOf('=')
                if (i > 0) {
                    val name = kv.substring(0, i).trim()
                    out[name] = mapOf("name" to name, "value" to kv.substring(i + 1).trim(), "domain" to ".$site", "path" to "/", "secure" to true)
                }
            }
        }
        return out.values.toList()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        textFrom(intent)?.let { channel?.invokeMethod("shared", it) }
    }

    private fun textFrom(intent: Intent?): String? {
        if (intent == null) return null
        return when (intent.action) {
            Intent.ACTION_SEND -> intent.getStringExtra(Intent.EXTRA_TEXT)
                ?: intent.getStringExtra(Intent.EXTRA_SUBJECT)
            Intent.ACTION_PROCESS_TEXT -> intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString()
            else -> null
        }
    }
}
