import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/conn.dart';
import '../core/fmt.dart' as fmt;
import '../core/models.dart';
import '../core/store.dart';
import '../main.dart' show pairRequests;
import 'apps_page.dart';
import 'page.dart';
import 'pair_sheet.dart';
import 'shell.dart';
import 'update_card.dart';
import 'theme.dart';
import 'widgets.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Conn.I, Store.I]),
        builder: (context, _) {
          final c = Conn.I;
          if (c.isPcWindow) return const _PcHome();
          if (Store.I.pcs.isEmpty) return const _Welcome();
          final link = c.link;
          final info = c.info;
          final name = info?.pcName ?? link?.name ?? 'Your PC';
          return PageFrame(
            section: Section.home,
            title: name,
            subtitle: switch (c.status) {
              PcStatus.online => info != null && info.keepingAwake ? 'Awake · ${info.keepAwakeReason}' : 'Awake and ready',
              PcStatus.offline => 'Asleep, off, or out of reach',
              PcStatus.unpaired => 'Needs pairing again',
              _ => 'Checking…',
            },
            onRefresh: () => Conn.I.check(),
            trailing: [
              if (Store.I.pcs.length > 1) IconBtn(Icons.swap_horiz_rounded, tooltip: 'Switch PC', onTap: () => _switchPc(context)),
              const SizedBox(width: 6),
              IconBtn(Icons.tune_rounded, tooltip: 'Settings (S)', onTap: () => Nav.I.go(Section.settings)),
            ],
            children: [
              const UpdateCard(),
              const _StatusCard(),
              const SizedBox(height: 12),
              if (c.online) ...[
                const _PowerCard(),
                const SizedBox(height: 12),
                const _SleepAgainCard(),
                const SizedBox(height: 18),
                Heading('Your apps', trailing: Btn('All apps', small: true, kind: BtnKind.ghost, icon: Icons.arrow_forward_rounded, onTap: () => Nav.I.go(Section.apps))),
                const QuickApps(),
              ],
            ],
          );
        },
      );

  void _switchPc(BuildContext context) => sheet(context, (c) => ListView(shrinkWrap: true, padding: const EdgeInsets.all(18), children: [
        Text('Choose a PC', style: t.heading),
        const SizedBox(height: 10),
        for (final pc in Store.I.pcs)
          Row2(pc.name,
              sub: pc.ip,
              icon: Icons.computer_rounded,
              colour: pc.id == Store.I.activeId ? Section.home.colour : null,
              trailing: pc.id == Store.I.activeId ? Icon(Icons.check_rounded, color: Section.home.colour) : null,
              onTap: () {
                Store.I.choose(pc.id);
                Conn.I.usePhoneLink(pc);
                Navigator.pop(c);
              }),
      ]));
}

class _Welcome extends StatelessWidget {
  const _Welcome();
  @override
  Widget build(BuildContext context) => PageFrame(
        section: Section.home,
        title: 'Hello!',
        subtitle: 'Let\'s connect Tether to your PC',
        children: [
          Card2(
            tint: Section.home.colour,
            padding: const EdgeInsets.all(22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Image.asset('assets/logo.png', width: 92, height: 92)),
              const SizedBox(height: 18),
              Text('Pair with your PC', style: t.heading),
              const SizedBox(height: 8),
              Text(
                'On the PC, open Tether (it lives in the tray, by the clock) and choose Pair a phone. '
                'It shows a 6-digit code. Then tap the button below while your phone is on the same Wi-Fi.',
                style: t.body.copyWith(color: t.sec),
              ),
              const SizedBox(height: 18),
              Btn('Find my PC', icon: Icons.wifi_find_rounded, kind: BtnKind.primary, expand: true, onTap: () => showPairSheet(context)),
            ]),
          ),
        ],
      );
}

