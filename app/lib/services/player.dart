import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import '../data/models.dart';

/// Player em segundo plano: notificação, tela de bloqueio, Bluetooth e fones.
class SonoraPlayer extends BaseAudioHandler with SeekHandler {
  SonoraPlayer(this.audioPath, this.coverPath) {
    player.playbackEventStream.listen((_) => _broadcast(), onError: (Object _) => _broadcast());
    player.shuffleModeEnabledStream.listen((_) => _broadcast());
    player.loopModeStream.listen((_) => _broadcast());
    player.speedStream.listen((_) => _broadcast());
    player.currentIndexStream.listen((_) => _syncCurrent());
    player.processingStateStream.listen((s) {
      if (s == ProcessingState.completed) {
        // Fim da fila: volta ao começo, parado, para o próximo toque em reproduzir funcionar.
        player.pause();
        player.seek(Duration.zero, index: player.effectiveIndices.isEmpty ? 0 : player.effectiveIndices.first);
      }
    });
  }

  final player = AudioPlayer();
  final String Function(Song) audioPath;
  final String? Function(Song) coverPath;
  final _current = StreamController<Song?>.broadcast();
  List<Song> songs = [];
  Song? current;

  /// Chamado quando uma música nova começa.
  void Function(Song)? onPlayed;
  Stream<Song?> get currentStream => _current.stream;

  static Future<void> configureSession() async => (await AudioSession.instance).configure(const AudioSessionConfiguration.music());

  Future<void> playSongs(List<Song> list, {int index = 0, bool shuffle = false}) async {
    final playable = list.where((s) => s.offline && File(audioPath(s)).existsSync()).toList();
    if (playable.isEmpty) return;
    final wanted = index < list.length ? playable.indexWhere((s) => s.id == list[index].id) : 0;
    songs = playable;
    current = null;
    queue.add([for (final s in playable) _item(s)]);
    await player.setShuffleModeEnabled(shuffle);
    await player.setAudioSources([for (final s in playable) AudioSource.file(audioPath(s))], initialIndex: wanted < 0 ? 0 : wanted);
    if (shuffle) await player.shuffle();
    _syncCurrent();
    unawaited(player.play());
  }

  MediaItem _item(Song s) {
    final cover = coverPath(s);
    return MediaItem(id: s.id, title: s.title, artist: s.genre.isEmpty ? 'Sonora AI' : s.genre, album: 'Sonora AI',
        duration: s.durationMs > 0 ? Duration(milliseconds: s.durationMs) : null, artUri: cover == null ? null : Uri.file(cover));
  }

  void _syncCurrent() {
    final i = player.currentIndex;
    final song = i == null || i >= songs.length ? null : songs[i];
    if (song == null || song.id == current?.id) return;
    current = song;
    mediaItem.add(_item(song));
    _current.add(song);
    onPlayed?.call(song);
  }

  /// Título, capa ou letra mudaram enquanto a música toca.
  void refresh(List<Song> latest) {
    final byId = {for (final s in latest) s.id: s};
    songs = [for (final s in songs) byId[s.id] ?? s];
    final now = current == null ? null : byId[current!.id];
    if (now == null || identical(now, current)) return;
    final changed = now.title != current!.title || now.cover != current!.cover;
    current = now;
    if (changed) mediaItem.add(_item(now));
    _current.add(now);
  }

  /// Tira uma música da fila antes de o arquivo ser apagado.
  Future<void> removeSong(String id) async {
    final i = songs.indexWhere((s) => s.id == id);
    if (i < 0) return;
    if (songs.length == 1) return stop();
    songs = [...songs]..removeAt(i);
    await player.removeAudioSourceAt(i);
    queue.add([for (final s in songs) _item(s)]);
    _syncCurrent();
  }

  @override
  Future<void> play() => player.play();
  @override
  Future<void> pause() => player.pause();
  @override
  Future<void> seek(Duration position) => player.seek(position);
  @override
  Future<void> skipToNext() => player.seekToNext();
  @override
  Future<void> skipToPrevious() =>
      player.position.inSeconds > 3 || !player.hasPrevious ? player.seek(Duration.zero) : player.seekToPrevious();
  @override
  Future<void> skipToQueueItem(int index) => player.seek(Duration.zero, index: index);
  @override
  Future<void> setSpeed(double speed) => player.setSpeed(speed);
  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final on = shuffleMode != AudioServiceShuffleMode.none;
    if (on) await player.shuffle();
    await player.setShuffleModeEnabled(on);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) => player.setLoopMode(switch (repeatMode) {
        AudioServiceRepeatMode.none => LoopMode.off,
        AudioServiceRepeatMode.one => LoopMode.one,
        _ => LoopMode.all,
      });

  @override
  Future<void> stop() async {
    await player.stop();
    songs = [];
    current = null;
    _current.add(null);
    queue.add([]);
    await super.stop();
  }

  @override
  Future<void> onTaskRemoved() async {
    if (!player.playing) await stop();
  }

  void _broadcast() {
    playbackState.add(PlaybackState(
      controls: [MediaControl.skipToPrevious, if (player.playing) MediaControl.pause else MediaControl.play, MediaControl.skipToNext],
      systemActions: const {MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: switch (player.processingState) {
        ProcessingState.idle => AudioProcessingState.idle,
        ProcessingState.loading => AudioProcessingState.loading,
        ProcessingState.buffering => AudioProcessingState.buffering,
        ProcessingState.ready => AudioProcessingState.ready,
        ProcessingState.completed => AudioProcessingState.completed,
      },
      playing: player.playing, updatePosition: player.position, bufferedPosition: player.bufferedPosition, speed: player.speed,
      queueIndex: player.currentIndex,
      shuffleMode: player.shuffleModeEnabled ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
      repeatMode: switch (player.loopMode) {
        LoopMode.off => AudioServiceRepeatMode.none,
        LoopMode.one => AudioServiceRepeatMode.one,
        LoopMode.all => AudioServiceRepeatMode.all,
      },
    ));
  }
}
