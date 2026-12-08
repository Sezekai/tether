import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/conn.dart';
import '../core/fmt.dart' as fmt;
import '../core/models.dart';
import '../core/transfers.dart';
import 'files_page.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Opens a file full screen. Swipe left and right for the other files in the folder, swipe down
/// anywhere to close. Pictures and videos have a black full-screen view with nothing else on screen.
Future<void> showPreview(BuildContext context, List<FileEntry> files, int index, {VoidCallback? onChanged}) {
  final onlyFiles = files.where((f) => !f.dir).toList();
  final start = onlyFiles.indexWhere((f) => f.path == files[index].path).clamp(0, math.max(0, onlyFiles.length - 1)).toInt();
  return Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: Duration(milliseconds: t.motion ? 260 : 0),
    reverseTransitionDuration: Duration(milliseconds: t.motion ? 200 : 0),
    pageBuilder: (_, _, _) => FileViewer(files: onlyFiles, index: start, onChanged: onChanged),
    transitionsBuilder: (_, a, _, child) => FadeTransition(
      opacity: a,
      child: SlideTransition(position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
    ),
  ));
}

class FileViewer extends StatefulWidget {
  const FileViewer({super.key, required this.files, required this.index, this.onChanged});
  final List<FileEntry> files;
  final int index;
  final VoidCallback? onChanged;
  @override
  State<FileViewer> createState() => _FileViewerState();
}

class _FileViewerState extends State<FileViewer> {
  late final List<FileEntry> files = [...widget.files];
  late int index = widget.index;
  late PageController pages = PageController(initialPage: index);
  bool immersive = false;
  bool zoomed = false;
  double drag = 0; // how far it has been pulled down to close
  bool dragging = false;
  final Map<String, VideoPlayerController> _videos = {};

  FileEntry get current => files[index];

