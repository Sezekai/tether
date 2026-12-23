import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tether/core/api.dart';
import 'package:tether/core/models.dart';

/// Sample answers, for tests and screenshots without a PC.
class DemoApi extends Api {
  DemoApi({this.isLocal = false});
  @override
  String get baseUrl => 'http://demo';
  @override
  String get token => 'demo';
  @override
  final bool isLocal;

  final _r = math.Random(4);
  List<double> _hist(double base, double spread) => [for (var i = 0; i < 60; i++) (base + math.sin(i / 5) * spread + _r.nextDouble() * spread).clamp(0, 100).toDouble()];

  @override
  Future<Hello> hello({Duration timeout = const Duration(seconds: 3)}) async => Hello('pc1', 'FAHEEM-LAPTOP', '1.0.0', 47821, false);

  @override
  Future<PcInfo> info() async => PcInfo.fromJson({
        'pcId': 'pc1',
        'pcName': 'FAHEEM-LAPTOP',
        'version': '1.0.0',
        'macs': ['7C:8A:E1:B9:D1:31'],
        'user': 'fahee',
        'uptimeMs': 3 * 3600000 + 22 * 60000,
        'wokeRemotely': true,
        'keepingAwake': true,
        'keepAwakeReason': 'Shiori is in use',
        'sleepAgainInSeconds': -1,
        'devices': [
          {'id': 'd1', 'name': 'HONOR Magic V3', 'pairedAt': DateTime(2026, 12, 7).millisecondsSinceEpoch, 'lastSeen': DateTime.now().millisecondsSinceEpoch, 'lastIp': '192.168.0.41', 'active': true},
        ],
        'settings': {
          'pcName': 'FAHEEM-LAPTOP',
          'startWithWindows': true,
          'sleepAgainEnabled': true,
          'sleepAgainMinutes': 10,
          'visibleFolders': <String>[],
          'hiddenFolders': [r'C:\Windows', r'C:\Program Files', r'C:\Program Files (x86)', r'C:\ProgramData', r'C:\Users\fahee\AppData'],
        },
        'root': r'E:\Pictures\Tether',
        'data': r'C:\Users\fahee\AppData\Local\Tether',
        'isLocal': isLocal,
      });

  @override
  Future<Result> settings(Map<String, Object?> patch) async => Result(true, 'Saved.');
  @override
  Future<List<Map<String, Object?>>> log(int since) async => since > 0
      ? []
      : [
          {'id': 1, 'time': '19:02:11', 'level': 'info', 'text': 'Tether 1.0.0 starting.'},
          {'id': 2, 'time': '19:02:12', 'level': 'info', 'text': 'Listening for your phone on port 47821.'},
          {'id': 3, 'time': '19:40:03', 'level': 'info', 'text': 'Opening Shiori…'},
          {'id': 4, 'time': '19:40:07', 'level': 'info', 'text': 'Shiori is ready (took 4.2 s).'},
        ];
  @override
  Future<Result> forgetMe() async => Result(true, 'Forgot.');
  @override
  Future<Result> removeDevice(String id) async => Result(true, 'Forgot.');

