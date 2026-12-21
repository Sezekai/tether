import 'dart:async';
import 'dart:ffi' hide Size;
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../core/conn.dart';
import '../core/fmt.dart' as fmt;
import '../core/log.dart';
import '../core/transfers.dart';
import '../core/updates.dart';
import '../main.dart' show navKey;
import 'apps_page.dart';
import 'clipboard_page.dart';
import 'files_page.dart';
import 'home_page.dart';
import 'look_page.dart';
import 'settings_page.dart';
import 'system_page.dart';
import 'theme.dart';
import 'transfers_sheet.dart';
import 'update_card.dart';
import 'widgets.dart';

/// Where the app is and what's open over it.
class Nav extends ChangeNotifier {
  Nav._();
  static final Nav I = Nav._();

  Section section = Section.home;
  bool keysOpen = false, logOpen = false, railHidden = false, panelsHidden = false, fullScreen = false;
  final FocusNode searchFocus = FocusNode();
  final List<bool Function()> _back = [];
  final List<Section> _history = [];

  /// Screens offered here: the phone gets Clipboard, the PC window doesn't need it.
  List<Section> get sections => Conn.I.isPcWindow
      ? const [Section.home, Section.apps, Section.files, Section.system]
      : const [Section.home, Section.apps, Section.files, Section.clipboard, Section.system];

  void go(Section s) {
    if (s == section) return;
    _history.add(section);
    if (_history.length > 30) _history.removeAt(0);
    section = s;
    notifyListeners();
  }

  void addBack(bool Function() h) => _back.add(h);
  void removeBack(bool Function() h) => _back.remove(h);

  /// Back (phone back gesture, mouse back button, Esc): innermost first.
  bool back() {
    if (keysOpen) {
      keysOpen = false;
      notifyListeners();
      return true;
    }
    // Anything open on top (the file viewer, a sheet, a dialog) closes first.
    final nav = navKey.currentState;
    if (nav != null && nav.canPop()) {
      nav.maybePop();
      return true;
    }
    for (final h in _back.reversed.toList()) {
      if (h()) return true;
    }
    if (logOpen) {
      logOpen = false;
      notifyListeners();
      return true;
    }
    if (_history.isNotEmpty) {
      section = _history.removeLast();
      notifyListeners();
      return true;
    }
    return false;
  }

  void toggle(String what) {
    switch (what) {
      case 'keys':
        keysOpen = !keysOpen;
      case 'log':
        logOpen = !logOpen;
      case 'rail':
        railHidden = !railHidden;
      case 'panels':
        panelsHidden = !panelsHidden;
    }
    notifyListeners();
  }

  Future<void> setFullScreen(bool on) async {
    fullScreen = on;
    if (Platform.isWindows) await windowManager.setFullScreen(on);
    notifyListeners();
  }
}

Widget pageFor(Section s) => switch (s) {
      Section.home => const HomePage(),
      Section.apps => const AppsPage(),
      Section.files => const FilesPage(),
      Section.clipboard => const ClipboardPage(),
      Section.system => const SystemPage(),
      Section.settings => const SettingsPage(),
      Section.look => const LookPage(),
    };

