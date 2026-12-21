import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/conn.dart';
import '../core/fmt.dart' as fmt;
import '../core/models.dart';
import '../core/updates.dart';
import 'page.dart';
import 'shell.dart';
import 'theme.dart';
import 'update_card.dart';
import 'widgets.dart';

/// Keeps the app list fresh while a screen that shows it is open.
class AppsFeed extends ChangeNotifier {
  AppsFeed._();
  static final AppsFeed I = AppsFeed._();
  List<AppInfo>? apps;
  String error = '';
  Timer? _timer;
  int _users = 0;

  void attach() {
    _users++;
    if (_users == 1) {
      refresh();
      _timer = Timer.periodic(const Duration(milliseconds: 1500), (_) => refresh());
    }
  }

  void detach() {
    _users--;
    if (_users <= 0) {
      _users = 0;
      _timer?.cancel();
    }
  }

  Future<void> refresh() async {
    final api = Conn.I.api;
    if (api == null || !Conn.I.online) return;
    try {
      apps = await api.apps();
      error = '';
    } on ApiError catch (e) {
      error = e.message;
    }
    notifyListeners();
  }
}

mixin _Feed<T extends StatefulWidget> on State<T> {
  @override
  void initState() {
    super.initState();
    AppsFeed.I.attach();
  }

  @override
  void dispose() {
    AppsFeed.I.detach();
    super.dispose();
  }
}

Future<void> openApp(AppInfo a) async {
  try {
    final r = await Conn.I.api!.openApp(a.id);
    if (!r.ok) Toasts.I.result(false, r.message);
    unawaited(AppsFeed.I.refresh());
  } on ApiError catch (e) {
    Toasts.I.result(false, e.message);
  }
}

Future<void> closeApp(AppInfo a, {bool force = false}) async {
  try {
    final r = await Conn.I.api!.closeApp(a.id, force: force);
    if (!r.ok) Toasts.I.result(false, r.message);
    unawaited(AppsFeed.I.refresh());
  } on ApiError catch (e) {
    Toasts.I.result(false, e.message);
  }
}

Color appColour(AppInfo a, List<AppInfo> all) => candyColours[all.indexWhere((x) => x.id == a.id).clamp(0, 99) % candyColours.length];

class AppsPage extends StatefulWidget {
  const AppsPage({super.key});
  @override
  State<AppsPage> createState() => _AppsPageState();
}

class _AppsPageState extends State<AppsPage> with _Feed {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([AppsFeed.I, Conn.I, Updates.I]),
        builder: (context, _) {
          if (!Conn.I.online) {
            return PageFrame(section: Section.apps, subtitle: 'Open and close programs on your PC', children: [
              SizedBox(height: 420, child: OfflineNote(section: Section.apps)),
            ]);
          }
          final apps = AppsFeed.I.apps;
          final open = apps?.where((a) => a.isOpen || a.busy).length ?? 0;
          return PageFrame(
            section: Section.apps,
            subtitle: apps == null ? 'Loading…' : '${fmt.plural(apps.length, 'app')} · $open open',
            onRefresh: AppsFeed.I.refresh,
            trailing: [Btn('Add', icon: Icons.add_rounded, kind: BtnKind.tinted, colour: Section.apps.colour, onTap: () => showAddApp(context))],
            children: [
              if (apps == null)
                const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
              else if (apps.isEmpty)
                Empty(Icons.apps_rounded, 'No apps yet. Add the programs you want to open from here, like Shiori, Ginkgo or Claude.',
                    colour: Section.apps.colour, action: Btn('Add an app', kind: BtnKind.primary, icon: Icons.add_rounded, onTap: () => showAddApp(context)))
              else
                ...() {
                  // Open (and opening or closing) apps first, then the rest.
                  final open = apps.where((a) => a.isOpen || a.busy).toList();
                  final closed = apps.where((a) => !(a.isOpen || a.busy)).toList();
                  Widget grid(List<AppInfo> list) => LayoutBuilder(builder: (_, c) {
                        final cols = ((c.maxWidth + 12) / 312).floor().clamp(1, 5);
                        final w = (c.maxWidth - 12 * (cols - 1)) / cols;
                        return Wrap(spacing: 12, runSpacing: 12, children: [
                          for (final a in list) SizedBox(width: w, child: AppTile(app: a, colour: appColour(a, apps))),
                        ]);
                      });
                  return [
                    if (open.isNotEmpty) ...[Heading('Open now'), grid(open), const SizedBox(height: 18)],
                    if (closed.isNotEmpty) ...[if (open.isNotEmpty) Heading('Not open'), grid(closed)],
                  ];
                }(),
            ],
          );
        },
      );
}