  @override
  void initState() {
    super.initState();
    Nav.I.addBack(_back);
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void dispose() {
    Nav.I.removeBack(_back);
    HardwareKeyboard.instance.removeHandler(_key);
    for (final v in _videos.values) {
      v.dispose();
    }
    if (immersive) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    pages.dispose();
    super.dispose();
  }

  bool _back() {
    if (immersive) {
      _setImmersive(false);
      return true;
    }
    Navigator.of(context).pop();
    return true;
  }

  bool _key(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted) return false;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.pageDown) {
      _go(index + 1);
      return true;
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.pageUp) {
      _go(index - 1);
      return true;
    }
    if (k == LogicalKeyboardKey.space && _videos[current.path] != null) {
      final v = _videos[current.path]!;
      v.value.isPlaying ? v.pause() : v.play();
      return true;
    }
    if (k == LogicalKeyboardKey.keyF || k == LogicalKeyboardKey.enter) {
      if (current.isImage || current.isVideo) _setImmersive(!immersive);
      return true;
    }
    return false;
  }

  void _go(int i) {
    if (i < 0 || i >= files.length) return;
    pages.animateToPage(i, duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic);
  }

  void _onPage(int i) {
    setState(() {
      index = i;
      zoomed = false;
    });
    // Only the video on screen keeps its player; the others stop and let go of it.
    for (final key in _videos.keys.where((k) => k != current.path).toList()) {
      _videos.remove(key)?.dispose();
    }
  }

  void _setImmersive(bool on) {
    if (on == immersive) return;
    final keep = index;
    final old = pages;
    setState(() {
      immersive = on;
      zoomed = false;
      pages = PageController(initialPage: keep);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  VideoPlayerController video(FileEntry f) => _videos.putIfAbsent(f.path, () {
        final c = VideoPlayerController.networkUrl(Uri.parse(Conn.I.api!.rawUrl(f.path)));
        c.initialize().then((_) {
          if (mounted) setState(() {});
        }).catchError((Object _) {
          if (mounted) setState(() {});
        });
        c.addListener(() {
          if (mounted) setState(() {});
        });
        return c;
      });

  // ---------- Swipe down to close, from anywhere ----------

  void _dragBy(double dy) {
    if (zoomed) return;
    setState(() {
      dragging = true;
      drag = math.max(0, drag + dy);
    });
  }

  void _dragEnd(double velocity) {
    if (!dragging) return;
    if (drag > 120 || velocity > 700) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        drag = 0;
        dragging = false;
      });
    }
  }

  // ---------- Actions ----------

  Future<void> _act(Future<Result> Function() f, {void Function()? after}) async {
    try {
      final r = await f();
      Toasts.I.result(r.ok, r.message);
      if (r.ok) {
        after?.call();
        widget.onChanged?.call();
      }
    } on ApiError catch (e) {
      Toasts.I.result(false, e.message);
    }
  }

  /// A file that's gone from this folder (moved or recycled): show the next one, or close.
  void _drop() {
    if (files.length <= 1) {
      Navigator.of(context).pop();
      return;
    }
    final old = pages;
    setState(() {
      _videos.remove(current.path)?.dispose();
      files.removeAt(index);
      index = index.clamp(0, files.length - 1);
      pages = PageController(initialPage: index);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  List<(IconData, String, Color, VoidCallback)> _actions() {
    final e = current;
    final api = Conn.I.api!;
    final phone = !Conn.I.isPcWindow;
    final c = Section.files.colour;
    return [
      if (phone)
        (Icons.download_rounded, 'Copy to phone', c, () {
          Transfers.I.copyToPhone(e.path, e.name, e.size);
          Toasts.I.show('Copying to the phone\'s Downloads/Tether.');
        }),
      if (phone)
        (Icons.open_in_new_rounded, 'Open on phone', c, () {
          Transfers.I.copyToPhone(e.path, e.name, e.size, arrive: Arrive.open);
          Toasts.I.show('Copying, then it opens.');
        }),
      (Icons.computer_rounded, 'Open on PC', Section.home.colour, () => _act(() => api.openOnPc(e.path))),
      (Icons.folder_open_rounded, 'In Explorer', Section.home.colour, () => _act(() => api.reveal(e.path))),
      (Icons.edit_rounded, 'Rename', Section.apps.colour, () async {
        final n = await askText(context, title: 'Rename', initial: e.name, action: 'Rename', selectStem: true);
        if (n == null || n.isEmpty || n == e.name) return;
        await _act(() => api.rename(e.path, n), after: () {
          final dir = e.path.substring(0, e.path.length - e.name.length);
          setState(() => files[index] = FileEntry(n, '$dir$n', false, e.size, e.modified, n.contains('.') ? n.split('.').last.toLowerCase() : ''));
        });
      }),
      (Icons.drive_file_move_rounded, 'Move', Section.apps.colour, () async {
        final dest = await pickPcFolder(context, title: 'Move "${e.name}" to…', start: e.path.substring(0, e.path.lastIndexOf('\\')));
        if (dest == null) return;
        await _act(() => api.move([e.path], dest), after: _drop);
      }),
      (Icons.content_copy_rounded, 'Copy path', Section.clipboard.colour, () {
        Clipboard.setData(ClipboardData(text: e.path));
        Toasts.I.show('Path copied.', ToastKind.ok);
      }),
      (Icons.delete_rounded, 'Recycle', t.danger, () async {
        final ok = await confirm(context,
            title: 'Send "${e.name}" to the Recycle Bin?',
            text: 'It goes to the PC\'s Recycle Bin, so it can be put back from there. Nothing is deleted for good.',
            action: 'Send to Recycle Bin',
            danger: true);
        if (ok) await _act(() => api.recycle([e.path]), after: _drop);
      }),
    ];
  }

  // ---------- Building ----------

  @override
  Widget build(BuildContext context) {
    final fade = (1 - drag / 500).clamp(0.0, 1.0);
    final bg = immersive ? Colors.black : t.ground;
    return PopScope(
      canPop: !immersive,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _setImmersive(false);
      },
      child: Material(
        color: bg.withValues(alpha: fade),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragUpdate: (d) => _dragBy(d.delta.dy),
          onVerticalDragEnd: (d) => _dragEnd(d.primaryVelocity ?? 0),
          child: AnimatedContainer(
            duration: Duration(milliseconds: dragging ? 0 : 200),
            transform: Matrix4.translationValues(0, drag, 0),
            child: NotificationListener<ScrollNotification>(
              // Pulling down past the top of something that scrolls (a text file) also closes.
              onNotification: (n) {
                if (n.metrics.axis != Axis.vertical) return false;
                if (n is OverscrollNotification && n.overscroll < 0 && n.dragDetails != null) _dragBy(-n.overscroll);
                if (n is ScrollEndNotification && dragging) _dragEnd(n.dragDetails?.primaryVelocity ?? 0);
                return false;
              },
              child: immersive ? _immersive() : _normal(context),
            ),
          ),
        ),
      ),
    );
  }

  Widget _immersive() => PageView.builder(
        key: const ValueKey('immersive'),
        controller: pages,
        physics: zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
        onPageChanged: _onPage,
        itemCount: files.length,
        itemBuilder: (_, i) {
          final f = files[i];
          Widget media;
          if (f.isImage) {
            media = _ZoomImage(
              url: Conn.I.api!.rawUrl(f.path),
              size: f.size,
              onZoom: (z) => setState(() => zoomed = z),
              onTap: () => _setImmersive(false),
            );
          } else if (f.isVideo && Platform.isAndroid && i == index) {
            final v = video(f);
            media = GestureDetector(
              onTap: () => _setImmersive(false),
              child: Center(child: v.value.isInitialized ? AspectRatio(aspectRatio: v.value.aspectRatio, child: VideoPlayer(v)) : const CircularProgressIndicator()),
            );
          } else {
            media = GestureDetector(onTap: () => _setImmersive(false), child: _thumbOrIcon(f, 1024));
          }
          return ColoredBox(color: Colors.black, child: SizedBox.expand(child: media));
        },
      );

  Widget _normal(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 720;
    final pad = MediaQuery.paddingOf(context);
    return Column(children: [
      // Top bar: close, which file, full screen.
      Padding(
        padding: EdgeInsets.fromLTRB(10, pad.top + 8, 10, 6),
        child: Row(children: [
          IconBtn(Icons.close_rounded, tooltip: 'Close (Esc, or swipe down)', onTap: () => Navigator.of(context).pop()),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(current.name, style: t.label.copyWith(fontSize: t.textSize + 1), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text('${index + 1} of ${files.length} · ${wide ? '← → for the others' : 'swipe for the others'}', style: t.tiny, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          if (wide) ...[
            IconBtn(Icons.chevron_left_rounded, tooltip: 'Previous (←)', onTap: index > 0 ? () => _go(index - 1) : null),
            const SizedBox(width: 6),
            IconBtn(Icons.chevron_right_rounded, tooltip: 'Next (→)', onTap: index < files.length - 1 ? () => _go(index + 1) : null),
            const SizedBox(width: 6),
          ],
          if (current.isImage || current.isVideo) IconBtn(Icons.fullscreen_rounded, tooltip: 'Full screen (F)', onTap: () => _setImmersive(true)),
        ]),
      ),
      Expanded(
        child: PageView.builder(
          key: const ValueKey('normal'),
          controller: pages,
          onPageChanged: _onPage,
          itemCount: files.length,
          itemBuilder: (_, i) => _page(files[i], i, pad.bottom),
        ),
      ),
    ]);
  }

  Widget _page(FileEntry f, int i, double bottomInset) {
    final actions = i == index ? _actions() : <(IconData, String, Color, VoidCallback)>[];
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 4, 14, 12 + bottomInset),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.rPanel - 4),
            child: ColoredBox(color: t.stage, child: SizedBox.expand(child: _media(f, i))),
          ),
        ),
        const SizedBox(height: 12),
        Text('${fmt.bytes(f.size)} · changed ${fmt.dateTime(f.modified)}', style: t.small, maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 2),
        Text(f.path, style: t.mono, maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (_, box) {
          // Same-size tiles: 4 to a row on the phone, all in one row when there's room.
          final perRow = box.maxWidth >= 640 ? math.max(1, actions.length) : 4;
          const gap = 8.0;
          final w = (box.maxWidth - gap * (perRow - 1)) / perRow;
          return Wrap(spacing: gap, runSpacing: gap, children: [
            for (final (icon, label, colour, onTap) in actions) SizedBox(width: w, child: _ActionTile(icon: icon, label: label, colour: colour, onTap: onTap)),
          ]);
        }),
      ]),
    );
  }

  Widget _media(FileEntry f, int i) {
    final api = Conn.I.api!;
    if (f.isImage) {
      return GestureDetector(
        onTap: () => _setImmersive(true),
        child: Image.network(
          api.rawUrl(f.path),
          fit: BoxFit.contain,
          gaplessPlayback: true,
          loadingBuilder: (_, child, p) => p == null ? child : _loading(p.cumulativeBytesLoaded, p.expectedTotalBytes ?? f.size),
          errorBuilder: (_, _, _) => _note('This picture can\'t be shown here. Copy it, or open it on the PC.'),
        ),
      );
    }
    if (f.isVideo && Platform.isAndroid) {
      if (i != index) return _thumbOrIcon(f, 512);
      return _VideoView(controller: video(f), onFullScreen: () => _setImmersive(true));
    }
    if (f.isText && f.size < 2 * 1024 * 1024) return _TextView(url: api.rawUrl(f.path));
    return _thumbOrIcon(f, 512);
  }

  Widget _thumbOrIcon(FileEntry f, int size) {
    final icon = Center(child: Bubble(fileIcon(f.ext, f.dir), fileColour(f.ext, f.dir), size: 84));
    if (!f.hasThumb) return icon;
    return Center(child: Image.network(Conn.I.api!.thumbUrl(f.path, size: size), fit: BoxFit.contain, errorBuilder: (_, _, _) => icon));
  }

  Widget _loading(int got, int total) => Center(
        child: SizedBox(
          width: 220,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Bar(fraction: total > 0 ? (got / total).clamp(0, 0.99) : null, height: 8),
            const SizedBox(height: 6),
            Text('${fmt.bytes(got)} of ${fmt.bytes(total)}', style: t.small),
          ]),
        ),
      );

  Widget _note(String s) => Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(s, style: t.small, textAlign: TextAlign.center)));
}

