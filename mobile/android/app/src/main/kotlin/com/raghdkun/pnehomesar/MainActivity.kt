package com.raghdkun.pnehomesar

import android.app.ActivityManager
import android.os.Handler
import android.os.Looper
import com.google.ar.core.ArCoreApk
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Tells the app whether to offer the AR modes on this device.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pnehomesar/ar")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isSupported" -> checkArSupport(result, attemptsLeft = 10)
                    // The most this app's Java heap may ever hold. The AR
                    // plugin loads models into it, so it bounds what AR can open.
                    "heapLimitBytes" -> result.success(Runtime.getRuntime().maxMemory())
                    // Total memory of the phone: decides whether the HD
                    // copy of a model is offered.
                    "deviceMemoryBytes" -> {
                        val info = ActivityManager.MemoryInfo()
                        (getSystemService(ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(info)
                        result.success(info.totalMem)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * ARCore may answer "still checking" while it asks Google Play whether
     * this device is supported, so the question is repeated for up to two
     * seconds before settling on "no".
     */
    private fun checkArSupport(result: MethodChannel.Result, attemptsLeft: Int) {
        val availability = try {
            ArCoreApk.getInstance().checkAvailability(this)
        } catch (error: Throwable) {
            result.success(false)
            return
        }

        if (availability.isTransient && attemptsLeft > 0) {
            Handler(Looper.getMainLooper()).postDelayed(
                { checkArSupport(result, attemptsLeft - 1) },
                200,
            )
            return
        }

        // Still no answer: say "not known yet" (null) rather than "no", so
        // the app asks again instead of hiding AR for the whole run.
        if (availability.isTransient) {
            result.success(null)
            return
        }

        // "Supported" includes devices that still need to install or update
        // Google Play Services for AR; the AR view prompts for that itself.
        result.success(availability.isSupported)
    }
}
