import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/app_updater.dart';
import '../core/conn.dart';
import '../core/fmt.dart' as fmt;
import '../core/models.dart';
import '../core/platform.dart';
import '../core/updates.dart';
import 'widgets.dart';

Future<void> openReleasePage([String? url]) async {
  final page = url == null || url.isEmpty ? 'https://github.com/${Updates.repo}/releases/latest' : url;
  final ok = await PlatformBits.openUrl(page);
  if (!ok) Toasts.I.show('The download page couldn\'t be opened. It\'s at $page', ToastKind.error);
}

String _size(int b) => b > 0 ? fmt.bytes(b) : 'size not known';

/// Asks, then starts updating a PC app (or Tether on the PC) through the helper.
Future<void> updatePcApp(BuildContext context, UpdateInfo u, {bool force = false}) async {
  final self = u.id == UpdateInfo.selfId;
  final local = Conn.I.api?.isLocal ?? false;
  final String text;
  if (self) {
    text = 'It downloads on the PC (${_size(u.size)}) and is checked. Then Tether on the PC restarts into the new version'
        '${local ? ', and this window opens again' : '. Your phone loses the connection for a few seconds, then reconnects by itself'}. '
        'Settings, paired phones and apps are kept.';
  } else if (force) {
    text = '${u.name} is still open and didn\'t close when asked. Force update ends it without letting it save anything first, '
        'then puts ${u.latest} in place and opens it again.';
  } else {
    text = 'It downloads on the PC (${_size(u.size)}) and is checked. '
        '${u.running ? '${u.name} is open: Tether closes it properly first, puts the new version in place, and opens it again.' : 'Then the new version goes in place of the old one.'} '
        'Its settings and files aren\'t touched, and if anything goes wrong the old version is put back.';
  }
  final ok = await confirm(context,
      title: force ? 'Force ${u.name} to close and update?' : 'Update ${self ? 'Tether on the PC' : u.name} to ${u.latest}?',
      text: text,
      action: force ? 'Force update' : 'Update',
      danger: force);
  if (!ok) return;
  final r = await Updates.I.startPc(u, force: force);
  if (!r.ok) Toasts.I.result(false, r.message);
}

/// One update with its progress, for Home, an app's sheet and Settings.
class UpdateRow extends StatelessWidget {
  const UpdateRow(this.u, {super.key, this.colour, this.title});
  final UpdateInfo u;
  final Color? colour;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final c = colour ?? t.acc;
    final name = title ?? (u.id == UpdateInfo.selfId ? 'Tether on the PC' : u.name);
    final children = <Widget>[];
    if (u.busy) {
      final downloading = u.phase == 'downloading';
      children.add(Progress(
        fraction: downloading ? u.fraction : null,
        elapsed: u.elapsed,
        left: u.left,
        title: u.step,
        detail: downloading ? '${fmt.bytes(u.received)} of ${_size(u.total)}${u.bytesPerSec > 0 ? ' · ${fmt.speed(u.bytesPerSec)}' : ''}' : null,
        colour: c,
        compact: true,
        unknownNote: downloading ? 'size not known yet' : 'a few seconds',
      ));
      if (u.canStop) {
        children.add(Align(alignment: Alignment.centerLeft, child: Btn('Stop', small: true, kind: BtnKind.ghost, icon: Icons.stop_circle_outlined, onTap: () => Updates.I.cancelPc(u))));
      }
    } else if (u.finished && u.message.isNotEmpty && !u.available) {
      children.add(Text(u.message, style: t.small.copyWith(color: u.failed ? t.danger : t.ok)));
    } else if (u.available) {
      if (u.finished && u.failed) children.add(Text(u.message, style: t.small.copyWith(color: t.danger)));
      children.add(Wrap(spacing: 8, runSpacing: 8, children: [
        Btn('Update to ${u.latest}', small: true, kind: BtnKind.primary, icon: Icons.system_update_alt_rounded, onTap: () => updatePcApp(context, u)),
        if (u.failed && u.message.contains('didn\'t close'))
          Btn('Force update', small: true, kind: BtnKind.dangerGhost, onTap: () => updatePcApp(context, u, force: true)),
        if (u.page.isNotEmpty) Btn('What\'s new', small: true, kind: BtnKind.ghost, onTap: () => openReleasePage(u.page)),
      ]));
    }
    final sub = !u.supported
        ? u.reason
        : u.available || u.busy
            ? '${u.installed} to ${u.latest} · ${_size(u.size)}${u.running && !u.busy ? ' · open now' : ''}'
            : u.checkError.isNotEmpty
                ? 'Version ${u.installed} · couldn\'t check: ${u.checkError}'
                : 'Version ${u.installed}${u.latest.isNotEmpty ? ' · up to date' : ''}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(name, style: t.label),
      const SizedBox(height: 2),
      Text(sub, style: t.small),
      for (final w in children) ...[const SizedBox(height: 8), w],
    ]);
  }
}

