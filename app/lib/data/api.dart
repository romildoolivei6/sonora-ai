import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import 'models.dart';

class ApiError implements Exception {
  const ApiError(this.message, {this.status, this.offline = false});
  final String message;
  final int? status;

  /// O servidor não foi alcançado: o pedido pode não ter chegado.
  final bool offline;
  @override
  String toString() => message;
}

class Session {
  const Session({required this.access, required this.refresh, required this.name, required this.email, required this.isAdmin});
  final String access, refresh, name, email;
  final bool isAdmin;

  factory Session.fromTokens(Map<String, dynamic> j) {
    final u = j['user'] as Map<String, dynamic>;
    return Session(access: j['access_token'] as String, refresh: j['refresh_token'] as String, name: u['name'] as String,
        email: u['email'] as String, isAdmin: u['is_admin'] == true);
  }
  factory Session.decode(String s) {
    final j = jsonDecode(s) as Map<String, dynamic>;
    return Session(access: j['a'] as String, refresh: j['r'] as String, name: j['n'] as String, email: j['e'] as String, isAdmin: j['m'] == true);
  }
  String encode() => jsonEncode({'a': access, 'r': refresh, 'n': name, 'e': email, 'm': isAdmin});
}

/// Cliente do servidor Sonora AI. Renova a sessão sozinho quando ela vence.
class Api {
  Api(this.server, {this.session, this.onSession, HttpClientAdapter? adapter})
      : dio = Dio(BaseOptions(
          baseUrl: server.url, connectTimeout: Duration(seconds: server.timeoutS.clamp(5, 60)),
          receiveTimeout: Duration(seconds: server.timeoutS), sendTimeout: Duration(seconds: server.timeoutS), followRedirects: false,
          validateStatus: (_) => true,
        )) {
    if (adapter != null) dio.httpClientAdapter = adapter;
  }

  final ServerConfig server;
  final Dio dio;
  Session? session;

  /// Avisa quando os tokens mudam; nulo quando a sessão acabou de vez.
  final Future<void> Function(Session?)? onSession;
  Future<void>? _refreshing;

  Future<Response<dynamic>> _raw(String method, String path, {Object? body, Map<String, dynamic>? query, ResponseType? type, Duration? timeout,
      CancelToken? cancel, bool auth = true}) async {
    try {
      return await dio.request<dynamic>(path, data: body, queryParameters: query, cancelToken: cancel, options: Options(
        method: method, responseType: type, receiveTimeout: timeout,
        headers: {if (auth && session != null) 'Authorization': 'Bearer ${session!.access}'},
      ));
    } on DioException catch (e) {
      throw switch (e.type) {
        DioExceptionType.badCertificate => const ApiError('O certificado de segurança do servidor não é válido.'),
        DioExceptionType.receiveTimeout => const ApiError('O servidor demorou demais para responder.', offline: true),
        DioExceptionType.cancel => const ApiError('Cancelado.'),
        _ => e.error is HandshakeException
            ? const ApiError('Não foi possível criar uma conexão segura com o servidor.')
            : const ApiError('Não consegui falar com o servidor. Confira a internet e se ele está ligado.', offline: true),
      };
    }
  }

  Future<Response<dynamic>> request(String method, String path, {Object? body, Map<String, dynamic>? query, ResponseType? type,
      Duration? timeout, CancelToken? cancel, bool auth = true}) async {
    var r = await _raw(method, path, body: body, query: query, type: type, timeout: timeout, cancel: cancel, auth: auth);
    if (r.statusCode == 401 && auth && session != null) {
      await (_refreshing ??= _refresh().whenComplete(() => _refreshing = null));
      r = await _raw(method, path, body: body is FormData ? body.clone() : body, query: query, type: type, timeout: timeout, cancel: cancel);
    }
    final code = r.statusCode ?? 0;
    if (code >= 200 && code < 300) return r;
    throw ApiError(await _message(r), status: code);
  }