bool _typing() {
  final f = FocusManager.instance.primaryFocus;
  return f?.context?.widget is EditableText || f?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// The app frame: phone (screens + candy dock) or PC window (title bar, rail, status bar).
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
    Look.I.addListener(_lookChanged);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    Look.I.removeListener(_lookChanged);
    super.dispose();
  }

  /// A new look redraws everything (keeping every screen's state), since widgets read the look directly.
  void _lookChanged() {
    if (!mounted) return;
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    (context as Element).visitChildren(mark);
  }

  bool _key(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final k = e.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    if (k == LogicalKeyboardKey.escape) {
      if (Nav.I.fullScreen) {
        Nav.I.setFullScreen(false);
        return true;
      }
      if (Nav.I.panelsHidden) {
        Nav.I.toggle('panels');
        return true;
      }
      return Nav.I.back();
    }
    if (k == LogicalKeyboardKey.f11) {
      Nav.I.setFullScreen(!Nav.I.fullScreen);
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.keyF) {
      Nav.I.go(Section.files);
      Nav.I.searchFocus.requestFocus();
      return true;
    }
    if (_typing() || ctrl || HardwareKeyboard.instance.isAltPressed) return false;
    if (Nav.I.keysOpen && k != LogicalKeyboardKey.keyK) return false;
    final secs = Nav.I.sections;
    final digit = k.keyLabel.length == 1 ? int.tryParse(k.keyLabel) : null;
    if (digit != null && digit >= 1 && digit <= secs.length) {
      Nav.I.go(secs[digit - 1]);
      return true;
    }
    switch (k.keyLabel.toUpperCase()) {
      case 'K':
        Nav.I.toggle('keys');
      case 'L':
        Nav.I.toggle('log');
      case 'M':
        Nav.I.toggle('rail');
      case 'H':
        Nav.I.toggle('panels');
      case 'S':
        Nav.I.go(Section.settings);
      case 'F':
        Nav.I.setFullScreen(!Nav.I.fullScreen);
      case '/':
        Nav.I.go(Section.files);
        Nav.I.searchFocus.requestFocus();
      default:
        return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([Nav.I, Look.I]),
      builder: (context, _) {
        final wide = MediaQuery.sizeOf(context).width > 720;
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && !Nav.I.back()) SystemNavigator.pop();
          },
          child: Scaffold(
              backgroundColor: t.ground,
              body: Stack(children: [
                Positioned.fill(child: wide ? MaximisedInset(child: _DesktopFrame()) : _PhoneFrame()),
                if (Nav.I.keysOpen) const KeysPopup(),
                ToastLayer(bottom: wide ? 52 : 84 + MediaQuery.paddingOf(context).bottom),
              ]),
            ),
        );
      },
    );
  }
}

// ---------- Phone ----------

class _PhoneFrame extends StatelessWidget {
  // Not const: it redraws whenever the screen changes.
  // ignore: prefer_const_constructors_in_immutables
  _PhoneFrame();
  @override
  Widget build(BuildContext context) {
    final s = Nav.I.section;
    return Column(children: [
      Expanded(
        child: Stack(children: [
          Positioned.fill(
            child: SafeArea(
              bottom: false,
              child: AnimatedSwitcher(
                duration: Duration(milliseconds: t.motion ? 220 : 0),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(a), child: child),
                ),
                child: KeyedSubtree(key: ValueKey(s), child: pageFor(s)),
              ),
            ),
          ),
          if (Nav.I.logOpen) const Positioned(left: 0, right: 0, bottom: 0, height: 360, child: LogDrawer()),
          const Positioned(left: 0, right: 0, bottom: 8, child: _TransferBubble()),
        ]),
      ),
      _BottomBar(),
    ]);
  }
}

