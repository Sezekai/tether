import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/api.dart';
import '../core/conn.dart';
import '../core/fmt.dart' as fmt;
import '../core/models.dart';
import '../core/platform.dart';
import '../core/store.dart';
import '../core/transfers.dart';
import 'files_page.dart';
import 'page.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Clipboard history kept on the phone (text only), newest first.
class ClipHistory {
  static List<Map<String, Object?>> get items => Store.I.get<List>('clip.history', []).cast<Map>().map((e) => e.cast<String, Object?>()).toList();

  static void add(String text, String direction) {
    if (text.trim().isEmpty) return;
    final list = items..removeWhere((e) => e['text'] == text);
    list.insert(0, {'text': text, 'dir': direction, 'at': DateTime.now().millisecondsSinceEpoch});
    Store.I.set('clip.history', list.take(30).toList());
  }

  static void clear() => Store.I.set('clip.history', <Object>[]);
}

/// Sends a picture from the phone to the PC's clipboard (decoded here, sent as plain pixels).
Future<Result> sendPictureToPcClipboard(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final img = frame.image;
  final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (data == null) return Result(false, 'That picture couldn\'t be read.');
  return Conn.I.api!.setClipboardImage(data.buffer.asUint8List(), img.width, img.height);
}

class ClipboardPage extends StatefulWidget {
  const ClipboardPage({super.key});
  @override
  State<ClipboardPage> createState() => _ClipboardPageState();
}