  @override
  Future<List<AppInfo>> apps() async => [
        AppInfo.fromJson({'id': 'a1', 'name': 'Shiori', 'path': r'E:\Pictures\Shiori\App\Shiori.exe', 'state': 'ready', 'cpuPct': 2.4, 'ramMb': 412.0, 'connections': 1, 'pids': [1200], 'keepAwake': 'connected', 'autoCloseMinutes': 30}),
        AppInfo.fromJson({'id': 'a2', 'name': 'Ginkgo', 'path': r'E:\Pictures\Ginkgo\App\Ginkgo.exe', 'state': 'opening', 'launch': {'elapsedMs': 2600, 'expectedMs': 6000, 'step': 'Opening', 'pct': 43}}),
        AppInfo.fromJson({'id': 'a3', 'name': 'Claude', 'path': r'C:\Users\fahee\AppData\Local\AnthropicClaude\claude.exe', 'state': 'closed', 'keepAwake': 'running'}),
        AppInfo.fromJson({'id': 'a4', 'name': 'Kestrel', 'path': r'E:\Pictures\Kestrel\App\Kestrel.exe', 'state': 'closed'}),
        AppInfo.fromJson({'id': 'a5', 'name': 'Sable', 'path': r'E:\Pictures\Sable\App\Sable.exe', 'state': 'closed'}),
        AppInfo.fromJson({'id': 'a6', 'name': 'Vesper', 'path': r'E:\Pictures\Vesper\App\Vesper.exe', 'state': 'running', 'cpuPct': 11.0, 'ramMb': 230.0, 'pids': [3300]}),
      ];
  @override
  Future<List<UpdateInfo>> updates() async => [
        UpdateInfo.fromJson({'id': 'tether', 'name': 'Tether', 'supported': true, 'installed': '1.1.0', 'latest': '1.1.1', 'available': true, 'size': 21 * 1048576, 'checkedAt': DateTime.now().millisecondsSinceEpoch}),
        UpdateInfo.fromJson({'id': 'a1', 'name': 'Shiori', 'supported': true, 'installed': '2.3.0', 'latest': '2.4.0', 'available': true, 'size': 31 * 1048576, 'running': true, 'canQuit': true, 'notes': '- Faster page turns'}),
        UpdateInfo.fromJson({'id': 'a6', 'name': 'Vesper', 'supported': true, 'installed': '0.9.1', 'latest': '0.9.2', 'available': true, 'size': 26 * 1048576, 'phase': 'downloading', 'step': 'Downloading', 'received': 11 * 1048576, 'total': 26 * 1048576, 'elapsedMs': 6400, 'leftMs': 8800, 'bytesPerSec': 1.7 * 1048576}),
        UpdateInfo.fromJson({'id': 'a3', 'name': 'Claude', 'supported': false, 'reason': 'It can\'t be updated from Tether yet: its folder has no app-info.json.'}),
      ];
  @override
  Future<Result> checkUpdates() async => Result(true, '2 updates available.');
  @override
  Future<Result> startUpdate(String id, {bool force = false, bool? reopen}) async => Result(true, 'Updating…');
  @override
  Future<Result> cancelUpdate(String id) async => Result(true, 'Stopping…');
  @override
  Future<Result> openApp(String id) async => Result(true, 'Opening…');
  @override
  Future<Result> closeApp(String id, {bool force = false}) async => Result(true, 'Closing…');
  @override
  Future<Result> saveApp(Map<String, Object?> app) async => Result(true, 'Saved.');
  @override
  Future<Result> removeApp(String id) async => Result(true, 'Removed.');
  @override
  Future<void> reorderApps(List<String> ids) async {}
  @override
  Future<List<StartMenuItem>> startMenu() async => [
        for (final n in ['Claude', 'Discord', 'Firefox', 'Notepad', 'Obsidian', 'Spotify', 'Steam'])
          StartMenuItem.fromJson({'name': n, 'path': 'C:\\…\\$n.lnk', 'target': 'C:\\Program Files\\$n\\$n.exe'}),
      ];

