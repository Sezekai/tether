import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';

import 'core/api.dart';
import 'core/conn.dart';
import 'core/log.dart';
import 'core/platform.dart';
import 'core/store.dart';
import 'core/transfers.dart';
import 'core/updates.dart';
import 'ui/clipboard_page.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

const appVersion = String.fromEnvironment('TETHER_VERSION', defaultValue: 'dev');
const _instancePort = 47619;
final GlobalKey _shotKey = GlobalKey();
final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

/// Asks the Home screen to make a pairing code (tray menu "Pair a phone…").
final ValueNotifier<int> pairRequests = ValueNotifier(0);

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) return _phone();
  return _pcWindow(args);
}

// ---------- The phone ----------

Future<void> _phone() async {
  final support = await getApplicationSupportDirectory();
  final temp = await getTemporaryDirectory();
  AppLog.I.init(p.join(support.path, 'logs'));
  Store.I.load(support.path);
  Look.I.load(support.path);
  Transfers.I.cacheDir = p.join(temp.path, 'tether');
  _catchErrors();
  PlatformBits.init();
  AppLog.I.info('Tether $appVersion on the phone.');
  Updates.I.start();
  Conn.I.usePhoneLink(Store.I.active);

  runApp(const TetherApp());

  // Things shared to Tether from other apps.
  void handle(List<SharedItem> items) {
    if (items.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = navKey.currentContext;
      if (ctx != null) showShareSheet(ctx, items);
    });
  }

  handle(await PlatformBits.takeShared());
  PlatformBits.shared.listen(handle);
}

// ---------- The Tether window on the PC ----------

/// Where the window keeps its own small things (same data folder as the helper).
String _dataDir() {
  final env = Platform.environment['TETHER_DATA'];
  if (env != null && env.isNotEmpty) return env;
  final local = Platform.environment['LOCALAPPDATA'] ?? p.join(Platform.environment['USERPROFILE'] ?? '.', 'AppData', 'Local');
  final def = p.join(local, 'Tether');
  try {
    final ptr = File(p.join(def, 'data-location.txt'));
    if (ptr.existsSync()) {
      final moved = ptr.readAsStringSync().trim();
      if (moved.isNotEmpty && Directory(moved).existsSync()) return moved;
    }
  } catch (_) {}
  return def;
}

/// The helper writes local.json with its port and a token only programs on this PC can read.
HttpApi? _localApi(String data) {
  try {
    final m = jsonDecode(File(p.join(data, 'local.json')).readAsStringSync()) as Map;
    return HttpApi('http://127.0.0.1:${m['port']}', m['token'] as String, isLocal: true);
  } catch (_) {
    return null;
  }
}

/// Starts the helper if it isn't running (the window sits in App\Window, the helper in App).
Future<HttpApi?> _ensureHelper(String data) async {
  var api = _localApi(data);
  if (api != null) {
    try {
      await api.hello(timeout: const Duration(seconds: 2));
      return api;
    } catch (_) {}
  }
  final exe = p.join(p.dirname(p.dirname(Platform.resolvedExecutable)), 'Tether.exe');
  if (File(exe).existsSync()) {
    AppLog.I.info('Starting Tether\'s helper…');
    await Process.start(exe, ['--startup'], mode: ProcessStartMode.detached);
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      api = _localApi(data);
      if (api == null) continue;
      try {
        await api.hello(timeout: const Duration(seconds: 1));
        return api;
      } catch (_) {}
    }
  }
  return _localApi(data);
}

