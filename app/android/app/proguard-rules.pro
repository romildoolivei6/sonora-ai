# O WorkManager cria estas classes por reflexão. Sem isto, o otimizador remove os construtores e o aplicativo trava ao abrir.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class * extends androidx.work.ListenableWorker { <init>(android.content.Context, androidx.work.WorkerParameters); }
-keep class * extends androidx.work.InputMerger { <init>(); }
