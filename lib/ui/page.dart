import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'widgets.dart';

/// How far the page's content sits in from the left and right (so lists inside a page can
/// span the whole width, and scroll from anywhere, while their items stay in the centred column).
class PageInset extends InheritedWidget {
  const PageInset({super.key, required this.inset, required super.child});
  final double inset;
  static double of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<PageInset>()?.inset ?? 0;
  @override
  bool updateShouldNotify(PageInset old) => old.inset != inset;
}

/// The frame of every screen: the friendly title, then the content in a centred column with margins.
/// Whatever scrolls spans the whole window, so the mouse wheel works anywhere on the page.
class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.section,
    required this.subtitle,
    required this.children,
    this.title,
    this.trailing,
    this.scroll = true,
    this.maxWidth = 1500,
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
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = wide(context);
        final margin = w ? 40.0 : 16.0;
        // Centre the column, keeping at least the margin on each side.
        final side = box.maxWidth - 2 * margin > maxWidth ? (box.maxWidth - maxWidth) / 2 : margin;
        final top = w ? 40.0 : 12.0, bottom = w ? 28.0 : 28.0;
        final head = ScreenTitle(section, subtitle, title: title, trailing: trailing);
        if (scroll) {
          Widget body = ListView(padding: EdgeInsets.fromLTRB(side, top, side, bottom), children: [head, ...children]);
          if (onRefresh != null) body = RefreshIndicator(onRefresh: onRefresh!, color: section.colour, backgroundColor: t.panel, child: body);
          return PageInset(inset: 0, child: body);
        }
        // Not scrolling as a whole: everything is inset except what fills the rest of the page
        // (an Expanded list), which spans the full width and insets its own items with PageInset.
        Widget pad(Widget c) => c is Expanded ? c : Padding(padding: EdgeInsets.symmetric(horizontal: side), child: c);
        return PageInset(
          inset: side,
          child: Padding(
            padding: EdgeInsets.only(top: top, bottom: w ? 16 : 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [pad(head), ...children.map(pad)]),
          ),
        );
      });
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
