import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/conn.dart';
import '../core/fmt.dart' as fmt;
import '../core/models.dart';
import '../core/store.dart';
import 'page.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Task Manager for the phone: how hard the PC is working, and what's running.
class SystemPage extends StatefulWidget {
  const SystemPage({super.key});
  @override
  State<SystemPage> createState() => _SystemPageState();
}

class _SystemPageState extends State<SystemPage> {
  SystemInfo? sys;
  List<Proc>? procs;
  Timer? _a, _b;
  String query = '';
  String sort = Store.I.get<String>('sys.sort', 'cpu');
  bool mine = Store.I.get<bool>('sys.mine', false);
  int showing = 40;

  @override
  void initState() {
    super.initState();
    _sys();
    _procs();
    _a = Timer.periodic(const Duration(seconds: 1), (_) => _sys());
    _b = Timer.periodic(const Duration(milliseconds: 2500), (_) => _procs());
  }

  @override
  void dispose() {
    _a?.cancel();
    _b?.cancel();
    super.dispose();
  }

  Future<void> _sys() async {
    if (!Conn.I.online) return;
    try {
      final s = await Conn.I.api!.system();
      if (mounted) setState(() => sys = s);
    } on ApiError catch (_) {}
  }

  Future<void> _procs() async {
    if (!Conn.I.online) return;
    try {
      final p = await Conn.I.api!.processes();
      if (mounted) setState(() => procs = p);
    } on ApiError catch (_) {}
  }

  Future<void> _end(Proc p) async {
    final ok = await confirm(context,
        title: 'End ${p.name}?',
        text: 'Tether asks it to close first, the same as clicking its X, so it can save. Anything unsaved in a program that won\'t close could be lost if you force it later.',
        action: 'End ${p.name}',
        danger: true);
    if (!ok) return;
    try {
      final r = await Conn.I.api!.endProcess(p.pid);
      Toasts.I.result(r.ok, r.message);
      if (r.ok && r.message.startsWith('Asked')) {
        await Future<void>.delayed(const Duration(seconds: 6));
        await _procs();
        if (procs?.any((x) => x.pid == p.pid) == true && mounted) {
          final force = await confirm(context,
              title: '${p.name} is still running',
              text: 'It may be asking something on the PC screen. Force it to close? It won\'t be able to save.',
              action: 'Force close',
              danger: true);
          if (force) {
            final r2 = await Conn.I.api!.endProcess(p.pid, force: true);
            Toasts.I.result(r2.ok, r2.message);
          }
        }
      }
      await _procs();
    } on ApiError catch (e) {
      Toasts.I.result(false, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Conn.I,
        builder: (context, _) {
          if (!Conn.I.online) {
            return PageFrame(section: Section.system, subtitle: 'How hard your PC is working', children: [
              SizedBox(height: 420, child: OfflineNote(section: Section.system)),
            ]);
          }
          final s = sys;
          return PageFrame(
            section: Section.system,
            subtitle: s == null ? 'Measuring…' : 'On for ${fmt.uptime(s.uptime)} · ${s.cpuName}',
            children: [
              if (s == null)
                const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
              else ...[
                CardFlow(minWidth: 260, children: _stats(s)),
                const SizedBox(height: 18),
                Heading('Drives'),
                CardFlow(minWidth: 260, children: [
                  for (final d in s.drives)
                    Card2(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${d.label.isEmpty ? 'Drive' : d.label} (${d.name})', style: t.label),
                        const SizedBox(height: 8),
                        Bar(fraction: d.ready ? d.usedFraction : 0, height: 8, stripes: false, colour: d.usedFraction > 0.9 ? t.warn : Section.system.colour),
                        const SizedBox(height: 6),
                        Text(d.ready ? '${fmt.bytes(d.free)} free of ${fmt.bytes(d.total)}' : 'Not connected', style: t.small),
                      ]),
                    ),
                ]),
              ],
              const SizedBox(height: 18),
              _processes(),
            ],
          );
        },
      );