/// The bar along the bottom of the phone, edge to edge. The current screen's icon sits in a bubble of its colour.
class _BottomBar extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  _BottomBar();
  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.only(top: 6, bottom: 6 + inset),
      decoration: BoxDecoration(color: t.panel, border: Border(top: BorderSide(color: t.line))),
      child: Row(children: [
        for (final s in Nav.I.sections)
          Expanded(
            child: Bouncy(
              onTap: () => Nav.I.go(s),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                AnimatedContainer(
                  duration: Duration(milliseconds: t.motion ? 220 : 0),
                  curve: Curves.easeOutBack,
                  width: s == Nav.I.section ? 58 : 40,
                  height: 32,
                  decoration: BoxDecoration(
                    color: s == Nav.I.section ? Color.lerp(t.panel, s.colour, 0.24) : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(s.icon, size: 22, color: s == Nav.I.section ? s.colour : t.faint),
                ),
                const SizedBox(height: 3),
                Text(s.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.tiny.copyWith(fontSize: 11.5, color: s == Nav.I.section ? t.text : t.faint, fontWeight: s == Nav.I.section ? FontWeight.w800 : FontWeight.w600)),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// While files are copying, a little progress bubble floats just above the bottom bar.
class _TransferBubble extends StatelessWidget {
  const _TransferBubble();
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Transfers.I,
        builder: (context, _) {
          final cur = Transfers.I.items.where((x) => x.state == TransferState.running).firstOrNull;
          if (cur == null) return const SizedBox.shrink();
          final o = Transfers.I.overall;
          return Bouncy(
            onTap: () => showTransfers(context),
            child: Container(
              margin: const EdgeInsets.fromLTRB(22, 0, 22, 2),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              decoration: BoxDecoration(
                color: t.panel,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: t.line2),
                boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 16, offset: Offset(0, 6))],
              ),
              child: Row(children: [
                Icon(cur.kind == TransferKind.toPhone ? Icons.south_rounded : Icons.north_rounded, color: Section.files.colour, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(o.count > 1 ? '${cur.name} · ${o.index} of ${o.count}' : cur.name, style: t.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 5),
                    Bar(fraction: cur.fraction, height: 7),
                    const SizedBox(height: 3),
                    Text(
                        '${cur.fraction == null ? '…' : '${(cur.fraction! * 100).floor()}%'} · ${fmt.clock(cur.elapsed)} elapsed · ${cur.stalled ? 'no progress for a while' : cur.left == null ? 'working out time left…' : fmt.left(cur.left!)}',
                        style: t.tiny.copyWith(color: cur.stalled ? t.warn : t.faint)),
                  ]),
                ),
              ]),
            ),
          );
        },
      );
}

// ---------- PC window ----------

class _DesktopFrame extends StatelessWidget {
  // Not const: it redraws whenever the screen changes.
  // ignore: prefer_const_constructors_in_immutables
  _DesktopFrame();
  @override
  Widget build(BuildContext context) {
    final s = Nav.I.section;
    final showChrome = !Nav.I.panelsHidden;
    return Column(children: [
      if (!Nav.I.fullScreen && Platform.isWindows) // ignore: prefer_const_constructors
      TitleBar(),
      Expanded(
        child: Row(children: [
          if (showChrome && !Nav.I.railHidden) _Rail(),
          Expanded(
            child: Stack(children: [
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: Duration(milliseconds: t.motion ? 180 : 0),
                  child: KeyedSubtree(key: ValueKey(s), child: pageFor(s)),
                ),
              ),
              if (Nav.I.logOpen) const Positioned(left: 0, right: 0, bottom: 0, height: 260, child: LogDrawer()),
            ]),
          ),
        ]),
      ),
      if (showChrome) const StatusBar(),
    ]);
  }
}

class TitleBar extends StatefulWidget {
  const TitleBar({super.key});
  @override
  State<TitleBar> createState() => _TitleBarState();
}

class _TitleBarState extends State<TitleBar> with WindowListener {
  bool maxed = false;
  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager.isMaximized().then((v) => mounted ? setState(() => maxed = v) : null).catchError((Object _) => null); // no window in tests
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => maxed = true);
  @override
  void onWindowUnmaximize() => setState(() => maxed = false);

  Widget _b(IconData i, VoidCallback onTap, {bool close = false}) => _CaptionButton(icon: i, onTap: onTap, close: close);

  @override
  Widget build(BuildContext context) => Container(
        height: 36,
        decoration: BoxDecoration(color: t.ground, border: Border(bottom: BorderSide(color: t.line))),
        child: Row(children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onDoubleTap: () async => (await windowManager.isMaximized()) ? windowManager.unmaximize() : windowManager.maximize(),
              child: DragToMoveArea(
                child: Row(children: [
                  const SizedBox(width: 12),
                  Image.asset('assets/logo.png', width: 18, height: 18),
                  const SizedBox(width: 8),
                  Text('Tether', style: t.label.copyWith(fontFamily: t.headingFont, fontSize: t.textSize - 1)),
                  Text('  ·  ${Nav.I.section.label}', style: t.small.copyWith(color: t.faint)),
                  const Spacer(),
                  const _TitlePills(),
                  const SizedBox(width: 8),
                ]),
              ),
            ),
          ),
          _b(Icons.remove_rounded, () => windowManager.minimize()),
          _b(maxed ? Icons.filter_none_rounded : Icons.crop_square_rounded, () => maxed ? windowManager.unmaximize() : windowManager.maximize()),
          _b(Icons.close_rounded, () => windowManager.close(), close: true),
        ]),
      );
}