  Future<void> _refresh() async {
    final r = await _raw('POST', '/auth/refresh', body: {'refresh_token': session!.refresh}, auth: false);
    if (r.statusCode == 200) {
      session = Session.fromTokens(r.data as Map<String, dynamic>);
      await onSession?.call(session);
    } else if (r.statusCode == 401) {
      session = null;
      await onSession?.call(null);
      throw const ApiError('Sua sessão terminou. Entre de novo no servidor.', status: 401);
    } else {
      throw ApiError(await _message(r), status: r.statusCode);
    }
  }

  static Future<String> _message(Response<dynamic> r) async {
    var data = r.data;
    try {
      if (data is ResponseBody) data = await utf8.decodeStream(data.stream);
      if (data is List<int>) data = utf8.decode(data);
      if (data is String && data.startsWith('{')) data = jsonDecode(data);
    } catch (_) {/* corpo ilegível: usa a mensagem padrão */}
    if (data is Map && data['detail'] is String) return data['detail'] as String;
    if (r.statusCode == 404) return 'Este endereço não parece ser um servidor do Sonora AI.';
    return 'O servidor respondeu com erro ${r.statusCode}.';
  }

  Future<Map<String, dynamic>> _map(String m, String p, {Object? body, Duration? timeout, bool auth = true}) async {
    final r = await request(m, p, body: body, timeout: timeout, auth: auth);
    if (r.data is! Map) throw const ApiError('Este endereço não parece ser um servidor do Sonora AI.');
    return (r.data as Map).cast<String, dynamic>();
  }

  Future<List<Map<String, dynamic>>> _list(String p, {Map<String, dynamic>? query}) async =>
      ((await request('GET', p, query: query)).data as List).cast<Map<String, dynamic>>();

  // --- servidor e conta ---
  Future<Map<String, dynamic>> health() async {
    final r = await _map('GET', '/health', auth: false, timeout: const Duration(seconds: 10));
    if (r['service'] != 'sonora-ai') throw const ApiError('Este endereço não parece ser um servidor do Sonora AI.');
    return r;
  }

  Future<void> login(String email, String password) => _open('/auth/login', {'email': email, 'password': password});
  Future<void> register(String name, String email, String password, String code) =>
      _open('/auth/register', {'name': name, 'email': email, 'password': password, 'setup_code': code});
  Future<void> _open(String path, Map<String, dynamic> body) async {
    session = Session.fromTokens(await _map('POST', path, body: body, auth: false));
    await onSession?.call(session);
  }

  Future<void> logout() async {
    try {
      await request('POST', '/auth/logout');
    } on ApiError {/* sem conexão, a sessão vence sozinha no servidor */}
    session = null;
    await onSession?.call(null);
  }

  Future<void> deleteAccount(String password) async {
    await request('POST', '/me/delete', body: {'password': password});
    session = null;
    await onSession?.call(null);
  }

  Future<Map<String, dynamic>> diagnostics() => _map('GET', '/diagnostics');

  // --- provedores ---
  Future<List<ProviderInfo>> providers() async => (await _list('/providers')).map(ProviderInfo.new).toList();
  Future<ProviderInfo> configure(String id, Map<String, dynamic> body) async => ProviderInfo(await _map('PUT', '/providers/$id', body: body));
  Future<Map<String, dynamic>> testProvider(String id) => _map('POST', '/providers/$id/test', timeout: const Duration(seconds: 40));

  // --- letras ---
  static const _aiTimeout = Duration(minutes: 10);
  Future<Map<String, dynamic>> chat(String provider, List<Map<String, String>> messages, Composition? draft) => _map('POST', '/assistant/chat',
      timeout: _aiTimeout, body: {'provider': provider, 'messages': messages, 'draft': draft?.toJson()});
  Future<Map<String, dynamic>> lyrics(String provider, String action, Composition c, {String selection = '', String instruction = ''}) =>
      _map('POST', '/lyrics', timeout: _aiTimeout,
          body: {'provider': provider, 'action': action, 'composition': c.toJson(), 'selection': selection, 'instruction': instruction});