  @override
  Future<FoundList> found() async => FoundList.fromJson({
        'items': [
          {'key': 'sezekai/orbit', 'name': 'Orbit', 'path': 'E:\\Pictures\\Orbit\\App\\Orbit.exe', 'exe': 'E:\\Pictures\\Orbit\\App\\Orbit.exe', 'folder': 'E:\\Pictures\\Orbit\\App', 'version': '1.0.0', 'repo': 'Sezekai/orbit', 'kind': 'new'},
          {'key': 'moved:a7:x', 'name': 'Claude', 'path': 'shell:AppsFolder\\Claude_pzs8sxrjxfjjc!Claude', 'exe': 'C:\\Program Files\\WindowsApps\\Claude_1.3.0.0_x64__pzs8sxrjxfjjc\\app\\claude.exe', 'folder': 'Microsoft Store app', 'kind': 'moved', 'appId': 'a7', 'appName': 'claude'},
        ],
        'scanning': false,
        'scannedAt': 0,
        'folders': ['D:\\Tools'],
      });
  @override
  Future<Result> lookForApps() async => Result(true, 'Looking…');
  @override
  Future<Result> useFound(String key) async => Result(true, 'Added.');
  @override
  Future<Result> dismissFound(String key) async => Result(true, 'Hidden.');
  @override
  Future<Result> setAppFolders(List<String> folders) async => Result(true, 'Saved.');

  @override
  Future<SystemInfo> system() async => SystemInfo.fromJson({
        'cpuName': 'AMD Ryzen 5 5600H with Radeon Graphics',
        'cpu': 23.0,
        'cores': 12,
        'ramUsedMb': 9800.0,
        'ramTotalMb': 15700.0,
        'gpu': {'name': 'GeForce RTX 3060 Laptop GPU', 'load': 31.0, 'memUsedMb': 2100.0, 'memTotalMb': 6144.0, 'tempC': 58.0},
        'diskReadBps': 12.5e6,
        'diskWriteBps': 1.2e6,
        'diskActivePct': 14.0,
        'netDownBps': 4.2e6,
        'netUpBps': 0.3e6,
        'battery': {'hasBattery': true, 'percent': 100, 'pluggedIn': true, 'charging': false},
        'uptimeMs': 3 * 3600000,
        'cpuHistory': _hist(20, 10),
        'ramHistory': _hist(60, 3),
        'gpuHistory': _hist(30, 12),
        'netDownHistory': [for (final v in _hist(30, 20)) v * 1e5],
        'netUpHistory': [for (final v in _hist(5, 4)) v * 1e5],
        'diskHistory': _hist(10, 8),
        'drives': [
          {'name': 'C:', 'path': 'C:\\', 'label': 'Windows', 'free': 92e9.toInt(), 'total': 512e9.toInt(), 'kind': 'fixed', 'ready': true},
          {'name': 'E:', 'path': 'E:\\', 'label': 'Hard drive', 'free': 310e9.toInt(), 'total': 2000e9.toInt(), 'kind': 'fixed', 'ready': true},
        ],
      });

  @override
  Future<List<Proc>> processes() async => [
        for (final (n, c, r, app, prot) in [
          ('Shiori', 2.4, 412.0, 'a1', false),
          ('Vesper', 11.0, 230.0, 'a6', false),
          ('firefox', 6.3, 1450.0, '', false),
          ('Tether', 0.1, 18.0, '', true),
          ('explorer', 0.6, 160.0, '', true),
          ('Discord', 1.1, 380.0, '', false),
          ('svchost', 0.3, 44.0, '', true),
        ])
          Proc.fromJson({'pid': 1000 + n.length * 37, 'name': n, 'cpuPct': c, 'ramMb': r, 'appId': app, 'protected': prot}),
      ];
  @override
  Future<Result> endProcess(int pid, {bool force = false}) async => Result(true, 'Ended.');
  @override
  Future<Result> power(String action) async => Result(true, 'Done.');

  @override
  Future<Roots> roots() async => Roots.fromJson({
        'drives': [
          {'name': 'C:', 'path': 'C:\\', 'label': 'Windows', 'free': 92e9.toInt(), 'total': 512e9.toInt(), 'kind': 'fixed', 'ready': true},
          {'name': 'E:', 'path': 'E:\\', 'label': 'Hard drive', 'free': 310e9.toInt(), 'total': 2000e9.toInt(), 'kind': 'fixed', 'ready': true},
        ],
        'folders': [
          for (final n in ['Desktop', 'Documents', 'Downloads', 'Pictures', 'Videos', 'Music'])
            {'name': n, 'path': 'C:\\Users\\fahee\\$n', 'dir': true, 'size': 0, 'modified': 0, 'ext': ''},
        ],
      });

