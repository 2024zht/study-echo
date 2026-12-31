package com.studyecho.studyecho_app

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

/**
 * Extends AudioServiceActivity so background lock-screen media playback (audio_service)
 * and Android Share Intent reception (ACTION_SEND image and text) coexist cleanly.
 */
class MainActivity : AudioServiceActivity() {
    private val channelName = "com.studyecho/share_intent"
    private var shareChannel: MethodChannel? = null
    private var pendingPayload: Map<String, Any?>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialSharedPayload" -> {
                        result.success(pendingPayload)
                        pendingPayload = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleShareIntent(intent, pushIfReady = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent, pushIfReady = true)
    }

    private fun handleShareIntent(intent: Intent?, pushIfReady: Boolean) {
        if (intent == null || intent.action != Intent.ACTION_SEND) return
        val type = intent.type ?: return
        val payload: Map<String, Any?>? = when {
            type.startsWith("image/") -> {
                val uri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                val copiedPath = uri?.let { copySharedUriToCache(it) }
                copiedPath?.let { mapOf("type" to "image", "path" to it) }
            }
            type == "text/plain" -> {
                intent.getStringExtra(Intent.EXTRA_TEXT)?.let {
                    mapOf("type" to "text", "text" to it)
                }
            }
            else -> null
        }

        if (payload != null) {
            if (pushIfReady && shareChannel != null) {
                shareChannel?.invokeMethod("onSharedPayload", payload)
            } else {
                pendingPayload = payload
            }
        }
    }

    private fun copySharedUriToCache(uri: Uri): String? {
        return try {
            val outFile = File(cacheDir, "shared_${System.currentTimeMillis()}.jpg")
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    input.copyTo(output)
                }
            }
            outFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }
}
