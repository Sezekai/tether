import 'package:material_ui/material_ui.dart';

import '../core/fmt.dart' as fmt;
import '../core/platform.dart';
import '../core/updates.dart';
import 'widgets.dart';

Future<void> openUpdatePage() async {
  final ok = await PlatformBits.openUrl(Updates.I.pageUrl);
  if (!ok) Toasts.I.show('The download page couldn\'t be opened. It\'s at ${Updates.I.pageUrl}', ToastKind.error);
}

/// "Tether 1.0.4 is out" at the top of Home, shown at startup when there's a newer release.
class UpdateCard extends StatelessWidget {
  const UpdateCard({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Updates.I,
        builder: (context, _) {
          final u = Updates.I;
          if (!u.available || u.dismissed) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card2(
              tint: t.acc,
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Bubble(Icons.system_update_alt_rounded, t.acc, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Tether ${u.latest} is out', style: t.heading),
                      Text('You have ${u.current}. Download it from GitHub and install it over this one; your settings are kept.', style: t.small),
                    ]),
                  ),
                ]),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  Btn('Update', kind: BtnKind.primary, icon: Icons.open_in_new_rounded, onTap: openUpdatePage, tooltip: 'Opens the download page'),
                  Btn('Later', kind: BtnKind.ghost, onTap: u.dismiss),
                ]),
              ]),
            ),
          );
        },
      );
}

/// The Version row in Settings → About: this version, whether there's a newer one, and Check now.
class VersionRow extends StatelessWidget {
  const VersionRow({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Updates.I,
        builder: (context, _) {
          final u = Updates.I;
          final String status;
          if (u.checking) {
            status = 'Checking for updates…';
          } else if (u.error.isNotEmpty) {
            status = u.error;
          } else if (u.available) {
            status = 'Tether ${u.latest} is available';
          } else if (u.checkedAt != null) {
            status = 'Up to date · checked ${fmt.ago(u.checkedAt!)}';
          } else {
            status = 'Not checked yet';
          }
          return Row2('Version ${u.current}',
              sub: status,
              icon: u.available ? Icons.system_update_alt_rounded : Icons.verified_rounded,
              colour: u.available ? t.acc : null,
              trailing: u.available
                  ? Btn('Update', small: true, kind: BtnKind.primary, icon: Icons.open_in_new_rounded, onTap: openUpdatePage)
                  : Btn('Check now', small: true, busy: u.checking, onTap: u.checking ? null : u.check));
        },
      );
}
