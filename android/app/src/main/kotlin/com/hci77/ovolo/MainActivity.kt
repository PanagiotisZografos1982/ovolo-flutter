package com.hci77.ovolo

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private class PendingSave(val text: String, val result: MethodChannel.Result)

    private var pendingSave: PendingSave? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "com.hci77.ovolo/files")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveText" -> askWhereToSave(call, result)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(messenger, "com.hci77.ovolo/settings")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openAppSettings" -> openAppSettings(result)
                    else -> result.notImplemented()
                }
            }
    }

    /** Opens this app's page in the device settings, where permissions are. */
    private fun openAppSettings(result: MethodChannel.Result) {
        try {
            startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", packageName, null),
                ),
            )
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error("unavailable", error.message, null)
        }
    }

    /** Opens Android's own save window, which needs no storage permission. */
    private fun askWhereToSave(call: MethodCall, result: MethodChannel.Result) {
        if (pendingSave != null) {
            result.error("busy", "A save window is already open", null)
            return
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(call.argument<String>("mimeType"))
            .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
        pendingSave = PendingSave(call.argument<String>("text")!!, result)
        try {
            startActivityForResult(intent, SAVE_REQUEST)
        } catch (error: ActivityNotFoundException) {
            pendingSave = null
            result.error("unavailable", error.message, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != SAVE_REQUEST) return
        val save = pendingSave ?: return
        pendingSave = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            save.result.success(false)
            return
        }
        // The chosen place can be slow, for example a cloud folder.
        thread {
            val failure = runCatching { write(uri, save.text) }.exceptionOrNull()
            runOnUiThread {
                if (failure == null) {
                    save.result.success(true)
                } else {
                    save.result.error("failed", failure.message, null)
                }
            }
        }
    }

    private fun write(uri: Uri, text: String) {
        // "wt" also empties an existing file that the user chose to replace.
        contentResolver.openOutputStream(uri, "wt")!!.use {
            it.write(text.toByteArray(Charsets.UTF_8))
        }
    }

    private companion object {
        const val SAVE_REQUEST = 7701
    }
}
