import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'widgets.dart';

/// The frame of every screen: the friendly title, then the content, with room for the phone's dock.
class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.section,
    required this.subtitle,
    required this.children,
    this.title,
    this.trailing,
    this.scroll = true,
    this.maxWidth = 1100,
    this.onRefresh,
  });
  final Section section;
  final String subtitle;
  final String? title;
  final List<Widget>? trailing;
  final List<Widget> children;
  final bool scroll;
  final double maxWidth;
  final Future<void> Function()? onRefresh;

  static bool wide(BuildContext c) => MediaQuery.sizeOf(c).width > 720;

  @override
  Widget build(BuildContext context) {
    final w = wide(context);
    final pad = EdgeInsets.fromLTRB(w ? 24 : 16, w ? 20 : 12, w ? 24 : 16, w ? 24 : 140);
    final head = ScreenTitle(section, subtitle, title: title, trailing: trailing);
    Widget body;
    if (scroll) {
      body = ListView(padding: pad, children: [head, ...children]);
      if (onRefresh != null) body = RefreshIndicator(onRefresh: onRefresh!, color: section.colour, backgroundColor: t.panel, child: body);
    } else {
      body = Padding(
        padding: pad.copyWith(bottom: w ? 16 : 100),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, ...children]),
      );
    }
    return Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: body));
  }
}

/// Lays cards out two (or three) to a row on wide screens, one under another on the phone.
class CardFlow extends StatelessWidget {
  const CardFlow({super.key, required this.children, this.minWidth = 320, this.gap = 12});
  final List<Widget> children;
  final double minWidth, gap;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, c) {
        final cols = (c.maxWidth / minWidth).floor().clamp(1, 3);
        if (cols == 1) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: gap), children[i]],
          ]);
        }
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: gap, children: [for (final ch in children) SizedBox(width: w, child: ch)]);
      });
}
