import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tether/core/conn.dart';
import 'package:tether/core/fmt.dart' as fmt;
import 'package:tether/core/models.dart';
import 'package:tether/core/net.dart';
import 'package:tether/core/transfers.dart';
import 'package:tether/core/updates.dart';
import 'package:tether/ui/theme.dart';

void main() {
  test('sizes, speeds and times read like a person wrote them', () {
    expect(fmt.bytes(512), '512 B');
    expect(fmt.bytes(1536), '1.50 KB');
    expect(fmt.bytes(1.21 * 1024 * 1024 * 1024), '1.21 GB');
    expect(fmt.speed(11.8 * 1024 * 1024), '11.8 MB/s');
    expect(fmt.clock(const Duration(seconds: 72)), '1:12');
    expect(fmt.clock(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    expect(fmt.left(const Duration(seconds: 52)), 'about 0:52 left');
    expect(fmt.left(const Duration(seconds: 3)), 'a few seconds left');
    expect(fmt.plural(1, 'file'), '1 file');
    expect(fmt.plural(3, 'match', 'matches'), '3 matches');
  });

  test('the wake signal is built from the network card address', () {
    expect(Net.macBytes('7C:8A:E1:B9:D1:31'), [0x7C, 0x8A, 0xE1, 0xB9, 0xD1, 0x31]);
    expect(Net.macBytes('7c-8a-e1-b9-d1-31'), [0x7C, 0x8A, 0xE1, 0xB9, 0xD1, 0x31]);
    expect(Net.macBytes('nonsense'), isNull);
  });

  test('progress never claims 100% before the end', () {
    final x = Transfer.toPhone('a.mp4', r'C:\a.mp4', 1000, Arrive.save)..state = TransferState.running;
    x.got = 1000;
    expect(x.fraction, 0.99);
    x.state = TransferState.done;
    expect(x.fraction, 1);
    final unknown = Transfer.toPhone('b', r'C:\b', 0, Arrive.save);
    expect(unknown.fraction, isNull);

    final wake = WakeJob(DateTime.now().subtract(const Duration(seconds: 30)), const Duration(seconds: 10));
    expect(wake.fraction, 0.99);
    expect(wake.left, isNull);
    final first = WakeJob(DateTime.now(), Duration.zero);
    expect(first.fraction, isNull);
  });

  test('app states from the helper', () {
    final a = AppInfo.fromJson({'id': 'x', 'name': 'Shiori', 'state': 'opening', 'launch': {'elapsedMs': 2000, 'expectedMs': 4000, 'step': 'Opening', 'pct': 50}});
    expect(a.busy, isTrue);
    expect(a.isOpen, isFalse);
    expect(a.launch!.pct, 50);
    expect(AppInfo.fromJson({'state': 'ready'}).stateLabel, 'Open');
  });

  test('a theme survives being saved and read back', () {
    final look = Look.I;
    look.reset();
    look.accent = const [Color(0xFF112233), Color(0xFF445566)];
    look.angle = 45;
    look.textSize = 15;
    look.buttonStyle = 'flat';
    final json = look.toThemeJson('Mine');
    look.reset();
    look.apply(json, save: false);
    expect(look.accent.map(toHex).toList(), ['#112233', '#445566']);
    expect(look.angle, 45);
    expect(look.textSize, 15);
    expect(look.buttonStyle, 'flat');
    // Bad values fall back instead of breaking.
    look.apply({'font': {'family': 'Comic Sans', 'size': 99}, 'accent': {'stops': ['#zz']}}, save: false);
    expect(look.font, 'Nunito');
    expect(look.textSize, 18);
    look.reset();
  });

  test('every built-in background keeps text readable (4.5:1 on panels)', () {
    for (final b in backgrounds) {
      for (final c in [b.value.text, b.value.sec, b.value.faint]) {
        expect(contrast(c, b.value.panel), greaterThanOrEqualTo(4.5), reason: b.name);
      }
    }
  });

  test('a newer release is spotted, and only a newer one', () {
    expect(Updates.isNewer('1.0.4', '1.0.3'), isTrue);
    expect(Updates.isNewer('1.1.0', '1.0.9'), isTrue);
    expect(Updates.isNewer('2.0.0', '1.12.3'), isTrue);
    expect(Updates.isNewer('1.0.3', '1.0.3'), isFalse);
    expect(Updates.isNewer('1.0.2', '1.0.3'), isFalse);
    expect(Updates.isNewer('1.0.10', '1.0.9'), isTrue);
    expect(Updates.isNewer('1.0.4', 'dev'), isFalse);
  });
}
