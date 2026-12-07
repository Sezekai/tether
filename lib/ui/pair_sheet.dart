import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/conn.dart';
import '../core/log.dart';
import '../core/net.dart';
import '../core/platform.dart';
import '../core/store.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> showPairSheet(BuildContext context) => sheet(context, (_) => const _PairSheet());

class _PairSheet extends StatefulWidget {
  const _PairSheet();
  @override
  State<_PairSheet> createState() => _PairSheetState();
}

class _PairSheetState extends State<_PairSheet> {
  List<Found>? found;
  Found? chosen;
  bool searching = false, pairing = false;
  String error = '';
  final code = TextEditingController();
  final name = TextEditingController(text: 'My phone');
  final manual = TextEditingController();

  @override
  void initState() {
    super.initState();
    PlatformBits.deviceName().then((n) => mounted ? name.text = n : null);
    _search();
  }

  Future<void> _search() async {
    setState(() {
      searching = true;
      error = '';
    });
    final f = await Net.discover(wait: const Duration(seconds: 2));
    if (!mounted) return;
    setState(() {
      found = f;
      searching = false;
      if (f.length == 1) chosen = f.first;
    });
  }

  Future<void> _manual() async {
    var host = manual.text.trim();
    if (host.isEmpty) return;
    if (!host.contains(':')) host = '$host:47821';
    setState(() => error = '');
    try {
      final h = await HttpApi.helloAt('http://$host');
      setState(() => chosen = Found(h, host.split(':').first));
    } on ApiError {
      setState(() => error = 'Nothing answered at $host. Check the address, and that Tether is running on the PC.');
    }
  }

  Future<void> _pair() async {
    final f = chosen;
    if (f == null) return;
    setState(() {
      pairing = true;
      error = '';
    });
    try {
      final r = await HttpApi.pair(f.baseUrl, code.text.replaceAll(' ', ''), name.text.trim());
      final link = PcLink(id: r.pcId, name: r.pcName, ip: f.ip, port: r.port, token: r.token, macs: r.macs, deviceId: r.deviceId);
      Store.I.upsert(link);
      Conn.I.usePhoneLink(link);
      AppLog.I.info('Paired with ${r.pcName} at ${f.ip}.');
      if (mounted) Navigator.pop(context);
      Toasts.I.show('Paired with ${r.pcName}!', ToastKind.ok);
    } on ApiError catch (e) {
      setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => pairing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Bubble(Icons.wifi_find_rounded, Section.home.colour),
          const SizedBox(width: 12),
          Expanded(child: Text(chosen == null ? 'Find your PC' : 'Pair with ${chosen!.hello.name}', style: t.heading)),
        ]),
        const SizedBox(height: 14),
        if (chosen == null) ...[
          if (searching)
            Row(children: [
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Section.home.colour)),
              const SizedBox(width: 12),
              Text('Looking on your Wi-Fi…', style: t.body),
            ])
          else if (found != null && found!.isEmpty)
            Text('No PC answered. Is Tether running on the PC, and is the phone on the same Wi-Fi? You can also type the PC\'s address below.',
                style: t.body.copyWith(color: t.sec))
          else
            for (final f in found ?? <Found>[])
              Card2(
                margin: const EdgeInsets.only(bottom: 8),
                onTap: () => setState(() => chosen = f),
                child: Row2(f.hello.name, sub: '${f.ip} · Tether ${f.hello.version}', icon: Icons.computer_rounded, trailing: const Icon(Icons.chevron_right_rounded)),
              ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Field(controller: manual, hint: 'Or type its address, e.g. 192.168.0.23', keyboardType: TextInputType.url, onSubmitted: (_) => _manual())),
            const SizedBox(width: 8),
            Btn('Connect', onTap: _manual),
          ]),
          const SizedBox(height: 10),
          Btn('Look again', kind: BtnKind.ghost, icon: Icons.refresh_rounded, onTap: searching ? null : _search),
        ] else ...[
          Text('On the PC, open Tether and choose "Make a pairing code" (or Pair a phone in the tray menu). Type the 6 digits here.',
              style: t.body.copyWith(color: t.sec)),
          const SizedBox(height: 14),
          Field(
            controller: code,
            hint: '000 000',
            autofocus: true,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            style: t.big.copyWith(fontSize: 30, letterSpacing: 6, color: Section.home.colour),
            onSubmitted: (_) => _pair(),
          ),
          const SizedBox(height: 10),
          Field(controller: name, hint: 'Name this phone', icon: Icons.phone_android_rounded),
          const SizedBox(height: 16),
          Btn('Pair', kind: BtnKind.primary, icon: Icons.link_rounded, expand: true, busy: pairing, onTap: _pair),
          const SizedBox(height: 6),
          Btn('Choose a different PC', kind: BtnKind.ghost, onTap: () => setState(() => chosen = null)),
        ],
        if (error.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(error, style: t.small.copyWith(color: t.danger)),
        ],
      ]),
    );
  }
}