class _StatusCard extends StatelessWidget {
  const _StatusCard();
  // Listens itself: a const widget isn't rebuilt by its parent when the PC's state changes.
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Conn.I, builder: (c, _) => _build(c));

  Widget _build(BuildContext context) {
    final c = Conn.I;
    final info = c.info;
    final wake = c.wake;
    if (c.status == PcStatus.unpaired) {
      return Card2(
        tint: t.warn,
        child: Row2('This phone was forgotten by the PC', sub: 'Pair again to keep using it.', icon: Icons.link_off_rounded, colour: t.warn,
            trailing: Btn('Pair', kind: BtnKind.primary, onTap: () => showPairSheet(context))),
      );
    }
    if (c.online && info != null) {
      final sleepIn = info.sleepAgainInSeconds;
      return Card2(
        tint: Section.home.colour,
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const _Orb(awake: true),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Pill('Awake', colour: t.ok, pulse: true)]),
                const SizedBox(height: 8),
                Text(info.keepingAwake ? 'Staying awake because ${info.keepAwakeReason}.' : 'Free to sleep whenever Windows wants.', style: t.body),
                const SizedBox(height: 4),
                Text('On for ${fmt.uptime(info.uptime)} · logged in as ${info.user}', style: t.small),
              ]),
            ),
          ]),
          if (wake != null && wake.finished != null && !wake.failed) ...[
            const SizedBox(height: 12),
            Text('Woke from your phone · took ${wake.elapsed.inSeconds} s', style: t.small.copyWith(color: t.ok)),
          ],
          if (info.wokeRemotely && sleepIn >= 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: t.field, borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Icon(Icons.bedtime_rounded, color: Section.home.colour, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text('Nothing is using it, so it goes back to sleep in ${fmt.clock(Duration(seconds: sleepIn))}.', style: t.small)),
              ]),
            ),
          ],
        ]),
      );
    }
    // Offline: the big wake button.
    final waking = wake != null && wake.finished == null;
    return Card2(
      tint: Section.home.colour,
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _Orb(awake: false, waking: waking, onTap: waking ? null : () => Conn.I.wakeUp()),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Pill(waking ? 'Waking' : c.status == PcStatus.unknown ? 'Checking' : 'Asleep or off', colour: waking ? Section.home.colour : t.faint, pulse: waking),
              const SizedBox(height: 8),
              Text(waking ? 'Sending the wake signal and waiting for Tether to answer…' : 'Tap the moon to wake it.', style: t.body),
              const SizedBox(height: 4),
              Text('Works while the PC is asleep with its charger and network cable in.', style: t.small),
            ]),
          ),
        ]),
        if (wake != null) ...[
          const SizedBox(height: 14),
          if (waking)
            Progress(
              fraction: wake.fraction,
              elapsed: wake.elapsed,
              left: wake.left,
              title: 'Waking ${c.link?.name ?? 'the PC'}',
              detail: '${wake.packets} wake signals sent',
              unknownNote: 'first wake, so no estimate yet',
              colour: Section.home.colour,
            )
          else if (wake.failed)
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(wake.message, style: t.small.copyWith(color: t.warn)),
              const SizedBox(height: 10),
              Row(children: [
                Btn('Try again', kind: BtnKind.primary, icon: Icons.refresh_rounded, onTap: () => Conn.I.wakeUp()),
                const SizedBox(width: 8),
                Btn('Dismiss', kind: BtnKind.ghost, onTap: Conn.I.clearWake),
              ]),
            ]),
        ],
      ]),
    );
  }
}

/// The big round button: a sleepy moon that becomes a sun.
class _Orb extends StatefulWidget {
  const _Orb({required this.awake, this.waking = false, this.onTap});
  final bool awake, waking;
  final VoidCallback? onTap;
  @override
  State<_Orb> createState() => _OrbState();
}

class _OrbState extends State<_Orb> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colour = widget.awake ? const Color(0xFFFFD166) : Section.home.colour;
    return Bouncy(
      onTap: widget.onTap,
      tooltip: widget.onTap == null ? null : 'Wake the PC',
      child: SizedBox(
        width: 84,
        height: 84,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Stack(alignment: Alignment.center, children: [
            if (widget.waking && t.motion)
              for (final k in [0.0, 0.5])
                Opacity(
                  opacity: (1 - ((_c.value + k) % 1)) * 0.6,
                  child: Container(
                    width: 60 + 24 * ((_c.value + k) % 1),
                    height: 60 + 24 * ((_c.value + k) % 1),
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: colour, width: 2)),
                  ),
                ),
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: widget.awake ? const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFFFB36B)]) : t.grad,
                boxShadow: [BoxShadow(color: colour.withValues(alpha: 0.45), blurRadius: 22, offset: const Offset(0, 6))],
              ),
              child: Icon(widget.awake ? Icons.wb_sunny_rounded : Icons.bedtime_rounded,
                  color: widget.awake ? const Color(0xFF5A3A00) : t.onAccent, size: 32),
            ),
          ]),
        ),
      ),
    );
  }
}

class _PowerCard extends StatelessWidget {
  const _PowerCard();

