import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/conn.dart';
import '../core/fmt.dart' as fmt;
import '../core/models.dart';
import '../core/store.dart';
import '../core/transfers.dart';
import 'page.dart';
import 'preview_sheet.dart';
import 'shell.dart';
import 'theme.dart';
import 'transfers_sheet.dart';
import 'widgets.dart';

class FilesPage extends StatefulWidget {
  const FilesPage({super.key});
  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  String? path = Store.I.get<String?>('files.path', null);
  Folder? folder;
  Roots? roots;
  bool loading = false;
  String error = '';
  final Set<String> picked = {};
  bool grid = Store.I.get<bool>('files.grid', false);
  double thumb = Store.I.get<num>('files.thumb', 120).toDouble();
  final search = TextEditingController();
  List<FileEntry>? hits;
  SearchLine? searchState;
  StreamSubscription<SearchLine>? _searchSub;
  bool searchRunning = false;
  DateTime? searchStarted;
  int _lastBusy = 0;

  @override
  void initState() {
    super.initState();
    Nav.I.addBack(_back);
    HardwareKeyboard.instance.addHandler(_key);
    Transfers.I.addListener(_transfersChanged);
    _load();
  }

  @override
  void dispose() {
    Nav.I.removeBack(_back);
    HardwareKeyboard.instance.removeHandler(_key);
    Transfers.I.removeListener(_transfersChanged);
    _searchSub?.cancel();
    super.dispose();
  }

  void _transfersChanged() {
    // When copies to the PC finish, show the new files.
    final n = Transfers.I.items.where((t) => t.kind == TransferKind.toPc && t.state == TransferState.done).length;
    if (n != _lastBusy) {
      _lastBusy = n;
      if (path != null) _load(quiet: true);
    }
  }