/// Up to six apps for the Home screen.
class QuickApps extends StatefulWidget {
  const QuickApps({super.key});
  @override
  State<QuickApps> createState() => _QuickAppsState();
}

class _QuickAppsState extends State<QuickApps> with _Feed {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppsFeed.I,
        builder: (context, _) {
          final apps = AppsFeed.I.apps;
          if (apps == null) return const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()));
          if (apps.isEmpty) {
            return Card2(child: Row2('No apps yet', sub: 'Add the programs you want to open from your phone.', icon: Icons.apps_rounded,
                trailing: Btn('Add', small: true, kind: BtnKind.primary, onTap: () => showAddApp(context))));
          }
          return LayoutBuilder(builder: (_, c) {
            final cols = ((c.maxWidth + 12) / 312).floor().clamp(1, 5);
            final w = (c.maxWidth - 12 * (cols - 1)) / cols;
            return Wrap(spacing: 12, runSpacing: 12, children: [
              // Open apps first.
              for (final a in [...apps.where((a) => a.isOpen || a.busy), ...apps.where((a) => !(a.isOpen || a.busy))].take(6))
                SizedBox(width: w, child: AppTile(app: a, colour: appColour(a, apps), compact: true)),
            ]);
          });
        },
      );
}

class AppIcon extends StatelessWidget {
  const AppIcon(this.app, this.colour, {super.key, this.size = 48});
  final AppInfo app;
  final Color colour;
  final double size;
  @override
  Widget build(BuildContext context) {
    final api = Conn.I.api;
    return Bubble(Icons.apps_rounded, colour,
        size: size,
        child: api == null
            ? null
            : Padding(
                padding: EdgeInsets.all(size * 0.18),
                child: Image.network(api.appIconUrl(app.id),
                    errorBuilder: (_, _, _) => Text(app.name.isEmpty ? '?' : app.name.characters.first.toUpperCase(),
                        style: t.heading.copyWith(color: colour, fontSize: size * 0.42))),
              ));
  }
}

