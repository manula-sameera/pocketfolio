package io.github.manulasameera.pocketfolio

import android.app.Activity
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Shares only the folder with downloaded updates, and only with Android's installer. */
class UpdateFileProvider : FileProvider()

/** Opens Android's own installer, which checks the signature and asks the user. */
fun registerUpdateInstaller(activity: Activity, messenger: BinaryMessenger) {
    MethodChannel(messenger, "pocketfolio/updates").setMethodCallHandler { call, result ->
        if (call.method != "install") {
            result.notImplemented()
            return@setMethodCallHandler
        }
        try {
            val authority = "${activity.packageName}.updates"
            val apk = FileProvider.getUriForFile(activity, authority, File(call.arguments as String))
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(apk, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            activity.startActivity(intent)
            result.success(null)
        } catch (error: Exception) {
            result.error("install_failed", error.message, null)
        }
    }
}