  List<Widget> _stats(SystemInfo s) {
    final c = Section.system.colour;
    final ramPct = s.ramTotalMb > 0 ? s.ramUsedMb * 100 / s.ramTotalMb : 0.0;
    return [
      _Stat(icon: Icons.memory_rounded, colour: c, label: 'CPU', value: fmt.pct(s.cpu), sub: '${s.cores} threads', history: s.cpuHistory, max: 100),
      _Stat(
          icon: Icons.developer_board_rounded,
          colour: const Color(0xFFAB8CFF),
          label: 'Memory',
          value: fmt.pct(ramPct),
          sub: '${fmt.megabytes(s.ramUsedMb)} of ${fmt.megabytes(s.ramTotalMb)}',
          history: s.ramHistory,
          max: 100),
      if (s.gpu != null)
        _Stat(
            icon: Icons.videogame_asset_rounded,
            colour: const Color(0xFF5EF0C2),
            label: 'GPU',
            value: fmt.pct(s.gpu!.load),
            sub: '${s.gpu!.name} · ${fmt.megabytes(s.gpu!.memUsedMb)} of ${fmt.megabytes(s.gpu!.memTotalMb)} · ${s.gpu!.tempC.round()}°C',
            history: s.gpuHistory,
            max: 100),
      _Stat(
          icon: Icons.album_rounded,
          colour: const Color(0xFFFFBF5A),
          label: 'Disk',
          value: fmt.pct(s.diskActive),
          sub: 'Read ${fmt.speed(s.diskRead)} · write ${fmt.speed(s.diskWrite)}',
          history: s.diskHistory,
          max: 100),
      _Stat(
          icon: Icons.swap_vert_rounded,
          colour: const Color(0xFF6CC8FF),
          label: 'Network',
          value: fmt.speed(s.netDown),
          sub: 'Down ${fmt.speed(s.netDown)} · up ${fmt.speed(s.netUp)}',
          history: s.netDownHistory,
          second: s.netUpHistory),
      if (s.battery.hasBattery)
        Card2(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Bubble(s.battery.charging ? Icons.battery_charging_full_rounded : Icons.battery_std_rounded,
                s.battery.pluggedIn ? t.ok : (s.battery.percent < 25 ? t.warn : const Color(0xFF7BE38A)),
                size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Battery · ${s.battery.percent}%', style: t.label),
                const SizedBox(height: 4),
                Text(
                  s.battery.pluggedIn
                      ? (s.battery.charging ? 'Plugged in and charging' : 'Plugged in')
                      : 'On battery. Waking from the phone needs the charger plugged in.',
                  style: t.small.copyWith(color: s.battery.pluggedIn ? t.sec : t.warn),
                ),
              ]),
            ),
          ]),
        ),
    ];
  }

  Widget _processes() {
    final all = procs;
    var list = (all ?? []).where((p) => (!mine || p.appId.isNotEmpty) && (query.isEmpty || p.name.toLowerCase().contains(query.toLowerCase()))).toList();
    list.sort((a, b) => switch (sort) {
          'ram' => b.ramMb.compareTo(a.ramMb),
          'name' => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          _ => b.cpu.compareTo(a.cpu) != 0 ? b.cpu.compareTo(a.cpu) : b.ramMb.compareTo(a.ramMb),
        });
    final more = list.length > showing;
    list = list.take(showing).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Heading('What\'s running', sub: all == null ? 'Loading…' : fmt.plural(all.length, 'process', 'processes')),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(width: 230, child: Field(icon: Icons.search_rounded, hint: 'Find a program', onChanged: (v) => setState(() => query = v))),
        Seg<String>(
          value: sort,
          colour: Section.system.colour,
          options: const [('cpu', 'CPU'), ('ram', 'Memory'), ('name', 'Name')],
          onChanged: (v) {
            setState(() => sort = v);
            Store.I.set('sys.sort', v);
          },
        ),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Toggle(mine, (v) {
            setState(() => mine = v);
            Store.I.set('sys.mine', v);
          }),
          Text('Only my apps', style: t.small),
        ]),
      ]),
      const SizedBox(height: 10),
      for (final p in list)
        Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          decoration: BoxDecoration(color: t.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: t.line)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(p.name, style: t.label, overflow: TextOverflow.ellipsis)),
                  if (p.appId.isNotEmpty) ...[const SizedBox(width: 6), Pill('Your app', colour: Section.apps.colour, dot: false)],
                ]),
                const SizedBox(height: 3),
                Row(children: [
                  SizedBox(width: 60, child: Bar(fraction: (p.cpu / 100).clamp(0, 1), height: 5, stripes: false, colour: Section.system.colour)),
                  const SizedBox(width: 6),
                  Text('${p.cpu.toStringAsFixed(1)}% CPU · ${fmt.megabytes(p.ramMb)} · ${p.pid}',
                      style: t.tiny.copyWith(color: t.sec, fontFeatures: const [FontFeature.tabularFigures()])),
                ]),
              ]),
            ),
            if (p.protected)
              Tooltip(message: 'Part of Windows (or Tether), so it can\'t be ended from here', child: Icon(Icons.shield_rounded, size: 18, color: t.faint))
            else
              Btn('End', small: true, kind: BtnKind.dangerGhost, onTap: () => _end(p)),
          ]),
        ),
      if (more) Center(child: Btn('Show more', kind: BtnKind.ghost, onTap: () => setState(() => showing += 60))),
    ]);
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.colour, required this.label, required this.value, required this.sub, required this.history, this.max, this.second});
  final IconData icon;
  final Color colour;
  final String label, value, sub;
  final List<double> history;
  final List<double>? second;
  final double? max;
  @override
  Widget build(BuildContext context) => Card2(
        tint: colour,
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Bubble(icon, colour, size: 34),
            const SizedBox(width: 10),
            Text(label, style: t.label),
            const Spacer(),
            Text(value, style: t.heading.copyWith(color: colour, fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
          const SizedBox(height: 8),
          Sparkline(history, colour: colour, max: max, second: second, height: 52),
          const SizedBox(height: 6),
          Text(sub, style: t.small, maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      );
}