class AppTile extends StatelessWidget {
  const AppTile({super.key, required this.app, required this.colour, this.compact = false});
  final AppInfo app;
  final Color colour;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l = app.launch;
    final stateColour = switch (app.state) {
      'ready' => t.ok,
      'running' => Section.apps.colour,
      'opening' => colour,
      'closing' => t.warn,
      _ => t.faint,
    };
    return Card2(
      tint: app.isOpen || app.busy ? colour : null,
      padding: const EdgeInsets.all(14),
      onTap: () => showAppSheet(context, app.id, colour),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          AppIcon(app, colour, size: compact ? 42 : 48),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(app.name, style: t.label.copyWith(fontSize: t.textSize + 1), maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 4, children: [
                Pill(app.state == 'opening' && l != null ? '${l.step} · ${l.pct}%' : app.stateLabel, colour: stateColour, pulse: app.busy),
                if (Updates.I.forApp(app.id) case final u? when u.available || u.busy)
                  Pill(u.busy ? 'Updating' : 'Update: ${u.latest}', colour: t.acc, icon: Icons.system_update_alt_rounded, pulse: u.busy),
              ]),
            ]),
          ),
          _OpenSwitch(app: app, colour: colour),
        ]),
        if (app.state == 'opening' && l != null) ...[
          const SizedBox(height: 12),
          Progress(
            fraction: l.expected == Duration.zero ? null : l.pct / 100,
            elapsed: l.elapsed,
            left: l.expected == Duration.zero || l.elapsed > l.expected ? null : l.expected - l.elapsed,
            compact: true,
            colour: colour,
            unknownNote: 'first time, so no estimate yet',
          ),
        ] else if (l != null && l.done) ...[
          const SizedBox(height: 8),
          Text(l.message, style: t.small.copyWith(color: l.failed ? t.danger : t.ok), maxLines: 3, overflow: TextOverflow.ellipsis),
        ] else if (app.closeMessage.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(app.closeMessage, style: t.small.copyWith(color: t.warn)),
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerLeft, child: Btn('Force close', small: true, kind: BtnKind.dangerGhost, onTap: () => closeApp(app, force: true))),
        ] else if (app.isOpen && !compact) ...[
          const SizedBox(height: 10),
          Text(
            '${app.cpu.toStringAsFixed(app.cpu < 10 ? 1 : 0)}% CPU · ${fmt.megabytes(app.ramMb)}'
            '${app.connections > 0 ? ' · ${fmt.plural(app.connections, 'connection')}' : ''}',
            style: t.small.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
        if (!compact)
          if (Updates.I.forApp(app.id) case final u? when u.busy || (u.finished && u.message.isNotEmpty && u.elapsed.inMinutes < 10)) ...[
            const SizedBox(height: 10),
            UpdateRow(u, colour: colour, title: u.busy ? 'Updating to ${u.latest}' : 'Update'),
          ],
        if (!app.exeFound) ...[
          const SizedBox(height: 8),
          Text('The program isn\'t at its saved place any more.', style: t.small.copyWith(color: t.warn)),
        ],
      ]),
    );
  }
}

/// The chunky open/close switch on each tile.
class _OpenSwitch extends StatelessWidget {
  const _OpenSwitch({required this.app, required this.colour});
  final AppInfo app;
  final Color colour;
  @override
  Widget build(BuildContext context) {
    final on = app.isOpen || app.state == 'opening';
    return Bouncy(
      tooltip: on ? 'Close ${app.name}' : 'Open ${app.name}',
      onTap: app.state == 'closing' ? null : () => on ? closeApp(app) : openApp(app),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        width: 58,
        height: 34,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: on ? colour : t.raised2,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: on ? colour : t.line2),
        ),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(color: on ? t.onAccent.withValues(alpha: 0.9) : t.sec, shape: BoxShape.circle),
          child: app.busy
              ? Padding(padding: const EdgeInsets.all(6), child: CircularProgressIndicator(strokeWidth: 2.2, color: on ? colour : t.panel))
              : Icon(on ? Icons.power_settings_new_rounded : Icons.play_arrow_rounded, size: 16, color: on ? colour : t.panel),
        ),
      ),
    );
  }
}

Future<void> showAppSheet(BuildContext context, String id, Color colour) => sheet(context, (_) => _AppSheet(id: id, colour: colour));

class _AppSheet extends StatefulWidget {
  const _AppSheet({required this.id, required this.colour});
  final String id;
  final Color colour;
  @override
  State<_AppSheet> createState() => _AppSheetState();
}

