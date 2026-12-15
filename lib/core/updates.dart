import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../main.dart' show appVersion;
import 'log.dart';
import 'store.dart';

/// Checks GitHub for a newer Tether release when the app starts (and twice a day while it runs).
/// It never downloads anything: Update opens the release page so the owner installs it themselves.
class Updates extends ChangeNotifier {
  Updates._();
  static final Updates I = Updates._();

  static const repo = 'Sezekai/tether';
  static const releasesPage = 'https://github.com/$repo/releases/latest';

  String current = appVersion;
  String latest = '';
  String pageUrl = releasesPage;
  DateTime? checkedAt;
  bool checking = false;
  String error = '';
  Timer? _timer;

  bool get available => latest.isNotEmpty && isNewer(latest, current);

  /// Hidden on Home after "Later", until a newer version than this one comes out.
  bool get dismissed => Store.I.get<String>('update.dismissed', '') == latest;
  void dismiss() => Store.I.set('update.dismissed', latest);

  void start() {
    unawaited(Future<void>.delayed(const Duration(seconds: 2), check));
    _timer ??= Timer.periodic(const Duration(hours: 12), (_) => check());
  }

  Future<void> check() async {
    if (checking) return;
    checking = true;
    error = '';
    notifyListeners();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$repo/releases/latest'));
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'Tether/$current');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw HttpException('GitHub answered ${res.statusCode}');
      final m = jsonDecode(body) as Map;
      latest = (m['tag_name'] as String? ?? '').replaceFirst(RegExp('^v'), '');
      pageUrl = m['html_url'] as String? ?? releasesPage;
      checkedAt = DateTime.now();
      AppLog.I.info(available ? 'Tether $latest is available (this is $current).' : 'Tether is up to date ($current).');
    } catch (e) {
      error = e is SocketException || e is TimeoutException ? 'Couldn\'t reach GitHub. Check the internet connection.' : 'The update check didn\'t work: $e';
      AppLog.I.warn(error);
    } finally {
      client.close();
      checking = false;
      notifyListeners();
    }
  }

  /// True when version [a] (like "1.2.0") is newer than [b]. A dev build is never "newer than" a release.
  static bool isNewer(String a, String b) {
    List<int> parts(String v) => v.split(RegExp(r'[.+-]')).take(3).map((p) => int.tryParse(p) ?? -1).toList();
    if (b == 'dev') return false;
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final xi = i < x.length ? x[i] : 0, yi = i < y.length ? y[i] : 0;
      if (xi != yi) return xi > yi;
    }
    return false;
  }
}