class _CaptionButton extends StatefulWidget {
  const _CaptionButton({required this.icon, required this.onTap, this.close = false});
  final IconData icon;
  final VoidCallback onTap;
  final bool close;
  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool hover = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => hover = true),
        onExit: (_) => setState(() => hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 46,
            height: 35,
            color: hover ? (widget.close ? const Color(0xFFE81123) : t.raised2) : Colors.transparent,
            child: Icon(widget.icon, size: 16, color: hover && widget.close ? Colors.white : t.sec),
          ),
        ),
      );
}

/// Work that's going on, visible on every screen.
class _TitlePills extends StatelessWidget {
  const _TitlePills();
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Conn.I, Transfers.I, Updates.I]),
        builder: (_, _) {
          final info = Conn.I.info;
          return Row(mainAxisSize: MainAxisSize.min, children: [
            if (Updates.I.self case final u? when u.available || u.busy) ...[
              Bouncy(
                  onTap: u.busy ? null : () => updatePcApp(context, u),
                  tooltip: u.busy ? u.step : 'Download and install Tether ${u.latest}',
                  child: Pill(u.busy ? '${u.step}${u.fraction != null ? ' · ${(u.fraction! * 100).floor()}%' : ''}' : 'Update: ${u.latest}',
                      colour: t.acc, icon: Icons.system_update_alt_rounded, pulse: u.busy)),
              const SizedBox(width: 6),
            ],
            if (Conn.I.status != PcStatus.online)
              Pill('Helper not running', colour: t.warn)
            else if (info != null && info.keepingAwake)
              Pill('Keeping awake: ${info.keepAwakeReason}', colour: Section.home.colour, pulse: true)
            else
              Pill('Ready', colour: t.ok),
            if (info != null && info.devices.any((d) => d.active)) ...[
              const SizedBox(width: 6),
              Pill('${info.devices.where((d) => d.active).length} phone connected', colour: Section.apps.colour, icon: Icons.phone_android_rounded),
            ],
          ]);
        },
      );
}

/// The side bar: each screen's icon with its name beside it; the current one sits in a bubble of its colour.
class _Rail extends StatelessWidget {
  // ignore: prefer_const_constructors_in_immutables
  _Rail();

  Widget _row({required IconData icon, required String label, required Color colour, required bool on, required VoidCallback onTap, String? key}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Bouncy(
          onTap: onTap,
          scale: 0.97,
          child: Hover(
            builder: (hover) => AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: on ? Color.lerp(t.rail, colour, 0.2) : hover ? t.raised : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(children: [
                Icon(icon, size: 21, color: on ? colour : (hover ? t.sec : t.faint)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.label.copyWith(color: on ? t.text : (hover ? t.text : t.sec), fontWeight: on ? FontWeight.w800 : FontWeight.w600)),
                ),
                if (key != null) KeyCap(key),
              ]),
            ),
          ),
        ),
      );

  Widget _section(Section s, [String? key]) =>
      _row(icon: s.icon, label: s.label, colour: s.colour, on: Nav.I.section == s, onTap: () => Nav.I.go(s), key: key);

  @override
  Widget build(BuildContext context) {
    final secs = Nav.I.sections;
    return Container(
      width: 200,
      decoration: BoxDecoration(color: t.rail, border: Border(right: BorderSide(color: t.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 16),
        for (var i = 0; i < secs.length; i++) _section(secs[i], '${i + 1}'),
        const Spacer(),
        _section(Section.look),
        _section(Section.settings, 'S'),
        _row(icon: Icons.keyboard_rounded, label: 'Keys', colour: t.text, on: Nav.I.keysOpen, onTap: () => Nav.I.toggle('keys'), key: 'K'),
        _row(icon: Icons.receipt_long_rounded, label: 'Log', colour: t.text, on: Nav.I.logOpen, onTap: () => Nav.I.toggle('log'), key: 'L'),
        const SizedBox(height: 14),
      ]),
    );
  }
}