  Future<void> _do(BuildContext context, String action) async {
    if (action == 'restart' || action == 'shutdown') {
      final ok = await confirm(
        context,
        title: action == 'restart' ? 'Restart the PC?' : 'Shut down the PC?',
        text: action == 'restart'
            ? 'Open programs close (they may ask to save on the PC screen). After a restart someone has to log in at the PC before Tether can connect again.'
            : 'Open programs close. A PC that\'s shut down can\'t be woken from your phone; put it to sleep instead if you want to wake it later.',
        action: action == 'restart' ? 'Restart' : 'Shut down',
        danger: true,
      );
      if (!ok) return;
    }
    try {
      final r = await Conn.I.api!.power(action);
      Toasts.I.result(r.ok, r.message);
      if (r.ok && (action == 'sleep' || action == 'shutdown' || action == 'restart')) {
        Future<void>.delayed(const Duration(seconds: 4), Conn.I.check);
      }
    } on ApiError catch (e) {
      Toasts.I.result(false, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget b(IconData i, String label, String action, Color c) => Expanded(
          child: Bouncy(
            onTap: () => _do(context, action),
            child: Column(children: [
              Bubble(i, c, size: 48),
              const SizedBox(height: 6),
              FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: t.tiny.copyWith(color: t.sec), textAlign: TextAlign.center)),
            ]),
          ),
        );
    return Card2(
      padding: const EdgeInsets.fromLTRB(10, 16, 10, 14),
      child: Row(children: [
        b(Icons.lock_rounded, 'Lock', 'lock', const Color(0xFF6CC8FF)),
        b(Icons.desktop_access_disabled_rounded, 'Screen off', 'screenoff', const Color(0xFF5EF0C2)),
        b(Icons.bedtime_rounded, 'Sleep', 'sleep', Section.home.colour),
        b(Icons.restart_alt_rounded, 'Restart', 'restart', const Color(0xFFFFBF5A)),
        b(Icons.power_settings_new_rounded, 'Shut down', 'shutdown', const Color(0xFFFF6B8B)),
      ]),
    );
  }
}

class _SleepAgainCard extends StatelessWidget {
  const _SleepAgainCard();
  // Listens itself: a const widget isn't rebuilt by its parent when the PC's state changes.
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Conn.I, builder: (c, _) => _build(c));

  Widget _build(BuildContext context) {
    final s = Conn.I.info?.settings;
    if (s == null) return const SizedBox.shrink();
    Future<void> set(Map<String, Object?> patch) async {
      try {
        final r = await Conn.I.api!.settings(patch);
        if (!r.ok) Toasts.I.result(false, r.message);
        await Conn.I.check();
      } on ApiError catch (e) {
        Toasts.I.result(false, e.message);
      }
    }

    return Card2(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row2('Sleep again when done',
            sub: 'After you wake the PC from here, it goes back to sleep once nothing has used it for a while.',
            icon: Icons.snooze_rounded,
            colour: null,
            trailing: Toggle(s.sleepAgainEnabled, (v) => set({'sleepAgainEnabled': v}))),
        if (s.sleepAgainEnabled)
          Padding(
            padding: const EdgeInsets.only(left: 32, top: 4),
            child: Seg<int>(
                value: s.sleepAgainMinutes,
                colour: Section.home.colour,
                options: const [(5, '5 min'), (10, '10 min'), (20, '20 min'), (30, '30 min'), (60, '1 hour')],
                onChanged: (v) => set({'sleepAgainMinutes': v}),
              ),
          ),
      ]),
    );
  }
}

// ---------- The Tether window on the PC ----------

class _PcHome extends StatelessWidget {
  const _PcHome();
  // Listens itself: a const widget isn't rebuilt by its parent when the PC's state changes.
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Conn.I, builder: (c, _) => _build(c));

  Widget _build(BuildContext context) {
    final c = Conn.I;
    final info = c.info;
    return PageFrame(
      section: Section.home,
      title: info?.pcName ?? 'This PC',
      subtitle: c.online ? 'Tether is running and ready for your phone' : 'The helper isn\'t answering',
      children: [
        const UpdateCard(),
        if (!c.online)
          Card2(
            tint: t.warn,
            child: Row2('Tether\'s helper isn\'t running',
                sub: 'This window needs it. Start Tether.exe (it lives in the tray by the clock). ${c.lastError}', icon: Icons.power_off_rounded, colour: t.warn),
          )
        else
          CardFlow(minWidth: 380, children: [
            const PairCard(),
            _PhonesCard(info: info!),
          ]),
        if (c.online) ...[
          const SizedBox(height: 12),
          const _FirewallCard(),
          const SizedBox(height: 18),
          Heading('Your apps', sub: 'Open or close them here too', trailing: Btn('All apps', small: true, kind: BtnKind.ghost, icon: Icons.arrow_forward_rounded, onTap: () => Nav.I.go(Section.apps))),
          const QuickApps(),
        ],
      ],
    );
  }
}

/// Makes a 6-digit pairing code for a phone, valid for 5 minutes.
class PairCard extends StatefulWidget {
  const PairCard({super.key});
  @override
  State<PairCard> createState() => _PairCardState();
}

class _PairCardState extends State<PairCard> {
  String? code;
  DateTime? expires;
  Timer? _tick;
  int _phones = -1;

