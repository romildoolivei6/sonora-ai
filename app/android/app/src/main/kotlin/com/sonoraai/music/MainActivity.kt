package com.sonoraai.music

import android.Manifest
import android.app.ActivityManager
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.StatFs
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.nio.ByteOrder
import java.util.concurrent.Executors

/** Funções do Android usadas pelo aplicativo. O lado Dart está em lib/services/native.dart. */
class MainActivity : AudioServiceActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val reader = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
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
            "device" -> result.success(device())
            "saveToDownloads" -> worker.execute {
                try {
                    saveToDownloads(File(arg("path")), arg("name"), arg("mime"))
                    main.post { result.success(null) }
                } catch (e: Exception) {
                    main.post { result.error("falha", e.message, null) }
                }
            }
            "levels" -> reader.execute {
                val found = try { Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND); levels(arg("path")) } catch (_: Exception) { null }
                main.post { result.success(found) }
            }
            "share" -> {
                val uri = uriOf(File(arg("path")))
                val intent = Intent(Intent.ACTION_SEND).setType(arg("mime")).putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                intent.clipData = ClipData.newRawUri(null, uri)
                startActivity(Intent.createChooser(intent, null))
                result.success(null)
            }
            "installApk" -> {
                startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uriOf(File(arg("path"))), "application/vnd.android.package-archive").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                result.success(null)
            }
            "openUrl" -> {
                val uri = Uri.parse(arg("url"))
                require(uri.scheme == "https") { "Endereço não permitido" }
                startActivity(Intent(Intent.ACTION_VIEW, uri))
                result.success(null)
            }
            "metered" -> result.success(getSystemService(ConnectivityManager::class.java).isActiveNetworkMetered)
            "askNotifications" -> askNotifications(result)
            "working" -> { WorkService.update(applicationContext, arg("title"), arg("text"), call.argument<Int>("percent")!!); result.success(null) }
            "idle" -> { WorkService.stop(); result.success(null) }
            "finished" -> { if (!visible) WorkService.finished(applicationContext, arg("title"), arg("text")); result.success(null) }
            else -> result.notImplemented()
        }
    }

    private fun device(): Map<String, Any> {
        val memory = ActivityManager.MemoryInfo().also { getSystemService(ActivityManager::class.java).getMemoryInfo(it) }
        val features = try { File("/proc/cpuinfo").readLines().firstOrNull { it.startsWith("Features") }?.substringAfter(':')?.trim() ?: "" } catch (_: IOException) { "" }
        // Núcleos rápidos: os que passam de 70% da maior frequência. Os lentos atrasam o cálculo em conjunto.
        val speeds = (0 until Runtime.getRuntime().availableProcessors()).mapNotNull { i ->
            try { File("/sys/devices/system/cpu/cpu$i/cpufreq/cpuinfo_max_freq").readText().trim().toLong() } catch (_: Exception) { null }
        }
        val fast = if (speeds.size < 2) (Runtime.getRuntime().availableProcessors() + 1) / 2 else speeds.count { it >= speeds.max() * 0.7 }
        val brand = Build.MANUFACTURER.replaceFirstChar { it.uppercase() }
        val given = Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME)
        return mapOf(
            "name" to (given?.takeIf { it.isNotBlank() } ?: if (Build.MODEL.startsWith(brand, true)) Build.MODEL else "$brand ${Build.MODEL}"),
            "ramMb" to (memory.totalMem / 1048576).toInt(), "freeMb" to (StatFs(filesDir.path).availableBytes / 1048576).toInt(),
            "features" to features, "abi" to Build.SUPPORTED_ABIS.first(), "fast" to fast, "libDir" to applicationInfo.nativeLibraryDir,
        )
    }

    /** Voltar na tela inicial só minimiza: fechar mataria a música que está sendo criada. */
    override fun popSystemNavigator(): Boolean { moveTaskToBack(true); return true }

    override fun onResume() { super.onResume(); visible = true }
    override fun onPause() { visible = false; super.onPause() }

    private fun askNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) return result.success(true)
        asking?.success(false)
        asking = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4102)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (requestCode != 4102) return super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        asking?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        asking = null
    }

    /** Decodifica o áudio e devolve a energia média de cada 1024 amostras, para desenhar a onda. */
    private fun levels(path: String): DoubleArray? {
        val source = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            source.setDataSource(path)
            val track = (0 until source.trackCount).firstOrNull { source.getTrackFormat(it).getString(MediaFormat.KEY_MIME)!!.startsWith("audio/") } ?: return null
            source.selectTrack(track)
            val format = source.getTrackFormat(track)
            codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!).apply { configure(format, null, null, 0); start() }
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var out = DoubleArray(16384)
            var size = 0; var sum = 0.0; var n = 0
            var samples = ShortArray(0)
            val info = MediaCodec.BufferInfo()
            var fed = false
            while (true) {
                if (!fed) {
                    val i = codec.dequeueInputBuffer(5000)
                    if (i >= 0) {
                        val got = source.readSampleData(codec.getInputBuffer(i)!!, 0)
                        fed = got < 0
                        codec.queueInputBuffer(i, 0, maxOf(got, 0), maxOf(source.sampleTime, 0), if (fed) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                        if (!fed) source.advance()
                    }
                }
                val o = codec.dequeueOutputBuffer(info, 5000)
                if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    val now = codec.outputFormat
                    channels = now.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    if (now.containsKey(MediaFormat.KEY_PCM_ENCODING) && now.getInteger(MediaFormat.KEY_PCM_ENCODING) != AudioFormat.ENCODING_PCM_16BIT) return null
                }
                if (o < 0) continue
                val pcm = codec.getOutputBuffer(o)!!.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                val count = info.size / 2
                if (samples.size < count) samples = ShortArray(count)
                pcm.get(samples, 0, count)
                codec.releaseOutputBuffer(o, false)
                for (k in 0 until count) {
                    val v = samples[k] / 32768.0
                    sum += v * v
                    if (++n == 1024 * channels) {
                        if (size == out.size) out = out.copyOf(size * 2)
                        out[size++] = sum / n
                        sum = 0.0; n = 0
                    }
                }
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return out.copyOf(size)
            }
        } finally {
            codec?.release()
            source.release()
        }
    }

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

    private companion object { @Volatile var visible = false }
}
