import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/conn.dart';
import '../core/fmt.dart' as fmt;
import '../core/models.dart';
import '../core/transfers.dart';
import 'files_page.dart';
import 'widgets.dart';

/// A file's preview and everything that can be done with it.
Future<void> showPreview(BuildContext context, FileEntry e, {VoidCallback? onChanged}) =>
    sheet(context, (_) => _Preview(entry: e, onChanged: onChanged), wide: true);

class _Preview extends StatelessWidget {
  const _Preview({required this.entry, this.onChanged});
  final FileEntry entry;
  final VoidCallback? onChanged;

  Future<void> _act(BuildContext context, Future<Result> Function() f, {bool close = false}) async {
    try {
      final r = await f();
      Toasts.I.result(r.ok, r.message);
      if (r.ok) onChanged?.call();
      if (r.ok && close && context.mounted) Navigator.pop(context);
    } on ApiError catch (e) {
      Toasts.I.result(false, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final api = Conn.I.api!;
    final phone = !Conn.I.isPcWindow;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(t.rPanel - 6),
          child: Container(
            color: t.stage,
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5, minHeight: 140),
            child: _body(context, api),
          ),
        ),
        const SizedBox(height: 14),
        Text(e.name, style: t.heading),
        const SizedBox(height: 4),
        Text('${fmt.bytes(e.size)} · changed ${fmt.dateTime(e.modified)}', style: t.small),
        const SizedBox(height: 2),
        Text(e.path, style: t.mono, maxLines: 2, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (phone) ...[
            Btn('Copy to phone', icon: Icons.download_rounded, kind: BtnKind.primary, onTap: () {
              Transfers.I.copyToPhone(e.path, e.name, e.size);
              Toasts.I.show('Copying to the phone\'s Downloads/Tether.');
              Navigator.pop(context);
            }),
            Btn('Open on phone', icon: Icons.open_in_new_rounded, onTap: () {
              Transfers.I.copyToPhone(e.path, e.name, e.size, arrive: Arrive.open);
              Navigator.pop(context);
            }),
          ],
          Btn('Open on PC', icon: Icons.computer_rounded, kind: phone ? BtnKind.normal : BtnKind.primary, onTap: () => _act(context, () => api.openOnPc(e.path))),
          Btn('Show in Explorer', icon: Icons.folder_open_rounded, onTap: () => _act(context, () => api.reveal(e.path))),
          Btn('Rename', icon: Icons.edit_rounded, onTap: () async {
            final n = await askText(context, title: 'Rename', initial: e.name, action: 'Rename', selectStem: true);
            if (n == null || n.isEmpty || n == e.name || !context.mounted) return;
            await _act(context, () => api.rename(e.path, n), close: true);
          }),
          Btn('Move…', icon: Icons.drive_file_move_rounded, onTap: () async {
            final dest = await pickPcFolder(context, title: 'Move "${e.name}" to…', start: e.path.substring(0, e.path.lastIndexOf('\\')));
            if (dest == null || !context.mounted) return;
            await _act(context, () => api.move([e.path], dest), close: true);
          }),
          Btn('Copy path', icon: Icons.content_copy_rounded, kind: BtnKind.ghost, onTap: () {
            Clipboard.setData(ClipboardData(text: e.path));
            Toasts.I.show('Path copied.', ToastKind.ok);
          }),
          Btn('Send to Recycle Bin', icon: Icons.delete_rounded, kind: BtnKind.dangerGhost, onTap: () async {
            final ok = await confirm(context,
                title: 'Send "${e.name}" to the Recycle Bin?',
                text: 'It goes to the PC\'s Recycle Bin, so it can be put back from there. Nothing is deleted for good.',
                action: 'Send to Recycle Bin',
                danger: true);
            if (ok && context.mounted) await _act(context, () => api.recycle([e.path]), close: true);
          }),
        ]),
      ]),
    );
  }

  Widget _body(BuildContext context, Api api) {
    final e = entry;
    if (e.isImage) return _ImagePreview(url: api.rawUrl(e.path), size: e.size);
    if (e.isVideo && Platform.isAndroid) return _VideoPreview(url: api.rawUrl(e.path));
    if (e.isText && e.size < 2 * 1024 * 1024) return _TextPreview(url: api.rawUrl(e.path));
    if (e.hasThumb) {
      return Center(child: Padding(padding: const EdgeInsets.all(16), child: Image.network(api.thumbUrl(e.path, size: 512), errorBuilder: (_, _, _) => _iconBody())));
    }
    return _iconBody();
  }

  Widget _iconBody() => SizedBox(
        height: 180,
        child: Center(child: Bubble(fileIcon(entry.ext, entry.dir), fileColour(entry.ext, entry.dir), size: 84)),
      );
}

