import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/fmt.dart' as fmt;
import 'theme.dart';

Tokens get t => Look.I.t;

/// Squishes a little when pressed: the playful touch on every tappable thing.
class Bouncy extends StatefulWidget {
  const Bouncy({super.key, required this.child, this.onTap, this.onLongPress, this.scale = 0.96, this.tooltip});
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final double scale;
  final String? tooltip;
  @override
  State<Bouncy> createState() => _BouncyState();
}

class _BouncyState extends State<Bouncy> {
  bool _down = false;
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    Widget w = AnimatedScale(
      scale: _down ? widget.scale : (_hover && enabled ? 1.015 : 1),
      duration: Duration(milliseconds: t.motion ? 120 : 0),
      curve: Curves.easeOutBack,
      child: widget.child,
    );
    if (enabled) {
      w = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _down = true),
          onTapUp: (_) => setState(() => _down = false),
          onTapCancel: () => setState(() => _down = false),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: w,
        ),
      );
    }
    if (widget.tooltip != null) w = Tooltip(message: widget.tooltip!, child: w);
    return w;
  }
}

enum BtnKind { primary, normal, ghost, danger, dangerGhost, tinted }

/// Buttons. The primary one is the candy gradient with a chunky bottom edge, like a sweet you can press.
class Btn extends StatelessWidget {
  const Btn(this.label,
      {super.key, this.icon, this.onTap, this.kind = BtnKind.normal, this.colour, this.small = false, this.busy = false, this.expand = false, this.tooltip});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final BtnKind kind;
  final Color? colour;
  final bool small, busy, expand;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final h = small ? t.hControl - 8 : t.hControl;
    final enabled = onTap != null && !busy;
    Color fg;
    BoxDecoration deco;
    final r = BorderRadius.circular(h / 2);
    final candy = t.buttonStyle == 'candy';
    switch (kind) {
      case BtnKind.primary:
        fg = t.onAccent;
        deco = BoxDecoration(
          gradient: t.grad,
          borderRadius: r,
          boxShadow: candy ? [BoxShadow(color: Color.lerp(t.accMid, Colors.black, 0.45)!, offset: const Offset(0, 3))] : null,
        );
      case BtnKind.tinted:
        final c = colour ?? t.acc;
        fg = c;
        deco = BoxDecoration(
          color: Color.lerp(t.raised, c, 0.16),
          borderRadius: r,
          border: Border.all(color: c.withValues(alpha: 0.35)),
        );
      case BtnKind.ghost:
        fg = colour ?? t.sec;
        deco = BoxDecoration(borderRadius: r);
      case BtnKind.danger:
        fg = Colors.white;
        deco = BoxDecoration(
          color: t.danger,
          borderRadius: r,
          boxShadow: candy ? [BoxShadow(color: Color.lerp(t.danger, Colors.black, 0.45)!, offset: const Offset(0, 3))] : null,
        );
      case BtnKind.dangerGhost:
        fg = t.danger;
        deco = BoxDecoration(borderRadius: r, border: Border.all(color: t.danger.withValues(alpha: 0.4)));
      case BtnKind.normal:
        fg = colour ?? t.text;
        deco = BoxDecoration(
          color: t.raised2,
          borderRadius: r,
          border: Border.all(color: t.line2),
          boxShadow: candy ? [BoxShadow(color: Color.lerp(t.raised2, Colors.black, 0.55)!, offset: const Offset(0, 2))] : null,
        );
    }
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy)
          SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2.4, color: fg))
        else if (icon != null)
          Icon(icon, size: small ? 16 : 18, color: fg),
        if ((icon != null || busy) && label.isNotEmpty) SizedBox(width: small ? 6 : 8),
        if (label.isNotEmpty)
          Flexible(
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: t.font, fontSize: small ? t.textSize - 1 : t.textSize, fontWeight: FontWeight.w700, color: fg)),
          ),
      ],
    );
    return Opacity(
      opacity: enabled || busy ? 1 : 0.45,
      child: Bouncy(
        onTap: enabled ? onTap : null,
        tooltip: tooltip,
        child: Container(
          height: h,
          padding: EdgeInsets.symmetric(horizontal: label.isEmpty ? 0 : (small ? 12 : 18)),
          width: label.isEmpty ? h : null,
          decoration: deco,
          child: content,
        ),
      ),
    );
  }
}

