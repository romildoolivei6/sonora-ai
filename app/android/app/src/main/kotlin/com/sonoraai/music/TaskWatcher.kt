package com.sonoraai.music

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/**
 * Consulta uma geração com o aplicativo fechado e avisa quando ela termina.
 * O endereço traz um código que só permite ler o estado dessa tarefa, nunca a conta.
 */
class TaskWatcher(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result {
        val url = inputData.getString("url") ?: return Result.failure()
        val id = inputData.getString("id") ?: return Result.failure()
        // O Android encerra um trabalho comum depois de 10 minutos; o resto fica para a próxima tentativa.
        val end = System.currentTimeMillis() + 8 * 60_000
        while (System.currentTimeMillis() < end && !isStopped) {
            val state = try { read(url) } catch (_: java.io.IOException) { return retry() } ?: return Result.failure()
            if (state.getBoolean("finished")) {
                if (!appVisible) notify(id, state.getString("title"), state.getString("status"))
                return Result.success()
            }
            try { Thread.sleep(8000) } catch (_: InterruptedException) { return retry() }
        }
        return retry()
    }

    private fun retry() = if (runAttemptCount > 60) Result.failure() else Result.retry()

    private fun read(url: String): JSONObject? {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 10_000
        c.readTimeout = 10_000
        c.instanceFollowRedirects = false
        try {
            if (c.responseCode == 404) return null
            if (c.responseCode != 200) throw java.io.IOException("HTTP ${c.responseCode}")
            return JSONObject(c.inputStream.bufferedReader().use { it.readText() })
        } finally {
            c.disconnect()
        }
    }

    private fun notify(id: String, title: String, status: String) {
        val text = when (status) { "completed" -> "Sua música está pronta para ouvir."; "failed" -> "A música não pôde ser gerada. Toque para ver o motivo."; else -> return }
        val ctx = applicationContext
        if (Build.VERSION.SDK_INT >= 33 && ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val manager = ctx.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel("geracoes", "Músicas prontas", NotificationManager.IMPORTANCE_DEFAULT))
        val open = PendingIntent.getActivity(ctx, 0, Intent(ctx, MainActivity::class.java).setAction(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), PendingIntent.FLAG_IMMUTABLE)
        manager.notify(id.hashCode(), NotificationCompat.Builder(ctx, "geracoes").setSmallIcon(R.drawable.ic_notification).setColor(0xFF8B5CF6.toInt())
            .setContentTitle(title).setContentText(text).setContentIntent(open).setAutoCancel(true).build())
    }

    companion object {
        @Volatile var appVisible = false

        fun start(context: Context, id: String, url: String, title: String) {
            val work = OneTimeWorkRequestBuilder<TaskWatcher>().setInputData(workDataOf("id" to id, "url" to url, "title" to title))
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.LINEAR, 15, TimeUnit.SECONDS).build()
            WorkManager.getInstance(context).enqueueUniqueWork("geracao-$id", ExistingWorkPolicy.REPLACE, work)
        }

        fun stop(context: Context, id: String) { WorkManager.getInstance(context).cancelUniqueWork("geracao-$id") }
    }
}
