import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

class LogEntry {
  LogEntry(this.time, this.level, this.text, {this.fromPc = false});
  final DateTime time;
  final String level; // info | warn | error
  final String text;
  final bool fromPc;
}

/// The app's own log (L opens it). On the PC it also holds the helper's log lines.
class AppLog extends ChangeNotifier {
  AppLog._();
  static final AppLog I = AppLog._();

  final List<LogEntry> lines = [];
  IOSink? _file;
  int pcSince = 0;

  void init(String folder) {
    try {
      final dir = Directory(folder)..createSync(recursive: true);
      final old = dir.listSync().whereType<File>().where((f) => p.basename(f.path).startsWith('window-')).toList()
        ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      for (final f in old.skip(7)) {
        try {
          f.deleteSync(); // our own old logs
        } catch (_) {}
      }
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
      _file = File(p.join(folder, 'window-$stamp.log')).openWrite();
    } catch (_) {}
  }

  void info(String t) => _add('info', t);
  void warn(String t) => _add('warn', t);
  void error(String t, [Object? e, StackTrace? st]) => _add('error', e == null ? t : '$t: $e${st == null ? '' : '\n$st'}');

  void _add(String level, String text, {bool fromPc = false, DateTime? time}) {
    final e = LogEntry(time ?? DateTime.now(), level, text, fromPc: fromPc);
    lines.add(e);
    if (lines.length > 3000) lines.removeRange(0, lines.length - 3000);
    if (!fromPc) {
      try {
        _file?.writeln('${e.time.toIso8601String()} [$level] $text');
      } catch (_) {}
      if (kDebugMode) debugPrint('[$level] $text');
    }
    notifyListeners();
  }

  /// Lines the PC helper wrote, shown in the same log with a "PC" mark.
  void addPc(int id, String time, String level, String text) {
    if (id <= pcSince) return;
    pcSince = id;
    final now = DateTime.now();
    final parts = time.split(':').map((s) => int.tryParse(s) ?? 0).toList();
    final t = parts.length == 3 ? DateTime(now.year, now.month, now.day, parts[0], parts[1], parts[2]) : now;
    _add(level, text, fromPc: true, time: t);
  }

  String asText() => lines
      .map((e) => '${e.time.toIso8601String().substring(11, 19)} ${e.fromPc ? 'PC  ' : 'app '}[${e.level}] ${e.text}')
      .join('\n');

  void clear() {
    lines.clear();
    notifyListeners();
  }
}