/// A round icon-only button.
class IconBtn extends StatelessWidget {
  const IconBtn(this.icon, {super.key, this.onTap, this.tooltip, this.colour, this.size = 36, this.filled = true});
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color? colour;
  final double size;
  final bool filled;
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: Bouncy(
          onTap: onTap,
          tooltip: tooltip,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(color: filled ? t.raised2 : null, shape: BoxShape.circle),
            child: Icon(icon, size: size * 0.5, color: colour ?? t.sec),
          ),
        ),
      );
}

/// A coloured bubble holding an icon: the section's badge, an app's tile, a stat card's mark.
class Bubble extends StatelessWidget {
  const Bubble(this.icon, this.colour, {super.key, this.size = 40, this.child});
  final IconData icon;
  final Color colour;
  final double size;
  final Widget? child;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Color.lerp(t.panel, colour, 0.2),
          borderRadius: BorderRadius.circular(size * 0.34),
          border: Border.all(color: colour.withValues(alpha: 0.32), width: 1.2),
        ),
        alignment: Alignment.center,
        child: child ?? Icon(icon, color: colour, size: size * 0.52),
      );
}

/// A rounded card. A tint colour gives it a soft wash of that colour.
class Card2 extends StatelessWidget {
  const Card2({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.tint, this.onTap, this.selected = false, this.margin});
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets? margin;
  final Color? tint;
  final VoidCallback? onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final box = Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: tint == null ? t.panel : Color.lerp(t.panel, tint, 0.09),
        gradient: tint == null
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color.lerp(t.panel, tint, 0.16)!, t.panel],
              ),
        borderRadius: BorderRadius.circular(t.rPanel),
        border: Border.all(
            color: selected ? t.outline : (tint == null ? t.line : tint!.withValues(alpha: 0.22)), width: selected ? t.outlineWidth : 1),
      ),
      child: child,
    );
    return onTap == null ? box : Bouncy(onTap: onTap, scale: 0.98, child: box);
  }
}

/// The big friendly screen heading: section bubble, title and one line on what the screen does.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.section, this.subtitle, {super.key, this.title, this.trailing});
  final Section section;
  final String? title;
  final String subtitle;
  final List<Widget>? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          children: [
            Bubble(section.icon, section.colour, size: 46),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Long names shrink to fit rather than being cut off.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(title ?? section.label, style: t.title, maxLines: 1),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: t.small, maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            ...?trailing,
          ],
        ),
      );
}

/// A small rounded label with an optional dot ("● Open", "Closed").
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.colour, this.dot = true, this.pulse = false, this.icon});
  final String text;
  final Color? colour;
  final bool dot, pulse;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final c = colour ?? t.faint;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Color.lerp(t.panel, c, 0.15),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: c.withValues(alpha: 0.3)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 13, color: c), const SizedBox(width: 5)],
        if (dot && icon == null) ...[pulse ? PulseDot(c) : Dot(c), const SizedBox(width: 6)],
        Flexible(child: Text(text, style: t.tiny.copyWith(color: c, fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis)),
      ]),
    );
  }
}

class Dot extends StatelessWidget {
  const Dot(this.colour, {super.key, this.size = 8});
  final Color colour;
  final double size;
  @override
  Widget build(BuildContext context) =>
      Container(width: size, height: size, decoration: BoxDecoration(color: colour, shape: BoxShape.circle));
}

/// A dot that softly breathes, for "something is happening right now".
class PulseDot extends StatefulWidget {
  const PulseDot(this.colour, {super.key, this.size = 8});
  final Color colour;
  final double size;
  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!t.motion) return Dot(widget.colour, size: widget.size);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          Transform.scale(
            scale: 1 + _c.value * 1.6,
            child: Dot(widget.colour.withValues(alpha: (1 - _c.value) * 0.5), size: widget.size),
          ),
          Dot(widget.colour, size: widget.size),
        ]),
      ),
    );
  }
}

