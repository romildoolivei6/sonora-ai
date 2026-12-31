package com.sonoraai.music

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/** Funções do Android usadas pelo aplicativo. O lado Dart está em lib/services/native.dart. */
class MainActivity : AudioServiceActivity() {
    private val worker = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())
    private var picking: MethodChannel.Result? = null
    private var asking: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sonora/native").setMethodCallHandler { call, result ->
            try {
                handle(call, result)
            } catch (e: Exception) {
                result.error("falha", e.message, null)
            }
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        fun arg(name: String) = call.argument<String>(name)!!
        when (call.method) {
            "pickFile" -> pick(call.argument<List<String>>("types")!!, result)
            "saveToDownloads" -> background(result) { saveToDownloads(File(arg("path")), arg("name"), arg("mime")) }
            "share" -> result.success(share(File(arg("path")), arg("mime"), call.argument("app"), call.argument("text")))
            "analyze" -> background(result) { AudioAnalyzer.analyze(arg("path"), File(arg("out"))) }
            "zip" -> background(result) { zip(File(arg("dir")), call.argument<List<String>>("entries")!!, File(arg("out"))) }
            "unzip" -> background(result) { unzip(File(arg("file")), File(arg("dir"))) }
            "installApk" -> {
                val uri = uriOf(File(arg("path")))
                startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                result.success(null)
            }
            "openUrl" -> {
                val uri = Uri.parse(arg("url"))
                require(uri.scheme == "https") { "Endereço não permitido" }
                startActivity(Intent(Intent.ACTION_VIEW, uri))
                result.success(null)
            }
            "askNotifications" -> askNotifications(result)
            "watchTask" -> { TaskWatcher.start(applicationContext, arg("id"), arg("url"), arg("title")); result.success(null) }
            "unwatchTask" -> { TaskWatcher.stop(applicationContext, arg("id")); result.success(null) }
            else -> result.notImplemented()
        }
    }

    private fun <T> background(result: MethodChannel.Result, job: () -> T) = worker.execute {
        try {
            val value = job()
            main.post { result.success(if (value is Unit) null else value) }
        } catch (e: Exception) {
            main.post { result.error("falha", e.message ?: "Falha ao processar o arquivo", null) }
        }
    }

    override fun onResume() { super.onResume(); TaskWatcher.appVisible = true }
    override fun onPause() { TaskWatcher.appVisible = false; super.onPause() }

    // --- seletor de arquivos ---
    private fun pick(types: List<String>, result: MethodChannel.Result) {
        picking?.success(null)
        picking = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(if (types.size == 1) types[0] else "*/*")
        if (types.size > 1) intent.putExtra(Intent.EXTRA_MIME_TYPES, types.toTypedArray())
        startActivityForResult(intent, PICK)
    }

    @Deprecated("O FlutterActivity ainda usa esta chamada")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK) return super.onActivityResult(requestCode, resultCode, data)
        val result = picking ?: return
        picking = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) return result.success(null)
        background(result) {
            var name = "arquivo"
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) name = it.getString(0) ?: name }
            val out = File.createTempFile("escolhido", null, cacheDir)
            (contentResolver.openInputStream(uri) ?: throw IOException("Não foi possível abrir o arquivo")).use { i -> out.outputStream().use { i.copyTo(it) } }
            mapOf("path" to out.path, "name" to name)
        }
    }

    // --- notificações ---
    private fun askNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return result.success(true)
        asking?.success(false)
        asking = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFY)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (requestCode != NOTIFY) return super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        asking?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        asking = null
    }

    // --- arquivos ---
    private fun uriOf(f: File): Uri = FileProvider.getUriForFile(this, "$packageName.files", f)

    private fun saveToDownloads(src: File, name: String, mime: String) {
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, name)
            put(MediaStore.Downloads.MIME_TYPE, mime)
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: throw IOException("Não foi possível criar o arquivo em Downloads")
        try {
            (contentResolver.openOutputStream(uri) ?: throw IOException("Sem acesso a Downloads")).use { o -> src.inputStream().use { it.copyTo(o) } }
            contentResolver.update(uri, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            contentResolver.delete(uri, null, null)
            throw e
        }
    }

    private fun share(f: File, mime: String, app: String?, text: String?): Boolean {
        val intent = Intent(Intent.ACTION_SEND).setType(mime).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        val uri = uriOf(f)
        intent.putExtra(Intent.EXTRA_STREAM, uri)
        intent.clipData = ClipData.newRawUri(f.name, uri)
        if (text != null) intent.putExtra(Intent.EXTRA_TEXT, text)
        if (app == null) {
            startActivity(Intent.createChooser(intent, null))
            return true
        }
        val names = if (app == "whatsapp") listOf("com.whatsapp", "com.whatsapp.w4b") else listOf("org.telegram.messenger")
        val target = names.firstOrNull { intent.setPackage(it).resolveActivity(packageManager) != null } ?: return false
        startActivity(intent.setPackage(target))
        return true
    }

    private fun zip(dir: File, entries: List<String>, out: File) = ZipOutputStream(out.outputStream().buffered()).use { z ->
        for (f in entries.flatMap { File(dir, it).walkTopDown().filter(File::isFile).toList() }) {
            z.putNextEntry(ZipEntry(f.relativeTo(dir).invariantSeparatorsPath))
            f.inputStream().use { it.copyTo(z) }
            z.closeEntry()
        }
    }

    private fun unzip(file: File, dir: File) {
        val root = dir.canonicalPath + File.separator
        var free = dir.usableSpace - 50L * 1024 * 1024
        ZipInputStream(file.inputStream().buffered()).use { z ->
            while (true) {
                val e = z.nextEntry ?: break
                val target = File(dir, e.name)
                if (!target.canonicalPath.startsWith(root)) throw IOException("Backup inválido")
                if (e.isDirectory) continue
                target.parentFile?.mkdirs()
                target.outputStream().use { o ->
                    val buf = ByteArray(65536)
                    while (true) {
                        val n = z.read(buf)
                        if (n < 0) break
                        free -= n
                        if (free < 0) throw IOException("Não há espaço livre para restaurar o backup")
                        o.write(buf, 0, n)
                    }
                }
            }
        }
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }

    private companion object { const val PICK = 4101; const val NOTIFY = 4102 }
}