Future<void> _pcWindow(List<String> args) async {
  final selftest = args.contains('--selftest') || Platform.environment['TETHER_SELFTEST'] == '1';

  // One window only: opening it again brings the first one forward.
  ServerSocket? instance;
  if (!selftest) {
    try {
      instance = await ServerSocket.bind(InternetAddress.loopbackIPv4, _instancePort);
    } catch (_) {
      try {
        final s = await Socket.connect(InternetAddress.loopbackIPv4, _instancePort, timeout: const Duration(seconds: 2));
        s.write(args.any((a) => a == '--screen=pair') ? 'pair' : 'show');
        await s.flush();
        await s.close();
      } catch (_) {}
      exit(0);
    }
  }

  final data = _dataDir();
  Directory(data).createSync(recursive: true);
  AppLog.I.init(p.join(data, 'logs'));
  Store.I.load(p.join(data, 'window'));
  Look.I.load(data);
  Transfers.I.cacheDir = p.join(data, 'window', 'cache');
  _catchErrors();
  AppLog.I.info('Tether window $appVersion. Data: $data');
  if (!selftest) Updates.I.start();

  final api = await _ensureHelper(data);
  if (api != null) {
    Conn.I.useLocal(api);
  } else {
    Conn.I.useLocal(HttpApi('http://127.0.0.1:47821', '', isLocal: true));
    AppLog.I.warn('Tether\'s helper isn\'t running, and it couldn\'t be started.');
  }

  await windowManager.ensureInitialized();
  final ws = Store.I.get<Map>('window', {});
  await windowManager.waitUntilReadyToShow(
    WindowOptions(
      size: selftest ? const Size(1440, 900) : Size((ws['w'] as num?)?.toDouble() ?? 1480, (ws['h'] as num?)?.toDouble() ?? 940),
      minimumSize: const Size(1100, 680),
      center: ws['x'] == null || selftest,
      title: 'Tether',
      titleBarStyle: TitleBarStyle.hidden,
      backgroundColor: Look.I.t.ground,
    ),
    () async {
      if (ws['x'] != null && !selftest) await windowManager.setPosition(Offset((ws['x'] as num).toDouble(), (ws['y'] as num).toDouble()));
      // A window that doesn't fit the screen (a bigger screen before, or the first start on a
      // small one) opens maximised instead of hanging off the edges.
      if (!selftest && (ws['max'] == true || windowTooBigForScreen())) await windowManager.maximize();
      await windowManager.show();
      await windowManager.focus();
    },
  );
  windowManager.addListener(_WindowKeeper());

  void showPair() {
    Nav.I.go(Section.home);
    pairRequests.value++;
  }

  instance?.listen((s) {
    s.listen((d) async {
      await windowManager.show();
      await windowManager.restore();
      await windowManager.focus();
      if (utf8.decode(d, allowMalformed: true).contains('pair')) showPair();
    });
  });
  if (args.contains('--screen=pair')) WidgetsBinding.instance.addPostFrameCallback((_) => showPair());
  // The tray's "Pair a phone…" while the window is already open.
  Timer.periodic(const Duration(seconds: 3), (_) async {
    try {
      if (Conn.I.online && await Conn.I.api!.pendingScreen() == 'pair') showPair();
    } catch (_) {}
  });

  runApp(RepaintBoundary(key: _shotKey, child: const TetherApp()));
  if (selftest) WidgetsBinding.instance.addPostFrameCallback((_) => _selftest());
}

void _catchErrors() {
  FlutterError.onError = (d) => AppLog.I.error('Interface error', d.exception, d.stack);
  ui.PlatformDispatcher.instance.onError = (e, st) {
    AppLog.I.error('Unexpected error', e, st);
    return true;
  };
}

class _WindowKeeper with WindowListener {
  Timer? _save;
  void _remember() {
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 600), () async {
      final max = await windowManager.isMaximized();
      if (max || await windowManager.isFullScreen() || await windowManager.isMinimized()) {
        // Keep the normal size and place for when it's restored; only note that it's maximised.
        if (max) Store.I.set('window', {...Store.I.get<Map>('window', {}), 'max': true});
        return;
      }
      final b = await windowManager.getBounds();
      Store.I.set('window', {'x': b.left, 'y': b.top, 'w': b.width, 'h': b.height, 'max': false});
    });
  }

  @override
  void onWindowMoved() => _remember();
  @override
  void onWindowResized() => _remember();
  @override
  void onWindowMaximize() => _remember();
  @override
  void onWindowUnmaximize() => _remember();
}

class TetherApp extends StatefulWidget {
  const TetherApp({super.key});
  @override
  State<TetherApp> createState() => _TetherAppState();
}

class _TetherAppState extends State<TetherApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The phone stops asking the PC for updates while Tether is in the background.
    if (!Platform.isAndroid) return;
    if (state == AppLifecycleState.paused) Conn.I.pause();
    if (state == AppLifecycleState.resumed) Conn.I.resume();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Look.I,
        builder: (_, _) => MaterialApp(
          navigatorKey: navKey,
          title: 'Tether',
          debugShowCheckedModeBanner: false,
          theme: Look.I.material,
          // Tether has its own Text size setting (Look), so the phone's font size is capped a little
          // to keep buttons and labels from being cut off.
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            // The mouse's back button goes back everywhere, over every screen, sheet and viewer.
            return Listener(
              onPointerDown: (e) {
                if (e.buttons & kBackMouseButton != 0) Nav.I.back();
              },
              child: MediaQuery(data: mq.copyWith(textScaler: mq.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.15)), child: child!),
            );
          },
          home: const Shell(),
        ),
      );
}