  bool _key(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted) return false;
    final f = FocusManager.instance.primaryFocus?.context?.widget;
    if (f is EditableText) return false;
    if (HardwareKeyboard.instance.isControlPressed && e.logicalKey == LogicalKeyboardKey.keyZ) {
      _undo(null);
      return true;
    }
    if (e.logicalKey == LogicalKeyboardKey.backspace && path != null) {
      _up();
      return true;
    }
    if (e.character == '+' || e.character == '=') {
      _size(thumb + 20);
      return true;
    }
    if (e.character == '-') {
      _size(thumb - 20);
      return true;
    }
    return false;
  }

  void _size(double v) {
    setState(() => thumb = v.clamp(72, 260));
    Store.I.set('files.thumb', thumb);
  }

  bool _back() {
    if (picked.isNotEmpty) {
      setState(picked.clear);
      return true;
    }
    if (hits != null) {
      _closeSearch();
      return true;
    }
    if (path != null) {
      _up();
      return true;
    }
    return false;
  }

  Future<void> _load({bool quiet = false}) async {
    final api = Conn.I.api;
    if (api == null) return;
    if (!quiet) setState(() => loading = true);
    try {
      if (path == null) {
        roots = await api.roots();
        folder = null;
      } else {
        folder = await api.list(path!);
      }
      error = '';
    } on ApiError catch (e) {
      error = e.message;
      if (e.status == 404 && path != null) {
        // The folder went away or isn't visible: go back to the start.
        path = null;
        Store.I.set('files.path', null);
      }
    }
    if (mounted) setState(() => loading = false);
  }

  void _open(String? p) {
    setState(() {
      path = p;
      picked.clear();
      folder = null;
    });
    Store.I.set('files.path', p);
    _load();
  }

  void _up() {
    final parent = folder?.parent ?? '';
    _open(parent.isEmpty ? null : parent);
  }

  // ---------- Search ----------

  void _search() {
    final q = search.text.trim();
    if (q.isEmpty) return;
    _searchSub?.cancel();
    setState(() {
      hits = [];
      searchState = null;
      searchRunning = true;
      searchStarted = DateTime.now();
    });
    _searchSub = Conn.I.api!.search(path, q).listen((line) {
      if (!mounted) return;
      setState(() {
        if (line.entry != null) hits!.add(line.entry!);
        searchState = line;
        if (line.done) searchRunning = false;
      });
    }, onError: (Object e) {
      if (mounted) setState(() => searchRunning = false);
      Toasts.I.result(false, e.toString());
    }, onDone: () {
      if (mounted) setState(() => searchRunning = false);
    });
  }

  void _stopSearch() {
    _searchSub?.cancel();
    setState(() => searchRunning = false);
  }

  void _closeSearch() {
    _searchSub?.cancel();
    search.clear();
    setState(() {
      hits = null;
      searchRunning = false;
    });
  }

  // ---------- Actions ----------

  Future<void> _sendHere() async {
    final dir = path;
    if (dir == null) return;
    final files = await FilePicker.pickFiles(dialogTitle: 'Send files to the PC');
    for (final f in files) {
      final size = await f.length() ?? 0;
      Transfers.I.sendToPc(f.name, size, dir, () async => f.readAsByteStream());
    }
    if (files.isNotEmpty) Toasts.I.show('Sending ${fmt.plural(files.length, 'file')} to ${folder?.path.split('\\').last ?? 'the PC'}.');
  }

  Future<void> _mkdir() async {
    final name = await askText(context, title: 'New folder', action: 'Make folder', initial: 'New folder');
    if (name == null || name.isEmpty) return;
    final r = await Conn.I.api!.mkdir(path!, name);
    Toasts.I.result(r.ok, r.message);
    await _load(quiet: true);
  }

  Future<void> _undo(String? id) async {
    try {
      final r = await Conn.I.api!.undo(id);
      Toasts.I.result(r.ok, r.message);
      await _load(quiet: true);
    } on ApiError catch (e) {
      Toasts.I.result(false, e.message);
    }
  }

  List<FileEntry> get _pickedEntries => [...?folder?.entries, ...?hits].where((e) => picked.contains(e.path)).toSet().toList();

  Future<void> _copyPicked() async {
    for (final e in _pickedEntries.where((e) => !e.dir)) {
      Transfers.I.copyToPhone(e.path, e.name, e.size);
    }
    Toasts.I.show('Copying ${fmt.plural(_pickedEntries.where((e) => !e.dir).length, 'file')} to the phone\'s Downloads/Tether.');
    setState(picked.clear);
  }

  Future<void> _movePicked() async {
    final dest = await pickPcFolder(context, title: 'Move ${fmt.plural(picked.length, 'item')} to…', start: path);
    if (dest == null) return;
    final r = await Conn.I.api!.move(picked.toList(), dest);
    Toasts.I.result(r.ok, r.message);
    setState(picked.clear);
    await _load(quiet: true);
  }

  Future<void> _recyclePicked() async {
    final items = _pickedEntries;
    final names = items.take(3).map((e) => '"${e.name}"').join(', ') + (items.length > 3 ? ' and ${items.length - 3} more' : '');
    final ok = await confirm(context,
        title: 'Send to the Recycle Bin?',
        text: '$names go${items.length == 1 ? 'es' : ''} to the PC\'s Recycle Bin. Nothing is deleted for good; you can put it back from there.',
        action: 'Send to Recycle Bin',
        danger: true);
    if (!ok) return;
    final r = await Conn.I.api!.recycle(items.map((e) => e.path).toList());
    Toasts.I.result(r.ok, r.message);
    setState(picked.clear);
    await _load(quiet: true);
  }

  void _tap(FileEntry e) {
    if (picked.isNotEmpty) {
      setState(() => picked.contains(e.path) ? picked.remove(e.path) : picked.add(e.path));
      return;
    }
    if (e.dir) {
      if (hits != null) _closeSearch();
      _open(e.path);
    } else {
      final list = hits ?? folder?.entries ?? [e];
      final i = list.indexWhere((x) => x.path == e.path);
      showPreview(context, list, i < 0 ? 0 : i, onChanged: () => _load(quiet: true));
    }
  }

  void _pick(FileEntry e) => setState(() => picked.contains(e.path) ? picked.remove(e.path) : picked.add(e.path));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Conn.I,
        builder: (context, _) {
          if (!Conn.I.online) {
            return PageFrame(section: Section.files, subtitle: 'Browse, copy and tidy your PC\'s files', children: [
              SizedBox(height: 420, child: OfflineNote(section: Section.files)),
            ]);
          }
          final wide = PageFrame.wide(context);
          return PageFrame(
            section: Section.files,
            scroll: false,
            title: hits != null ? 'Search' : path == null ? 'Files' : _lastPart(path!),
            subtitle: hits != null
                ? '"${search.text}" in ${path ?? 'every visible place'}'
                : path == null
                    ? 'Browse, copy and tidy your PC\'s files'
                    : '${fmt.plural(folder?.entries.length ?? 0, 'item')}${(folder?.hidden ?? 0) > 0 ? ' · ${folder!.hidden} hidden' : ''}',
            trailing: [
              IconBtn(Icons.history_rounded, tooltip: 'Moves and renames (undo)', onTap: () => _showMoveLog(context)),
              const SizedBox(width: 6),
              ListenableBuilder(
                listenable: Transfers.I,
                builder: (_, _) => Bouncy(
                  onTap: () => showTransfers(context),
                  tooltip: 'Copies',
                  child: Stack(clipBehavior: Clip.none, children: [
                    IconBtn(Icons.swap_vert_rounded, onTap: () => showTransfers(context)),
                    if (Transfers.I.active.isNotEmpty)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(gradient: t.grad, borderRadius: BorderRadius.circular(9)),
                          child: Text('${Transfers.I.active.length}', style: t.tiny.copyWith(color: t.onAccent)),
                        ),
                      ),
                  ]),
                ),
              ),
            ],
            children: [
              // Search box and the folder trail
              Row(children: [
                Expanded(
                  child: Field(
                    controller: search,
                    focusNode: Nav.I.searchFocus,
                    icon: Icons.search_rounded,
                    hint: path == null ? 'Search every visible place' : 'Search in ${_lastPart(path!)}',
                    onSubmitted: (_) => _search(),
                    suffix: hits != null ? IconBtn(Icons.close_rounded, size: 28, filled: false, onTap: _closeSearch, tooltip: 'Close search') : null,
                  ),
                ),
                if (wide) ...[
                  const SizedBox(width: 8),
                  Btn('Search', onTap: _search, kind: BtnKind.tinted, colour: Section.files.colour),
                ],
              ]),
              const SizedBox(height: 10),
              if (hits == null) _trail(),
              if (hits != null) _searchBar(),
              const SizedBox(height: 8),
              if (picked.isNotEmpty) _pickBar(),
              Expanded(
                child: Builder(builder: (c) {
                  _inset = PageInset.of(c);
                  return _body();
                }),
              ),
            ],
          );
        },
      );

  String _lastPart(String p) {
    final parts = p.split('\\').where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? p : parts.last;
  }

  final _trailScroll = ScrollController();
  double _inset = 0; // how far the list's items sit in from the window's edges

  Widget _trail() {
    // Keep the deepest folder in view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_trailScroll.hasClients) _trailScroll.jumpTo(_trailScroll.position.maxScrollExtent);
    });
    final parts = path == null ? <String>[] : path!.split('\\').where((s) => s.isNotEmpty).toList();
    final crumbs = SizedBox(
      height: 34,
      child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          controller: _trailScroll,
          child: Row(children: [
            _crumb('This PC', Icons.computer_rounded, () => _open(null), path == null),
            for (var i = 0; i < parts.length; i++) ...[
              Icon(Icons.chevron_right_rounded, size: 18, color: t.faint),
              _crumb(parts[i], null, () => _open('${parts.take(i + 1).join('\\')}${i == 0 ? '\\' : ''}'), i == parts.length - 1),
            ],
          ]),
        ),
    );
    if (path == null) return crumbs;
    final actions = <Widget>[
        IconBtn(Icons.arrow_upward_rounded, tooltip: 'Up (Backspace)', onTap: _up, size: 34),
        const SizedBox(width: 6),
        IconBtn(Icons.create_new_folder_rounded, tooltip: 'New folder', onTap: _mkdir, size: 34),
        const SizedBox(width: 6),
        IconBtn(grid ? Icons.view_list_rounded : Icons.grid_view_rounded, tooltip: grid ? 'List' : 'Grid', size: 34, onTap: () {
          setState(() => grid = !grid);
          Store.I.set('files.grid', grid);
        }),
    ];
    final send = Conn.I.isPcWindow
        ? null
        : Btn('Send files here', small: true, icon: Icons.upload_rounded, kind: BtnKind.primary, onTap: _sendHere, tooltip: 'Send files from this phone into this folder');
    // Wide: crumbs and buttons on one line. Phone: crumbs, then the buttons underneath.
    if (PageFrame.wide(context)) {
      return Row(children: [Expanded(child: crumbs), const SizedBox(width: 6), ...actions, if (send != null) ...[const SizedBox(width: 6), send]]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      crumbs,
      const SizedBox(height: 8),
      Row(children: [...actions, const Spacer(), ?send]),
    ]);
  }

  Widget _crumb(String label, IconData? icon, VoidCallback onTap, bool current) => Bouncy(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: current ? Color.lerp(t.raised, Section.files.colour, 0.18) : t.raised, borderRadius: BorderRadius.circular(99)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 15, color: Section.files.colour), const SizedBox(width: 6)],
            Text(label, style: t.small.copyWith(color: current ? t.text : t.sec, fontWeight: FontWeight.w700)),
          ]),
        ),
      );

  Widget _searchBar() {
    final s = searchState;
    final elapsed = s?.elapsed ?? (searchStarted == null ? Duration.zero : DateTime.now().difference(searchStarted!));
    return Card2(
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        Expanded(
          child: searchRunning
              ? Progress(
                  fraction: null,
                  elapsed: elapsed,
                  title: 'Searching',
                  detail: '${fmt.plural(s?.folders ?? 0, 'folder')} looked at · ${fmt.plural(hits?.length ?? 0, 'match', 'matches')}'
                      '${s?.current.isNotEmpty == true ? ' · ${s!.current}' : ''}',
                  unknownNote: 'how many folders there are isn\'t known yet',
                  colour: Section.files.colour,
                  compact: true,
                )
              : Text(
                  'Finished: ${fmt.plural(hits?.length ?? 0, 'match', 'matches')} in ${fmt.plural(s?.folders ?? 0, 'folder')} · took ${fmt.clock(elapsed)}'
                  '${s?.current.isNotEmpty == true ? ' · ${s!.current}' : ''}',
                  style: t.small.copyWith(color: t.text)),
        ),
        const SizedBox(width: 10),
        if (searchRunning) Btn('Stop', small: true, onTap: _stopSearch),
      ]),
    );
  }

  Widget _pickBar() {
    final n = picked.length;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: Color.lerp(t.panel, Section.files.colour, 0.14), borderRadius: BorderRadius.circular(18), border: Border.all(color: Section.files.colour.withValues(alpha: 0.35))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${fmt.plural(n, 'item')} chosen', style: t.label)),
          IconBtn(Icons.close_rounded, filled: false, size: 30, tooltip: 'Clear the choice', onTap: () => setState(picked.clear)),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (!Conn.I.isPcWindow) Btn('Copy to phone', small: true, icon: Icons.download_rounded, onTap: _copyPicked),
          Btn('Move…', small: true, icon: Icons.drive_file_move_rounded, onTap: _movePicked),
          Btn('Recycle', small: true, kind: BtnKind.dangerGhost, icon: Icons.delete_rounded, onTap: _recyclePicked),
        ]),
      ]),
    );
  }

  Widget _body() {
    if (error.isNotEmpty) {
      return Empty(Icons.folder_off_rounded, error, colour: Section.files.colour, action: Btn('Back to the start', onTap: () => _open(null)));
    }
    if (hits != null) {
      if (hits!.isEmpty) return searchRunning ? const SizedBox.shrink() : Empty(Icons.search_off_rounded, 'Nothing matched. Try fewer words.', colour: Section.files.colour);
      return _list(hits!, showFolder: true);
    }
    if (loading && folder == null && roots == null) return const Center(child: CircularProgressIndicator());
    if (path == null) return _roots();
    final f = folder;
    if (f == null) return const Center(child: CircularProgressIndicator());
    if (f.entries.isEmpty) {
      return Empty(Icons.folder_open_rounded, 'This folder is empty.', colour: Section.files.colour,
          action: Conn.I.isPcWindow ? null : Btn('Send files here', kind: BtnKind.primary, icon: Icons.upload_rounded, onTap: _sendHere));
    }
    return RefreshIndicator(onRefresh: () => _load(quiet: true), color: Section.files.colour, child: grid ? _grid(f.entries) : _list(f.entries));
  }

  Widget _roots() {
    final r = roots;
    if (r == null) return const Center(child: CircularProgressIndicator());
    return ListView(padding: EdgeInsets.fromLTRB(_inset, 0, _inset, 24), children: [
      if (r.folders.isNotEmpty) ...[
        Heading('Places'),
        EqualWrap(minWidth: 150, children: [
          for (final f in r.folders)
            Bouncy(
              onTap: () => _open(f.path),
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
                decoration: BoxDecoration(color: t.panel, borderRadius: BorderRadius.circular(18), border: Border.all(color: t.line)),
                child: Row(children: [
                  Bubble(_placeIcon(f.name), Section.files.colour, size: 34),
                  const SizedBox(width: 10),
                  Expanded(child: Text(f.name, style: t.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ]),
              ),
            ),
        ]),
        const SizedBox(height: 16),
      ],
      Heading('Drives'),
      CardFlow(minWidth: 280, children: [
        for (final d in r.drives)
          Card2(
            onTap: d.ready ? () => _open(d.path) : null,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Bubble(d.kind == 'removable' ? Icons.usb_rounded : Icons.storage_rounded, Section.files.colour, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${d.label.isEmpty ? 'Drive' : d.label} (${d.name})', style: t.label),
                    Text(d.ready ? '${fmt.bytes(d.free)} free of ${fmt.bytes(d.total)}' : 'Not connected', style: t.small),
                  ]),
                ),
              ]),
              if (d.ready) ...[
                const SizedBox(height: 10),
                Bar(fraction: d.usedFraction, height: 8, stripes: false, colour: d.usedFraction > 0.9 ? t.warn : Section.files.colour),
              ],
            ]),
          ),
      ]),
    ]);
  }

  IconData _placeIcon(String name) => switch (name.toLowerCase()) {
        'desktop' => Icons.desktop_windows_rounded,
        'documents' => Icons.description_rounded,
        'downloads' => Icons.download_rounded,
        'pictures' => Icons.image_rounded,
        'videos' => Icons.movie_rounded,
        'music' => Icons.music_note_rounded,
        _ => Icons.folder_rounded,
      };

  Widget _list(List<FileEntry> entries, {bool showFolder = false}) => ListView.builder(
        padding: EdgeInsets.fromLTRB(_inset, 0, _inset, 24),
        itemCount: entries.length,
        itemBuilder: (_, i) {
          final e = entries[i];
          final on = picked.contains(e.path);
          return Bouncy(
            scale: 0.985,
            onTap: () => _tap(e),
            onLongPress: () => _pick(e),
            child: Hover(builder: (hover) => AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: on ? Color.lerp(t.panel, t.highlight, 0.17) : hover ? t.raised : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                border: on ? Border.all(color: t.outline, width: t.outlineWidth) : Border.all(color: hover ? t.line2 : Colors.transparent),
              ),
              child: Row(children: [
                Thumb(entry: e, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.name, style: t.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(
                      showFolder
                          ? e.path.substring(0, e.path.length - e.name.length).replaceAll(RegExp(r'\\$'), '')
                          : e.dir
                              ? fmt.date(e.modified)
                              : '${fmt.bytes(e.size)} · ${fmt.date(e.modified)}',
                      style: t.small,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ]),
                ),
                if (picked.isNotEmpty || PageFrame.wide(context))
                  Checkbox(value: on, onChanged: (_) => _pick(e))
                else if (e.dir)
                  Icon(Icons.chevron_right_rounded, color: t.faint),
              ]),
            )),
          );
        },
      );

  Widget _grid(List<FileEntry> entries) => GridView.builder(
        padding: EdgeInsets.fromLTRB(_inset, 0, _inset, 24),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: thumb + 24, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.82),
        itemCount: entries.length,
        itemBuilder: (_, i) {
          final e = entries[i];
          final on = picked.contains(e.path);
          return Bouncy(
            onTap: () => _tap(e),
            onLongPress: () => _pick(e),
            child: Hover(builder: (hover) => AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: on ? Color.lerp(t.panel, t.highlight, 0.17) : hover ? t.raised : t.panel,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: on ? t.outline : hover ? t.line2 : t.line, width: on ? t.outlineWidth : 1),
              ),
              child: Column(children: [
                Expanded(child: Stack(children: [Positioned.fill(child: Thumb(entry: e, size: thumb, fill: true))])),
                const SizedBox(height: 6),
                Text(e.name, style: t.small.copyWith(color: t.text), maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            )),
          );
        },
      );

  void _showMoveLog(BuildContext context) => sheet(context, (c) => _MoveLogSheet(onUndo: (id) async {
        await _undo(id);
        if (c.mounted) Navigator.pop(c);
      }));
}