  @override
  void dispose() {
    _tick?.cancel();
    pairRequests.removeListener(_requested);
    super.dispose();
  }

  Future<void> _make() async {
    try {
      final (c, e) = await Conn.I.api!.pairCode();
      _phones = Conn.I.info?.devices.length ?? 0;
      setState(() {
        code = c;
        expires = e;
      });
      _tick?.cancel();
      _tick = Timer.periodic(const Duration(seconds: 1), (_) async {
        if (!mounted) return;
        if (expires != null && DateTime.now().isAfter(expires!)) {
          setState(() => code = null);
          _tick?.cancel();
        } else {
          setState(() {});
        }
        await Conn.I.check();
        if ((Conn.I.info?.devices.length ?? 0) > _phones && code != null) {
          setState(() => code = null);
          _tick?.cancel();
          Toasts.I.show('Paired! Your phone can reach this PC now.', ToastKind.ok);
        }
      });
    } on ApiError catch (e) {
      Toasts.I.result(false, e.message);
    }
  }

  @override
  void initState() {
    super.initState();
    pairRequests.addListener(_requested);
    if (pairRequests.value > 0 && code == null) _make();
  }

  void _requested() {
    if (mounted && code == null) _make();
  }

  @override
  Widget build(BuildContext context) {
    final left = expires == null ? Duration.zero : expires!.difference(DateTime.now());
    return Card2(
      tint: Section.home.colour,
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Bubble(Icons.phonelink_ring_rounded, Section.home.colour), const SizedBox(width: 12), Text('Pair a phone', style: t.heading)]),
        const SizedBox(height: 12),
        if (code == null) ...[
          Text('On your phone, open Tether and tap Find my PC. Then make a code here and type it on the phone.', style: t.body.copyWith(color: t.sec)),
          const SizedBox(height: 16),
          Btn('Make a pairing code', kind: BtnKind.primary, icon: Icons.pin_rounded, onTap: _make),
        ] else ...[
          Text('Type this on your phone:', style: t.small),
          const SizedBox(height: 10),
          Row(children: [
            for (var i = 0; i < code!.length; i++) ...[
              if (i == 3) const SizedBox(width: 14),
              Container(
                width: 46,
                height: 58,
                margin: const EdgeInsets.only(right: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: t.field, borderRadius: BorderRadius.circular(14), border: Border.all(color: Section.home.colour.withValues(alpha: 0.5), width: 1.5)),
                child: Text(code![i], style: t.big.copyWith(fontSize: 30, color: Section.home.colour)),
              ),
            ],
          ]),
          const SizedBox(height: 12),
          Progress(fraction: (1 - left.inSeconds / 300).clamp(0, 0.99), elapsed: Duration(seconds: 300 - left.inSeconds), left: left, compact: true, colour: Section.home.colour),
          const SizedBox(height: 6),
          Text('The code stops working after 5 minutes or 5 wrong tries.', style: t.tiny),
        ],
      ]),
    );
  }
}

class _PhonesCard extends StatelessWidget {
  const _PhonesCard({required this.info});
  final PcInfo info;
  @override
  Widget build(BuildContext context) => Card2(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Bubble(Icons.phone_android_rounded, Section.apps.colour), const SizedBox(width: 12), Text('Paired phones', style: t.heading)]),
          const SizedBox(height: 8),
          if (info.devices.isEmpty) Text('None yet. Make a code to pair one.', style: t.small),
          for (final d in info.devices)
            Row2(d.name,
                sub: d.active ? 'Connected now · ${d.lastIp}' : 'Last seen ${fmt.ago(d.lastSeen)} · paired ${fmt.date(d.pairedAt)}',
                icon: d.active ? Icons.wifi_rounded : Icons.phone_android_rounded,
                colour: d.active ? Section.apps.colour : null,
                trailing: Btn('Forget', small: true, kind: BtnKind.dangerGhost, onTap: () async {
                  final ok = await confirm(context,
                      title: 'Forget ${d.name}?', text: 'It won\'t be able to reach this PC until it\'s paired again.', action: 'Forget phone', danger: true);
                  if (!ok) return;
                  final r = await Conn.I.api!.removeDevice(d.id);
                  Toasts.I.result(r.ok, r.message);
                  await Conn.I.check();
                })),
        ]),
      );
}

class _FirewallCard extends StatelessWidget {
  const _FirewallCard();
  @override
  Widget build(BuildContext context) => Card2(
        child: Row2('Phone can\'t connect?',
            sub: 'Windows Firewall may be blocking Tether. This adds a rule for your home (private) network; Windows asks for permission first.',
            icon: Icons.shield_rounded,
            trailing: Btn('Allow through firewall', small: true, onTap: () async {
              final r = await Conn.I.api!.firewall();
              Toasts.I.result(r.ok, r.message);
            })),
      );
}