/// This phone's own Tether: downloads the APK, then opens Android's installer.
class PhoneUpdateRow extends StatelessWidget {
  const PhoneUpdateRow({super.key});
  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: AppUpdater.I,
      builder: (context, _) {
        final u = AppUpdater.I;
        final r = u.latest;
        final downloading = u.phase == UpdatePhase.downloading || u.phase == UpdatePhase.checking;
        final sub = downloading
            ? 'Downloading ${r?.version}'
            : u.ready
                ? '${r!.version} is downloaded: press Install'
                : u.available
                    ? '${u.cfg.current} to ${r!.version} · ${_size(r.size)}'
                    : u.checking
                        ? 'Checking…'
                        : u.checkError != null
                            ? 'Version ${u.cfg.current} · couldn\'t check: ${u.checkError}'
                            : 'Version ${u.cfg.current}${u.checkedAt != null ? ' · up to date' : ''}';
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Tether on this phone', style: t.label),
          const SizedBox(height: 2),
          Text(sub, style: t.small),
          if (downloading) ...[
            const SizedBox(height: 8),
            Progress(
              fraction: u.phase == UpdatePhase.checking ? null : u.fraction,
              elapsed: u.elapsed,
              left: u.timeLeft,
              detail: '${fmt.bytes(u.received)} of ${_size(u.total)}${u.speed > 0 ? ' · ${fmt.speed(u.speed)}' : ''}',
              compact: true,
              unknownNote: 'checking the download',
            ),
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerLeft, child: Btn('Stop', small: true, kind: BtnKind.ghost, icon: Icons.stop_circle_outlined, onTap: u.cancel)),
          ],
          if (u.error != null && !downloading) ...[
            const SizedBox(height: 6),
            Text(u.error!, style: t.small.copyWith(color: u.phase == UpdatePhase.failed ? t.danger : t.warn)),
          ],
          if (!downloading && (u.available || u.ready)) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (u.ready)
                Btn('Install ${r!.version}', small: true, kind: BtnKind.primary, icon: Icons.install_mobile_rounded, onTap: u.install)
              else
                Btn('Update to ${r!.version}', small: true, kind: BtnKind.primary, icon: Icons.system_update_alt_rounded, onTap: () async {
                  final ok = await confirm(context,
                      title: 'Update Tether on this phone to ${r.version}?',
                      text: 'It downloads from GitHub (${_size(r.size)}) and is checked, then Android\'s installer opens: press Install. '
                          'Your paired PCs and settings are kept.',
                      action: 'Download');
                  if (ok && await u.download()) await u.install();
                }),
              Btn('What\'s new', small: true, kind: BtnKind.ghost, onTap: () => openReleasePage(r.page)),
            ]),
          ],
        ]);
      },
    );
  }
}

/// "Updates" at the top of Home: whatever has a newer version, with progress while it updates.
class UpdateCard extends StatefulWidget {
  const UpdateCard({super.key});
  @override
  State<UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends State<UpdateCard> {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Updates.I,
        builder: (context, _) {
          final u = Updates.I;
          final list = u.shown;
          final phone = Platform.isAndroid && (u.phoneAvailable || AppUpdater.I.busy || AppUpdater.I.ready);
          if ((list.isEmpty && !phone) || u.dismissed) return const SizedBox.shrink();
          final n = list.where((x) => x.available).length + (u.phoneAvailable ? 1 : 0);
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card2(
              tint: t.acc,
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Bubble(Icons.system_update_alt_rounded, t.acc, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(n == 0 ? 'Updating' : n == 1 ? '1 update' : '$n updates', style: t.heading),
                      Text('Downloaded and installed for you, with the old version kept until the new one works.', style: t.small),
                    ]),
                  ),
                ]),
                if (phone) ...[const SizedBox(height: 14), const PhoneUpdateRow()],
                for (final x in list) ...[const SizedBox(height: 14), UpdateRow(x)],
                if (n > 0 && !list.any((x) => x.busy)) ...[
                  const SizedBox(height: 10),
                  Align(alignment: Alignment.centerLeft, child: Btn('Later', small: true, kind: BtnKind.ghost, onTap: u.dismiss)),
                ],
              ]),
            ),
          );
        },
      );
}

/// Settings → About: Tether on this phone and on the PC, and Check now.
class VersionRow extends StatefulWidget {
  const VersionRow({super.key});
  @override
  State<VersionRow> createState() => _VersionRowState();
}

class _VersionRowState extends State<VersionRow> {
  bool _checking = false;
  @override
  void initState() {
    super.initState();
    Updates.I.attach();
  }

  @override
  void dispose() {
    Updates.I.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Updates.I,
        builder: (context, _) {
          final self = Updates.I.self;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (Platform.isAndroid) ...[const PhoneUpdateRow(), const SizedBox(height: 14)],
            if (self != null) UpdateRow(self) else Text(Conn.I.online ? 'Asking the PC…' : 'Tether on the PC isn\'t connected.', style: t.small),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Btn('Check for updates', small: true, icon: Icons.refresh_rounded, busy: _checking, onTap: () async {
                setState(() => _checking = true);
                final m = await Updates.I.checkNow();
                if (mounted) setState(() => _checking = false);
                Toasts.I.show(m);
              }),
            ),
          ]);
        },
      );
}

/// On an app's sheet: its version and update, or why it can't be updated from here.
class AppUpdateSection extends StatefulWidget {
  const AppUpdateSection({super.key, required this.id, required this.colour});
  final String id;
  final Color colour;
  @override
  State<AppUpdateSection> createState() => _AppUpdateSectionState();
}

class _AppUpdateSectionState extends State<AppUpdateSection> {
  @override
  void initState() {
    super.initState();
    Updates.I.attach();
  }

  @override
  void dispose() {
    Updates.I.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Updates.I,
        builder: (context, _) {
          final u = Updates.I.forApp(widget.id);
          if (u == null) return const SizedBox.shrink();
          return UpdateRow(u, colour: widget.colour, title: 'Version and updates');
        },
      );
}
