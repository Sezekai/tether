import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// Wake-on-LAN and finding PCs on the home network.
class Net {
  static const discoveryPort = 47820;

  /// Sends the "magic packet" that wakes a sleeping PC: 6 × 0xFF, then the MAC 16 times.
  /// Sent to the whole network and to the PC's own subnet, on ports 9 and 7.
  static Future<int> wake(List<String> macs, {String? lastIp}) async {
    var sent = 0;
    final targets = <InternetAddress>{InternetAddress('255.255.255.255')};
    if (lastIp != null) {
      final parts = lastIp.split('.');
      if (parts.length == 4) targets.add(InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
    }
    RawDatagramSocket? s;
    try {
      s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      s.broadcastEnabled = true;
      for (final mac in macs) {
        final bytes = macBytes(mac);
        if (bytes == null) continue;
        final packet = <int>[...List.filled(6, 0xFF)];
        for (var i = 0; i < 16; i++) {
          packet.addAll(bytes);
        }
        for (final t in targets) {
          for (final port in const [9, 7]) {
            sent += s.send(packet, t, port) > 0 ? 1 : 0;
          }
        }
      }
    } catch (_) {
    } finally {
      s?.close();
    }
    return sent;
  }

  static List<int>? macBytes(String mac) {
    final hex = mac.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    if (hex.length != 12) return null;
    return [for (var i = 0; i < 12; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];
  }

  /// Asks the network "TETHER?" and collects the PCs that answer within [wait].
  static Future<List<Found>> discover({Duration wait = const Duration(seconds: 2)}) async {
    final found = <String, Found>{};
    RawDatagramSocket? s;
    try {
      s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      s.broadcastEnabled = true;
      final msg = utf8.encode('TETHER?');
      void shout() {
        s?.send(msg, InternetAddress('255.255.255.255'), discoveryPort);
      }

      shout();
      final again = Timer(const Duration(milliseconds: 600), shout);
      final sub = s.listen((ev) {
        if (ev != RawSocketEvent.read) return;
        final d = s?.receive();
        if (d == null) return;
        try {
          final m = jsonDecode(utf8.decode(d.data)) as Map;
          if (m['app'] != 'tether') return;
          final h = Hello.fromJson(m);
          found[h.id] = Found(h, d.address.address);
        } catch (_) {}
      });
      await Future<void>.delayed(wait);
      again.cancel();
      await sub.cancel();
    } catch (_) {
    } finally {
      s?.close();
    }
    return found.values.toList();
  }
}

class Found {
  Found(this.hello, this.ip);
  final Hello hello;
  final String ip;
  String get baseUrl => 'http://$ip:${hello.port}';
}
