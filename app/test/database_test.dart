import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonora_ai/data/database.dart';
import 'package:sonora_ai/data/models.dart';

import 'helpers.dart';

void main() {
  late AppDatabase db;
  setUp(() async => db = await memoryDb());
  tearDown(() => db.db.close());

  test('projeto: nome automático, versões, duplicação e exclusão', () async {
    final p = await db.createProject();
    await db.saveDraft(p.id, draft);
    expect((await db.project(p.id))!.title, 'Férias do TI');
    await db.renameProject(p.id, 'Meu nome');
    await db.saveDraft(p.id, draft.withFields({'title': 'Outro'}));
    expect((await db.project(p.id))!.title, 'Meu nome');
    await db.addLyricsVersion(p.id, 'v1', 'a');
    await db.addLyricsVersion(p.id, 'v1 de novo', 'a');
    await db.addLyricsVersion(p.id, 'v2', 'b');
    expect((await db.lyricsVersions(p.id)).map((v) => v.label), ['v2', 'v1']);
    final c = (await db.duplicateProject(p.id))!;
    expect(c.title, 'Meu nome (cópia)');
    expect((await db.lyricsVersions(c.id)).map((v) => v.content), ['b', 'a']);
    await db.insertSong(song('s', project: p.id));
    await db.deleteProject(p.id);
    expect((await db.projects()).map((x) => x.id), [c.id]);
    expect(await db.lyricsVersions(p.id), isEmpty);
    expect(await db.song('s'), isNotNull);
  });

  test('playlists: ordem, repetição e música na lixeira', () async {
    for (final id in ['a', 'b', 'c']) {
      await db.insertSong(song(id));
    }
    final p = await db.savePlaylist('Festa');
    for (final id in ['a', 'b', 'c', 'a']) {
      await db.addToPlaylist(p, id);
    }
    await db.reorderPlaylist(p, ['c', 'a', 'b']);
    expect((await db.playlistSongs(p)).map((s) => s.id), ['c', 'a', 'b']);
    await db.updateSong('a', {'deleted_at': 1});
    expect((await db.playlists()).single.count, 2);
    await db.removeSong('c');
    expect((await db.playlistSongs(p)).map((s) => s.id), ['b']);
  });

  test('música não é duplicada ao chegar duas vezes', () async {
    expect(await db.insertSong(song('a')), isTrue);
    await db.updateSong('a', {'title': 'Meu título'});
    await db.insertSong(song('a'));
    expect((await db.songs()).single.title, 'Meu título');
  });

  test('backup restaura tudo em outro aparelho e não sobrescreve', () async {
    final p = await db.createProject(draft: draft);
    await db.addLyricsVersion(p.id, 'v1', lyrics);
    await db.addMessage(p.id, 'assistant', 'oi', draft: draft);
    await db.insertSong(song('s', project: p.id));
    await db.addToPlaylist(await db.savePlaylist('Festa'), 's');
    await db.saveServer(const ServerConfig(id: 'x', name: 'Casa', url: 'http://10.0.0.1', kind: 'own'));
    final dump = await db.dump();
    expect(dump, isNot(contains('10.0.0.1')));
    final other = await memoryDb();
    expect(await other.restore(dump), 2);
    expect(await other.restore(dump), 0);
    expect((await other.messages(p.id)).single.draft!.toJson(), draft.toJson());
    expect((await other.playlists()).single.count, 1);
    // projeto apagado volta quando a pessoa restaura
    await db.deleteProject(p.id);
    await db.restore(dump);
    expect((await db.projects()).single.id, p.id);
    expect(await db.lyricsVersions(p.id), hasLength(1));
    await other.db.close();
  });

  test('backup inválido ou malicioso', () async {
    for (final bad in ['nada', '[]', '{"format":"outro"}', '{"format":"sonora-backup","version":9}']) {
      await expectLater(db.restore(bad), throwsFormatException, reason: bad);
    }
    final row = song('s').toRow()..['file'] = '../../sonora.db'..['intruso'] = 1;
    await db.restore(jsonEncode({'format': 'sonora-backup', 'version': 1, 'songs': [row]}));
    expect((await db.songs()).single.file, isNull);
  });

  test('servidores: sempre um padrão', () async {
    ServerConfig s(String id, bool d) => ServerConfig(id: id, name: id, url: 'http://10.0.0.1', kind: 'own', isDefault: d);
    await db.saveServer(s('a', true));
    await db.saveServer(s('b', true));
    expect((await db.servers()).where((x) => x.isDefault).map((x) => x.id), ['b']);
    await db.deleteServer('b');
    expect((await db.servers()).single.isDefault, isTrue);
  });
}
