import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'log.dart';
import 'models.dart';
import 'net.dart';
import 'store.dart';

enum PcStatus { unknown, online, offline, unpaired, noHelper, notSetUp }

/// Waking the PC: when it started, and whether it's still trying.
class WakeJob {
  WakeJob(this.started, this.expected);
  final DateTime started;
  final Duration expected;
  DateTime? finished;
  bool failed = false;
  String message = '';
  int packets = 0;
  Duration get elapsed => (finished ?? DateTime.now()).difference(started);
  double? get fraction {
    if (finished != null) return failed ? null : 1;
    if (expected == Duration.zero) return null;
    return (elapsed.inMilliseconds / expected.inMilliseconds).clamp(0, 0.99);
  }

  Duration? get left => expected == Duration.zero || elapsed > expected ? null : expected - elapsed;
}

/// The connection to the current PC: is it up, what's it doing, and waking it.
class Conn extends ChangeNotifier {
  Conn._();
  static final Conn I = Conn._();

  Api? api;
  PcLink? link;
  PcStatus status = PcStatus.unknown;
  PcInfo? info;
  String lastError = '';
  WakeJob? wake;
  bool isPcWindow = false;
  Timer? _timer;
  bool _paused = false;
  DateTime _lastDiscovery = DateTime(2000);
  bool _checking = false;

  bool get online => status == PcStatus.online;

  /// The Tether window on the PC talks to the helper on this same PC.
  void useLocal(Api local) {
    isPcWindow = true;
    api = local;
    _start();
  }

  /// The phone talks to the chosen paired PC.
  void usePhoneLink(PcLink? l) {
    isPcWindow = false;
    link = l;
    api = l == null ? null : HttpApi(l.baseUrl, l.token);
    info = null;
    status = l == null ? PcStatus.notSetUp : PcStatus.unknown;
    wake = null;
    notifyListeners();
    _start();
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => check());
    check();
  }

  void pause() {
    _paused = true;
    _timer?.cancel();
  }

  void resume() {
    if (!_paused) return;
    _paused = false;
    _start();
  }

  bool _again = false;

  Future<void> check() async {
    final a = api;
    if (a == null) return;
    if (_checking) {
      // A check is already running: run another as soon as it ends, so a change just made shows up.
      _again = true;
      return;
    }
    _checking = true;
    try {
      final i = await a.info();
      info = i;
      if (status != PcStatus.online) AppLog.I.info('Connected to ${i.pcName}.');
      status = PcStatus.online;
      lastError = '';
      if (link != null && link!.name != i.pcName) {
        link!.name = i.pcName;
        if (i.macs.isNotEmpty) link!.macs = i.macs;
        Store.I.save();
      }
    } on ApiError catch (e) {
      lastError = e.message;
      if (e.unpaired) {
        status = PcStatus.unpaired;
      } else if (isPcWindow) {
        status = PcStatus.noHelper;
      } else {
        if (status == PcStatus.online) AppLog.I.warn('Lost the connection to the PC: ${e.message}');
        status = PcStatus.offline;
        unawaited(_findMovedPc());
      }
    } finally {
      _checking = false;
      notifyListeners();
      if (_again) {
        _again = false;
        unawaited(check());
      }
    }
  }

  /// If the PC's address changed (a new IP from the router), find it again by its id.
  Future<void> _findMovedPc() async {
    final l = link;
    if (l == null || DateTime.now().difference(_lastDiscovery) < const Duration(seconds: 30)) return;
    _lastDiscovery = DateTime.now();
    final found = await Net.discover(wait: const Duration(milliseconds: 1500));
    final me = found.where((f) => f.hello.id == l.id).firstOrNull;
    if (me != null && (me.ip != l.ip || me.hello.port != l.port)) {
      AppLog.I.info('${l.name} is now at ${me.ip}.');
      l.ip = me.ip;
      l.port = me.hello.port;
      Store.I.save();
      api = HttpApi(l.baseUrl, l.token);
      unawaited(check());
    }
  }

  /// Wakes the PC from sleep, then waits until Tether on the PC answers.
  Future<void> wakeUp() async {
    final l = link;
    if (l == null || (wake != null && wake!.finished == null)) return;
    final job = WakeJob(DateTime.now(), l.expectedWake);
    wake = job;
    if (l.macs.isEmpty) {
      job
        ..finished = DateTime.now()
        ..failed = true
        ..message = 'Tether doesn\'t know this PC\'s network card yet. Connect once while it\'s awake, then try again.';
      notifyListeners();
      return;
    }
    AppLog.I.info('Waking ${l.name}…');
    notifyListeners();
    final deadline = DateTime.now().add(const Duration(seconds: 90));
    var nextPacket = DateTime.now();
    while (DateTime.now().isBefore(deadline) && wake == job) {
      if (DateTime.now().isAfter(nextPacket) && job.elapsed < const Duration(seconds: 30)) {
        job.packets += await Net.wake(l.macs, lastIp: l.ip);
        nextPacket = DateTime.now().add(const Duration(seconds: 4));
      }
      try {
        await HttpApi.helloAt(l.baseUrl, timeout: const Duration(milliseconds: 900));
        job.finished = DateTime.now();
        job.message = 'Awake · took ${job.elapsed.inSeconds} s';
        l.wakeTimesMs = [...l.wakeTimesMs, job.elapsed.inMilliseconds].reversed.take(5).toList().reversed.toList();
        Store.I.save();
        AppLog.I.info('${l.name} woke up in ${job.elapsed.inSeconds} s.');
        await check();
        return;
      } catch (_) {}
      notifyListeners();
      await Future<void>.delayed(const Duration(milliseconds: 800));
    }
    if (wake != job) return;
    job
      ..finished = DateTime.now()
      ..failed = true
      ..message = 'The PC didn\'t wake within 90 seconds. Waking only works while it\'s asleep (not hibernating or off) '
          'with the charger and network cable plugged in.';
    AppLog.I.warn(job.message);
    notifyListeners();
  }

  void clearWake() {
    wake = null;
    notifyListeners();
  }
}