/// The progress display every task and copy uses: bar, %, elapsed, time left, and proof it's moving.
class Progress extends StatelessWidget {
  const Progress({
    super.key,
    required this.fraction,
    required this.elapsed,
    this.left,
    this.title,
    this.detail,
    this.stalled = false,
    this.colour,
    this.compact = false,
    this.unknownNote = 'size not known yet',
  });
  final double? fraction; // null: unknown, a sliding bar
  final Duration elapsed;
  final Duration? left;
  final String? title, detail;
  final bool stalled, compact;
  final Color? colour;
  final String unknownNote;

  @override
  Widget build(BuildContext context) {
    final pct = fraction == null ? null : (fraction! * 100).floor().clamp(0, 100);
    final timeText = StringBuffer('${fmt.clock(elapsed)} elapsed · ');
    if (stalled) {
      timeText.write('no progress for a while, the log shows what\'s running');
    } else if (fraction == null) {
      timeText.write(unknownNote);
    } else if (left == null) {
      timeText.write('working out time left…');
    } else {
      timeText.write(fmt.left(left!));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null || detail != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              if (title != null) Flexible(child: Text(title!, style: t.label, overflow: TextOverflow.ellipsis)),
              if (detail != null) ...[
                const SizedBox(width: 8),
                Expanded(child: Text(detail!, style: t.small, overflow: TextOverflow.ellipsis)),
              ],
            ]),
          ),
        Row(children: [
          Expanded(child: Bar(fraction: fraction, height: compact ? 8 : 12, colour: colour)),
          const SizedBox(width: 10),
          SizedBox(
            width: 44,
            child: Text(pct == null ? '…' : '$pct%', textAlign: TextAlign.right, style: t.nums.copyWith(fontWeight: FontWeight.w800)),
          ),
        ]),
        const SizedBox(height: 5),
        Text(timeText.toString(),
            style: t.small.copyWith(color: stalled ? t.warn : t.sec, fontFeatures: const [FontFeature.tabularFigures()])),
      ],
    );
  }
}

/// A chunky rounded bar with moving candy stripes while it runs. Unknown size: a sliding blob.
class Bar extends StatefulWidget {
  const Bar({super.key, required this.fraction, this.height = 12, this.colour, this.stripes = true});
  final double? fraction;
  final double height;
  final Color? colour;
  final bool stripes;
  @override
  State<Bar> createState() => _BarState();
}

class _BarState extends State<Bar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: widget.height,
        width: double.infinity,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(
            painter: _BarPainter(widget.fraction, t.motion ? _c.value : 0, widget.colour, widget.stripes),
          ),
        ),
      );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.f, this.phase, this.colour, this.stripes);
  final double? f;
  final double phase;
  final Color? colour;
  final bool stripes;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = t.raised2);
    Rect fill;
    if (f == null) {
      final w = size.width * 0.28;
      final x = (size.width + w) * (phase) - w;
      fill = Rect.fromLTWH(x.clamp(0, size.width), 0, (math.min(x + w, size.width) - math.max(x, 0)).clamp(0, size.width), size.height);
    } else {
      fill = Rect.fromLTWH(0, 0, size.width * f!.clamp(0, 1), size.height);
    }
    if (fill.width <= 0) return;
    final rr = RRect.fromRectAndRadius(fill, r);
    final paint = Paint();
    if (colour != null) {
      paint.color = colour!;
    } else {
      paint.shader = t.grad.createShader(Offset.zero & size);
    }
    canvas.drawRRect(rr, paint);
    if (stripes && f != null && f! < 1 && size.height >= 8) {
      canvas.save();
      canvas.clipRRect(rr);
      final sp = Paint()..color = Colors.white.withValues(alpha: 0.16);
      final step = size.height * 1.6;
      for (double x = -step * 2 + phase * step * 2; x < fill.right; x += step * 2) {
        final path = Path()
          ..moveTo(x, size.height)
          ..lineTo(x + step, 0)
          ..lineTo(x + step * 2, 0)
          ..lineTo(x + step, size.height)
          ..close();
        canvas.drawPath(path, sp);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _BarPainter old) => old.f != f || old.phase != phase || old.colour != colour;
}