class _AppSheetState extends State<_AppSheet> with _Feed {
  Future<void> _save(AppInfo a, Map<String, Object?> change) async {
    final body = {
      'id': a.id,
      'name': a.name,
      'path': a.path,
      'args': a.args,
      'exe': a.exe,
      'readiness': a.readiness,
      'port': a.port,
      'keepAwake': a.keepAwake,
      'autoCloseMinutes': a.autoCloseMinutes,
      ...change,
    };
    try {
      final r = await Conn.I.api!.saveApp(body);
      if (!r.ok) Toasts.I.result(false, r.message);
      await AppsFeed.I.refresh();
    } on ApiError catch (e) {
      Toasts.I.result(false, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([AppsFeed.I, Updates.I]),
        builder: (context, _) {
          final a = AppsFeed.I.apps?.where((x) => x.id == widget.id).firstOrNull;
          if (a == null) return const SizedBox(height: 200, child: Center(child: Text('That app was removed.')));
          final c = widget.colour;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                AppIcon(a, c, size: 56),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(a.name, style: t.heading.copyWith(fontSize: t.textSize + 7)),
                    const SizedBox(height: 4),
                    Text(a.path, style: t.mono, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              AppTile(app: a, colour: c),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: a.isOpen || a.state == 'opening'
                      ? Btn('Close ${a.name}', icon: Icons.power_settings_new_rounded, expand: true, onTap: () => closeApp(a))
                      : Btn('Open ${a.name}', icon: Icons.play_arrow_rounded, kind: BtnKind.primary, expand: true, onTap: () => openApp(a)),
                ),
                if (a.isOpen) ...[
                  const SizedBox(width: 8),
                  Btn('Force', kind: BtnKind.dangerGhost, tooltip: 'Force it to close (it can\'t save first)', onTap: () async {
                    final ok = await confirm(context,
                        title: 'Force ${a.name} to close?', text: 'It closes straight away without asking to save anything.', action: 'Force close', danger: true);
                    if (ok) await closeApp(a, force: true);
                  }),
                ],
              ]),
              const SizedBox(height: 18),
              AppUpdateSection(id: a.id, colour: c),
              const SizedBox(height: 18),
              Text('Keep the PC awake', style: t.label),
              const SizedBox(height: 6),
              Seg<String>(
                value: a.keepAwake,
                colour: c,
                options: const [('running', 'While it\'s open'), ('connected', 'While in use'), ('never', 'Never')],
                onChanged: (v) => _save(a, {'keepAwake': v}),
              ),
              const SizedBox(height: 4),
              Text(
                switch (a.keepAwake) {
                  'running' => 'The PC won\'t sleep while ${a.name} is open. Good for Claude.',
                  'connected' => 'The PC stays awake while your phone (or anything on the network) is connected to ${a.name}.',
                  _ => '${a.name} doesn\'t stop the PC from sleeping.',
                },
                style: t.small,
              ),
              const SizedBox(height: 16),
              Text('Close it when nothing is connected for', style: t.label),
              const SizedBox(height: 6),
              Seg<int>(
                  value: a.autoCloseMinutes,
                  colour: c,
                  options: const [(0, 'Never'), (15, '15 min'), (30, '30 min'), (60, '1 hour'), (120, '2 hours')],
                  onChanged: (v) => _save(a, {'autoCloseMinutes': v}),
                ),
              const SizedBox(height: 4),
              Text('Only when Tether opened it, so it never closes something you opened at the PC.', style: t.small),
              const SizedBox(height: 16),
              Text('It\'s ready when', style: t.label),
              const SizedBox(height: 6),
              Seg<String>(
                value: a.readiness,
                colour: c,
                options: const [('window', 'Its window appears'), ('port', 'Its server answers'), ('process', 'It starts')],
                onChanged: (v) => _save(a, {'readiness': v}),
              ),
              if (a.readiness == 'port') ...[
                const SizedBox(height: 8),
                Row(children: [
                  Text('Port', style: t.small),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 120,
                    child: Field(
                      controller: TextEditingController(text: a.port == 0 ? '' : '${a.port}'),
                      keyboardType: TextInputType.number,
                      hint: 'e.g. 47612',
                      onSubmitted: (v) => _save(a, {'port': int.tryParse(v) ?? 0}),
                    ),
                  ),
                ]),
              ],
              const SizedBox(height: 18),
              Row(children: [
                Btn('Rename', icon: Icons.edit_rounded, small: true, onTap: () async {
                  final n = await askText(context, title: 'Rename ${a.name}', initial: a.name, action: 'Rename');
                  if (n != null && n.isNotEmpty) await _save(a, {'name': n});
                }),
                const Spacer(),
                Btn('Remove from list', small: true, kind: BtnKind.dangerGhost, onTap: () async {
                  final ok = await confirm(context,
                      title: 'Remove ${a.name}?', text: 'It leaves Tether\'s list. The program itself isn\'t touched.', action: 'Remove from list', danger: true);
                  if (!ok) return;
                  final r = await Conn.I.api!.removeApp(a.id);
                  Toasts.I.result(r.ok, r.message);
                  await AppsFeed.I.refresh();
                  if (context.mounted) Navigator.pop(context);
                }),
              ]),
            ]),
          );
        },
      );
}