class StatusBar extends StatelessWidget {
  const StatusBar({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Conn.I, Transfers.I]),
        builder: (context, _) {
          final cur = Transfers.I.items.where((x) => x.state == TransferState.running).firstOrNull;
          final info = Conn.I.info;
          Widget left;
          if (cur != null) {
            left = Row(children: [
              Text(cur.kind == TransferKind.toPhone ? 'Copying' : 'Sending', style: t.label),
              const SizedBox(width: 8),
              Flexible(child: Text(cur.name, style: t.small, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 12),
              SizedBox(width: 180, child: Bar(fraction: cur.fraction, height: 8)),
              const SizedBox(width: 8),
              Text(cur.fraction == null ? '…' : '${(cur.fraction! * 100).floor()}%', style: t.nums),
              const SizedBox(width: 10),
              Text('${fmt.clock(cur.elapsed)} elapsed · ${cur.left == null ? 'working out time left…' : fmt.left(cur.left!)}',
                  style: t.small.copyWith(color: cur.stalled ? t.warn : t.sec)),
            ]);
          } else if (Conn.I.status == PcStatus.online && info != null) {
            left = Row(children: [
              Text('Ready', style: t.label),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  'The helper is running · ${fmt.plural(info.devices.length, 'phone')} paired · ${info.keepingAwake ? 'keeping the PC awake (${info.keepAwakeReason})' : 'the PC can sleep normally'}',
                  style: t.small,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ]);
          } else {
            left = Row(children: [
              Text('Not connected', style: t.label.copyWith(color: t.warn)),
              const SizedBox(width: 10),
              Flexible(child: Text(Conn.I.lastError, style: t.small, overflow: TextOverflow.ellipsis)),
            ]);
          }
          return Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: t.panel, border: Border(top: BorderSide(color: t.line))),
            child: Row(children: [
              Expanded(child: left),
              if (cur != null) ...[Btn('Stop', small: true, onTap: Transfers.I.stopAll), const SizedBox(width: 6)],
              Btn('Log', small: true, kind: BtnKind.ghost, icon: Icons.receipt_long_rounded, onTap: () => Nav.I.toggle('log')),
            ]),
          );
        },
      );
}

// ---------- Log drawer ----------

class LogDrawer extends StatefulWidget {
  const LogDrawer({super.key});
  @override
  State<LogDrawer> createState() => _LogDrawerState();
}

