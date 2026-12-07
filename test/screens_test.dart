// Draws every screen with sample data and saves PNGs to build/shots (for checking the design).
// It also fails if any screen throws or overflows.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tether/core/conn.dart';
import 'package:tether/core/store.dart';
import 'package:tether/core/transfers.dart';
import 'package:tether/ui/shell.dart';
import 'package:tether/ui/theme.dart';

import 'demo_api.dart';

Future<void> _fonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      final bytes = File('assets/fonts/$f').readAsBytesSync();
      l.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await l.load();
  }

  await load('Nunito', ['Nunito-400.ttf', 'Nunito-600.ttf', 'Nunito-700.ttf', 'Nunito-800.ttf']);
  await load('Fredoka', ['Fredoka-500.ttf', 'Fredoka-600.ttf', 'Fredoka-700.ttf']);
  await load('JetBrains Mono', ['JetBrainsMono-Regular.ttf']);
  // Material icons, from the Flutter SDK's own copy.
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '/home/claude/sdk/flutter';
  final icons = File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final l = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(icons.readAsBytesSync().buffer)));
    await l.load();
  }
}

Future<void> _shot(WidgetTester tester, GlobalKey key, String name) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.runAsync(() async {
    final ro = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final im = await ro.toImage(pixelRatio: 1);
    final png = await im.toByteData(format: ui.ImageByteFormat.png);
    Directory('build/shots').createSync(recursive: true);
    File('build/shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    await _fonts();
    final tmp = Directory.systemTemp.createTempSync('tether-test');
    Store.I.load(tmp.path);
    Transfers.I.cacheDir = tmp.path;
  });

  Future<void> run(WidgetTester tester, {required bool phone}) async {
    final size = phone ? const Size(412, 915) : const Size(1440, 900);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = DemoApi(isLocal: !phone);
    final c = Conn.I;
    c.api = api;
    c.isPcWindow = !phone;
    c.info = await api.info();
    c.status = PcStatus.online;
    if (phone) {
      Store.I.upsert(PcLink(id: 'pc1', name: 'FAHEEM-LAPTOP', ip: '192.168.0.23', port: 47821, token: 'x', macs: ['7C:8A:E1:B9:D1:31']));
    }

    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: Look.I.material, home: const Shell()),
    ));
    final sections = phone
        ? [Section.home, Section.apps, Section.files, Section.clipboard, Section.system, Section.settings, Section.look]
        : [Section.home, Section.apps, Section.files, Section.system, Section.settings, Section.look];
    final prefix = phone ? 'phone' : 'pc';
    for (final s in sections) {
      Nav.I.go(s);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await _shot(tester, key, '$prefix-${s.name}');
      expect(Nav.I.section, s);
    }
    // Asleep state on the phone's Home screen
    if (phone) {
      c.status = PcStatus.offline;
      c.wake = WakeJob(DateTime.now().subtract(const Duration(seconds: 6)), const Duration(seconds: 14))..packets = 4;
      Nav.I.go(Section.home);
      await _shot(tester, key, 'phone-waking');
      c.wake = null;
      c.status = PcStatus.online;
    }
    Nav.I.toggle('keys');
    await _shot(tester, key, '$prefix-keys');
    Nav.I.toggle('keys');
    Nav.I.go(Section.home);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('phone screens', (tester) => run(tester, phone: true));
  testWidgets('PC window screens', (tester) => run(tester, phone: false));
}