class _ImagePreview extends StatelessWidget {
  const _ImagePreview({required this.url, required this.size});
  final String url;
  final int size;
  @override
  Widget build(BuildContext context) => InteractiveViewer(
        maxScale: 8,
        child: Center(
          child: Image.network(
            url,
            fit: BoxFit.contain,
            loadingBuilder: (_, child, p) {
              if (p == null) return child;
              final total = p.expectedTotalBytes ?? size;
              return SizedBox(
                height: 200,
                child: Center(
                  child: SizedBox(
                    width: 240,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Bar(fraction: total > 0 ? (p.cumulativeBytesLoaded / total).clamp(0, 0.99) : null, height: 8),
                      const SizedBox(height: 6),
                      Text('${fmt.bytes(p.cumulativeBytesLoaded)} of ${fmt.bytes(total)}', style: t.small),
                    ]),
                  ),
                ),
              );
            },
            errorBuilder: (_, _, _) => SizedBox(height: 160, child: Center(child: Text('This picture can\'t be shown on the phone.', style: t.small))),
          ),
        ),
      );
}

class _VideoPreview extends StatefulWidget {
  const _VideoPreview({required this.url});
  final String url;
  @override
  State<_VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<_VideoPreview> {
  late final VideoPlayerController _c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
  String error = '';
  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (mounted) setState(() {});
      _c.play();
    }).catchError((Object e) {
      if (mounted) setState(() => error = 'This video can\'t play on the phone. Copy it, or open it on the PC.');
    });
    _c.addListener(() => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (error.isNotEmpty) return SizedBox(height: 160, child: Center(child: Text(error, style: t.small, textAlign: TextAlign.center)));
    if (!_c.value.isInitialized) return const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()));
    final v = _c.value;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(_c))),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(children: [
          IconBtn(v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, onTap: () => v.isPlaying ? _c.pause() : _c.play()),
          Expanded(child: VideoProgressIndicator(_c, allowScrubbing: true, colors: VideoProgressColors(playedColor: t.acc, bufferedColor: t.line2, backgroundColor: t.raised2))),
          const SizedBox(width: 8),
          Text('${fmt.clock(v.position)} / ${fmt.clock(v.duration)}', style: t.small),
        ]),
      ),
    ]);
  }
}

class _TextPreview extends StatefulWidget {
  const _TextPreview({required this.url});
  final String url;
  @override
  State<_TextPreview> createState() => _TextPreviewState();
}

class _TextPreviewState extends State<_TextPreview> {
  String? text;
  @override
  void initState() {
    super.initState();
    () async {
      try {
        final req = await HttpClient().getUrl(Uri.parse(widget.url));
        final res = await req.close();
        final bytes = <int>[];
        await for (final c in res) {
          bytes.addAll(c);
          if (bytes.length > 200000) break;
        }
        text = utf8.decode(bytes, allowMalformed: true);
      } catch (e) {
        text = 'It couldn\'t be read: $e';
      }
      if (mounted) setState(() {});
    }();
  }

  @override
  Widget build(BuildContext context) => text == null
      ? const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()))
      : SingleChildScrollView(padding: const EdgeInsets.all(14), child: SelectableText(text!, style: t.mono.copyWith(color: t.text)));
}