class _LogDrawerState extends State<LogDrawer> {
  Timer? _timer;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _pull();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _pull());
  }

  Future<void> _pull() async {
    final api = Conn.I.api;
    if (api == null || !Conn.I.online) return;
    try {
      for (final l in await api.log(AppLog.I.pcSince)) {
        AppLog.I.addPc((l['id'] as num).toInt(), l['time'] as String? ?? '', l['level'] as String? ?? 'info', l['text'] as String? ?? '');
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: t.panel,
          border: Border(top: BorderSide(color: t.line2)),
          borderRadius: BorderRadius.vertical(top: Radius.circular(t.rPanel)),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 30, offset: Offset(0, -6))],
        ),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
            child: Row(children: [
              Text('Log', style: t.heading),
              const SizedBox(width: 8),
              Text('PC lines are marked PC', style: t.small),
              const Spacer(),
              Btn('Copy', small: true, icon: Icons.copy_rounded, onTap: () {
                Clipboard.setData(ClipboardData(text: AppLog.I.asText()));
                Toasts.I.show('Log copied.', ToastKind.ok);
              }),
              const SizedBox(width: 6),
              Btn('Clear', small: true, kind: BtnKind.ghost, onTap: AppLog.I.clear),
              IconBtn(Icons.close_rounded, onTap: () => Nav.I.toggle('log'), tooltip: 'Close (L or Esc)', filled: false),
            ]),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: AppLog.I,
              builder: (_, _) {
                final lines = AppLog.I.lines;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
                });
                return ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: lines.length,
                  itemBuilder: (_, i) {
                    final l = lines[i];
                    final c = l.level == 'error' ? t.danger : l.level == 'warn' ? t.warn : t.sec;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1.5),
                      child: SelectableText.rich(TextSpan(style: t.mono, children: [
                        TextSpan(text: '${l.time.toIso8601String().substring(11, 19)}  ', style: TextStyle(color: t.faint)),
                        TextSpan(text: l.fromPc ? 'PC   ' : 'app  ', style: TextStyle(color: l.fromPc ? Section.home.colour : Section.apps.colour)),
                        TextSpan(text: l.text, style: TextStyle(color: c)),
                      ])),
                    );
                  },
                );
              },
            ),
          ),
        ]),
      );
}

// ---------- Keyboard shortcuts popup ----------

class KeysPopup extends StatelessWidget {
  const KeysPopup({super.key});

  static const groups = <(String, List<(String, String)>)>[
    ('Anywhere', [
      ('K', 'Show or hide these keys'),
      ('1 – 5', 'Go to a screen (in rail order)'),
      ('/ · Ctrl+F', 'Search files'),
      ('S', 'Settings'),
      ('L', 'Open or close the log'),
      ('M', 'Show or hide the side rail'),
      ('H', 'Hide the rail and status bar'),
      ('F · F11', 'Full screen'),
      ('Esc', 'Close or go back, innermost first'),
      ('Mouse back', 'Go back'),
    ]),
    ('Files', [
      ('Enter', 'Open the chosen folder or file'),
      ('Backspace', 'Up one folder'),
      ('Ctrl+Z', 'Undo the last move or rename'),
      ('+ −', 'Bigger or smaller thumbnails'),
    ]),
    ('Dialogs', [
      ('Enter', 'Confirm'),
      ('Esc', 'Cancel'),
    ]),
  ];

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final cols = (size.width - 80) ~/ 340;
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => Nav.I.toggle('keys'),
        child: Container(
          color: Colors.black54,
          alignment: Alignment.center,
          child: GestureDetector(
            onTap: () {},
            child: Container(
              constraints: BoxConstraints(maxWidth: size.width - 40, maxHeight: size.height - 60),
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: t.panel,
                borderRadius: BorderRadius.circular(t.rPanel),
                border: Border.all(color: t.line2),
                boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 40, offset: Offset(0, 18))],
              ),
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text('Keyboard shortcuts', style: t.heading),
                    Text('K or Esc closes', style: t.small),
                  ]),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 28,
                    runSpacing: 16,
                    children: [
                      for (final (g, keys) in groups)
                        SizedBox(
                          width: cols >= 2 ? 320 : size.width - 90,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(g, style: t.label.copyWith(color: Section.look.colour)),
                            const SizedBox(height: 8),
                            for (final (k, what) in keys)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 3.5),
                                child: Row(children: [
                                  SizedBox(width: 118, child: Wrap(spacing: 4, children: [for (final part in k.split(' · ')) KeyCap(part)])),
                                  Expanded(child: Text(what, style: t.small.copyWith(color: t.text))),
                                ]),
                              ),
                          ]),
                        ),
                    ],
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown on screens that need the PC while it can't be reached.
class OfflineNote extends StatelessWidget {
  const OfflineNote({super.key, required this.section});
  final Section section;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Conn.I,
        builder: (context, _) {
          final c = Conn.I;
          if (c.status == PcStatus.unpaired) {
            return Empty(Icons.link_off_rounded, 'This phone isn\'t paired with the PC any more. Pair it again in Settings.',
                colour: section.colour, action: Btn('Open Settings', kind: BtnKind.primary, onTap: () => Nav.I.go(Section.settings)));
          }
          if (c.isPcWindow) {
            return Empty(Icons.power_off_rounded, 'Tether\'s helper isn\'t running on this PC. Start Tether.exe again.', colour: section.colour);
          }
          return Empty(Icons.bedtime_rounded, 'The PC is asleep or off. Wake it from Home, then come back.',
              colour: section.colour, action: Btn('Go to Home', kind: BtnKind.primary, icon: Icons.wb_sunny_rounded, onTap: () => Nav.I.go(Section.home)));
        },
      );
}