/// A soft little line chart with a filled area underneath.
class Sparkline extends StatelessWidget {
  const Sparkline(this.values, {super.key, required this.colour, this.max, this.second, this.height = 56});
  final List<double> values;
  final List<double>? second;
  final Color colour;
  final double? max;
  final double height;
  @override
  Widget build(BuildContext context) =>
      SizedBox(height: height, child: CustomPaint(size: Size.infinite, painter: _SparkPainter(values, second, colour, max)));
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.v, this.v2, this.colour, this.max);
  final List<double> v;
  final List<double>? v2;
  final Color colour;
  final double? max;
  @override
  void paint(Canvas canvas, Size size) {
    final all = [...v, ...?v2];
    final top = max ?? (all.isEmpty ? 1 : math.max(all.reduce(math.max), 1));
    void line(List<double> vals, Color c, bool fill) {
      if (vals.length < 2) return;
      const n = 60;
      final dx = size.width / (n - 1);
      final start = n - vals.length;
      final path = Path();
      for (var i = 0; i < vals.length; i++) {
        final x = (start + i) * dx;
        final y = size.height - (vals[i] / top).clamp(0, 1) * (size.height - 4) - 2;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          final px = (start + i - 1) * dx;
          final py = size.height - (vals[i - 1] / top).clamp(0, 1) * (size.height - 4) - 2;
          path.cubicTo(px + dx / 2, py, x - dx / 2, y, x, y);
        }
      }
      if (fill) {
        final area = Path.from(path)
          ..lineTo(size.width, size.height)
          ..lineTo(start * dx, size.height)
          ..close();
        canvas.drawPath(
            area,
            Paint()
              ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: 0.35), c.withValues(alpha: 0.0)])
                  .createShader(Offset.zero & size));
      }
      canvas.drawPath(
          path,
          Paint()
            ..color = c
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round);
    }

    line(v, colour, true);
    if (v2 != null) line(v2!, Color.lerp(colour, Colors.white, 0.45)!, false);
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => true;
}

/// "Nothing here yet" with one friendly sentence and the button that fills it.
class Empty extends StatelessWidget {
  const Empty(this.icon, this.text, {super.key, this.action, this.colour});
  final IconData icon;
  final String text;
  final Widget? action;
  final Color? colour;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Bubble(icon, colour ?? t.faint, size: 56),
            const SizedBox(height: 14),
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: Text(text, textAlign: TextAlign.center, style: t.body.copyWith(color: t.sec))),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ]),
        ),
      );
}

/// A row with a label, an explanation and a control on the right (settings, sheets).
class Row2 extends StatelessWidget {
  const Row2(this.label, {super.key, this.sub, this.trailing, this.onTap, this.icon, this.colour, this.stack = false});
  final String label;
  final String? sub;
  final Widget? trailing;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? colour;

  /// Puts the trailing buttons under the text when the row is narrow (phone), instead of squeezing the text.
  final bool stack;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final tr = trailing;
        // Wide trailing controls (several buttons, or a long label) go under the text on a narrow screen.
        final wideTrailing = stack || tr is Wrap || tr is Row || (tr is Btn && tr.label.length > 8);
        final under = wideTrailing && tr != null && box.maxWidth < 520;
        final text = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: t.label.copyWith(color: colour ?? t.text)),
          if (sub != null && sub!.isNotEmpty) ...[const SizedBox(height: 2), Text(sub!, style: t.small)],
          if (under) ...[const SizedBox(height: 8), trailing!],
        ]);
        final row = Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(crossAxisAlignment: under ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
            if (icon != null) ...[
              Padding(padding: EdgeInsets.only(top: under ? 1 : 0), child: Icon(icon, color: colour ?? t.sec, size: 20)),
              const SizedBox(width: 12),
            ],
            Expanded(child: text),
            if (trailing != null && !under) ...[const SizedBox(width: 12), trailing!],
          ]),
        );
        return onTap == null ? row : Bouncy(onTap: onTap, scale: 0.985, child: row);
      });
}

