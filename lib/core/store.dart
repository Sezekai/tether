import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// A PC this phone is paired with.
class PcLink {
  PcLink({
    required this.id,
    required this.name,
    required this.ip,
    required this.port,
    required this.token,
    required this.macs,
    this.deviceId = '',
    this.wakeTimesMs = const [],
  });

  factory PcLink.fromJson(Map m) => PcLink(
        id: m['id'] as String? ?? '',
        name: m['name'] as String? ?? 'PC',
        ip: m['ip'] as String? ?? '',
        port: (m['port'] as num?)?.toInt() ?? 47821,
        token: m['token'] as String? ?? '',
        macs: ((m['macs'] as List?) ?? []).cast<String>(),
        deviceId: m['deviceId'] as String? ?? '',
        wakeTimesMs: ((m['wakeTimesMs'] as List?) ?? []).cast<num>().map((e) => e.toInt()).toList(),
      );

  String id, name, ip, token, deviceId;
  int port;
  List<String> macs;
  List<int> wakeTimesMs;

  String get baseUrl => 'http://$ip:$port';

  /// How long waking usually takes, from the last few times (0 when unknown).
  Duration get expectedWake =>
      wakeTimesMs.isEmpty ? Duration.zero : Duration(milliseconds: wakeTimesMs.reduce((a, b) => a + b) ~/ wakeTimesMs.length);

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'ip': ip,
        'port': port,
        'token': token,
        'macs': macs,
        'deviceId': deviceId,
        'wakeTimesMs': wakeTimesMs,
      };
}

/// The phone's own saved things: paired PCs, preferences, clipboard history, last folders.
class Store extends ChangeNotifier {
  Store._();
  static final Store I = Store._();

  String folder = '';
  List<PcLink> pcs = [];
  String activeId = '';
  Map<String, Object?> prefs = {};

  File get _file => File(p.join(folder, 'tether.json'));

  void load(String dir) {
    folder = dir;
    Directory(dir).createSync(recursive: true);
    try {
      if (_file.existsSync()) {
        final m = jsonDecode(_file.readAsStringSync()) as Map;
        pcs = ((m['pcs'] as List?) ?? []).map((e) => PcLink.fromJson(e as Map)).toList();
        activeId = m['active'] as String? ?? '';
        prefs = ((m['prefs'] as Map?) ?? {}).cast<String, Object?>();
      }
    } catch (_) {
      try {
        _file.copySync('${_file.path}.broken');
      } catch (_) {}
    }
    if (pcs.isNotEmpty && pcs.every((x) => x.id != activeId)) activeId = pcs.first.id;
  }

  void save() {
    try {
      final tmp = File('${_file.path}.tmp');
      tmp.writeAsStringSync(jsonEncode({'pcs': pcs.map((e) => e.toJson()).toList(), 'active': activeId, 'prefs': prefs}));
      tmp.renameSync(_file.path);
    } catch (_) {}
    notifyListeners();
  }

  PcLink? get active => pcs.where((x) => x.id == activeId).firstOrNull;

  void upsert(PcLink link) {
    pcs.removeWhere((x) => x.id == link.id);
    pcs.add(link);
    activeId = link.id;
    save();
  }

  void remove(String id) {
    pcs.removeWhere((x) => x.id == id);
    if (activeId == id) activeId = pcs.isEmpty ? '' : pcs.first.id;
    save();
  }

  void choose(String id) {
    activeId = id;
    save();
  }

  T get<T>(String key, T fallback) {
    final v = prefs[key];
    return v is T ? v : fallback;
  }

  void set(String key, Object? value) {
    prefs[key] = value;
    save();
  }
}
