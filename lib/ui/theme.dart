import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Tether's look: "Night candy". Dark plum-ink surfaces, a candy gradient for the main
/// actions, a colour for each section, round chunky shapes and a rounded font.
/// Every value here can be changed on the Appearance screen and saved as a theme.

Color hex(String s, [Color fallback = const Color(0xFFFF00FF)]) {
  var h = s.trim().replaceAll('#', '');
  if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
  if (h.length != 6) return fallback;
  final v = int.tryParse(h, radix: 16);
  return v == null ? fallback : Color(0xFF000000 | v);
}

String toHex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

double luminance(Color c) => c.computeLuminance();
double contrast(Color a, Color b) {
  final la = luminance(a), lb = luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// The surface colours of one background preset.
class Surfaces {
  const Surfaces({
    required this.ground,
    required this.rail,
    required this.panel,
    required this.raised,
    required this.raised2,
    required this.field,
    required this.line,
    required this.line2,
    required this.text,
    required this.sec,
    required this.faint,
    required this.stage,
  });
  final Color ground, rail, panel, raised, raised2, field, line, line2, text, sec, faint, stage;

  static const keys = ['ground', 'rail', 'panel', 'raised', 'raised2', 'field', 'line', 'line2', 'text', 'sec', 'faint', 'stage'];

  Color byKey(String k) => switch (k) {
        'ground' => ground,
        'rail' => rail,
        'panel' => panel,
        'raised' => raised,
        'raised2' => raised2,
        'field' => field,
        'line' => line,
        'line2' => line2,
        'text' => text,
        'sec' => sec,
        'faint' => faint,
        _ => stage,
      };

  Surfaces withKey(String k, Color c) => Surfaces(
        ground: k == 'ground' ? c : ground,
        rail: k == 'rail' ? c : rail,
        panel: k == 'panel' ? c : panel,
        raised: k == 'raised' ? c : raised,
        raised2: k == 'raised2' ? c : raised2,
        field: k == 'field' ? c : field,
        line: k == 'line' ? c : line,
        line2: k == 'line2' ? c : line2,
        text: k == 'text' ? c : text,
        sec: k == 'sec' ? c : sec,
        faint: k == 'faint' ? c : faint,
        stage: k == 'stage' ? c : stage,
      );

  Map<String, String> toJson() => {for (final k in keys) k: toHex(byKey(k))};

  static Surfaces fromJson(Map m, Surfaces fallback) {
    var s = fallback;
    for (final k in keys) {
      if (m[k] is String) s = s.withKey(k, hex(m[k] as String, fallback.byKey(k)));
    }
    return s;
  }
}

class Preset<T> {
  const Preset(this.id, this.name, this.value);
  final String id, name;
  final T value;
}

const nightCandy = Surfaces(
  ground: Color(0xFF120E1E),
  rail: Color(0xFF0D0A17),
  panel: Color(0xFF1B152B),
  raised: Color(0xFF261E3B),
  raised2: Color(0xFF31274B),
  field: Color(0xFF0F0B19),
  line: Color(0xFF342A4C),
  line2: Color(0xFF4A3D69),
  text: Color(0xFFF7F3FF),
  sec: Color(0xFFC2B8E2),
  faint: Color(0xFF9E92C6),
  stage: Color(0xFF09070F),
);

const backgrounds = <Preset<Surfaces>>[
  Preset('night-candy', 'Night candy', nightCandy),
  Preset('midnight-soda', 'Midnight soda', Surfaces(
    ground: Color(0xFF0C1020), rail: Color(0xFF080B17), panel: Color(0xFF131A30), raised: Color(0xFF1B2440), raised2: Color(0xFF243053),
    field: Color(0xFF0A0E1B), line: Color(0xFF26314F), line2: Color(0xFF364570), text: Color(0xFFF0F4FF), sec: Color(0xFFB3C0E4),
    faint: Color(0xFF8E9DC8), stage: Color(0xFF06080F))),
  Preset('berry-jam', 'Berry jam', Surfaces(
    ground: Color(0xFF1A0C16), rail: Color(0xFF130810), panel: Color(0xFF241321), raised: Color(0xFF321A2E), raised2: Color(0xFF41223C),
    field: Color(0xFF150A12), line: Color(0xFF452440), line2: Color(0xFF5E3356), text: Color(0xFFFFF0F8), sec: Color(0xFFE5B9D2),
    faint: Color(0xFFC495B1), stage: Color(0xFF0C050A))),
  Preset('mint-ink', 'Mint ink', Surfaces(
    ground: Color(0xFF09161A), rail: Color(0xFF061013), panel: Color(0xFF0F2026), raised: Color(0xFF152C33), raised2: Color(0xFF1C3941),
    field: Color(0xFF071215), line: Color(0xFF1E3A42), line2: Color(0xFF2B4F59), text: Color(0xFFEFFFFB), sec: Color(0xFFA7D6CC),
    faint: Color(0xFF84B4AA), stage: Color(0xFF040C0E))),
  Preset('cocoa', 'Cocoa', Surfaces(
    ground: Color(0xFF17110E), rail: Color(0xFF110C0A), panel: Color(0xFF211814), raised: Color(0xFF2E221C), raised2: Color(0xFF3B2C24),
    field: Color(0xFF120D0B), line: Color(0xFF3E2F27), line2: Color(0xFF574236), text: Color(0xFFFFF6EF), sec: Color(0xFFE0C7B5),
    faint: Color(0xFFBFA390), stage: Color(0xFF0B0807))),
  Preset('obsidian', 'Obsidian', Surfaces(
    ground: Color(0xFF0A0A0B), rail: Color(0xFF060607), panel: Color(0xFF111113), raised: Color(0xFF19191C), raised2: Color(0xFF232327),
    field: Color(0xFF070708), line: Color(0xFF212125), line2: Color(0xFF2E2E33), text: Color(0xFFECECEE), sec: Color(0xFFA0A0A7),
    faint: Color(0xFF8A8A91), stage: Color(0xFF040405))),
];

const accents = <Preset<List<Color>>>[
  Preset('bubblegum', 'Bubblegum', [Color(0xFF9B7BFF), Color(0xFFFF6FB1), Color(0xFFFFB36B)]),
  Preset('sherbet', 'Sherbet', [Color(0xFFFF8FAB), Color(0xFFFFD166)]),
  Preset('lagoon', 'Lagoon', [Color(0xFF5EF0C2), Color(0xFF6CC8FF)]),
  Preset('grape-soda', 'Grape soda', [Color(0xFFB18CFF), Color(0xFF6CC8FF)]),
  Preset('lime-fizz', 'Lime fizz', [Color(0xFFC6F36B), Color(0xFF5EF0C2)]),
  Preset('sunset', 'Sunset', [Color(0xFFFF6B8B), Color(0xFFFFB36B)]),
  Preset('cotton-candy', 'Cotton candy', [Color(0xFF8FD3FF), Color(0xFFFF9FD8)]),
  Preset('pink', 'Pink', [Color(0xFFFF6FB1)]),
  Preset('grape', 'Grape', [Color(0xFFAB8CFF)]),
  Preset('mint', 'Mint', [Color(0xFF5EF0C2)]),
];

/// Every screen has its own candy colour, used for its icon bubble, its nav bubble and its charts.
enum Section {
  home('Home', Color(0xFFAB8CFF), Icons.home_rounded),
  apps('Apps', Color(0xFF5EF0C2), Icons.apps_rounded),
  files('Files', Color(0xFF6CC8FF), Icons.folder_rounded),
  clipboard('Clipboard', Color(0xFFFFDF6B), Icons.content_paste_rounded),
  system('System', Color(0xFFFF8F6B), Icons.monitor_heart_rounded),
  settings('Settings', Color(0xFFFF8FC8), Icons.tune_rounded),
  look('Look', Color(0xFFFFB36B), Icons.palette_rounded);

  const Section(this.label, this.colour, this.icon);
  final String label;
  final Color colour;
  final IconData icon;
}

/// Colours for groups the owner makes (app tiles get one each, in order).
const candyColours = [
  Color(0xFFAB8CFF), Color(0xFF5EF0C2), Color(0xFFFF6FB1), Color(0xFFFFBF5A), Color(0xFF6CC8FF),
  Color(0xFF7BE38A), Color(0xFFFF8A5C), Color(0xFFD07BFF), Color(0xFF7FD4FF), Color(0xFFF2E05A),
];

/// The whole look, resolved: what widgets read through [Look.I.t].
class Tokens {
  Tokens({
    required this.s,
    required this.accent,
    required this.angle,
    required this.onAccent,
    required this.ok,
    required this.warn,
    required this.danger,
    required this.font,
    required this.headingFont,
    required this.textSize,
    required this.rControl,
    required this.rPanel,
    required this.hControl,
    required this.hRow,
    required this.buttonStyle,
    required this.outline,
    required this.outlineWidth,
    required this.highlight,
    required this.motion,
  });

  final Surfaces s;
  final List<Color> accent;
  final double angle;
  final Color onAccent, ok, warn, danger;
  final String font, headingFont;
  final double textSize, rControl, rPanel, hControl, hRow;
  final String buttonStyle; // candy | flat
  final Color outline, highlight;
  final double outlineWidth;
  final bool motion;

  Color get ground => s.ground;
  Color get rail => s.rail;
  Color get panel => s.panel;
  Color get raised => s.raised;
  Color get raised2 => s.raised2;
  Color get field => s.field;
  Color get line => s.line;
  Color get line2 => s.line2;
  Color get text => s.text;
  Color get sec => s.sec;
  Color get faint => s.faint;
  Color get stage => s.stage;
  Color get acc => accent.first;
  Color get accMid => accent[accent.length ~/ 2];

  Gradient get grad {
    final colours = accent.length == 1 ? [accent.first, accent.first] : accent;
    final r = angle * math.pi / 180;
    return LinearGradient(
      colors: colours,
      begin: Alignment(-math.cos(r), -math.sin(r)),
      end: Alignment(math.cos(r), math.sin(r)),
    );
  }

  Color tint(Color c, double amount, [Color? on]) => Color.lerp(on ?? panel, c, amount)!;

  TextStyle get body => TextStyle(fontFamily: font, fontSize: textSize, color: text, height: 1.35);
  TextStyle get small => TextStyle(fontFamily: font, fontSize: textSize - 1.5, color: sec, height: 1.3);
  TextStyle get tiny => TextStyle(fontFamily: font, fontSize: textSize - 2.5, color: faint, height: 1.25, fontWeight: FontWeight.w600);
  TextStyle get label => TextStyle(fontFamily: font, fontSize: textSize - 0.5, color: text, fontWeight: FontWeight.w700);
  TextStyle get title => TextStyle(fontFamily: headingFont, fontSize: textSize + 11, color: text, fontWeight: FontWeight.w600, height: 1.1);
  TextStyle get heading => TextStyle(fontFamily: headingFont, fontSize: textSize + 3, color: text, fontWeight: FontWeight.w600, height: 1.2);
  TextStyle get big => TextStyle(fontFamily: headingFont, fontSize: textSize + 17, color: text, fontWeight: FontWeight.w600, height: 1.0);
  TextStyle get mono => TextStyle(fontFamily: 'JetBrains Mono', fontSize: textSize - 2, color: sec, height: 1.4);
  TextStyle get nums => body.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}

/// Appearance: the current look, saved themes, and the theme file format shared with the other apps.
class Look extends ChangeNotifier {
  Look._();
  static final Look I = Look._();

  String bgId = 'night-candy';
  Surfaces surfaces = nightCandy;
  String accentId = 'bubblegum';
  List<Color> accent = accents.first.value;
  double angle = 120;
  String onAccentMode = 'auto';
  Color ok = const Color(0xFF6EF0A8), warn = const Color(0xFFFFD166), danger = const Color(0xFFFF6B8B);
  String font = 'Nunito', headingFont = 'Fredoka';
  double textSize = 14;
  String corners = 'bubbly';
  double rControl = 14, rPanel = 24;
  String density = 'cosy';
  double hControl = 38, hRow = 44;
  String buttonStyle = 'candy';
  String outlineColour = '';
  double outlineWidth = 2;
  String highlightColour = '';
  bool motion = true;
  List<Map<String, Object?>> saved = [];
  String activeTheme = '';
  String _file = '';

  late Tokens t = _resolve();

  static const fonts = ['Nunito', 'Fredoka', 'Segoe UI', 'Bahnschrift', 'Calibri'];
  static const cornerPresets = {'square': (4.0, 6.0), 'soft': (10.0, 16.0), 'bubbly': (14.0, 24.0), 'round': (22.0, 30.0)};
  static const densityPresets = {'snug': (32.0, 36.0), 'cosy': (38.0, 44.0), 'roomy': (46.0, 54.0)};

  Color _onAccent() {
    if (onAccentMode == 'dark') return const Color(0xFF16101F);
    if (onAccentMode == 'light') return Colors.white;
    final dark = const Color(0xFF16101F);
    final worstDark = accent.map((c) => contrast(c, dark)).reduce(math.min);
    final worstLight = accent.map((c) => contrast(c, Colors.white)).reduce(math.min);
    return worstDark >= worstLight ? dark : Colors.white;
  }

  Tokens _resolve() => Tokens(
        s: surfaces,
        accent: accent,
        angle: angle,
        onAccent: _onAccent(),
        ok: ok,
        warn: warn,
        danger: danger,
        font: font,
        headingFont: headingFont,
        textSize: textSize,
        rControl: rControl,
        rPanel: rPanel,
        hControl: hControl,
        hRow: hRow,
        buttonStyle: buttonStyle,
        outline: outlineColour.isEmpty ? accent.first : hex(outlineColour),
        outlineWidth: outlineWidth,
        highlight: highlightColour.isEmpty ? accent.first : hex(highlightColour),
        motion: motion,
      );

  void changed() {
    t = _resolve();
    notifyListeners();
    _save();
  }

  void load(String folder) {
    _file = p.join(folder, 'appearance.json');
    try {
      final f = File(_file);
      if (f.existsSync()) {
        final m = jsonDecode(f.readAsStringSync()) as Map;
        if (m['current'] is Map) apply(m['current'] as Map, save: false);
        saved = ((m['saved'] as List?) ?? []).cast<Map>().map((e) => e.cast<String, Object?>()).toList();
        activeTheme = m['active'] as String? ?? '';
      }
    } catch (_) {}
    t = _resolve();
  }

  void _save() {
    if (_file.isEmpty) return;
    try {
      final tmp = File('$_file.tmp');
      tmp.writeAsStringSync(jsonEncode({'current': toThemeJson('Current'), 'saved': saved, 'active': activeTheme}));
      tmp.renameSync(_file);
    } catch (_) {}
  }

  /// The theme file format (*.theme.json): the same as the other apps, plus Tether's own extras.
  Map<String, Object?> toThemeJson(String name) => {
        'version': 1,
        'name': name,
        'background': surfaces.toJson(),
        'states': {'ok': toHex(ok), 'warn': toHex(warn), 'danger': toHex(danger)},
        'accent': {'stops': accent.map(toHex).toList(), 'angle': angle.round(), 'onAccent': onAccentMode},
        'font': {'family': font, 'size': textSize},
        'corners': {'control': rControl, 'panel': rPanel},
        'density': {'control': hControl, 'row': hRow},
        'buttons': {'style': buttonStyle == 'candy' ? 'glow' : 'flat'},
        'outline': {'colour': outlineColour, 'width': outlineWidth},
        'highlight': {'colour': highlightColour},
        'tether': {'background': bgId, 'accent': accentId, 'headingFont': headingFont, 'buttons': buttonStyle, 'corners': corners, 'density': density, 'motion': motion},
      };

  void apply(Map m, {bool save = true}) {
    double n(Object? v, double fallback, double lo, double hi) => v is num ? v.toDouble().clamp(lo, hi) : fallback;
    final tether = (m['tether'] as Map?) ?? {};
    if (m['background'] is Map) surfaces = Surfaces.fromJson(m['background'] as Map, nightCandy);
    bgId = tether['background'] as String? ?? 'custom';
    final st = (m['states'] as Map?) ?? {};
    ok = hex(st['ok'] as String? ?? '', ok);
    warn = hex(st['warn'] as String? ?? '', warn);
    danger = hex(st['danger'] as String? ?? '', danger);
    final a = (m['accent'] as Map?) ?? {};
    final stops = ((a['stops'] as List?) ?? []).whereType<String>().map((s) => hex(s)).take(4).toList();
    if (stops.isNotEmpty) accent = stops;
    angle = n(a['angle'], angle, 0, 360);
    onAccentMode = const ['auto', 'dark', 'light'].contains(a['onAccent']) ? a['onAccent'] as String : 'auto';
    accentId = tether['accent'] as String? ?? 'custom';
    final f = (m['font'] as Map?) ?? {};
    font = fonts.contains(f['family']) ? f['family'] as String : 'Nunito';
    textSize = n(f['size'], 14, 11, 18);
    headingFont = fonts.contains(tether['headingFont']) ? tether['headingFont'] as String : 'Fredoka';
    final c = (m['corners'] as Map?) ?? {};
    rControl = n(c['control'], rControl, 0, 24);
    rPanel = n(c['panel'], rPanel, 0, 32);
    corners = tether['corners'] as String? ?? 'custom';
    final d = (m['density'] as Map?) ?? {};
    hControl = n(d['control'], hControl, 28, 56);
    hRow = n(d['row'], hRow, 28, 64);
    density = tether['density'] as String? ?? 'custom';
    buttonStyle = tether['buttons'] as String? ?? ((m['buttons'] as Map?)?['style'] == 'flat' ? 'flat' : 'candy');
    final o = (m['outline'] as Map?) ?? {};
    outlineColour = o['colour'] as String? ?? '';
    outlineWidth = n(o['width'], 2, 1, 4);
    highlightColour = ((m['highlight'] as Map?)?['colour'] as String?) ?? '';
    motion = tether['motion'] as bool? ?? true;
    t = _resolve();
    if (save) changed();
  }

  void reset() {
    bgId = 'night-candy';
    surfaces = nightCandy;
    accentId = 'bubblegum';
    accent = accents.first.value;
    angle = 120;
    onAccentMode = 'auto';
    ok = const Color(0xFF6EF0A8);
    warn = const Color(0xFFFFD166);
    danger = const Color(0xFFFF6B8B);
    font = 'Nunito';
    headingFont = 'Fredoka';
    textSize = 14;
    corners = 'bubbly';
    rControl = 14;
    rPanel = 24;
    density = 'cosy';
    hControl = 38;
    hRow = 44;
    buttonStyle = 'candy';
    outlineColour = '';
    outlineWidth = 2;
    highlightColour = '';
    motion = true;
    activeTheme = '';
    changed();
  }

  ThemeData get material {
    final tt = t;
    return ThemeData(
      brightness: luminance(tt.ground) < 0.3 ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: tt.ground,
      fontFamily: tt.font,
      canvasColor: tt.panel,
      colorScheme: ColorScheme.dark(
        primary: tt.acc,
        secondary: tt.accMid,
        surface: tt.panel,
        onSurface: tt.text,
        onPrimary: tt.onAccent,
        error: tt.danger,
      ),
      splashFactory: InkSparkle.splashFactory,
      textSelectionTheme: TextSelectionThemeData(cursorColor: tt.acc, selectionColor: tt.acc.withValues(alpha: 0.35), selectionHandleColor: tt.acc),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: tt.raised2, borderRadius: BorderRadius.circular(10), border: Border.all(color: tt.line2)),
        textStyle: tt.small.copyWith(color: tt.text),
        waitDuration: const Duration(milliseconds: 400),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(tt.line2),
        radius: const Radius.circular(8),
        thickness: const WidgetStatePropertyAll(6),
      ),
      sliderTheme: SliderThemeData(activeTrackColor: tt.acc, thumbColor: tt.acc, inactiveTrackColor: tt.raised2, overlayColor: tt.acc.withValues(alpha: 0.15)),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? tt.onAccent : tt.sec),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? tt.acc : tt.raised2),
        trackOutlineColor: WidgetStatePropertyAll(tt.line2),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? tt.acc : Colors.transparent),
        checkColor: WidgetStatePropertyAll(tt.onAccent),
        side: BorderSide(color: tt.line2, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: tt.acc),
      dividerColor: tt.line,
      iconTheme: IconThemeData(color: tt.sec, size: 20),
    );
  }
}