final class _Rect extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;
}

final class _MonitorInfo extends Struct {
  @Uint32()
  external int cbSize;
  external _Rect rcMonitor;
  external _Rect rcWork;
  @Uint32()
  external int dwFlags;
}

/// How much of the window's drawing area actually sits off the screen on each side, in logical
/// pixels, measured from Windows: the Flutter view's rectangle against the monitor's work area.
/// window_manager normally pulls a maximised window back onto the screen itself, so this is
/// usually zero; padding by a guessed amount instead leaves a gap and moves the window buttons
/// away from the corner.
EdgeInsets measureOffScreen(double dpr) {
  try {
    final u = DynamicLibrary.open('user32.dll');
    final findWindow = u.lookupFunction<IntPtr Function(Pointer<Utf16>, Pointer<Utf16>), int Function(Pointer<Utf16>, Pointer<Utf16>)>('FindWindowW');
    final getWindow = u.lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>('GetWindow');
    final getRect = u.lookupFunction<Int32 Function(IntPtr, Pointer<_Rect>), int Function(int, Pointer<_Rect>)>('GetWindowRect');
    final fromWindow = u.lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>('MonitorFromWindow');
    final monitorInfo = u.lookupFunction<Int32 Function(IntPtr, Pointer<_MonitorInfo>), int Function(int, Pointer<_MonitorInfo>)>('GetMonitorInfoW');
    final cls = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16(), title = 'Tether'.toNativeUtf16();
    final rect = calloc<_Rect>();
    final info = calloc<_MonitorInfo>()..ref.cbSize = sizeOf<_MonitorInfo>();
    try {
      final top = findWindow(cls, title);
      if (top == 0) return EdgeInsets.zero;
      final view = getWindow(top, 5 /* GW_CHILD: the Flutter view */);
      if (getRect(view != 0 ? view : top, rect) == 0) return EdgeInsets.zero;
      if (monitorInfo(fromWindow(top, 2 /* nearest */), info) == 0) return EdgeInsets.zero;
      final r = rect.ref, w = info.ref.rcWork;
      double side(int px) => px > 0 ? px / dpr : 0;
      return EdgeInsets.fromLTRB(side(w.left - r.left), side(w.top - r.top), side(r.right - w.right), side(r.bottom - w.bottom));
    } finally {
      calloc.free(cls);
      calloc.free(title);
      calloc.free(rect);
      calloc.free(info);
    }
  } catch (_) {
    return EdgeInsets.zero;
  }
}