/// One action under a file: a same-size tile with an icon and a short label.
class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.icon, required this.label, required this.colour, required this.onTap});
  final IconData icon;
  final String label;
  final Color colour;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Bouncy(
        onTap: onTap,
        tooltip: label,
        child: Container(
          height: 66,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          decoration: BoxDecoration(
            color: Color.lerp(t.panel, colour, 0.1),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colour.withValues(alpha: 0.3)),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 22, color: colour),
            const SizedBox(height: 5),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, maxLines: 1, textAlign: TextAlign.center, style: t.tiny.copyWith(color: t.text, fontSize: 11.5, fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
      );
}

/// A picture that can be pinched or double-tapped to zoom (black full-screen view).
/// Zooming reads raw touches, so swiping between files and pulling down to close keep working when not zoomed.
class _ZoomImage extends StatefulWidget {
  const _ZoomImage({required this.url, required this.size, required this.onZoom, required this.onTap});
  final String url;
  final int size;
  final ValueChanged<bool> onZoom;
  final VoidCallback onTap;
  @override
  State<_ZoomImage> createState() => _ZoomImageState();
}

class _ZoomImageState extends State<_ZoomImage> {
  double scale = 1, _startScale = 1, _startDist = 0;
  Offset offset = Offset.zero;
  final Map<int, Offset> _pts = {};
  Size _box = Size.zero;