class Toggle extends StatelessWidget {
  const Toggle(this.value, this.onChanged, {super.key});
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => Switch(value: value, onChanged: onChanged);
}

/// A choice of a few options, as candy chips that wrap onto the next line when space runs out
/// (so no label is ever cut off on a narrow phone).
class Seg<T> extends StatelessWidget {
  const Seg({super.key, required this.value, required this.options, required this.onChanged, this.colour});
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  final Color? colour;
  @override
  Widget build(BuildContext context) {
    final c = colour ?? t.acc;
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final (v, label) in options)
        Bouncy(
          onTap: () => onChanged(v),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            constraints: const BoxConstraints(minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: v == value ? Color.lerp(t.raised2, c, 0.28) : t.field,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: v == value ? c.withValues(alpha: 0.7) : t.line2, width: v == value ? 1.5 : 1),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (v == value) ...[Icon(Icons.check_rounded, size: 15, color: c), const SizedBox(width: 5)],
              Flexible(child: Text(label, style: t.small.copyWith(color: v == value ? t.text : t.sec, fontWeight: FontWeight.w700))),
            ]),
          ),
        ),
    ]);
  }
}

/// A rounded text box.
class Field extends StatelessWidget {
  const Field({super.key, this.controller, this.hint, this.onChanged, this.onSubmitted, this.icon, this.focusNode, this.autofocus = false,
      this.keyboardType, this.mono = false, this.maxLines = 1, this.suffix, this.textAlign = TextAlign.start, this.style});
  final TextEditingController? controller;
  final String? hint;
  final ValueChanged<String>? onChanged, onSubmitted;
  final IconData? icon;
  final FocusNode? focusNode;
  final bool autofocus, mono;
  final TextInputType? keyboardType;
  final int? maxLines;
  final Widget? suffix;
  final TextAlign textAlign;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) => Container(
        constraints: BoxConstraints(minHeight: t.hControl),
        decoration: BoxDecoration(color: t.field, borderRadius: BorderRadius.circular(t.rControl), border: Border.all(color: t.line2)),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          if (icon != null) ...[Icon(icon, size: 18, color: t.faint), const SizedBox(width: 8)],
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              autofocus: autofocus,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              keyboardType: keyboardType,
              maxLines: maxLines,
              minLines: 1,
              textAlign: textAlign,
              style: style ?? (mono ? t.mono.copyWith(color: t.text, fontSize: t.textSize - 1) : t.body),
              cursorColor: t.acc,
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: t.body.copyWith(color: t.faint),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
          ),
          ?suffix,
        ]),
      );
}

class KeyCap extends StatelessWidget {
  const KeyCap(this.k, {super.key});
  final String k;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: t.raised,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: t.line2),
          boxShadow: [BoxShadow(color: t.line2, offset: const Offset(0, 2))],
        ),
        child: Text(k, style: t.mono.copyWith(color: t.text, fontSize: t.textSize - 2.5)),
      );
}

// ---------- Dialogs, sheets and toasts ----------

/// An in-app question with the action named on its button. Enter confirms, Esc cancels.
Future<bool> confirm(BuildContext context,
    {required String title, required String text, required String action, bool danger = false, String cancel = 'Cancel'}) async {
  final r = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black54,
    builder: (c) => _Dialog(
      title: title,
      body: Text(text, style: t.body.copyWith(color: t.sec)),
      actions: [
        Btn(cancel, kind: BtnKind.ghost, onTap: () => Navigator.pop(c, false)),
        Btn(action, kind: danger ? BtnKind.danger : BtnKind.primary, onTap: () => Navigator.pop(c, true)),
      ],
      onEnter: () => Navigator.pop(c, true),
    ),
  );
  return r ?? false;
}