// ---------- Adding an app ----------

Future<void> showAddApp(BuildContext context) => sheet(context, (_) => const _AddApp(), wide: true);

class _AddApp extends StatefulWidget {
  const _AddApp();
  @override
  State<_AddApp> createState() => _AddAppState();
}

class _AddAppState extends State<_AddApp> {
  List<StartMenuItem>? items;
  String query = '', error = '';
  String? adding;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Conn.I.api!.startMenu();
      if (mounted) setState(() => items = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => error = e.message);
    }
  }

  Future<void> _add(String name, String path) async {
    setState(() => adding = path);
    try {
      final isClaude = name.toLowerCase().contains('claude');
      final r = await Conn.I.api!.saveApp({
        'id': null,
        'name': name,
        'path': path,
        'args': '',
        'exe': '',
        'readiness': 'window',
        'port': 0,
        'keepAwake': isClaude ? 'running' : 'connected',
        'autoCloseMinutes': 0,
      });
      Toasts.I.result(r.ok, r.message);
      await AppsFeed.I.refresh();
      if (r.ok && mounted) Navigator.pop(context);
    } on ApiError catch (e) {
      Toasts.I.result(false, e.message);
    } finally {
      if (mounted) setState(() => adding = null);
    }
  }

  Future<void> _pickExe() async {
    final f = await FilePicker.pickFile(dialogTitle: 'Choose a program', type: FileType.custom, allowedExtensions: ['exe', 'lnk']);
    final path = f?.path;
    if (path == null) return;
    final name = path.split(RegExp(r'[\\/]')).last.replaceAll(RegExp(r'\.(exe|lnk)$', caseSensitive: false), '');
    await _add(name, path);
  }

  @override
  Widget build(BuildContext context) {
    final shown = (items ?? []).where((i) => query.isEmpty || i.name.toLowerCase().contains(query.toLowerCase())).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Bubble(Icons.add_rounded, Section.apps.colour),
          const SizedBox(width: 12),
          Expanded(child: Text('Add an app', style: t.heading)),
          if (Conn.I.isPcWindow) Btn('Choose a program…', icon: Icons.folder_open_rounded, onTap: _pickExe),
        ]),
        const SizedBox(height: 6),
        Text(Conn.I.isPcWindow ? 'Pick from the Start menu, or choose any program file.' : 'Pick a program from the PC\'s Start menu. (Any other program can be added in the Tether window on the PC.)',
            style: t.small),
        const SizedBox(height: 12),
        Field(icon: Icons.search_rounded, hint: 'Search the Start menu', onChanged: (v) => setState(() => query = v), autofocus: PageFrame.wide(context)),
        const SizedBox(height: 10),
        Flexible(
          child: items == null
              ? Padding(
                  padding: const EdgeInsets.all(30),
                  child: error.isNotEmpty
                      ? Text(error, style: t.small.copyWith(color: t.danger))
                      : Column(mainAxisSize: MainAxisSize.min, children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 10),
                          Text('Reading the Start menu…', style: t.small),
                        ]),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 20),
                  itemCount: shown.length,
                  itemBuilder: (_, i) {
                    final it = shown[i];
                    return Row2(it.name,
                        sub: it.target.isEmpty ? 'Shortcut' : it.target,
                        icon: Icons.apps_rounded,
                        trailing: Btn('Add', small: true, kind: BtnKind.tinted, colour: Section.apps.colour, busy: adding == it.path, onTap: () => _add(it.name, it.path)));
                  },
                ),
        ),
      ]),
    );
  }
}