class _ClipboardPageState extends State<ClipboardPage> {
  ClipInfo? pc;
  Uint8List? pcImage;
  int _imageFor = -1;
  final typed = TextEditingController();
  Timer? _timer;
  bool sending = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!Conn.I.online) return;
    try {
      final c = await Conn.I.api!.clipboard();
      if (c.kind == 'image' && c.changed != _imageFor) {
        _imageFor = c.changed;
        pcImage = await Conn.I.api!.clipboardImage();
      }
      if (mounted) setState(() => pc = c);
    } on ApiError catch (_) {}
  }

  Future<void> _sendText(String text) async {
    if (text.trim().isEmpty) {
      Toasts.I.show('There\'s nothing to send.');
      return;
    }
    setState(() => sending = true);
    try {
      final r = await Conn.I.api!.setClipboardText(text);
      Toasts.I.result(r.ok, r.ok ? 'On the PC\'s clipboard. Paste away!' : r.message);
      if (r.ok) ClipHistory.add(text, 'toPc');
      await _refresh();
    } on ApiError catch (e) {
      Toasts.I.result(false, e.message);
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> _sendPhoneClipboard() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    await _sendText(d?.text ?? '');
  }

  Future<void> _sendPicture() async {
    final f = await FilePicker.pickFile(dialogTitle: 'Choose a picture', type: FileType.image);
    if (f == null) return;
    setState(() => sending = true);
    try {
      final r = await sendPictureToPcClipboard(await f.readAsBytes());
      Toasts.I.result(r.ok, r.message);
      await _refresh();
    } catch (e) {
      Toasts.I.result(false, 'That picture couldn\'t be sent: $e');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> _savePcPicture() async {
    final bytes = pcImage;
    if (bytes == null) return;
    final name = 'PC clipboard ${DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first}.png';
    final tmp = File(p.join(Transfers.I.cacheDir, name))..writeAsBytesSync(bytes);
    final where = await PlatformBits.saveToDownloads(tmp.path, name, 'image/png');
    try {
      tmp.deleteSync(); // our own temporary copy
    } catch (_) {}
    Toasts.I.show('Saved to $where', ToastKind.ok);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Conn.I, Store.I]),
        builder: (context, _) {
          if (!Conn.I.online) {
            return PageFrame(section: Section.clipboard, subtitle: 'Copy here, paste there', children: [
              SizedBox(height: 420, child: OfflineNote(section: Section.clipboard)),
            ]);
          }
          final c = Section.clipboard.colour;
          final history = ClipHistory.items;
          return PageFrame(
            section: Section.clipboard,
            subtitle: 'Copy here, paste there',
            onRefresh: _refresh,
            children: [
              CardFlow(minWidth: 340, children: [
                // The PC's clipboard
                Card2(
                  tint: c,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Bubble(Icons.computer_rounded, c, size: 36),
                      const SizedBox(width: 10),
                      Expanded(child: Text('On the PC\'s clipboard', style: t.label)),
                      IconBtn(Icons.refresh_rounded, size: 30, onTap: _refresh, tooltip: 'Check again'),
                    ]),
                    const SizedBox(height: 12),
                    if (pc == null)
                      const Center(child: CircularProgressIndicator())
                    else if (pc!.kind == 'text') ...[
                      Container(
                        constraints: const BoxConstraints(maxHeight: 180),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: t.field, borderRadius: BorderRadius.circular(14)),
                        child: SingleChildScrollView(child: SelectableText(pc!.text, style: t.body)),
                      ),
                      const SizedBox(height: 10),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        Btn('Copy to phone', icon: Icons.content_copy_rounded, kind: BtnKind.primary, onTap: () {
                          Clipboard.setData(ClipboardData(text: pc!.text));
                          ClipHistory.add(pc!.text, 'toPhone');
                          Toasts.I.show('Copied to the phone.', ToastKind.ok);
                        }),
                      ]),
                    ] else if (pc!.kind == 'image') ...[
                      if (pcImage != null)
                        ClipRRect(borderRadius: BorderRadius.circular(14), child: Container(color: t.stage, height: 180, child: Image.memory(pcImage!, fit: BoxFit.contain))),
                      const SizedBox(height: 6),
                      Text('A picture, ${pc!.width} × ${pc!.height}', style: t.small),
                      const SizedBox(height: 10),
                      Btn('Save to phone', icon: Icons.download_rounded, kind: BtnKind.primary, onTap: pcImage == null ? null : _savePcPicture),
                    ] else
                      Text(pc!.kind == 'busy' ? 'Another program is using the clipboard. Trying again shortly…' : 'Empty, or something Tether can\'t show (like files).',
                          style: t.small),
                  ]),
                ),
                // Sending from the phone
                Card2(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Bubble(Icons.phone_android_rounded, c, size: 36),
                      const SizedBox(width: 10),
                      Expanded(child: Text('Send to the PC', style: t.label)),
                    ]),
                    const SizedBox(height: 12),
                    Field(controller: typed, hint: 'Type or paste something…', maxLines: 5),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      Btn('Send this', icon: Icons.send_rounded, kind: BtnKind.primary, busy: sending, onTap: () => _sendText(typed.text)),
                      Btn('Send my clipboard', icon: Icons.content_paste_go_rounded, onTap: _sendPhoneClipboard),
                      Btn('Send a picture', icon: Icons.image_rounded, onTap: _sendPicture),
                    ]),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              Heading('Recent', sub: 'Tap one to copy it again, or send it to the PC',
                  trailing: history.isEmpty ? null : Btn('Clear', small: true, kind: BtnKind.ghost, onTap: ClipHistory.clear)),
              if (history.isEmpty) Text('Things you send or copy show up here.', style: t.small),
              for (final h in history)
                Card2(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                  child: Row(children: [
                    Icon(h['dir'] == 'toPc' ? Icons.north_east_rounded : Icons.south_west_rounded, size: 18, color: c),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(h['text'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.body),
                        Text('${h['dir'] == 'toPc' ? 'Sent to the PC' : 'Copied from the PC'} · ${fmt.ago(DateTime.fromMillisecondsSinceEpoch((h['at'] as num).toInt()))}', style: t.tiny),
                      ]),
                    ),
                    IconBtn(Icons.content_copy_rounded, size: 32, tooltip: 'Copy on the phone', onTap: () {
                      Clipboard.setData(ClipboardData(text: h['text'] as String));
                      Toasts.I.show('Copied.', ToastKind.ok);
                    }),
                    const SizedBox(width: 4),
                    IconBtn(Icons.north_east_rounded, size: 32, tooltip: 'Send to the PC', onTap: () => _sendText(h['text'] as String)),
                  ]),
                ),
            ],
          );
        },
      );
}

// ---------- Shared to Tether from another app ----------

/// What to do with things shared from another app: send to a PC folder, copy to the clipboard, or open a link.
Future<void> showShareSheet(BuildContext context, List<SharedItem> items) => sheet(context, (_) => _ShareSheet(items: items));

