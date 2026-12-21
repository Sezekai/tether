import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../main.dart' show appVersion;
import 'api.dart';
import 'app_updater.dart';
import 'conn.dart';
import 'log.dart';
import 'models.dart';
import 'store.dart';

/// Every update Tether knows about:
/// - this phone's own Tether app (Android: [AppUpdater], which downloads the APK and opens the installer);
/// - Tether on the PC and the PC apps in the list, which the helper checks, downloads and installs
///   (/updates). The list is fetched every few minutes, and every 1.5 s while an update is running or
///   a screen that shows progress is open.
class Updates extends ChangeNotifier {
  Updates._();
  static final Updates I = Updates._();

  static const repo = 'Sezekai/tether';

  /// From the helper: "tether" first, then the apps.
  List<UpdateInfo> pc = [];
  String error = '';
  DateTime? fetchedAt;
  Timer? _timer;
  int _users = 0;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    if (Platform.isAndroid) {
      AppUpdater.setUp(UpdateConfig(
        appName: 'Tether',
        repo: repo,
        current: appVersion,
        log: (m, {warn = false}) => warn ? AppLog.I.warn(m) : AppLog.I.info(m),
      )).addListener(notifyListeners);
      unawaited(Future<void>.delayed(const Duration(seconds: 2), AppUpdater.I.check));
      Timer.periodic(const Duration(hours: 12), (_) => AppUpdater.I.check());
    }
    Conn.I.addListener(_connChanged);
    _schedule();
  }

  bool _wasOnline = false;
  void _connChanged() {
    if (Conn.I.online && !_wasOnline) unawaited(refresh());
    _wasOnline = Conn.I.online;
  }

  bool get _fast => _users > 0 || pc.any((u) => u.busy);

  void _schedule() {
    if (!_started) return; // tests draw screens without the timers
    _timer?.cancel();
    _timer = Timer(_fast ? const Duration(milliseconds: 1500) : const Duration(minutes: 5), () async {
      await refresh();
      _schedule();
    });
  }

  /// A screen showing update progress is open: refresh often.
  void attach() {
    _users++;
    if (_users == 1) {
      unawaited(refresh());
      _schedule();
    }
  }

  void detach() => _users = (_users - 1).clamp(0, 999);

  Future<void> refresh() async {
    final api = Conn.I.api;
    if (api == null || !Conn.I.online) return;
    try {
      pc = await api.updates();
      error = '';
      fetchedAt = DateTime.now();
    } on ApiError catch (e) {
      error = e.message;
    }
    notifyListeners();
  }

  /// Check GitHub again for everything (the phone's own app too).
  Future<String> checkNow() async {
    if (Platform.isAndroid) unawaited(AppUpdater.I.check());
    final api = Conn.I.api;
    if (api == null || !Conn.I.online) return 'The PC isn\'t connected, so only this phone was checked.';
    try {
      final r = await api.checkUpdates();
      await refresh();
      return r.message;
    } on ApiError catch (e) {
      return e.message;
    }
  }

  UpdateInfo? forApp(String id) => pc.where((u) => u.id == id).firstOrNull;
  UpdateInfo? get self => forApp(UpdateInfo.selfId);

  /// Tether on this phone (Android only).
  bool get phoneAvailable => Platform.isAndroid && AppUpdater.I.available;

  /// What the Home card shows: available, updating, or finished in the last ten minutes.
  List<UpdateInfo> get shown => pc.where((u) => u.available || u.busy || (u.finished && u.elapsed.inMinutes < 10 && u.message.isNotEmpty)).toList();

  /// For "Later" on Home: the versions on offer right now.
  String get _offerKey => [if (phoneAvailable) 'phone:${AppUpdater.I.latest!.version}', for (final u in pc.where((u) => u.available)) '${u.id}:${u.latest}'].join(',');
  bool get dismissed => _offerKey.isNotEmpty && Store.I.get<String>('update.dismissed', '') == _offerKey && !pc.any((u) => u.busy);
  void dismiss() {
    Store.I.set('update.dismissed', _offerKey);
    notifyListeners();
  }

  bool get anyAvailable => phoneAvailable || pc.any((u) => u.available);

  Future<Result> startPc(UpdateInfo u, {bool force = false}) async {
    final api = Conn.I.api;
    if (api == null) return Result(false, 'The PC isn\'t connected.');
    try {
      final r = await api.startUpdate(u.id, force: force);
      await refresh();
      _schedule();
      return r;
    } on ApiError catch (e) {
      return Result(false, e.message);
    }
  }

  Future<void> cancelPc(UpdateInfo u) async {
    try {
      await Conn.I.api?.cancelUpdate(u.id);
      await refresh();
    } on ApiError catch (_) {}
  }

  /// True when version [a] (like "1.2.0") is newer than [b]. A dev build is never "newer than" a release.
  static bool isNewer(String a, String b) => AppUpdater.newer(a, b);
}
