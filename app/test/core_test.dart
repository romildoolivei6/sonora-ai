import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonora_ai/core/util.dart';
import 'package:sonora_ai/data/lyrics.dart';
import 'package:sonora_ai/data/models.dart';
import 'package:sonora_ai/services/spectrum.dart';
import 'package:sonora_ai/ui/library.dart';

import 'helpers.dart';

void main() {
  test('identificadores são UUID v4 e não se repetem', () {
    final ids = {for (var i = 0; i < 2000; i++) newId()};
    expect(ids.length, 2000);
    expect(ids.every(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch), isTrue);
  });

  test('formatação', () {
    expect(formatDuration(65400), '1:05');
    expect(formatDuration(3725000), '1:02:05');
    expect(formatBytes(1536 * 1024), '1,5 MB');
    final now = DateTime(2027, 1, 1, 10);
    expect(formatDate(DateTime(2027, 1, 1, 9, 5).millisecondsSinceEpoch, now: now), 'Hoje, 09:05');
    expect(formatDate(DateTime(2026, 12, 31, 23, 59).millisecondsSinceEpoch, now: now), 'Ontem, 23:59');
    expect(formatDate(DateTime(2026, 5, 3).millisecondsSinceEpoch, now: now), '3 mai 2026');
    expect(safeFileName('Férias: do/TI?', 'mp3'), 'Férias doTI.mp3');
    expect(safeFileName('../..', 'mp3'), 'musica.mp3');
    expect(compareVersions('1.10.0', '1.9.9'), greaterThan(0));
    expect(compareVersions('v1.0.0+3', '1.0.0'), 0);
  });

  test('endereço do servidor: HTTP só em rede local', () {
    expect(checkServerUrl('192.168.0.10:8080').url, 'http://192.168.0.10:8080');
    expect(checkServerUrl('100.101.102.103:8080/').url, 'http://100.101.102.103:8080');
    expect(checkServerUrl('sonora.exemplo.com').url, 'https://sonora.exemplo.com');
    expect(checkServerUrl('https://x.com/api//').url, 'https://x.com/api');
    for (final bad in ['http://sonora.exemplo.com', 'http://8.8.8.8', 'http://172.32.0.1', 'http://192.168.0.1.atacante.com', 'ftp://192.168.0.1', '', 'http://']) {
      expect(checkServerUrl(bad).error, isNotNull, reason: bad);
    }
  });

  test('partes da letra: separar, juntar e numerar', () {
    final s = parseSections('solta\n$lyrics\n[Solo]');
    expect(s.map((x) => x.name), ['Verso', 'Verso 1', 'Refrão', 'Solo']);
    expect(joinSections(parseSections(lyrics)), lyrics);
    expect(sungLines(lyrics).length, 3);
    expect(numberedSection('Verso', s), 'Verso 3');
    expect(numberedSection('Refrão', s), 'Refrão');
  });

  test('desfazer e refazer agrupam a digitação', () {
    final h = UndoHistory('');
    h.push('a', typing: true, now: 1000);
    h.push('ab', typing: true, now: 1200);
    h.push('ab c', typing: true, now: 5000);
    expect(h.undo(), 'ab');
    expect(h.undo(), '');
    expect(h.canUndo, isFalse);
    expect(h.redo(), 'ab');
    h.push('outro');
    expect(h.canRedo, isFalse);
    expect(h.undo(), 'ab');
  });

  test('composição sobrevive à ida e volta em JSON e permite limpar campos', () {
    final c = Composition.fromJson(jsonDecode(jsonEncode(draft.toJson())) as Map<String, dynamic>);
    expect(c.toJson(), draft.toJson());
    expect(c.withFields({'bpm': null, 'vocals': ['Sem vocais']}).toJson(), containsPair('bpm', null));
    expect(c.withFields({'vocals': ['Sem vocais']}).instrumental, isTrue);
    expect(Composition.fromJson(const {'language': 'xx', 'vocals': null, 'duration_s': 'x'}).language, 'pt');
  });

  test('LRC só existe com tempos marcados', () {
    expect(song('a').toLrc(), isNull);
    const s = Song(id: 'a', title: 'T', createdAt: 0, durationMs: 65000, timed: [TimedLine(1230, 'Um'), TimedLine(61050, 'Dois')]);
    expect(s.toLrc(), '[ti:T]\n[length:1:05]\n[by:Sonora AI]\n[00:01.23]Um\n[01:01.05]Dois\n');
  });

  test('filtros, pesquisa sem acento e ordenação', () {
    final all = [song('a', title: 'Açaí', genre: 'Samba'), song('b', title: 'Zebra', daysAgo: 20, favorite: true, vocals: false, text: ''), song('c', title: 'bola', daysAgo: 400, file: null, text: '')];
    List<String> ids(List<Song> s) => [for (final x in s) x.id];
    expect(ids(filterSongs(all)), ['a', 'b', 'c']);
    expect(ids(filterSongs(all, query: 'acai')), ['a']);
    expect(ids(filterSongs(all, query: 'reinicia')), ['a']);
    expect(ids(filterSongs(all, filter: 'Favoritos')), ['b']);
    expect(ids(filterSongs(all, filter: 'Instrumentais')), ['b']);
    expect(ids(filterSongs(all, filter: 'Downloads')), ['a', 'b']);
    expect(ids(filterSongs(all, period: '30', sort: 'old')), ['b', 'a']);
    expect(ids(filterSongs(all, sort: 'title')), ['a', 'c', 'b']);
    expect(ids(filterSongs(all, genre: 'Samba')), ['a']);
  });

  test('espectro: leitura, interpolação e arquivo inválido', () {
    final s = Spectrum.parse(Uint8List.fromList([1, 2, 10, 0, 3, 9, 8, 7, 0, 255, 255, 0]))!;
    expect(s.peaks, [9, 8, 7]);
    expect(s.at(Duration.zero, 1), 1);
    expect(s.at(const Duration(milliseconds: 50), 0), closeTo(0.5, 0.01));
    expect(s.at(const Duration(hours: 1), 0), 1);
    expect(Spectrum.parse(Uint8List.fromList([1, 2])), isNull);
    expect(Spectrum.parse(Uint8List.fromList([2, 2, 10, 0, 1, 0])), isNull);
  });
}
