import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'api.dart';
import 'conn.dart';
import 'fmt.dart' as fmt;
import 'log.dart';
import 'platform.dart';

enum TransferKind { toPhone, toPc }

enum TransferState { queued, running, done, failed, stopped }

/// What to do with a file once it's on the phone.
enum Arrive { save, open, keep }

/// One copy between the phone and the PC, with everything the progress display needs.
class Transfer {
  Transfer.toPhone(this.name, this.pcPath, this.total, this.arrive)
      : kind = TransferKind.toPhone,
        destDir = '',
        source = null;
  Transfer.toPc(this.name, this.source, this.total, this.destDir)
      : kind = TransferKind.toPc,
        pcPath = '',
        arrive = Arrive.keep;

  final TransferKind kind;
  final String name;
  final String pcPath; // toPhone: the file on the PC
  final String destDir; // toPc: the PC folder
  final Arrive arrive;
  final Future<Stream<List<int>>> Function()? source; // toPc: the bytes
  int total;
  int got = 0;
  TransferState state = TransferState.queued;
  DateTime? started, finished;
  DateTime lastMove = DateTime.now();
  String result = '';
  String localPath = '';
  Completer<void>? cancel;
  final List<(DateTime, int)> _samples = [];

  Duration get elapsed => started == null ? Duration.zero : (finished ?? DateTime.now()).difference(started!);
  double? get fraction => total <= 0 ? null : (state == TransferState.done ? 1 : (got / total).clamp(0, 0.99));
  bool get active => state == TransferState.running || state == TransferState.queued;
  bool get stalled => state == TransferState.running && DateTime.now().difference(lastMove) > const Duration(seconds: 20);

  /// Bytes per second over the last few seconds.
  double get speed {
    if (_samples.length < 2) return 0;
    final a = _samples.first, b = _samples.last;
    final ms = b.$1.difference(a.$1).inMilliseconds;
    return ms <= 0 ? 0 : (b.$2 - a.$2) * 1000 / ms;
  }

  Duration? get left {
    final s = speed;
    if (s <= 0 || total <= 0) return null;
    return Duration(seconds: ((total - got) / s).ceil());
  }

  void _progress(int n) {
    if (n != got) lastMove = DateTime.now();
    got = n;
    final now = DateTime.now();
    _samples.add((now, n));
    while (_samples.length > 2 && now.difference(_samples.first.$1) > const Duration(seconds: 4)) {
      _samples.removeAt(0);
    }
  }

  String get line => total > 0
      ? '${fmt.bytes(got)} of ${fmt.bytes(total)}${speed > 0 ? ' · ${fmt.speed(speed)}' : ''}'
      : '${fmt.bytes(got)}${speed > 0 ? ' · ${fmt.speed(speed)}' : ''}';
}

/// The copy queue: one copy at a time, the rest wait their turn. Stop clears the queue; finished copies stay listed.
class Transfers extends ChangeNotifier {
  Transfers._();
  static final Transfers I = Transfers._();

  final List<Transfer> items = [];
  bool _running = false;
  Timer? _tick;
  String cacheDir = '';

  List<Transfer> get active => items.where((t) => t.active).toList();
  bool get busy => items.any((t) => t.active);

  /// One progress line for everything queued: bytes and the item count.
  ({int got, int total, int index, int count}) get overall {
    final batch = items.where((t) => t.active || (t.finished != null && DateTime.now().difference(t.finished!) < const Duration(seconds: 1))).toList();
    final got = batch.fold<int>(0, (a, t) => a + t.got);
    final total = batch.fold<int>(0, (a, t) => a + t.total);
    final idx = batch.indexWhere((t) => t.state == TransferState.running);
    return (got: got, total: total, index: idx < 0 ? 0 : idx + 1, count: batch.length);
  }

  Transfer copyToPhone(String pcPath, String name, int size, {Arrive arrive = Arrive.save}) {
    final t = Transfer.toPhone(name, pcPath, size, arrive);
    _add(t);
    return t;
  }

  Transfer sendToPc(String name, int size, String destDir, Future<Stream<List<int>>> Function() source) {
    final t = Transfer.toPc(name, source, size, destDir);
    _add(t);
    return t;
  }

  void _add(Transfer t) {
    items.insert(0, t);
    if (items.length > 100) items.removeRange(100, items.length);
    notifyListeners();
    unawaited(_pump());
  }

