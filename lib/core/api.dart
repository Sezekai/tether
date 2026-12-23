import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'models.dart';

/// A call to the PC that didn't work, with a sentence the owner can act on.
class ApiError implements Exception {
  ApiError(this.message, {this.status = 0, this.offline = false});
  final String message;
  final int status;
  final bool offline;
  bool get unpaired => status == 401;
  @override
  String toString() => message;
}

/// Everything the app asks of the PC helper. [HttpApi] talks to the real one;
/// [DemoApi] (demo_api.dart) answers with sample data for tests and screenshots.
abstract class Api {
  String get baseUrl;
  String get token;
  bool get isLocal;

  Future<Hello> hello({Duration timeout = const Duration(seconds: 3)});
  Future<PcInfo> info();
  Future<Result> settings(Map<String, Object?> patch);
  Future<List<Map<String, Object?>>> log(int since);
  Future<Result> forgetMe();
  Future<Result> removeDevice(String id);

  Future<List<AppInfo>> apps();
  Future<Result> openApp(String id);
  Future<Result> closeApp(String id, {bool force = false});
  Future<Result> saveApp(Map<String, Object?> app);
  Future<Result> removeApp(String id);
  Future<void> reorderApps(List<String> ids);
  Future<List<StartMenuItem>> startMenu();
  Future<FoundList> found();
  Future<Result> lookForApps();
  Future<Result> useFound(String key);
  Future<Result> dismissFound(String key);
  Future<Result> setAppFolders(List<String> folders);

  /// Updates for the apps in the list and Tether itself ("tether").
  Future<List<UpdateInfo>> updates();
  Future<Result> checkUpdates();
  Future<Result> startUpdate(String id, {bool force = false, bool? reopen});
  Future<Result> cancelUpdate(String id);
  String appIconUrl(String id) => '$baseUrl/apps/$id/icon?t=${Uri.encodeQueryComponent(token)}';

  Future<SystemInfo> system();
  Future<List<Proc>> processes();
  Future<Result> endProcess(int pid, {bool force = false});
  Future<Result> power(String action);

  Future<Roots> roots();
  Future<Folder> list(String path);
  String thumbUrl(String path, {int size = 160}) =>
      '$baseUrl/files/thumb?size=$size&path=${Uri.encodeQueryComponent(path)}&t=${Uri.encodeQueryComponent(token)}';
  String rawUrl(String path) => '$baseUrl/files/raw?path=${Uri.encodeQueryComponent(path)}&t=${Uri.encodeQueryComponent(token)}';
  Future<Result> openOnPc(String path);
  Future<Result> reveal(String path);
  Future<Result> rename(String path, String newName);
  Future<Result> move(List<String> paths, String dest);
  Future<Result> mkdir(String dir, String name);
  Future<Result> recycle(List<String> paths);
  Stream<SearchLine> search(String? root, String query);
  Future<List<MoveLogEntry>> moveLog();
  Future<Result> undo(String? id);

  /// Copies a PC file into [sink], from byte [from] (to resume). Reports bytes received and the total.
  Future<void> download(String path, IOSink sink, {int from = 0, void Function(int got, int total)? progress, Completer<void>? cancel});

  /// Sends bytes to a PC folder. Returns the saved file's entry (its name may get " (2)").
  Future<FileEntry> upload(String dir, String name, Stream<List<int>> data, int length,
      {void Function(int sent)? progress, Completer<void>? cancel});

  Future<ClipInfo> clipboard();
  Future<Uint8List?> clipboardImage();
  Future<Result> setClipboardText(String text);
  Future<Result> setClipboardImage(Uint8List rgba, int width, int height);
  Future<Result> openUrl(String url);

  // PC window only
  Future<(String code, DateTime expires)> pairCode();
  Future<String> pendingScreen();
  Future<List<StorageItem>> storage();
  Future<Result> moveStorage(String to);
  Future<Result> clearLogs();
  Future<Result> reset(String part);
  Future<Result> firewall();
  Future<Result> quitHelper();
}

class HttpApi extends Api {
  HttpApi(this.baseUrl, this.token, {this.isLocal = false});

  @override
  final String baseUrl;
  @override
  final String token;
  @override
  final bool isLocal;