/// Asks for a line of text (a name, a folder).
Future<String?> askText(BuildContext context,
    {required String title, String text = '', String initial = '', required String action, String? hint, bool selectStem = false}) async {
  final ctl = TextEditingController(text: initial);
  if (selectStem && initial.contains('.')) {
    ctl.selection = TextSelection(baseOffset: 0, extentOffset: initial.lastIndexOf('.'));
  } else {
    ctl.selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  }
  return showDialog<String>(
    context: context,
    barrierColor: Colors.black54,
    builder: (c) => _Dialog(
      title: title,
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (text.isNotEmpty) ...[Text(text, style: t.body.copyWith(color: t.sec)), const SizedBox(height: 12)],
        Field(controller: ctl, autofocus: true, hint: hint, onSubmitted: (v) => Navigator.pop(c, v.trim())),
      ]),
      actions: [
        Btn('Cancel', kind: BtnKind.ghost, onTap: () => Navigator.pop(c)),
        Btn(action, kind: BtnKind.primary, onTap: () => Navigator.pop(c, ctl.text.trim())),
      ],
    ),
  );
}

class _Dialog extends StatelessWidget {
  const _Dialog({required this.title, required this.body, required this.actions, this.onEnter});
  final String title;
  final Widget body;
  final List<Widget> actions;
  final VoidCallback? onEnter;
  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.enter): ?onEnter},
        child: Focus(
          autofocus: true,
          child: Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
                decoration: BoxDecoration(
                  color: t.panel,
                  borderRadius: BorderRadius.circular(t.rPanel),
                  border: Border.all(color: t.line2),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 40, offset: Offset(0, 18))],
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  Text(title, style: t.heading),
                  const SizedBox(height: 10),
                  body,
                  const SizedBox(height: 18),
                  Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: actions),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// A sheet that slides up from the bottom (phone) or appears in the middle (PC).
Future<T?> sheet<T>(BuildContext context, Widget Function(BuildContext) builder, {bool wide = false}) {
  final desktop = MediaQuery.sizeOf(context).width > 720;
  if (desktop) {
    return showDialog<T>(
      context: context,
      barrierColor: Colors.black54,
      builder: (c) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 760 : 520, maxHeight: MediaQuery.sizeOf(c).height * 0.88),
          child: Container(
            decoration: BoxDecoration(
              color: t.panel,
              borderRadius: BorderRadius.circular(t.rPanel),
              border: Border.all(color: t.line2),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 40, offset: Offset(0, 18))],
            ),
            clipBehavior: Clip.antiAlias,
            child: builder(c),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: t.panel,
    barrierColor: Colors.black54,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(t.rPanel + 4))),
    builder: (c) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.92),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 44, height: 5, margin: const EdgeInsets.only(top: 10, bottom: 4), decoration: BoxDecoration(color: t.line2, borderRadius: BorderRadius.circular(9))),
        Flexible(child: builder(c)),
      ]),
    ),
  );
}

enum ToastKind { ok, error, info }

/// Short messages that pop up and go away by themselves.
class Toasts extends ChangeNotifier {
  Toasts._();
  static final Toasts I = Toasts._();
  final List<(int, String, ToastKind)> items = [];
  int _n = 0;

  void show(String text, [ToastKind kind = ToastKind.info]) {
    final id = _n++;
    items.add((id, text, kind));
    if (items.length > 3) items.removeAt(0);
    notifyListeners();
    Timer(Duration(milliseconds: kind == ToastKind.error ? 7000 : 4200), () {
      items.removeWhere((e) => e.$1 == id);
      notifyListeners();
    });
  }

  void result(bool ok, String message) => show(message, ok ? ToastKind.ok : ToastKind.error);
}