/// A file's picture: its thumbnail from the PC, or a coloured icon.
class Thumb extends StatelessWidget {
  const Thumb({super.key, required this.entry, this.size = 44, this.fill = false});
  final FileEntry entry;
  final double size;
  final bool fill;
  @override
  Widget build(BuildContext context) {
    final icon = Bubble(fileIcon(entry.ext, entry.dir), fileColour(entry.ext, entry.dir), size: fill ? size * 0.5 : size);
    if (!entry.hasThumb || Conn.I.api == null) return fill ? Center(child: icon) : icon;
    final px = (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(48, 320);
    final img = ClipRRect(
      borderRadius: BorderRadius.circular(fill ? 12 : size * 0.3),
      child: Container(
        color: t.stage,
        width: fill ? null : size,
        height: fill ? null : size,
        child: Image.network(
          Conn.I.api!.thumbUrl(entry.path, size: px),
          fit: fill ? BoxFit.contain : BoxFit.cover,
          gaplessPlayback: true,
          cacheWidth: px,
          errorBuilder: (_, _, _) => Center(child: Icon(fileIcon(entry.ext, entry.dir), color: fileColour(entry.ext, entry.dir), size: size * 0.45)),
        ),
      ),
    );
    return img;
  }
}

class _MoveLogSheet extends StatefulWidget {
  const _MoveLogSheet({required this.onUndo});
  final Future<void> Function(String id) onUndo;
  @override
  State<_MoveLogSheet> createState() => _MoveLogSheetState();
}

class _MoveLogSheetState extends State<_MoveLogSheet> {
  List<MoveLogEntry>? items;
  @override
  void initState() {
    super.initState();
    Conn.I.api!.moveLog().then((v) => mounted ? setState(() => items = v) : null).catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Bubble(Icons.history_rounded, Section.files.colour),
            const SizedBox(width: 12),
            Expanded(child: Text('Moves and renames', style: t.heading)),
          ]),
          const SizedBox(height: 6),
          Text('Everything moved or renamed from Tether, newest first. Undo puts it back. Ctrl+Z undoes the last one.', style: t.small),
          const SizedBox(height: 10),
          Flexible(
            child: items == null
                ? const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))
                : items!.isEmpty
                    ? Padding(padding: const EdgeInsets.all(24), child: Text('Nothing moved yet.', style: t.small))
                    : ListView(shrinkWrap: true, children: [
                        for (final e in items!)
                          Row2(
                            '${e.kind == 'rename' ? 'Renamed' : 'Moved'} ${e.from.split('\\').last}',
                            sub: '${e.kind == 'rename' ? 'to ${e.to.split('\\').last}' : 'to ${e.to}'} · ${fmt.ago(e.time)}',
                            icon: e.kind == 'rename' ? Icons.edit_rounded : Icons.drive_file_move_rounded,
                            trailing: e.undone ? Text('Undone', style: t.tiny) : Btn('Undo', small: true, onTap: () => widget.onUndo(e.id)),
                          ),
                      ]),
          ),
        ]),
      );
}

