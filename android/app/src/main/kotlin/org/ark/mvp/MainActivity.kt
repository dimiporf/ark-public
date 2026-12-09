package org.ark.mvp

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.ark.engine.ArkEngineBridge

class MainActivity : FlutterActivity() {
    private var engineBridge: ArkEngineBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.ark.mvp/links")
            .setMethodCallHandler { call, result ->
                val uri = (call.arguments as? String)?.let(Uri::parse)
                if (call.method != "open") {
                    result.notImplemented()
                } else if (uri == null || uri.scheme !in listOf("https", "http") || uri.host.isNullOrBlank()) {
                    result.error("INVALID_LINK", "Expected an HTTP or HTTPS link.", null)
                } else {
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
                        result.success(null)
                    } catch (_: ActivityNotFoundException) {
                        result.error("NO_BROWSER", "No browser available.", null)
                    }
                }
            }
        engineBridge = ArkEngineBridge(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
        )
    }

    override fun onStop() {
        engineBridge?.releaseModel()
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        engineBridge?.close()
        engineBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
