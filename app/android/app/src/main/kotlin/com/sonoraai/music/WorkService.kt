package com.sonoraai.music

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import com.ryanheise.audioservice.AudioService

/** Mantém o aplicativo trabalhando com a tela apagada, enquanto baixa um modelo ou cria uma música. */
class WorkService : Service() {
    private var lock: PowerManager.WakeLock? = null

    // O código do aplicativo vive no serviço de áudio, que o encerra quando a janela some. Enquanto há trabalho,
    // esta ligação o mantém aberto: tirar o aplicativo dos recentes não perde a música.
    private val engine = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {}
        override fun onServiceDisconnected(name: ComponentName?) {}
    }
    private var bound = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // O Android exige o aviso fixo mesmo quando o trabalho já acabou antes de o serviço abrir.
        val note = last ?: return START_NOT_STICKY.also { stopSelf() }
        if (Build.VERSION.SDK_INT >= 34) startForeground(ID, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE) else startForeground(ID, note)
        if (!wanted) { stopForeground(STOP_FOREGROUND_REMOVE); stopSelf(); return START_NOT_STICKY }
        running = this
        if (!bound) bound = bindService(Intent(this, AudioService::class.java).setAction("android.media.browse.MediaBrowserService"), engine, Context.BIND_AUTO_CREATE)
        if (lock == null) lock = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "sonora:trabalho").apply { acquire(6 * 60 * 60 * 1000L) }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = null
        if (bound) unbindService(engine)
        bound = false
        lock?.takeIf { it.isHeld }?.release()
        lock = null
        super.onDestroy()
    }

    companion object {
        private const val ID = 7301
        @Volatile private var last: Notification? = null
        @Volatile private var wanted = false
        @Volatile private var running: WorkService? = null

        private fun open(c: Context) = PendingIntent.getActivity(c, 0, Intent(c, MainActivity::class.java).setAction(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), PendingIntent.FLAG_IMMUTABLE)

        private fun manager(c: Context): NotificationManager = c.getSystemService(NotificationManager::class.java).apply {
            createNotificationChannel(NotificationChannel("trabalho", "Criação e downloads", NotificationManager.IMPORTANCE_LOW))
            createNotificationChannel(NotificationChannel("prontas", "Músicas prontas", NotificationManager.IMPORTANCE_DEFAULT))
        }

        fun update(c: Context, title: String, text: String, percent: Int) {
            val m = manager(c)
            val note = NotificationCompat.Builder(c, "trabalho").setSmallIcon(R.drawable.ic_notification).setColor(0xFF8B5CF6.toInt()).setContentTitle(title).setContentText(text)
                .setOngoing(true).setOnlyAlertOnce(true).setContentIntent(open(c)).setProgress(100, maxOf(0, percent), percent < 0).setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE).build()
            last = note
            wanted = true
            if (running != null) m.notify(ID, note) else c.startForegroundService(Intent(c, WorkService::class.java))
        }

        fun stop() {
            wanted = false
            running?.apply { stopForeground(STOP_FOREGROUND_REMOVE); stopSelf() }
            running = null
        }

        fun finished(c: Context, title: String, text: String) {
            val m = manager(c)
            if (!m.areNotificationsEnabled()) return
            m.notify(ID + 1, NotificationCompat.Builder(c, "prontas").setSmallIcon(R.drawable.ic_notification).setColor(0xFF8B5CF6.toInt()).setContentTitle(title).setContentText(text)
                .setStyle(NotificationCompat.BigTextStyle().bigText(text)).setContentIntent(open(c)).setAutoCancel(true).build())
        }
    }
}