class _ShareSheet extends StatefulWidget {
  const _ShareSheet({required this.items});
  final List<SharedItem> items;
  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  String? dest;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    dest = Store.I.get<String?>('share.dest', null);
    if (dest == null) {
      Conn.I.api?.roots().then((r) {
        final dl = r.folders.where((f) => f.name.toLowerCase() == 'downloads').firstOrNull;
        if (mounted && dl != null && dest == null) setState(() => dest = dl.path);
      }).catchError((Object _) {});
    }
  }

  List<SharedItem> get files => widget.items.where((i) => i.kind == 'file').toList();
  List<SharedItem> get texts => widget.items.where((i) => i.kind == 'text').toList();

  Future<void> _sendFiles() async {
    final d = dest;
    if (d == null) return;
    for (final f in files) {
      Transfers.I.sendToPc(f.name, f.size, d, () async => File(f.path).openRead());
    }
    Store.I.set('share.dest', d);
    Toasts.I.show('Sending ${fmt.plural(files.length, 'file')} to the PC.');
    Navigator.pop(context);
    Nav.I.go(Section.files);
  }

  Future<void> _act(Future<Result> Function() f) async {
    setState(() => busy = true);
    try {
      final r = await f();
      Toasts.I.result(r.ok, r.message);
      if (r.ok && mounted) Navigator.pop(context);
    } on ApiError catch (e) {
      Toasts.I.result(false, e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = Conn.I.online;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Bubble(Icons.ios_share_rounded, Section.files.colour),
          const SizedBox(width: 12),
          Expanded(child: Text('Send to ${Conn.I.info?.pcName ?? 'the PC'}', style: t.heading)),
        ]),
        const SizedBox(height: 12),
        if (!online)
          Text('The PC isn\'t reachable right now. Wake it from Home, then share again.', style: t.body.copyWith(color: t.warn)),
        if (files.isNotEmpty) ...[
          for (final f in files.take(4)) Row2(f.name, sub: fmt.bytes(f.size), icon: f.isImage ? Icons.image_rounded : Icons.insert_drive_file_rounded),
          if (files.length > 4) Text('and ${files.length - 4} more', style: t.small),
          const SizedBox(height: 8),
          Text('Into this folder on the PC:', style: t.small),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text(dest ?? 'Choose a folder', style: t.mono.copyWith(color: t.text))),
            Btn('Change', small: true, onTap: !online
                ? null
                : () async {
                    final d = await pickPcFolder(context, title: 'Send to which folder?', start: dest);
                    if (d != null) setState(() => dest = d);
                  }),
          ]),
          const SizedBox(height: 14),
          Btn('Send ${fmt.plural(files.length, 'file')}', kind: BtnKind.primary, icon: Icons.upload_rounded, expand: true, onTap: online && dest != null ? _sendFiles : null),
          if (files.length == 1 && files.first.isImage) ...[
            const SizedBox(height: 8),
            Btn('Copy the picture to the PC\'s clipboard', icon: Icons.content_paste_rounded, expand: true, busy: busy,
                onTap: online ? () => _act(() async => sendPictureToPcClipboard(await File(files.first.path).readAsBytes())) : null),
          ],
        ],
        for (final x in texts) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: t.field, borderRadius: BorderRadius.circular(14)),
            child: Text(x.text, maxLines: 6, overflow: TextOverflow.ellipsis, style: t.body),
          ),
          const SizedBox(height: 12),
          if (x.isUrl) ...[
            Btn('Open the link on the PC', kind: BtnKind.primary, icon: Icons.open_in_browser_rounded, expand: true, busy: busy,
                onTap: online ? () => _act(() => Conn.I.api!.openUrl(x.text.trim())) : null),
            const SizedBox(height: 8),
          ],
          Btn('Copy to the PC\'s clipboard', kind: x.isUrl ? BtnKind.normal : BtnKind.primary, icon: Icons.content_paste_rounded, expand: true, busy: busy,
              onTap: online
                  ? () => _act(() async {
                        final r = await Conn.I.api!.setClipboardText(x.text);
                        if (r.ok) ClipHistory.add(x.text, 'toPc');
                        return r;
                      })
                  : null),
        ],
      ]),
    );
  }
}