  void _set(double s, Offset o) {
    final was = scale > 1.01;
    s = s.clamp(1.0, 6.0);
    final maxX = (_box.width * (s - 1)) / 2, maxY = (_box.height * (s - 1)) / 2;
    setState(() {
      scale = s;
      offset = s <= 1.01 ? Offset.zero : Offset(o.dx.clamp(-maxX, maxX), o.dy.clamp(-maxY, maxY));
    });
    if (was != (s > 1.01)) widget.onZoom(s > 1.01);
  }

  double _dist() {
    final p = _pts.values.toList();
    return (p[0] - p[1]).distance;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        _box = box.biggest;
        return Listener(
          onPointerDown: (e) {
            _pts[e.pointer] = e.position;
            if (_pts.length == 2) {
              _startDist = _dist();
              _startScale = scale;
            }
          },
          onPointerMove: (e) {
            final prev = _pts[e.pointer];
            _pts[e.pointer] = e.position;
            if (_pts.length >= 2 && _startDist > 0) {
              _set(_startScale * _dist() / _startDist, offset);
            } else if (_pts.length == 1 && scale > 1.01 && prev != null) {
              _set(scale, offset + (e.position - prev));
            }
          },
          onPointerUp: (e) {
            _pts.remove(e.pointer);
            if (_pts.length < 2) _startDist = 0;
          },
          onPointerCancel: (e) {
            _pts.remove(e.pointer);
            if (_pts.length < 2) _startDist = 0;
          },
          child: GestureDetector(
            onTap: widget.onTap,
            onDoubleTap: () => _set(scale > 1.01 ? 1 : 2.5, Offset.zero),
            child: ClipRect(
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.translationValues(offset.dx, offset.dy, 0)..multiply(Matrix4.diagonal3Values(scale, scale, 1)),
                child: Image.network(
                  widget.url,
                  fit: BoxFit.contain,
                  width: box.maxWidth,
                  height: box.maxHeight,
                  gaplessPlayback: true,
                  loadingBuilder: (_, child, p) {
                    if (p == null) return child;
                    final total = p.expectedTotalBytes ?? widget.size;
                    return Center(child: SizedBox(width: 200, child: Bar(fraction: total > 0 ? (p.cumulativeBytesLoaded / total).clamp(0, 0.99) : null, height: 6)));
                  },
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
      });
}

class _VideoView extends StatelessWidget {
  const _VideoView({required this.controller, required this.onFullScreen});
  final VideoPlayerController controller;
  final VoidCallback onFullScreen;
  @override
  Widget build(BuildContext context) {
    final v = controller.value;
    if (v.hasError) {
      return Center(
          child: Padding(padding: const EdgeInsets.all(20), child: Text('This video can\'t play on the phone. Copy it, or open it on the PC.', style: t.small, textAlign: TextAlign.center)));
    }
    if (!v.isInitialized) return const Center(child: CircularProgressIndicator());
    return Column(children: [
      Expanded(
        child: GestureDetector(
          onTap: onFullScreen,
          child: Center(child: AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(controller))),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 12, 8),
        child: Row(children: [
          IconBtn(v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, onTap: () => v.isPlaying ? controller.pause() : controller.play()),
          const SizedBox(width: 8),
          Expanded(
            child: VideoProgressIndicator(controller,
                allowScrubbing: true, padding: const EdgeInsets.symmetric(vertical: 10), colors: VideoProgressColors(playedColor: t.acc, bufferedColor: t.line2, backgroundColor: t.raised2)),
          ),
          const SizedBox(width: 10),
          Text('${fmt.clock(v.position)} / ${fmt.clock(v.duration)}', style: t.small.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ),
    ]);
  }
}

class _TextView extends StatefulWidget {
  const _TextView({required this.url});
  final String url;
  @override
  State<_TextView> createState() => _TextViewState();
}

class _TextViewState extends State<_TextView> {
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
      ? const Center(child: CircularProgressIndicator())
      : SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          padding: const EdgeInsets.all(14),
          child: SelectableText(text!, style: t.mono.copyWith(color: t.text)),
        );
}
