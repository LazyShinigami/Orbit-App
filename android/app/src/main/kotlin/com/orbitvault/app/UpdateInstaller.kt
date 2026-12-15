package com.orbitvault.app

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File

/**
 * Verifies a downloaded APK archive and then hands it to the standard Android
 * package installer. Orbit never installs silently: the system prompt is always
 * shown, and a blocked or unreadable archive is reported honestly.
 */
object UpdateInstaller {
    fun installedVersion(context: Context): Map<String, Any?> {
        return runCatching {
            val info = context.packageManager.getPackageInfo(context.packageName, 0)
            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
            mapOf("versionName" to (info.versionName ?: ""), "versionCode" to code)
        }.getOrElse {
            mapOf("versionName" to "unknown", "versionCode" to 0L)
        }
    }

    fun verifyAndInstall(
        context: Context,
        path: String,
        expectedPackage: String,
        expectedVersionCode: Long,
    ): Map<String, Any?> {
        val file = File(path)
        if (!file.exists() || !file.isFile) {
            return failure("The downloaded update file is missing.")
        }
        val archive = readArchive(context, path)
            ?: return failure("Android could not read the downloaded APK.")
        if (archive.packageName != expectedPackage) {
            return failure("The downloaded APK belongs to a different package.")
        }
        val archiveCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            archive.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            archive.versionCode.toLong()
        }
        if (archiveCode != expectedVersionCode) {
            return failure("The downloaded APK does not match the published version.")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !context.packageManager.canRequestPackageInstalls()
        ) {
            // Send the user to the per-app "install unknown apps" switch. The
            // installer cannot be started until Android grants this.
            runCatching {
                context.startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:${context.packageName}"),
                    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
            }
            return mapOf(
                "launched" to false,
                "blocked" to true,
                "message" to
                    "Allow installs from Orbit in Android settings, then tap Install again.",
            )
        }

        return runCatching {
            val uri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
            mapOf("launched" to true, "blocked" to false, "message" to "")
        }.getOrElse { error ->
            failure(error.message ?: "The installer did not start.")
        }
    }

    private fun readArchive(context: Context, path: String): android.content.pm.PackageInfo? {
        val pm = context.packageManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getPackageArchiveInfo(
                path,
                PackageManager.PackageInfoFlags.of(PackageManager.GET_META_DATA.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageArchiveInfo(path, PackageManager.GET_META_DATA)
        }
    }

    private fun failure(message: String): Map<String, Any?> = mapOf(
        "launched" to false,
        "blocked" to false,
        "message" to message,
    )
}
