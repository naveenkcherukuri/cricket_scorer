package com.naveen.cricscorer

import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Scoring mode: while the scoring screen is open the app shows over the
 * lock screen and keeps the screen on (like navigation apps), so the phone
 * can be locked and handed to someone else to score. Everything else in the
 * app still needs the phone unlocked: once scoring mode ends, Android's own
 * lock screen comes back.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    private val screenEvents = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            // Screen off: nothing to check until it's back on (saves battery).
            if (intent?.action == Intent.ACTION_SCREEN_OFF) {
                channel?.invokeMethod("screenOff", null)
            } else {
                reportLock()
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "cricscorer/screen",
        ).also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "setScoring" -> {
                        setScoring(call.argument<Boolean>("on") == true)
                        result.success(null)
                    }
                    "isLocked" -> result.success(isLocked())
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        // System broadcasts still arrive at a non-exported receiver.
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(screenEvents, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(screenEvents, filter)
        }
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(screenEvents)
        } catch (_: IllegalArgumentException) {
        }
        super.onDestroy()
    }

    override fun onResume() {
        super.onResume()
        reportLock()
    }

    private fun isLocked(): Boolean =
        (getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isKeyguardLocked

    private fun reportLock() {
        channel?.invokeMethod("lockChanged", isLocked())
    }

    private fun setScoring(on: Boolean) {
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(on)
        } else {
            @Suppress("DEPRECATION")
            if (on) {
                window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED)
            }
        }
        if (on) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
        reportLock()
    }
}