  static final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 4)
    ..idleTimeout = const Duration(seconds: 15);

  /// Pairs this phone with the PC at [baseUrl] using the code shown on the PC.
  static Future<PairResult> pair(String baseUrl, String code, String deviceName) async {
    final api = HttpApi(baseUrl, '');
    final m = await api._json('POST', '/pair', body: {'code': code, 'device': deviceName}, auth: false);
    return PairResult.fromJson(m as Map);
  }

  static Future<Hello> helloAt(String baseUrl, {Duration timeout = const Duration(seconds: 3)}) =>
      HttpApi(baseUrl, '').hello(timeout: timeout);

  Future<HttpClientRequest> _open(String method, String path, {bool auth = true}) async {
    final req = await _client.openUrl(method, Uri.parse('$baseUrl$path'));
    if (auth) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    return req;
  }

  Future<Object?> _json(String method, String path,
      {Object? body, bool auth = true, Duration timeout = const Duration(seconds: 20)}) async {
    try {
      final req = await _open(method, path, auth: auth).timeout(timeout);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close().timeout(timeout);
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      final data = text.isEmpty ? null : jsonDecode(text);
      if (res.statusCode >= 400) {
        String msg = 'The PC said no (${res.statusCode}).';
        if (data is Map) msg = (data['error'] ?? data['message'] ?? msg).toString();
        // Most actions answer 400 with {ok:false, message}; let callers read those as results.
        if (res.statusCode == 400 && data is Map && data.containsKey('ok')) return data;
        throw ApiError(msg, status: res.statusCode);
      }
      return data;
    } on ApiError {
      rethrow;
    } on TimeoutException {
      throw ApiError('The PC didn\'t answer in time. It may be asleep or off.', offline: true);
    } on SocketException {
      throw ApiError('Can\'t reach the PC. It may be asleep, off, or on another network.', offline: true);
    } on HttpException catch (e) {
      throw ApiError('The connection to the PC broke: ${e.message}', offline: true);
    } on FormatException {
      throw ApiError('The PC sent something Tether didn\'t understand. Are both apps on the same version?');
    }
  }

  Future<Result> _result(String method, String path, [Object? body]) async =>
      Result.fromJson((await _json(method, path, body: body)) as Map? ?? {'ok': true});

  @override
  Future<Hello> hello({Duration timeout = const Duration(seconds: 3)}) async =>
      Hello.fromJson(await _json('GET', '/hello', auth: false, timeout: timeout) as Map);
  @override
  Future<PcInfo> info() async => PcInfo.fromJson(await _json('GET', '/info') as Map);
  @override
  Future<Result> settings(Map<String, Object?> patch) => _result('POST', '/settings', patch);
  @override
  Future<List<Map<String, Object?>>> log(int since) async =>
      ((await _json('GET', '/log?since=$since')) as List).cast<Map>().map((e) => e.cast<String, Object?>()).toList();
  @override
  Future<Result> forgetMe() => _result('DELETE', '/devices/me');
  @override
  Future<Result> removeDevice(String id) => _result('DELETE', '/devices/${Uri.encodeComponent(id)}');

  @override
  Future<List<AppInfo>> apps() async =>
      ((await _json('GET', '/apps')) as List).map((e) => AppInfo.fromJson(e as Map)).toList();
  @override
  Future<Result> openApp(String id) => _result('POST', '/apps/$id/open');
  @override
  Future<Result> closeApp(String id, {bool force = false}) => _result('POST', '/apps/$id/close', {'force': force});
  @override
  Future<Result> saveApp(Map<String, Object?> app) => _result('POST', '/apps', app);
  @override
  Future<List<UpdateInfo>> updates() async =>
      ((await _json('GET', '/updates')) as List).map((e) => UpdateInfo.fromJson(e as Map)).toList();
  @override
  Future<Result> checkUpdates() async => Result.fromJson((await _json('POST', '/updates/check', timeout: const Duration(seconds: 90))) as Map? ?? {'ok': true});
  @override
  Future<Result> startUpdate(String id, {bool force = false, bool? reopen}) =>
      _result('POST', '/updates/${Uri.encodeComponent(id)}/start', {'force': force, 'reopen': reopen});
  @override
  Future<Result> cancelUpdate(String id) => _result('POST', '/updates/${Uri.encodeComponent(id)}/cancel');
  @override
  Future<Result> removeApp(String id) => _result('DELETE', '/apps/$id');
  @override
  Future<void> reorderApps(List<String> ids) => _json('POST', '/apps/order', body: {'paths': ids});
  @override
  Future<List<StartMenuItem>> startMenu() async =>
      ((await _json('GET', '/startmenu', timeout: const Duration(seconds: 60))) as List)
          .map((e) => StartMenuItem.fromJson(e as Map))
          .toList();
  @override
  Future<FoundList> found() async => FoundList.fromJson(await _json('GET', '/apps/found') as Map);
  @override
  Future<Result> lookForApps() => _result('POST', '/apps/found/scan');
  @override
  Future<Result> useFound(String key) => _result('POST', '/apps/found/use', {'key': key});
  @override
  Future<Result> dismissFound(String key) => _result('POST', '/apps/found/dismiss', {'key': key});
  @override
  Future<Result> setAppFolders(List<String> folders) => _result('POST', '/apps/found/folders', {'paths': folders});

  @override
  Future<SystemInfo> system() async => SystemInfo.fromJson(await _json('GET', '/system') as Map);
  @override
  Future<List<Proc>> processes() async =>
      ((await _json('GET', '/processes')) as List).map((e) => Proc.fromJson(e as Map)).toList();
  @override
  Future<Result> endProcess(int pid, {bool force = false}) => _result('POST', '/processes/$pid/end', {'force': force});
  @override
  Future<Result> power(String action) => _result('POST', '/power/$action');

  @override
  Future<Roots> roots() async => Roots.fromJson(await _json('GET', '/files/roots') as Map);
  @override
  Future<Folder> list(String path) async =>
      Folder.fromJson(await _json('GET', '/files/list?path=${Uri.encodeQueryComponent(path)}') as Map);
  @override
  Future<Result> openOnPc(String path) => _result('POST', '/files/open', {'path': path});
  @override
  Future<Result> reveal(String path) => _result('POST', '/files/reveal', {'path': path});
  @override
  Future<Result> rename(String path, String newName) => _result('POST', '/files/rename', {'path': path, 'newName': newName});
  @override
  Future<Result> move(List<String> paths, String dest) => _result('POST', '/files/move', {'paths': paths, 'dest': dest});
  @override
  Future<Result> mkdir(String dir, String name) => _result('POST', '/files/mkdir', {'dir': dir, 'name': name});
  @override
  Future<Result> recycle(List<String> paths) => _result('POST', '/files/recycle', {'paths': paths});
  @override
  Future<List<MoveLogEntry>> moveLog() async =>
      ((await _json('GET', '/files/movelog')) as List).map((e) => MoveLogEntry.fromJson(e as Map)).toList();
  @override
  Future<Result> undo(String? id) => _result('POST', '/files/undo', {'id': id});

  @override
  Stream<SearchLine> search(String? root, String query) async* {
    final q = 'q=${Uri.encodeQueryComponent(query)}${root == null ? '' : '&root=${Uri.encodeQueryComponent(root)}'}';
    HttpClientResponse res;
    try {
      final req = await _open('GET', '/files/search?$q');
      res = await req.close();
    } on SocketException {
      throw ApiError('Can\'t reach the PC.', offline: true);
    }
    if (res.statusCode >= 400) throw ApiError('Search was refused (${res.statusCode}).', status: res.statusCode);
    await for (final line in res.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.trim().isEmpty) continue;
      yield SearchLine.fromJson(jsonDecode(line) as Map);
    }
  }

  @override
  Future<void> download(String path, IOSink sink,
      {int from = 0, void Function(int got, int total)? progress, Completer<void>? cancel}) async {
    HttpClientRequest req;
    try {
      req = await _open('GET', '/files/raw?dl=1&path=${Uri.encodeQueryComponent(path)}');
    } on SocketException {
      throw ApiError('Can\'t reach the PC.', offline: true);
    }
    if (from > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$from-');
    final res = await req.close();
    if (res.statusCode >= 400) throw ApiError('The PC couldn\'t send that file (${res.statusCode}).', status: res.statusCode);
    final resumed = res.statusCode == 206;
    final total = (resumed ? from : 0) + (res.contentLength < 0 ? 0 : res.contentLength);
    var got = resumed ? from : 0;
    if (!resumed && from > 0) throw ApiError('The PC didn\'t resume; starting again.');
    final sub = res.listen(null);
    final done = Completer<void>();
    cancel?.future.then((_) {
      sub.cancel();
      if (!done.isCompleted) done.completeError(ApiError('Stopped.'));
    });
    sub
      ..onData((chunk) {
        sink.add(chunk);
        got += chunk.length;
        progress?.call(got, total);
      })
      ..onError((Object e) {
        if (!done.isCompleted) done.completeError(ApiError('The copy broke off: $e', offline: e is SocketException));
      })
      ..onDone(() {
        if (!done.isCompleted) done.complete();
      });
    await done.future;
    if (total > 0 && got < total) throw ApiError('The copy broke off at ${(got * 100 / total).round()}%.', offline: true);
  }

  @override
  Future<FileEntry> upload(String dir, String name, Stream<List<int>> data, int length,
      {void Function(int sent)? progress, Completer<void>? cancel}) async {
    final req = await _open('POST',
        '/files/upload?dir=${Uri.encodeQueryComponent(dir)}&name=${Uri.encodeQueryComponent(name)}');
    req.contentLength = length;
    req.headers.contentType = ContentType.binary;
    var sent = 0;
    var stopped = false;
    cancel?.future.then((_) {
      stopped = true;
      req.abort(ApiError('Stopped.'));
    });
    try {
      await req.addStream(data.map((chunk) {
        if (stopped) throw ApiError('Stopped.');
        sent += chunk.length;
        progress?.call(sent);
        return chunk;
      }));
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      final m = jsonDecode(text) as Map;
      if (res.statusCode >= 400 || m['ok'] == false) throw ApiError((m['message'] ?? m['error'] ?? 'The PC refused the file.').toString());
      return FileEntry.fromJson(m);
    } on SocketException {
      throw ApiError(stopped ? 'Stopped.' : 'The copy broke off.', offline: !stopped);
    }
  }

  @override
  Future<ClipInfo> clipboard() async => ClipInfo.fromJson(await _json('GET', '/clipboard') as Map);
  @override
  Future<Uint8List?> clipboardImage() async {
    final req = await _open('GET', '/clipboard/image');
    final res = await req.close();
    if (res.statusCode != 200) return null;
    final b = BytesBuilder(copy: false);
    await for (final c in res) {
      b.add(c);
    }
    return b.takeBytes();
  }

  @override
  Future<Result> setClipboardText(String text) => _result('POST', '/clipboard/text', {'text': text});
  @override
  Future<Result> setClipboardImage(Uint8List rgba, int width, int height) async {
    final req = await _open('POST', '/clipboard/image?w=$width&h=$height');
    req.contentLength = rgba.length;
    req.add(rgba);
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    return Result.fromJson(jsonDecode(text) as Map);
  }

  @override
  Future<Result> openUrl(String url) => _result('POST', '/open-url', {'url': url});

  @override
  Future<(String, DateTime)> pairCode() async {
    final m = await _json('POST', '/local/pair-code') as Map;
    return (m['code'] as String, DateTime.fromMillisecondsSinceEpoch((m['expiresAt'] as num).toInt()));
  }

  @override
  Future<String> pendingScreen() async => ((await _json('GET', '/local/screen')) as Map)['message'] as String? ?? '';
  @override
  Future<List<StorageItem>> storage() async =>
      ((await _json('GET', '/local/storage', timeout: const Duration(seconds: 60))) as List)
          .map((e) => StorageItem.fromJson(e as Map))
          .toList();
  @override
  Future<Result> moveStorage(String to) => _result('POST', '/local/storage/move', {'to': to});
  @override
  Future<Result> clearLogs() => _result('POST', '/local/storage/clear-logs');
  @override
  Future<Result> reset(String part) => _result('POST', '/local/reset/$part');
  @override
  Future<Result> firewall() => _result('POST', '/local/firewall');
  @override
  Future<Result> quitHelper() => _result('POST', '/local/quit');
}