  /// Stops the copy that's running and empties the queue. Finished copies are kept.
  void stopAll() {
    for (final t in items.where((t) => t.active)) {
      if (t.state == TransferState.queued) {
        t.state = TransferState.stopped;
        t.result = 'Stopped before it started.';
      }
      if (t.cancel != null && !t.cancel!.isCompleted) t.cancel!.complete();
    }
    notifyListeners();
  }

  void stop(Transfer t) {
    if (t.state == TransferState.queued) {
      t.state = TransferState.stopped;
      t.result = 'Stopped before it started.';
    } else if (t.cancel != null && !t.cancel!.isCompleted) {
      t.cancel!.complete();
    }
    notifyListeners();
  }

  void retry(Transfer t) {
    if (t.active) return;
    t
      ..state = TransferState.queued
      ..result = ''
      ..finished = null;
    notifyListeners();
    unawaited(_pump());
  }

  void clearFinished() {
    items.removeWhere((t) => !t.active);
    notifyListeners();
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    _tick ??= Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (busy) notifyListeners();
    });
    try {
      while (true) {
        final next = items.reversed.where((t) => t.state == TransferState.queued).firstOrNull;
        if (next == null) break;
        await _run(next);
      }
    } finally {
      _running = false;
      _tick?.cancel();
      _tick = null;
      notifyListeners();
    }
  }

  Future<void> _run(Transfer t) async {
    final api = Conn.I.api;
    t
      ..state = TransferState.running
      ..started = DateTime.now()
      ..lastMove = DateTime.now()
      ..cancel = Completer<void>();
    notifyListeners();
    try {
      if (api == null) throw ApiError('Not connected to a PC.');
      if (t.kind == TransferKind.toPhone) {
        await _download(api, t);
      } else {
        await _upload(api, t);
      }
      t.state = TransferState.done;
      AppLog.I.info('${t.kind == TransferKind.toPhone ? 'Copied to the phone' : 'Sent to the PC'}: ${t.name} (${fmt.bytes(t.total)}, took ${fmt.clock(t.elapsed)}).');
    } on ApiError catch (e) {
      final stopped = t.cancel?.isCompleted ?? false;
      t.state = stopped ? TransferState.stopped : TransferState.failed;
      t.result = stopped ? 'Stopped. Retry carries on from ${fmt.bytes(t.got)}.' : e.message;
      if (!stopped) AppLog.I.warn('Copy of ${t.name} failed: ${e.message}');
    } catch (e) {
      t.state = TransferState.failed;
      t.result = 'It didn\'t finish: $e';
      AppLog.I.warn('Copy of ${t.name} failed: $e');
    } finally {
      t.finished = DateTime.now();
      notifyListeners();
    }
  }

  Future<void> _download(Api api, Transfer t) async {
    final dir = Directory(p.join(cacheDir, 'incoming'))..createSync(recursive: true);
    final part = File(p.join(dir.path, '${t.name}.part'));
    final from = part.existsSync() ? part.lengthSync() : 0;
    final sink = part.openWrite(mode: from > 0 ? FileMode.append : FileMode.write);
    try {
      await api.download(t.pcPath, sink, from: from, cancel: t.cancel, progress: (got, total) {
        if (total > 0) t.total = total;
        t._progress(got);
      });
    } on ApiError catch (e) {
      await sink.close();
      if (e.message.startsWith('The PC didn\'t resume')) {
        part.deleteSync();
        rethrow;
      }
      rethrow;
    }
    await sink.close();
    final done = File(p.join(dir.path, t.name));
    if (done.existsSync()) done.deleteSync(); // our own cached copy from before
    part.renameSync(done.path);
    t.localPath = done.path;
    final mime = mimeFor(t.name);
    switch (t.arrive) {
      case Arrive.save:
        final where = await PlatformBits.saveToDownloads(done.path, t.name, mime);
        t.result = 'Saved to $where';
        try {
          done.deleteSync(); // the cached copy; the saved one is in Downloads
        } catch (_) {}
        t.localPath = '';
      case Arrive.open:
        t.result = 'Opened on the phone';
        await PlatformBits.openFile(done.path, mime);
      case Arrive.keep:
        t.result = 'Ready';
    }
  }

  Future<void> _upload(Api api, Transfer t) async {
    final entry = await api.upload(t.destDir, t.name, await t.source!(), t.total, cancel: t.cancel, progress: t._progress);
    t.result = entry.name == t.name ? 'Saved on the PC in ${t.destDir}' : 'Saved on the PC as "${entry.name}" (the name was taken)';
  }
}
