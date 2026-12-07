// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/conn.dart';
import '../core/fmt.dart' as fmt;
import '../core/log.dart';
import '../core/models.dart';
import '../core/store.dart';
import '../core/transfers.dart';
import '../main.dart' show appVersion;
import 'clipboard_page.dart';
import 'page.dart';
import 'pair_sheet.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  List<StorageItem>? storage;
  int cacheSize = -1;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    if (Conn.I.isPcWindow && Conn.I.online) {
      try {
        storage = await Conn.I.api!.storage();
      } on ApiError catch (_) {}
    }
    cacheSize = await _folderSize(Transfers.I.cacheDir);
    if (mounted) setState(() {});
  }

  static Future<int> _folderSize(String path) async {
    var n = 0;
    try {
      await for (final f in Directory(path).list(recursive: true)) {
        if (f is File) n += await f.length();
      }
    } catch (_) {}
    return n;
  }

  Future<void> _patch(Map<String, Object?> p) async {
    try {
      final r = await Conn.I.api!.settings(p);
      if (!r.ok) Toasts.I.result(false, r.message);
      await Conn.I.check();
    } on ApiError catch (e) {
      Toasts.I.result(false, e.message);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Conn.I, Store.I]),
        builder: (context, _) {
          final c = Conn.I;
          final s = c.info?.settings;
          return PageFrame(
            section: Section.settings,
            subtitle: 'Choices apply straight away',
            trailing: [if (!PageFrame.wide(context)) IconBtn(Icons.close_rounded, tooltip: 'Back', onTap: Nav.I.back)],
            children: [
              if (!c.isPcWindow) ...[
                _group('Your PCs', 'The computers this phone is paired with', [
                  for (final pc in Store.I.pcs)
                    Row2(pc.name,
                        sub: '${pc.ip}:${pc.port} · wake signal to ${pc.macs.isEmpty ? 'unknown card' : pc.macs.join(', ')}',
                        icon: Icons.computer_rounded,
                        colour: pc.id == Store.I.activeId ? Section.home.colour : null,
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (pc.id != Store.I.activeId)
                            Btn('Use', small: true, onTap: () {
                              Store.I.choose(pc.id);
                              Conn.I.usePhoneLink(pc);
                            }),
                          const SizedBox(width: 6),
                          Btn('Forget', small: true, kind: BtnKind.dangerGhost, onTap: () => _forget(pc)),
                        ])),
                  const SizedBox(height: 6),
                  Align(alignment: Alignment.centerLeft, child: Btn('Pair another PC', icon: Icons.add_link_rounded, onTap: () => showPairSheet(context))),
                ]),
              ],
              if (s != null) ...[
                _group(c.isPcWindow ? 'This PC' : 'On ${c.info!.pcName}', 'How the PC behaves for Tether', [
                  if (c.isPcWindow) ...[
                    Row2('PC name', sub: 'What your phone calls this PC', trailing: Btn(s.pcName, small: true, icon: Icons.edit_rounded, onTap: () async {
                      final n = await askText(context, title: 'Name this PC', initial: s.pcName, action: 'Save');
                      if (n != null && n.isNotEmpty) await _patch({'pcName': n});
                    })),
                    Row2('Start with Windows', sub: 'Tether starts quietly in the tray when you log in', trailing: Toggle(s.startWithWindows, (v) => _patch({'startWithWindows': v}))),
                  ],
                  Row2('Sleep again when done',
                      sub: 'After a wake from the phone, the PC goes back to sleep once nothing has used it for ${s.sleepAgainMinutes} min',
                      trailing: Toggle(s.sleepAgainEnabled, (v) => _patch({'sleepAgainEnabled': v}))),
                  if (s.sleepAgainEnabled)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Seg<int>(
                          value: s.sleepAgainMinutes,
                          colour: Section.settings.colour,
                          options: const [(5, '5 min'), (10, '10 min'), (20, '20 min'), (30, '30 min'), (60, '1 hour')],
                          onChanged: (v) => _patch({'sleepAgainMinutes': v}),
                        ),
                      ),
                    ),
                ]),
                if (c.isPcWindow) _folders(s),
              ],
              _group('Appearance', 'Colours, fonts and shapes', [
                Row2('Look', sub: '${backgrounds.where((b) => b.id == Look.I.bgId).firstOrNull?.name ?? 'Custom'} · ${Look.I.font}',
                    icon: Icons.palette_rounded, trailing: const Icon(Icons.chevron_right_rounded), onTap: () => Nav.I.go(Section.look)),
              ]),
              _storage(),
              _reset(),
              _group('About', 'Tether $appVersion', [
                Row2('Log', sub: 'Everything the app and the PC helper did (L)', icon: Icons.receipt_long_rounded, trailing: const Icon(Icons.chevron_right_rounded), onTap: () => Nav.I.toggle('log')),
                if (c.info != null) Row2('PC helper', sub: 'Version ${c.info!.version} · data in ${c.info!.data}', icon: Icons.dns_rounded),
                if (c.isPcWindow)
                  Row2('Quit Tether', sub: 'Stops the helper: your phone can\'t reach this PC until Tether starts again', icon: Icons.logout_rounded, trailing: Btn('Quit', small: true, kind: BtnKind.dangerGhost, onTap: () async {
                    final ok = await confirm(context, title: 'Quit Tether?', text: 'Your phone won\'t be able to open apps or wake-and-use this PC until you start Tether again.', action: 'Quit Tether', danger: true);
                    if (!ok) return;
                    await Conn.I.api!.quitHelper();
                    exit(0);
                  })),
              ]),
            ],
          );
        },
      );

  Future<void> _forget(PcLink pc) async {
    final ok = await confirm(context,
        title: 'Forget ${pc.name}?', text: 'This phone won\'t be able to reach it until you pair again. The PC forgets this phone too, if it\'s reachable.', action: 'Forget PC', danger: true);
    if (!ok) return;
    if (pc.id == Store.I.activeId && Conn.I.online) {
      try {
        await Conn.I.api!.forgetMe();
      } catch (_) {}
    }
    Store.I.remove(pc.id);
    Conn.I.usePhoneLink(Store.I.active);
    AppLog.I.info('Forgot ${pc.name}.');
  }

  Widget _group(String title, String sub, List<Widget> rows) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Card2(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: t.heading),
            Text(sub, style: t.small),
            const SizedBox(height: 6),
            ...rows,
          ]),
        ),
      );

  Widget _folders(PcSettings s) => _group('What the phone can see', 'Folders shown in Files. Windows and program folders are always hidden.', [
        if (s.visibleFolders.isEmpty) Text('Every drive (except the hidden folders below).', style: t.small),
        for (final f in s.visibleFolders)
          Row2(f, icon: Icons.folder_rounded, trailing: IconBtn(Icons.close_rounded, size: 30, tooltip: 'Stop showing it (nothing is touched on disk)', onTap: () => _patch({'visibleFolders': [...s.visibleFolders]..remove(f)}))),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn(s.visibleFolders.isEmpty ? 'Only show certain folders…' : 'Add a folder…', small: true, icon: Icons.add_rounded, onTap: () async {
            final d = await FilePicker.getDirectoryPath(dialogTitle: 'Show this folder to the phone');
            if (d != null) await _patch({'visibleFolders': [...s.visibleFolders, d]});
          }),
        ),
        const SizedBox(height: 12),
        Text('Always hidden', style: t.label),
        for (final f in s.hiddenFolders)
          Row2(f, icon: Icons.visibility_off_rounded, trailing: IconBtn(Icons.close_rounded, size: 30, tooltip: 'Stop hiding it', onTap: () => _patch({'hiddenFolders': [...s.hiddenFolders]..remove(f)}))),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn('Hide a folder…', small: true, icon: Icons.add_rounded, onTap: () async {
            final d = await FilePicker.getDirectoryPath(dialogTitle: 'Hide this folder from the phone');
            if (d != null) await _patch({'hiddenFolders': [...s.hiddenFolders, d]});
          }),
        ),
      ]);

  Widget _storage() {
    final rows = <Widget>[];
    if (Conn.I.isPcWindow) {
      for (final s in storage ?? <StorageItem>[]) {
        rows.add(Row2(s.what,
            sub: '${s.path} · ${fmt.bytes(s.size)}',
            icon: Icons.folder_special_rounded,
            trailing: Wrap(spacing: 6, children: [
              Btn('Open', small: true, onTap: () => Process.run('explorer.exe', [s.path])),
              if (s.canMove)
                Btn('Move…', small: true, onTap: () async {
                  final d = await FilePicker.getDirectoryPath(dialogTitle: 'Move Tether\'s data to…');
                  if (d == null || !mounted) return;
                  final ok = await confirm(context,
                      title: 'Move Tether\'s data?',
                      text: 'Settings, paired phones, the app list and the move log are copied to $d, checked, then the old copy is removed. Tether restarts to use the new place.',
                      action: 'Move data');
                  if (!ok) return;
                  final r = await Conn.I.api!.moveStorage(d);
                  Toasts.I.result(r.ok, r.message);
                }),
              if (s.canClear)
                Btn('Clear', small: true, kind: BtnKind.ghost, onTap: () async {
                  final ok = await confirm(context, title: 'Clear old logs?', text: 'Old log files (${fmt.bytes(s.size)}) are removed. Today\'s log stays.', action: 'Clear old logs');
                  if (!ok) return;
                  final r = await Conn.I.api!.clearLogs();
                  Toasts.I.result(r.ok, r.message);
                  await _measure();
                }),
            ])));
      }
      if (storage == null) rows.add(Text('Working out…', style: t.small));
    }
    rows.add(Row2(Conn.I.isPcWindow ? 'This window\'s copies and previews' : 'Copies and previews on this phone',
        sub: '${Transfers.I.cacheDir} · ${cacheSize < 0 ? 'Working out…' : fmt.bytes(cacheSize)}',
        icon: Icons.cached_rounded,
        trailing: Btn('Clear', small: true, kind: BtnKind.ghost, onTap: () async {
          final ok = await confirm(context,
              title: 'Clear copies and previews?',
              text: 'Files opened on the phone from the PC (${fmt.bytes(cacheSize < 0 ? 0 : cacheSize)}) are removed from Tether\'s own cache. Files saved to Downloads/Tether stay.',
              action: 'Clear cache');
          if (!ok) return;
          try {
            Directory(Transfers.I.cacheDir).deleteSync(recursive: true); // Tether's own cache, not the owner's files
          } catch (_) {}
          await _measure();
        })));
    if (!Conn.I.isPcWindow) rows.add(Row2('Files copied to the phone', sub: 'Downloads/Tether', icon: Icons.download_rounded));
    return _group('Storage', 'Where Tether keeps things', rows);
  }

  Widget _reset() {
    Future<void> part(String title, String text, Future<void> Function() go) async {
      final ok = await confirm(context, title: title, text: text, action: 'Reset', danger: true);
      if (ok) await go();
    }

    Future<void> pc(String p) async {
      final r = await Conn.I.api!.reset(p);
      Toasts.I.result(r.ok, r.message);
      await Conn.I.check();
    }

    return _group('Reset', 'One part at a time. Your files are never touched.', [
      if (Conn.I.isPcWindow && Conn.I.online) ...[
        Row2('Settings', sub: 'PC name, folders and sleep choices go back to the defaults', trailing: Btn('Reset', small: true, kind: BtnKind.dangerGhost, onTap: () => part('Reset settings?', 'Apps and paired phones are kept.', () => pc('settings')))),
        Row2('App list', sub: 'Empties the list; the programs themselves aren\'t touched', trailing: Btn('Reset', small: true, kind: BtnKind.dangerGhost, onTap: () => part('Clear the app list?', 'The programs stay installed.', () => pc('apps')))),
        Row2('Paired phones', sub: 'Every phone will need pairing again', trailing: Btn('Reset', small: true, kind: BtnKind.dangerGhost, onTap: () => part('Forget every phone?', 'Each one needs pairing again.', () => pc('phones')))),
        Row2('Move log', sub: 'Earlier moves can\'t be undone from Tether after this', trailing: Btn('Reset', small: true, kind: BtnKind.dangerGhost, onTap: () => part('Clear the move log?', 'The files stay where they are now.', () => pc('movelog')))),
      ],
      if (!Conn.I.isPcWindow) ...[
        Row2('Clipboard history', sub: 'The list of recent things on this phone', trailing: Btn('Reset', small: true, kind: BtnKind.dangerGhost, onTap: () => part('Clear the clipboard history?', 'Only the list on this phone.', () async => ClipHistory.clear()))),
        Row2('Paired PCs', sub: 'This phone forgets every PC', trailing: Btn('Reset', small: true, kind: BtnKind.dangerGhost, onTap: () => part('Forget every PC?', 'You\'ll need to pair again. The PCs keep their own list until you remove this phone there.', () async {
              for (final pc in [...Store.I.pcs]) {
                Store.I.remove(pc.id);
              }
              Conn.I.usePhoneLink(null);
            }))),
      ],
      Row2('Appearance', sub: 'Back to Night candy, Bubblegum and Nunito. Saved themes stay.', trailing: Btn('Reset', small: true, kind: BtnKind.dangerGhost, onTap: () => part('Reset the look?', 'Saved themes are kept.', () async => Look.I.reset()))),
    ]);
  }
}