  @override
  Future<Folder> list(String path) async => Folder.fromJson({
        'path': path,
        'parent': 'E:\\',
        'hidden': 2,
        'entries': [
          for (final n in ['Doujinshi', 'IMGs', 'Shiori', 'Tether']) {'name': n, 'path': '$path\\$n', 'dir': true, 'size': 0, 'modified': DateTime(2026, 12, 1).millisecondsSinceEpoch, 'ext': ''},
          for (final (n, s) in [('holiday.mp4', 1.95e9), ('notes.txt', 1200.0), ('artbook.cbz', 220e6), ('sunset.png', 4.2e6), ('tax 2026.pdf', 310e3)])
            {'name': n, 'path': '$path\\$n', 'dir': false, 'size': s.toInt(), 'modified': DateTime(2026, 11, 28).millisecondsSinceEpoch, 'ext': n.split('.').last},
        ],
      });
  @override
  Future<Result> openOnPc(String path) async => Result(true, 'Opened.');
  @override
  Future<Result> reveal(String path) async => Result(true, 'Shown.');
  @override
  Future<Result> rename(String path, String newName) async => Result(true, 'Renamed.');
  @override
  Future<Result> move(List<String> paths, String dest) async => Result(true, 'Moved.');
  @override
  Future<Result> mkdir(String dir, String name) async => Result(true, 'Made.');
  @override
  Future<Result> recycle(List<String> paths) async => Result(true, 'Recycled.');
  @override
  Stream<SearchLine> search(String? root, String query) async* {}
  @override
  Future<List<MoveLogEntry>> moveLog() async => [];
  @override
  Future<Result> undo(String? id) async => Result(true, 'Put back.');
  @override
  Future<void> download(String path, IOSink sink, {int from = 0, void Function(int got, int total)? progress, Completer<void>? cancel}) async {}
  @override
  Future<FileEntry> upload(String dir, String name, Stream<List<int>> data, int length, {void Function(int sent)? progress, Completer<void>? cancel}) async =>
      FileEntry(name, '$dir\\$name', false, length, DateTime.now(), '');

  @override
  Future<ClipInfo> clipboard() async => ClipInfo.fromJson({'kind': 'text', 'text': 'https://github.com/Sezekai/tether', 'changed': 3});
  @override
  Future<Uint8List?> clipboardImage() async => null;
  @override
  Future<Result> setClipboardText(String text) async => Result(true, 'Copied.');
  @override
  Future<Result> setClipboardImage(Uint8List rgba, int width, int height) async => Result(true, 'Copied.');
  @override
  Future<Result> openUrl(String url) async => Result(true, 'Opened.');

  @override
  Future<(String, DateTime)> pairCode() async => ('482913', DateTime.now().add(const Duration(minutes: 4, seconds: 12)));
  @override
  Future<String> pendingScreen() async => '';
  @override
  Future<List<StorageItem>> storage() async => [
        StorageItem.fromJson({'what': 'Settings, paired phones, app list and move log', 'path': r'C:\Users\fahee\AppData\Local\Tether', 'size': 24000, 'canMove': true}),
        StorageItem.fromJson({'what': 'Logs', 'path': r'C:\Users\fahee\AppData\Local\Tether\logs', 'size': 180000, 'canClear': true}),
      ];
  @override
  Future<Result> moveStorage(String to) async => Result(true, 'Moved.');
  @override
  Future<Result> clearLogs() async => Result(true, 'Cleared.');
  @override
  Future<Result> reset(String part) async => Result(true, 'Reset.');
  @override
  Future<Result> firewall() async => Result(true, 'Done.');
  @override
  Future<Result> quitHelper() async => Result(true, 'Closing.');
}