  // --- geração ---
  Map<String, dynamic> _gen(String provider, Composition c) => {'provider': provider, 'composition': c.toJson(), 'versions': c.versions};
  Future<Map<String, dynamic>> estimate(String provider, Composition c) => _map('POST', '/generations/estimate', body: _gen(provider, c));
  Future<Map<String, dynamic>> generate(String id, String projectId, String provider, Composition c) =>
      _map('POST', '/generations', body: {'id': id, 'project_id': projectId, ..._gen(provider, c)});
  Future<Map<String, dynamic>> task(String id) => _map('GET', '/generations/$id');
  Future<List<Map<String, dynamic>>> tasks() => _list('/generations');
  Future<Map<String, dynamic>> cancel(String id) => _map('POST', '/generations/$id/cancel');

  /// Atualizações das tarefas enquanto a conexão durar.
  Stream<Map<String, dynamic>> events(CancelToken cancel) async* {
    final r = await request('GET', '/events', type: ResponseType.stream, timeout: const Duration(seconds: 40), cancel: cancel);
    final lines = (r.data as ResponseBody).stream.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter());
    await for (final line in lines) {
      if (line.startsWith('data: ')) yield jsonDecode(line.substring(6)) as Map<String, dynamic>;
    }
  }

  // --- biblioteca ---
  Future<List<Map<String, dynamic>>> library() => _list('/library');
  Future<void> renameSong(String id, String title) => request('PATCH', '/songs/$id', body: {'title': title});
  Future<void> deleteSong(String id) => request('DELETE', '/songs/$id');
  Future<void> uploadCover(String id, String path) async =>
      request('PUT', '/songs/$id/cover', body: FormData.fromMap({'file': await MultipartFile.fromFile(path, filename: 'capa')}));
  Future<List<int>> generateCover(String provider, String prompt) async => (await request('POST', '/covers',
          body: {'provider': provider, 'prompt': prompt}, type: ResponseType.bytes, timeout: const Duration(minutes: 5))).data as List<int>;

  Future<void> downloadAudio(String id, String target, {void Function(double)? onProgress}) => _download('/songs/$id/audio', target, onProgress);
  Future<void> export(String id, String format, String target) =>
      _download('/songs/$id/export?format=$format', target, null, timeout: const Duration(minutes: 6));

  /// Baixa para um arquivo temporário e só troca o nome no fim: queda de rede não deixa arquivo pela metade.
  Future<void> _download(String path, String target, void Function(double)? onProgress, {Duration? timeout}) async {
    final r = await request('GET', path, type: ResponseType.stream, timeout: timeout ?? const Duration(seconds: 60));
    final total = int.tryParse(r.headers.value('content-length') ?? '') ?? 0;
    final tmp = File('$target.parcial');
    final out = tmp.openWrite();
    var got = 0;
    try {
      await for (final chunk in (r.data as ResponseBody).stream) {
        out.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress?.call(got / total);
      }
      await out.close();
      if (total > 0 && got != total) throw const ApiError('O download foi interrompido.', offline: true);
      await tmp.rename(target);
    } catch (e) {
      await out.close().catchError((_) {});
      if (tmp.existsSync()) tmp.deleteSync();
      if (e is ApiError) rethrow;
      throw const ApiError('O download foi interrompido. Verifique a conexão e o espaço livre.', offline: true);
    }
  }

  // --- projetos ---
  Future<List<Map<String, dynamic>>> projects(int since) => _list('/projects', query: {'since': since});
  Future<void> pushProject(String id, Map<String, dynamic> body) => request('PUT', '/projects/$id', body: body);

  void close() => dio.close(force: true);
}
