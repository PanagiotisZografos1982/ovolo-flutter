package com.hci77.ovolo.voice

import android.Manifest
import android.app.Activity
import android.app.Application
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.security.DigestInputStream
import java.security.DigestOutputStream
import java.security.MessageDigest
import kotlin.concurrent.thread

/**
 * Connects [VoiceRecorder] and the bundled recognition models to Dart.
 *
 * A recording ends when the user leaves the app or its activity stops, so nothing is
 * recorded in the background.
 */
class VoiceRecorderPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    PluginRegistry.RequestPermissionsResultListener,
    PluginRegistry.UserLeaveHintListener,
    Application.ActivityLifecycleCallbacks {

    private val main = Handler(Looper.getMainLooper())
    private lateinit var application: Application
    private lateinit var channel: MethodChannel
    private lateinit var recorder: VoiceRecorder
    private var binding: ActivityPluginBinding? = null

    /** Every caller that waits for the one visible permission dialog. */
    private val permissionResults = mutableListOf<MethodChannel.Result>()

    override fun onAttachedToEngine(flutter: FlutterPlugin.FlutterPluginBinding) {
        application = flutter.applicationContext as Application
        channel = MethodChannel(flutter.binaryMessenger, "ovolo/voice_recorder")
        channel.setMethodCallHandler(this)
        recorder = VoiceRecorder(application) {
            if (it["event"] != "level") keepScreenOn(false)
            channel.invokeMethod("event", it)
        }
    }

    override fun onDetachedFromEngine(flutter: FlutterPlugin.FlutterPluginBinding) {
        recorder.interrupt("closed")
        channel.setMethodCallHandler(null)
    }

    override fun onAttachedToActivity(activity: ActivityPluginBinding) {
        binding = activity
        activity.addRequestPermissionsResultListener(this)
        activity.addOnUserLeaveHintListener(this)
        application.registerActivityLifecycleCallbacks(this)
    }

    override fun onDetachedFromActivity() {
        recorder.interrupt("closed")
        recorder.visible = false
        application.unregisterActivityLifecycleCallbacks(this)
        binding?.removeRequestPermissionsResultListener(this)
        binding?.removeOnUserLeaveHintListener(this)
        binding = null
        answerPermission("denied")
    }

    override fun onReattachedToActivityForConfigChanges(activity: ActivityPluginBinding) = onAttachedToActivity(activity)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "prepareModel" -> prepareModel(call.argument("name")!!, call.argument("sha256")!!, result)
            "permission" -> requestMicrophone(result)
            "settings" -> {
                binding?.activity?.startActivity(
                    Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", application.packageName, null),
                    ),
                )
                result.success(null)
            }
            "start" -> recorder.start(call.argument<Int>("max_ms")!!) { opened ->
                opened.fold(
                    {
                        keepScreenOn(true)
                        result.success(null)
                    },
                    { result.error(if (it is SecurityException) "permission" else "unavailable", it.message, null) },
                )
            }
            "stop" -> recorder.stop {
                keepScreenOn(false)
                result.success(it)
            }
            "cancel" -> recorder.cancel {
                keepScreenOn(false)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun keepScreenOn(on: Boolean) {
        val window = binding?.activity?.window ?: return
        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        if (on) window.addFlags(flag) else window.clearFlags(flag)
    }

    /** Called only after the user taps the microphone button. */
    private fun requestMicrophone(result: MethodChannel.Result) {
        if (recorder.hasPermission()) return result.success("granted")
        val activity = binding?.activity ?: return result.success("denied")
        permissionResults += result
        if (permissionResults.size == 1) {
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION_REQUEST)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != PERMISSION_REQUEST) return false
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        // Without a rationale, Android may not show its dialog again.
        val mayAskAgain =
            binding?.activity?.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO) == true
        answerPermission(if (granted) "granted" else if (mayAskAgain) "denied" else "blocked")
        return true
    }

    private fun answerPermission(answer: String) {
        val waiting = permissionResults.toList()
        permissionResults.clear()
        waiting.forEach { it.success(answer) }
    }

    /** Copies a bundled model to app storage unless the same file is already there. */
    private fun prepareModel(name: String, sha256: String, result: MethodChannel.Result) {
        thread(name = "voice-model") {
            val outcome = runCatching {
                val target = File(application.noBackupFilesDir, "voice/$name")
                // Android can create two instances of the screen at once; they share the files.
                synchronized(modelLock) {
                    if (!target.exists() || digest(target) != sha256) copy(name, sha256, target)
                }
                target.path
            }
            main.post {
                outcome.fold({ result.success(it) }, { result.error("model", it.toString(), null) })
            }
        }
    }

    private fun copy(name: String, sha256: String, target: File) {
        target.parentFile!!.mkdirs()
        val part = File(target.path + ".part")
        try {
            val digest = MessageDigest.getInstance("SHA-256")
            application.assets.open("voice/$name").use { input ->
                DigestOutputStream(part.outputStream(), digest).use { input.copyTo(it, 1 shl 16) }
            }
            check(hex(digest) == sha256) { "checksum" }
            check(part.renameTo(target)) { "rename" }
        } finally {
            part.delete()
        }
    }

    private fun digest(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(1 shl 16)
        DigestInputStream(file.inputStream(), digest).use { while (it.read(buffer) >= 0) Unit }
        return hex(digest)
    }

    private fun hex(digest: MessageDigest) = digest.digest().joinToString("") { "%02x".format(it) }

    /** Android can delay onActivityStopped, or skip it when the user returns at once. */
    override fun onUserLeaveHint() = recorder.interrupt("background")

    override fun onActivityStarted(activity: Activity) {
        if (activity === binding?.activity) recorder.visible = true
    }

    override fun onActivityStopped(activity: Activity) {
        if (activity !== binding?.activity) return
        recorder.visible = false
        recorder.interrupt("background")
    }

    override fun onActivityCreated(activity: Activity, state: Bundle?) = Unit
    override fun onActivityResumed(activity: Activity) = Unit
    override fun onActivityPaused(activity: Activity) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = Unit
    override fun onActivityDestroyed(activity: Activity) = Unit

    private companion object {
        /** Must not be used by another plugin of the app. */
        const val PERMISSION_REQUEST = 7103
        val modelLock = Any()
    }
}
