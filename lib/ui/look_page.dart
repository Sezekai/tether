import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'page.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Appearance: background, candy colours, fonts, shapes, saved themes and theme files.
class LookPage extends StatefulWidget {
  const LookPage({super.key});
  @override
  State<LookPage> createState() => _LookPageState();
}

class _LookPageState extends State<LookPage> {
  bool showTokens = false;
  Look get l => Look.I;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Look.I,
        builder: (context, _) => PageFrame(
          section: Section.look,
          subtitle: 'Make Tether look the way you like',
          trailing: [
            Btn('Reset', small: true, kind: BtnKind.dangerGhost, onTap: () async {
              if (await confirm(context, title: 'Reset the look?', text: 'Back to Night candy, Bubblegum, Nunito and Fredoka. Saved themes stay.', action: 'Reset')) l.reset();
            }),
            if (!PageFrame.wide(context)) ...[const SizedBox(width: 6), IconBtn(Icons.close_rounded, onTap: Nav.I.back)],
          ],
          children: [
            CardFlow(minWidth: 420, children: [_themes(), _preview()]),
            const SizedBox(height: 14),
            _card('Background', [
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final b in backgrounds)
                  _swatch(b.name, l.bgId == b.id, [b.value.ground, b.value.panel, b.value.raised2, b.value.sec], () {
                    l.surfaces = b.value;
                    l.bgId = b.id;
                    l.changed();
                  }),
              ]),
              const SizedBox(height: 10),
              Btn(showTokens ? 'Hide every colour' : 'Change every colour…', small: true, kind: BtnKind.ghost, onTap: () => setState(() => showTokens = !showTokens)),
              if (showTokens) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  for (final k in Surfaces.keys)
                    _hexBox(k, l.surfaces.byKey(k), (c) {
                      l.surfaces = l.surfaces.withKey(k, c);
                      l.bgId = 'custom';
                      l.changed();
                    }),
                  _hexBox('ok', l.ok, (c) {
                    l.ok = c;
                    l.changed();
                  }),
                  _hexBox('warn', l.warn, (c) {
                    l.warn = c;
                    l.changed();
                  }),
                  _hexBox('danger', l.danger, (c) {
                    l.danger = c;
                    l.changed();
                  }),
                ]),
                const SizedBox(height: 8),
                _contrastNote(),
              ],
            ]),
            _card('Candy colour', [
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final a in accents)
                  _swatch(a.name, l.accentId == a.id, a.value, () {
                    l.accent = a.value;
                    l.accentId = a.id;
                    l.changed();
                  }, gradient: true),
              ]),
              const SizedBox(height: 12),
              Text('Your own: 1 to 4 colours', style: t.label),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (var i = 0; i < l.accent.length; i++)
                  _hexBox('Stop ${i + 1}', l.accent[i], (c) {
                    l.accent = [...l.accent]..[i] = c;
                    l.accentId = 'custom';
                    l.changed();
                  }),
                if (l.accent.length < 4)
                  IconBtn(Icons.add_rounded, tooltip: 'Add a colour', onTap: () {
                    l.accent = [...l.accent, l.accent.last];
                    l.accentId = 'custom';
                    l.changed();
                  }),
                if (l.accent.length > 1)
                  IconBtn(Icons.remove_rounded, tooltip: 'Remove the last colour', onTap: () {
                    l.accent = [...l.accent]..removeLast();
                    l.accentId = 'custom';
                    l.changed();
                  }),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Text('Direction', style: t.small),
                Expanded(child: Slider(value: l.angle, min: 0, max: 360, onChanged: (v) {
                  l.angle = v;
                  l.changed();
                })),
                Text('${l.angle.round()}°', style: t.nums),
              ]),
              Row(children: [
                Text('Text on the candy', style: t.small),
                const SizedBox(width: 10),
                Seg<String>(value: l.onAccentMode, options: const [('auto', 'Auto'), ('dark', 'Dark'), ('light', 'Light')], onChanged: (v) {
                  l.onAccentMode = v;
                  l.changed();
                }),
                const SizedBox(width: 10),
                Flexible(child: Text('Contrast ${l.accent.map((c) => contrast(c, t.onAccent)).reduce((a, b) => a < b ? a : b).toStringAsFixed(1)}:1', style: t.small.copyWith(color: l.accent.map((c) => contrast(c, t.onAccent)).reduce((a, b) => a < b ? a : b) < 4.5 ? t.warn : t.sec))),
              ]),
            ]),
            _card('Fonts', [
              Text('Text', style: t.label),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final f in Look.fonts)
                  _chip(f, l.font == f, () {
                    l.font = f;
                    l.changed();
                  }, font: f),
              ]),
              const SizedBox(height: 12),
              Text('Headings', style: t.label),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final f in Look.fonts)
                  _chip(f, l.headingFont == f, () {
                    l.headingFont = f;
                    l.changed();
                  }, font: f),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Text('Text size', style: t.label),
                const SizedBox(width: 10),
                Seg<double>(value: l.textSize, options: const [(13, 'Small'), (14, 'Normal'), (15, 'Large'), (16, 'Larger')], onChanged: (v) {
                  l.textSize = v;
                  l.changed();
                }),
              ]),
              const SizedBox(height: 6),
              Text('Segoe UI, Bahnschrift and Calibri come with Windows; on the phone they fall back to the system font.', style: t.tiny),
            ]),
            _card('Shapes and feel', [
              Wrap(spacing: 18, runSpacing: 12, children: [
                _labelled('Corners', Seg<String>(value: l.corners, options: const [('square', 'Square'), ('soft', 'Soft'), ('bubbly', 'Bubbly'), ('round', 'Round')], onChanged: (v) {
                  final (c, p) = Look.cornerPresets[v]!;
                  l
                    ..corners = v
                    ..rControl = c
                    ..rPanel = p
                    ..changed();
                })),
                _labelled('Spacing', Seg<String>(value: l.density, options: const [('snug', 'Snug'), ('cosy', 'Cosy'), ('roomy', 'Roomy')], onChanged: (v) {
                  final (c, r) = Look.densityPresets[v]!;
                  l
                    ..density = v
                    ..hControl = c
                    ..hRow = r
                    ..changed();
                })),
                _labelled('Buttons', Seg<String>(value: l.buttonStyle, options: const [('candy', 'Candy (raised)'), ('flat', 'Flat')], onChanged: (v) {
                  l.buttonStyle = v;
                  l.changed();
                })),
                _labelled('Outline', Seg<double>(value: l.outlineWidth, options: const [(1, '1 px'), (2, '2 px'), (3, '3 px'), (4, '4 px')], onChanged: (v) {
                  l.outlineWidth = v;
                  l.changed();
                })),
              ]),
              const SizedBox(height: 8),
              Row2('Bouncy motion', sub: 'Squishy buttons, breathing dots and moving stripes', trailing: Toggle(l.motion, (v) {
                l.motion = v;
                l.changed();
              })),
            ]),
          ],
        ),
      );

  Widget _card(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Card2(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: t.heading), const SizedBox(height: 12), ...children]),
        ),
      );

  Widget _labelled(String label, Widget w) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: t.small),
        const SizedBox(height: 6),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: w),
      ]);

  Widget _chip(String label, bool on, VoidCallback onTap, {String? font}) => Bouncy(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: on ? Color.lerp(t.raised, t.acc, 0.2) : t.raised,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: on ? t.outline : t.line2, width: on ? t.outlineWidth : 1),
          ),
          child: Text(label, style: t.body.copyWith(fontFamily: font, fontWeight: FontWeight.w600)),
        ),
      );

  Widget _swatch(String name, bool on, List<Color> colours, VoidCallback onTap, {bool gradient = false}) => Bouncy(
        onTap: onTap,
        child: Container(
          width: 128,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: t.raised,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: on ? t.outline : t.line2, width: on ? t.outlineWidth + 0.5 : 1),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              height: 34,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(colors: colours.length == 1 ? [colours.first, colours.first] : colours),
              ),
              clipBehavior: Clip.antiAlias,
              child: gradient ? null : Row(children: [for (final c in colours) Expanded(child: Container(color: c))]),
            ),
            const SizedBox(height: 6),
            Text(name, style: t.small.copyWith(color: t.text, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      );

  Widget _hexBox(String label, Color c, ValueChanged<Color> onChanged) {
    final ctl = TextEditingController(text: toHex(c));
    return SizedBox(
      width: 150,
      child: Row(children: [
        Container(width: 26, height: 26, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(8), border: Border.all(color: t.line2))),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: t.tiny),
            SizedBox(
              height: 30,
              child: TextField(
                controller: ctl,
                style: t.mono.copyWith(color: t.text),
                decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 6)),
                onSubmitted: (v) {
                  final parsed = hex(v, c);
                  if (parsed != c) onChanged(parsed);
                },
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _contrastNote() {
    final worst = [
      ('text', contrast(t.text, t.panel)),
      ('sec', contrast(t.sec, t.panel)),
      ('faint', contrast(t.faint, t.panel)),
    ].where((e) => e.$2 < 4.5).toList();
    if (worst.isEmpty) return Text('All text is easy to read on panels (4.5:1 or better).', style: t.small.copyWith(color: t.ok));
    return Text('Hard to read on panels: ${worst.map((e) => '${e.$1} ${e.$2.toStringAsFixed(1)}:1').join(', ')}. Aim for 4.5:1.', style: t.small.copyWith(color: t.warn));
  }

  Widget _themes() => Card2(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Themes', style: t.heading),
          const SizedBox(height: 10),
          if (l.saved.isEmpty) Text('Save the look you make to switch back to it later, or share it with your other apps.', style: t.small),
          for (final th in l.saved)
            Row2(th['name'] as String? ?? 'Theme',
                icon: Icons.style_rounded,
                colour: l.activeTheme == th['name'] ? Section.look.colour : null,
                onTap: () {
                  l.apply(th);
                  l.activeTheme = th['name'] as String? ?? '';
                  l.changed();
                },
                trailing: Wrap(spacing: 4, children: [
                  IconBtn(Icons.save_rounded, size: 30, tooltip: 'Update with the current look', onTap: () {
                    final i = l.saved.indexOf(th);
                    l.saved[i] = l.toThemeJson(th['name'] as String? ?? 'Theme');
                    l.changed();
                    Toasts.I.show('Updated.', ToastKind.ok);
                  }),
                  IconBtn(Icons.ios_share_rounded, size: 30, tooltip: 'Export', onTap: () => _export(th)),
                  IconBtn(Icons.delete_rounded, size: 30, tooltip: 'Delete', onTap: () async {
                    if (await confirm(context, title: 'Delete "${th['name']}"?', text: 'Only the saved theme goes; the current look stays.', action: 'Delete theme', danger: true)) {
                      l.saved.remove(th);
                      l.changed();
                    }
                  }),
                ])),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Btn('Save as theme…', small: true, kind: BtnKind.primary, icon: Icons.add_rounded, onTap: () async {
              final n = await askText(context, title: 'Save this look', action: 'Save theme', initial: 'My theme');
              if (n == null || n.isEmpty) return;
              l.saved.add(l.toThemeJson(n));
              l.activeTheme = n;
              l.changed();
            }),
            Btn('Import…', small: true, icon: Icons.file_open_rounded, onTap: _import),
            Btn('Export…', small: true, icon: Icons.ios_share_rounded, onTap: () => _export(l.toThemeJson('Tether look'))),
          ]),
        ]),
      );

  Future<void> _import() async {
    final f = await FilePicker.pickFile(dialogTitle: 'Import a theme file', type: FileType.custom, allowedExtensions: ['json']);
    if (f == null) return;
    try {
      final m = jsonDecode(utf8.decode(await f.readAsBytes())) as Map;
      l.apply(m);
      final name = m['name'] as String? ?? 'Imported theme';
      l.saved.add(l.toThemeJson(name));
      l.activeTheme = name;
      l.changed();
      Toasts.I.show('Imported "$name".', ToastKind.ok);
    } catch (e) {
      Toasts.I.result(false, 'That file isn\'t a theme Tether can read.');
    }
  }

  Future<void> _export(Map<String, Object?> th) async {
    final name = (th['name'] as String? ?? 'theme').replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '');
    final bytes = Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(th)));
    await FilePicker.saveFile(dialogTitle: 'Export theme', fileName: '$name.theme.json', bytes: bytes);
  }

  Widget _preview() => Card2(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Preview', style: t.heading),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Btn('Main action', kind: BtnKind.primary, icon: Icons.bolt_rounded, onTap: () {}),
            Btn('Normal', onTap: () {}),
            Btn('Ghost', kind: BtnKind.ghost, onTap: () {}),
            Btn('Remove', kind: BtnKind.dangerGhost, onTap: () {}),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            Pill('Open', colour: t.ok),
            Pill('Opening', colour: Section.apps.colour, pulse: true),
            Pill('Stuck?', colour: t.warn),
            Pill('Failed', colour: t.danger),
            for (final s in Section.values.take(5)) Pill(s.label, colour: s.colour, dot: false),
          ]),
          const SizedBox(height: 12),
          Progress(fraction: 0.62, elapsed: const Duration(seconds: 72), left: const Duration(seconds: 44), title: 'Copying', detail: 'holiday.mp4 · 1.21 GB of 1.95 GB · 11.8 MB/s'),
          const SizedBox(height: 10),
          Row(children: [Checkbox(value: true, onChanged: (_) {}), Text('A tick box', style: t.body), const Spacer(), Toggle(true, (_) {})]),
        ]),
      );
}
