package com.sezekai.tether

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/**
 * The Android bits Flutter can't do by itself: receiving things from the share menu,
 * saving into Downloads/Tether, and opening or sharing a file with another app.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pendingIntent: Intent? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (isShare(intent)) pendingIntent = intent
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // app_updater.dart: open Android's installer for a downloaded update (kit 1.3; this part is unchanged since kit 1). Uses the
        // existing ".files" provider, whose cache path covers the update folder.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app_updater").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "canInstall" -> result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls())
                    "openInstallSettings" -> {
                        startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    }
                    "install" -> {
                        val uri = FileProvider.getUriForFile(this, "$packageName.files", File(call.argument<String>("path")!!))
                        val i = Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(i)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("update", e.message, null)
            }
        }
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tether/platform")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeShared" -> {
                    val i = pendingIntent
                    pendingIntent = null
                    if (i == null) result.success(emptyList<Map<String, Any>>())
                    else thread { val items = readShare(i); main.post { result.success(items) } }
                }
                "saveToDownloads" -> {
                    val path = call.argument<String>("path")!!
                    val name = call.argument<String>("name")!!
                    val mime = call.argument<String>("mime") ?: "application/octet-stream"
                    thread {
                        try {
                            val where = saveToDownloads(File(path), name, mime)
                            main.post { result.success(where) }
                        } catch (e: Exception) {
                            main.post { result.error("save", "It couldn't be saved to Downloads: ${e.message}", null) }
                        }
                    }
                }
                "openFile" -> result.success(openWith(call.argument<String>("path")!!, call.argument<String>("mime") ?: "*/*", Intent.ACTION_VIEW))
                "shareFile" -> result.success(openWith(call.argument<String>("path")!!, call.argument<String>("mime") ?: "*/*", Intent.ACTION_SEND))
                "deviceName" -> result.success(deviceName())
                "openUrl" -> result.success(try {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url")!!)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    true
                } catch (_: Exception) { false })
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (!isShare(intent)) return
        thread {
            val items = readShare(intent)
            main.post { channel?.invokeMethod("shared", items) }
        }
    }

    private fun isShare(i: Intent?) = i?.action == Intent.ACTION_SEND || i?.action == Intent.ACTION_SEND_MULTIPLE

    /** Copies shared files into Tether's cache (so they can be sent), and collects shared text. */
    private fun readShare(i: Intent): List<Map<String, Any>> {
        val out = mutableListOf<Map<String, Any>>()
        val uris = mutableListOf<Uri>()
        if (i.action == Intent.ACTION_SEND) {
            @Suppress("DEPRECATION")
            (i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))?.let { uris.add(it) }
        } else {
            @Suppress("DEPRECATION")
            i.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let { uris.addAll(it) }
        }
        val dir = File(cacheDir, "shared").apply { mkdirs() }
        for (u in uris) {
            try {
                val name = displayName(u) ?: "shared-${System.currentTimeMillis()}"
                val dest = File(dir, name)
                contentResolver.openInputStream(u)?.use { input -> dest.outputStream().use { input.copyTo(it, 1 shl 16) } }
                val mime = contentResolver.getType(u) ?: i.type ?: "application/octet-stream"
                out.add(mapOf("kind" to "file", "path" to dest.absolutePath, "name" to name, "mime" to mime, "size" to dest.length()))
            } catch (_: Exception) { }
        }
        val text = i.getStringExtra(Intent.EXTRA_TEXT)
        if (uris.isEmpty() && !text.isNullOrBlank()) out.add(mapOf("kind" to "text", "text" to text))
        return out
    }

    private fun displayName(u: Uri): String? {
        contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) return c.getString(0)
        }
        return u.lastPathSegment
    }

    /** Saves into Downloads/Tether. Android picks "name (1)" if the name is taken, so nothing is replaced. */
    private fun saveToDownloads(src: File, name: String, mime: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name)
                put(MediaStore.Downloads.MIME_TYPE, mime)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/Tether")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: throw Exception("Android refused")
            contentResolver.openOutputStream(uri)?.use { out -> src.inputStream().use { it.copyTo(out, 1 shl 16) } }
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
            val saved = displayName(uri) ?: name
            return "Downloads/Tether/$saved"
        }
        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "Tether").apply { mkdirs() }
        var dest = File(dir, name)
        var n = 2
        while (dest.exists()) {
            val dot = name.lastIndexOf('.')
            dest = File(dir, if (dot > 0) "${name.substring(0, dot)} ($n)${name.substring(dot)}" else "$name ($n)")
            n++
        }
        src.copyTo(dest)
        return "Downloads/Tether/${dest.name}"
    }

    private fun openWith(path: String, mime: String, action: String): Boolean {
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.files", File(path))
            val i = Intent(action).apply {
                if (action == Intent.ACTION_SEND) {
                    type = mime
                    putExtra(Intent.EXTRA_STREAM, uri)
                } else setDataAndType(uri, mime)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(i, if (action == Intent.ACTION_SEND) "Share" else "Open with"))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun deviceName(): String {
        val n = try { Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME) } catch (_: Exception) { null }
        if (!n.isNullOrBlank()) return n
        val brand = Build.MANUFACTURER.replaceFirstChar { it.uppercase() }
        return if (Build.MODEL.startsWith(brand, true)) Build.MODEL else "$brand ${Build.MODEL}"
    }
}
