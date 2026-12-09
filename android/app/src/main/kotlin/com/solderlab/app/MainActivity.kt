package com.solderlab.app

import android.Manifest
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val TAG = "SolderLabMainActivity"
        private const val PLATFORM_CHANNEL = "com.solderlab.app/platform"
        private const val CAMERA_PERMISSION_REQ = 1001
    }

    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PLATFORM_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasCameraPermission" -> {
                        val granted = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.CAMERA
                        ) == PackageManager.PERMISSION_GRANTED
                        result.success(granted)
                    }
                    "requestCameraPermission" -> handleRequestCameraPermission(result)
                    "shareExportFile" -> {
                        val path = call.argument<String>("path")
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val title = call.argument<String>("title") ?: "Share SolderLab Report"
                        result.success(handleShareExportFile(path, mimeType, title))
                    }
                    "clearShareExports" -> {
                        var deleted = 0
                        val shareDir = File(filesDir, "exports")
                        if (shareDir.exists()) {
                            shareDir.listFiles()?.forEach { file ->
                                if (file.isFile && file.delete()) {
                                    deleted++
                                }
                            }
                        }
                        result.success(deleted)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        pendingPermissionResult = null
        super.onDestroy()
    }

    private fun handleRequestCameraPermission(result: MethodChannel.Result) {
        val granted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.CAMERA
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success(true)
            return
        }
        if (pendingPermissionResult != null) {
            result.success(false)
            return
        }
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.CAMERA),
            CAMERA_PERMISSION_REQ
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == CAMERA_PERMISSION_REQ) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
        }
    }

    private fun handleShareExportFile(rawPath: String?, mimeType: String, title: String): Boolean {
        if (rawPath.isNullOrBlank()) return false
        return try {
            val srcFile = File(rawPath).canonicalFile
            val dataRoot = File(applicationInfo.dataDir).canonicalPath
            // Path traversal & sandbox boundary guard: only allow files inside app sandbox exports/
            if (!srcFile.exists() || !srcFile.isFile ||
                srcFile.parentFile?.name != "exports" ||
                !srcFile.canonicalPath.startsWith(dataRoot + File.separator)
            ) {
                return false
            }

            val shareDir = File(filesDir, "exports")
            if (!shareDir.exists()) shareDir.mkdirs()
            // Keep share directory bounded so shared copies do not accumulate
            shareDir.listFiles()
                ?.filter { it.isFile }
                ?.sortedByDescending { it.lastModified() }
                ?.drop(4)
                ?.forEach { it.delete() }
            val stagedFile = File(shareDir, srcFile.name).canonicalFile
            if (!stagedFile.path.startsWith(shareDir.canonicalPath + File.separator)) {
                return false
            }
            if (stagedFile != srcFile) {
                srcFile.copyTo(stagedFile, overwrite = true)
            }

            val contentUri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                stagedFile
            )
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                clipData = ClipData.newRawUri("", contentUri)
                putExtra(Intent.EXTRA_STREAM, contentUri)
                putExtra(Intent.EXTRA_SUBJECT, srcFile.name)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(sendIntent, title).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(chooser)
            true
        } catch (e: Exception) {
            Log.e(TAG, "Failed to share export file: $rawPath", e)
            false
        }
    }
}
