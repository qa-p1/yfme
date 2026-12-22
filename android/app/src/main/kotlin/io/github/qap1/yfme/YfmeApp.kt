package io.github.qap1.yfme

import android.app.Application
import com.pravera.flutter_foreground_task.FlutterForegroundTaskLifecycleListener
import com.pravera.flutter_foreground_task.FlutterForegroundTaskPlugin
import com.pravera.flutter_foreground_task.FlutterForegroundTaskStarter
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class YfmeApp : Application() {
    override fun onCreate() {
        super.onCreate()
        // "Keep up in the background" also runs after a restart of the phone, when nobody opened yfme. Then the app itself goes
        // on too, without a page, because it is what puts copies on the clipboard and saves what is behind links.
        FlutterForegroundTaskPlugin.addTaskLifecycleListener(object : FlutterForegroundTaskLifecycleListener {
            override fun onEngineCreate(flutterEngine: FlutterEngine?) {
                Yfme.main.post { Yfme.start(this@YfmeApp) }
                // That engine must not look for places by itself: the app has them watched.
                flutterEngine?.dartExecutor?.binaryMessenger?.let { m ->
                    MethodChannel(m, "yfme/phone").setMethodCallHandler { call, answer ->
                        if (call.method == "places") answer.success(true) else answer.notImplemented()
                    }
                }
                Staying.dress(this@YfmeApp)
            }

            override fun onTaskStart(starter: FlutterForegroundTaskStarter) = Unit
            override fun onTaskRepeatEvent() = Unit
            override fun onTaskDestroy() = Unit
            override fun onEngineWillDestroy() = Unit
        })
    }
}