/// Called at startup before the window is shown. Checks the window's drawing area against the
/// work area (the screen minus the taskbar) of the monitor it is on, in real pixels:
/// - fits: nothing to do;
/// - fits but partly off the screen: moved fully onto it;
/// - bigger than the screen: resized to 85% of it (its size when restored) and returns true, so
///   the caller opens it maximised.
bool windowTooBigForScreen() {
  try {
    final u = DynamicLibrary.open('user32.dll');
    final findWindow = u.lookupFunction<IntPtr Function(Pointer<Utf16>, Pointer<Utf16>), int Function(Pointer<Utf16>, Pointer<Utf16>)>('FindWindowW');
    final getWindow = u.lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>('GetWindow');
    final getRect = u.lookupFunction<Int32 Function(IntPtr, Pointer<_Rect>), int Function(int, Pointer<_Rect>)>('GetWindowRect');
    final fromWindow = u.lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>('MonitorFromWindow');
    final monitorInfo = u.lookupFunction<Int32 Function(IntPtr, Pointer<_MonitorInfo>), int Function(int, Pointer<_MonitorInfo>)>('GetMonitorInfoW');
    final setPos = u.lookupFunction<Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32), int Function(int, int, int, int, int, int, int)>('SetWindowPos');
    final cls = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16(), title = 'Tether'.toNativeUtf16();
    final view = calloc<_Rect>(), outer = calloc<_Rect>();
    final info = calloc<_MonitorInfo>()..ref.cbSize = sizeOf<_MonitorInfo>();
    try {
      final top = findWindow(cls, title);
      if (top == 0) return false;
      final child = getWindow(top, 5 /* GW_CHILD */);
      if (getRect(top, outer) == 0 || getRect(child != 0 ? child : top, view) == 0) return false;
      if (monitorInfo(fromWindow(top, 2 /* nearest */), info) == 0) return false;
      final r = view.ref, w = info.ref.rcWork;
      final ww = w.right - w.left, wh = w.bottom - w.top;
      if (r.right - r.left > ww || r.bottom - r.top > wh) {
        // Give it a normal size that fits (85% of the screen, centred) for when it's restored.
        final nw = (ww * 0.85).round(), nh = (wh * 0.85).round();
        setPos(top, 0, w.left + (ww - nw) ~/ 2, w.top + (wh - nh) ~/ 2, nw, nh, 0x0004 | 0x0010 /* NOZORDER NOACTIVATE */);
        return true;
      }
      var dx = 0, dy = 0;
      if (r.left < w.left) dx = w.left - r.left;
      if (r.right > w.right) dx = w.right - r.right;
      if (r.top < w.top) dy = w.top - r.top;
      if (r.bottom > w.bottom) dy = w.bottom - r.bottom;
      if (dx != 0 || dy != 0) {
        setPos(top, 0, outer.ref.left + dx, outer.ref.top + dy, 0, 0, 0x0001 | 0x0004 | 0x0010 /* NOSIZE NOZORDER NOACTIVATE */);
      }
      return false;
    } finally {
      calloc.free(cls);
      calloc.free(title);
      calloc.free(view);
      calloc.free(outer);
      calloc.free(info);
    }
  } catch (_) {
    return false;
  }
}

/// While maximised, pads only what is really off the screen (usually nothing), so the window
/// buttons sit right in the corner and nothing is cut off.
class MaximisedInset extends StatefulWidget {
  const MaximisedInset({super.key, required this.child});
  final Widget child;
  @override
  State<MaximisedInset> createState() => _MaximisedInsetState();
}

class _MaximisedInsetState extends State<MaximisedInset> with WindowListener {
  EdgeInsets inset = EdgeInsets.zero;

  @override
  void initState() {
    super.initState();
    if (!Platform.isWindows) return;
    windowManager.addListener(this);
    _measure();
  }

  @override
  void dispose() {
    if (Platform.isWindows) windowManager.removeListener(this);
    super.dispose();
  }

  /// Measure once the window has settled into its new size.
  void _measure() => Future<void>.delayed(const Duration(milliseconds: 150), () async {
        if (!mounted) return;
        bool maxed = false;
        try {
          maxed = await windowManager.isMaximized();
        } catch (_) {}
        if (!mounted) return;
        final next = maxed && !Nav.I.fullScreen ? measureOffScreen(MediaQuery.devicePixelRatioOf(context)) : EdgeInsets.zero;
        if (next != inset) setState(() => inset = next);
      });

  @override
  void onWindowMaximize() => _measure();
  @override
  void onWindowUnmaximize() => _measure();
  @override
  void onWindowRestore() => _measure();
  @override
  void onWindowResized() => _measure();

  @override
  Widget build(BuildContext context) => ColoredBox(color: t.ground, child: Padding(padding: inset, child: widget.child));
}