/// Lets the owner browse PC folders and pick one (for Move and for the share menu).
Future<String?> pickPcFolder(BuildContext context, {required String title, String? start}) =>
    sheet<String>(context, (_) => _FolderPicker(title: title, start: start), wide: true);

class _FolderPicker extends StatefulWidget {
  const _FolderPicker({required this.title, this.start});
  final String title;
  final String? start;
  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  String? path;
  Folder? folder;
  Roots? roots;
  String error = '';

  @override
  void initState() {
    super.initState();
    path = widget.start;
    _load();
  }

  Future<void> _load() async {
    try {
      if (path == null) {
        roots = await Conn.I.api!.roots();
      } else {
        folder = await Conn.I.api!.list(path!);
      }
      error = '';
    } on ApiError catch (e) {
      error = e.message;
    }
    if (mounted) setState(() {});
  }

  void _go(String? p) {
    setState(() {
      path = p;
      folder = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final dirs = folder?.entries.where((e) => e.dir).toList() ?? [];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(widget.title, style: t.heading),
        const SizedBox(height: 6),
        Text(path ?? 'This PC', style: t.mono),
        const SizedBox(height: 10),
        Flexible(
          child: error.isNotEmpty
              ? Text(error, style: t.small.copyWith(color: t.danger))
              : ListView(shrinkWrap: true, children: [
                  if (path != null)
                    Row2('Up one folder', icon: Icons.arrow_upward_rounded, onTap: () => _go((folder?.parent.isEmpty ?? true) ? null : folder!.parent)),
                  if (path == null)
                    for (final p in [...?roots?.folders.map((f) => (f.name, f.path)), ...?roots?.drives.where((d) => d.ready).map((d) => ('${d.label.isEmpty ? 'Drive' : d.label} (${d.name})', d.path))])
                      Row2(p.$1, icon: Icons.folder_rounded, colour: null, onTap: () => _go(p.$2))
                  else
                    for (final d in dirs) Row2(d.name, icon: Icons.folder_rounded, onTap: () => _go(d.path)),
                  if (path != null && dirs.isEmpty && folder != null) Padding(padding: const EdgeInsets.all(12), child: Text('No folders inside.', style: t.small)),
                ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          if (path != null)
            Btn('New folder', small: true, icon: Icons.create_new_folder_rounded, onTap: () async {
              final n = await askText(context, title: 'New folder', action: 'Make folder', initial: 'New folder');
              if (n == null || n.isEmpty) return;
              final r = await Conn.I.api!.mkdir(path!, n);
              Toasts.I.result(r.ok, r.message);
              await _load();
            }),
          const Spacer(),
          Btn('Cancel', kind: BtnKind.ghost, onTap: () => Navigator.pop(context)),
          const SizedBox(width: 8),
          Btn('Choose this folder', kind: BtnKind.primary, onTap: path == null ? null : () => Navigator.pop(context, path)),
        ]),
      ]),
    );
  }
}