// ---------- Self-test (CI): the real window against the real helper ----------

final StringBuffer _report = StringBuffer();
var _failed = 0;

void _pass(String s) {
  _report.writeln('PASS  $s');
  AppLog.I.info('Self-test: $s');
}

void _fail(String s) {
  _report.writeln('FAIL  $s');
  AppLog.I.error('Self-test failed: $s');
  _failed++;
}

Future<void> _shot(String name) async {
  await Future<void>.delayed(const Duration(milliseconds: 900));
  await WidgetsBinding.instance.endOfFrame;
  try {
    final ro = _shotKey.currentContext?.findRenderObject();
    if (ro is! RenderRepaintBoundary) return;
    final im = await ro.toImage(pixelRatio: 1);
    final png = await im.toByteData(format: ui.ImageByteFormat.png);
    final path = p.join(_dataDir(), 'logs', 'selftest-$name.png');
    File(path).writeAsBytesSync(png!.buffer.asUint8List());
    _pass('screenshot $name (${im.width}×${im.height})');
  } catch (e) {
    _fail('screenshot $name: $e');
  }
}

Future<void> _selftest() async {
  final sw = Stopwatch()..start();
  try {
    for (var i = 0; i < 40 && !Conn.I.online; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (Conn.I.online) {
      _pass('the window reached the helper (${Conn.I.info?.pcName})');
    } else {
      _fail('the window couldn\'t reach the helper: ${Conn.I.lastError}');
    }

    // The PC window, every screen at 1440 wide, then 1100 and 1920.
    for (final s in [Section.home, Section.apps, Section.files, Section.system, Section.settings, Section.look]) {
      Nav.I.go(s);
      await _shot('pc-${s.name}');
    }
    Nav.I.go(Section.home);
    pairRequests.value++;
    await _shot('pc-pair-code');
    Nav.I.toggle('keys');
    await _shot('pc-keys');
    Nav.I.toggle('keys');
    Nav.I.toggle('log');
    await _shot('pc-log');
    Nav.I.toggle('log');
    for (final w in [1100.0, 1920.0]) {
      await windowManager.setSize(Size(w, w == 1100 ? 680 : 1080));
      Nav.I.go(Section.files);
      await _shot('pc-files-${w.round()}');
      Nav.I.go(Section.apps);
      await _shot('pc-apps-${w.round()}');
    }

    // The phone's layout: pair like a phone would, then draw each screen at phone size.
    final local = Conn.I.api!;
    final (code, _) = await local.pairCode();
    final r = await HttpApi.pair(local.baseUrl, code, 'Self-test phone');
    final link = PcLink(id: r.pcId, name: r.pcName, ip: '127.0.0.1', port: r.port, token: r.token, macs: r.macs);
    Store.I.upsert(link);
    Conn.I.usePhoneLink(link);
    _pass('paired as a phone (wake MACs: ${r.macs.join(', ')})');
    await windowManager.setMinimumSize(const Size(380, 600));
    await windowManager.setSize(const Size(412, 900));
    for (var i = 0; i < 20 && !Conn.I.online; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    for (final s in [Section.home, Section.apps, Section.files, Section.clipboard, Section.system, Section.settings]) {
      Nav.I.go(s);
      await _shot('phone-${s.name}');
    }
    try {
      await Conn.I.api!.forgetMe();
    } catch (_) {}
  } catch (e, st) {
    _fail('crashed: $e\n$st');
  }
  final errors = AppLog.I.lines.where((l) => l.level == 'error' && !l.fromPc && !l.text.startsWith('Self-test')).toList();
  for (final e in errors.take(10)) {
    _fail('error in the log: ${e.text.split('\n').first}');
  }
  _report.writeln('\n${_failed == 0 ? 'PASSED' : 'FAILED'}: $_failed failed · took ${sw.elapsed.inSeconds} s');
  File(p.join(_dataDir(), 'logs', 'window-selftest.txt')).writeAsStringSync(_report.toString());
  exit(_failed == 0 ? 0 : 1);
}