class ToastLayer extends StatelessWidget {
  const ToastLayer({super.key, this.bottom = 20});
  final double bottom;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Toasts.I,
        builder: (_, _) => Positioned(
          right: 16,
          left: MediaQuery.sizeOf(context).width > 720 ? null : 16,
          bottom: bottom,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (id, text, kind) in Toasts.I.items)
                TweenAnimationBuilder<double>(
                  key: ValueKey(id),
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
                  builder: (_, v, child) => Transform.translate(offset: Offset(0, (1 - v) * 20), child: Opacity(opacity: v.clamp(0, 1), child: child)),
                  child: Container(
                    margin: const EdgeInsets.only(top: 8),
                    constraints: const BoxConstraints(maxWidth: 420),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: t.raised,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: t.line2),
                      boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 18, offset: Offset(0, 8))],
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(
                          switch (kind) {
                            ToastKind.ok => Icons.check_circle_rounded,
                            ToastKind.error => Icons.error_rounded,
                            ToastKind.info => Icons.info_rounded,
                          },
                          size: 20,
                          color: switch (kind) { ToastKind.ok => t.ok, ToastKind.error => t.danger, ToastKind.info => t.acc }),
                      const SizedBox(width: 10),
                      Flexible(child: Text(text, style: t.body)),
                    ]),
                  ),
                ),
            ],
          ),
        ),
      );
}

/// A section heading inside a screen.
class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.trailing, this.sub});
  final String text;
  final String? sub;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 10),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(text, style: t.heading),
              if (sub != null) Text(sub!, style: t.small),
            ]),
          ),
          ?trailing,
        ]),
      );
}

/// Icon for a file by its kind.
IconData fileIcon(String ext, bool dir) {
  if (dir) return Icons.folder_rounded;
  const img = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'avif', 'heic', 'jfif'};
  const vid = {'mp4', 'm4v', 'webm', 'mkv', 'mov', 'avi', 'wmv'};
  const aud = {'mp3', 'm4a', 'flac', 'wav', 'ogg', 'opus', 'aac'};
  const arc = {'zip', 'rar', '7z', 'cbz', 'cbr', 'tar', 'gz'};
  if (img.contains(ext)) return Icons.image_rounded;
  if (vid.contains(ext)) return Icons.movie_rounded;
  if (aud.contains(ext)) return Icons.music_note_rounded;
  if (arc.contains(ext)) return Icons.inventory_2_rounded;
  if (ext == 'pdf') return Icons.picture_as_pdf_rounded;
  if (ext == 'exe' || ext == 'msi' || ext == 'lnk') return Icons.terminal_rounded;
  if ({'doc', 'docx', 'odt', 'rtf', 'txt', 'md'}.contains(ext)) return Icons.description_rounded;
  if ({'xls', 'xlsx', 'csv'}.contains(ext)) return Icons.table_chart_rounded;
  return Icons.insert_drive_file_rounded;
}

Color fileColour(String ext, bool dir) {
  if (dir) return Section.files.colour;
  final i = fileIcon(ext, dir);
  if (i == Icons.image_rounded) return const Color(0xFFFF8FC8);
  if (i == Icons.movie_rounded) return const Color(0xFFAB8CFF);
  if (i == Icons.music_note_rounded) return const Color(0xFF5EF0C2);
  if (i == Icons.picture_as_pdf_rounded) return const Color(0xFFFF8F6B);
  if (i == Icons.inventory_2_rounded) return const Color(0xFFFFBF5A);
  return t.sec;
}

/// Lays things out in equal-width columns that fill the row (as many as fit at [minWidth] each).
class EqualWrap extends StatelessWidget {
  const EqualWrap({super.key, required this.children, this.minWidth = 140, this.maxCols = 6, this.gap = 10});
  final List<Widget> children;
  final double minWidth, gap;
  final int maxCols;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final cols = ((box.maxWidth + gap) / (minWidth + gap)).floor().clamp(1, maxCols);
        final w = (box.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: gap, children: [for (final c in children) SizedBox(width: w, child: c)]);
      });
}

/// Tells its builder whether the mouse is over it, for hover highlights.
class Hover extends StatefulWidget {
  const Hover({super.key, required this.builder});
  final Widget Function(bool hover) builder;
  @override
  State<Hover> createState() => _HoverState();
}

class _HoverState extends State<Hover> {
  bool _on = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _on = true),
        onExit: (_) => setState(() => _on = false),
        child: widget.builder(_on),
      );
}
