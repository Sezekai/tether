import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Something shared to Tether from another Android app.
class SharedItem {
  SharedItem({required this.kind, this.path = '', this.name = '', this.mime = '', this.text = '', this.size = 0});
  factory SharedItem.fromMap(Map m) => SharedItem(
        kind: m['kind'] as String? ?? 'file',
        path: m['path'] as String? ?? '',
        name: m['name'] as String? ?? '',
        mime: m['mime'] as String? ?? '',
        text: m['text'] as String? ?? '',
        size: (m['size'] as num?)?.toInt() ?? 0,
      );
  final String kind; // file | text
  final String path, name, mime, text;
  final int size;
  bool get isUrl => kind == 'text' && RegExp(r'^https?://\S+$').hasMatch(text.trim());
  bool get isImage => mime.startsWith('image/');
}

/// Android-only extras: the share menu, saving to Downloads, opening files with other apps.
class PlatformBits {
  static const _ch = MethodChannel('tether/platform');
  static final StreamController<List<SharedItem>> _shared = StreamController.broadcast();

  /// Items shared to Tether while it was already open.
  static Stream<List<SharedItem>> get shared => _shared.stream;

  static void init() {
    if (!Platform.isAndroid) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'shared') {
        _shared.add(((call.arguments as List?) ?? []).map((e) => SharedItem.fromMap(e as Map)).toList());
      }
      return null;
    });
  }

  /// Items Tether was opened with from the share menu (empty when opened normally).
  static Future<List<SharedItem>> takeShared() async {
    if (!Platform.isAndroid) return [];
    try {
      final r = await _ch.invokeMethod<List>('takeShared');
      return (r ?? []).map((e) => SharedItem.fromMap(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  /// Copies a file into the phone's Downloads/Tether folder. Returns where it went.
  static Future<String> saveToDownloads(String path, String name, String mime) async {
    if (!Platform.isAndroid) return path;
    final r = await _ch.invokeMethod<String>('saveToDownloads', {'path': path, 'name': name, 'mime': mime});
    return r ?? 'Downloads/Tether/$name';
  }

  static Future<bool> openFile(String path, String mime) async {
    if (!Platform.isAndroid) return false;
    return await _ch.invokeMethod<bool>('openFile', {'path': path, 'mime': mime}) ?? false;
  }

  static Future<void> shareFile(String path, String mime) async {
    if (!Platform.isAndroid) return;
    await _ch.invokeMethod('shareFile', {'path': path, 'mime': mime});
  }

  /// Opens a web page in the phone's browser, or the PC's default browser.
  static Future<bool> openUrl(String url) async {
    try {
      if (Platform.isAndroid) return await _ch.invokeMethod<bool>('openUrl', {'url': url}) ?? false;
      if (Platform.isWindows) {
        await Process.start('rundll32', ['url.dll,FileProtocolHandler', url], mode: ProcessStartMode.detached);
        return true;
      }
    } catch (_) {}
    return false;
  }

  static Future<String> deviceName() async {
    if (!Platform.isAndroid) return Platform.localHostname;
    try {
      return await _ch.invokeMethod<String>('deviceName') ?? 'Phone';
    } catch (_) {
      return 'Phone';
    }
  }
}

String mimeFor(String name) {
  final ext = name.split('.').last.toLowerCase();
  return const {
        'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'gif': 'image/gif', 'webp': 'image/webp',
        'bmp': 'image/bmp', 'mp4': 'video/mp4', 'mkv': 'video/x-matroska', 'webm': 'video/webm', 'mov': 'video/quicktime',
        'mp3': 'audio/mpeg', 'm4a': 'audio/mp4', 'flac': 'audio/flac', 'wav': 'audio/wav', 'ogg': 'audio/ogg',
        'pdf': 'application/pdf', 'txt': 'text/plain', 'md': 'text/plain', 'json': 'application/json',
        'zip': 'application/zip', 'apk': 'application/vnd.android.package-archive', 'epub': 'application/epub+zip',
        'doc': 'application/msword', 'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'xls': 'application/vnd.ms-excel', 'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'ppt': 'application/vnd.ms-powerpoint', 'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        'cbz': 'application/vnd.comicbook+zip', 'csv': 'text/csv', 'html': 'text/html',
      }[ext] ??
      'application/octet-stream';
}
