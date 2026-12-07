import 'package:material_ui/material_ui.dart';

import '../core/fmt.dart' as fmt;
import '../core/platform.dart';
import '../core/transfers.dart';
import 'theme.dart';
import 'widgets.dart';

/// Every copy between the phone and the PC: running, waiting, done and failed.
Future<void> showTransfers(BuildContext context) => sheet(context, (_) => const _TransfersSheet(), wide: true);

class _TransfersSheet extends StatelessWidget {
  const _TransfersSheet();
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Transfers.I,
        builder: (context, _) {
          final items = Transfers.I.items;
          final o = Transfers.I.overall;
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Bubble(Icons.swap_vert_rounded, Section.files.colour),
                const SizedBox(width: 12),
                Expanded(child: Text('Copies', style: t.heading)),
                if (Transfers.I.busy) Btn('Stop all', small: true, onTap: Transfers.I.stopAll),
                if (items.any((x) => !x.active)) ...[
                  const SizedBox(width: 6),
                  Btn('Clear finished', small: true, kind: BtnKind.ghost, onTap: Transfers.I.clearFinished),
                ],
              ]),
              if (Transfers.I.busy && o.count > 1) ...[
                const SizedBox(height: 12),
                Text('${o.index} of ${o.count} · ${fmt.bytes(o.got)} of ${fmt.bytes(o.total)} altogether', style: t.small),
              ],
              const SizedBox(height: 10),
              Flexible(
                child: items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('Nothing copied yet. Open a file in Files and choose Copy to phone, or use Send here in a folder.',
                            style: t.small, textAlign: TextAlign.center),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: items.length,
                        separatorBuilder: (_, _) => Divider(color: t.line, height: 18),
                        itemBuilder: (_, i) => _TransferRow(items[i]),
                      ),
              ),
            ]),
          );
        },
      );
}

class _TransferRow extends StatelessWidget {
  const _TransferRow(this.x);
  final Transfer x;
  @override
  Widget build(BuildContext context) {
    final toPhone = x.kind == TransferKind.toPhone;
    final (label, colour) = switch (x.state) {
      TransferState.queued => ('Waiting', t.faint),
      TransferState.running => (x.stalled ? 'Stuck?' : 'Copying', x.stalled ? t.warn : Section.files.colour),
      TransferState.done => ('Done', t.ok),
      TransferState.failed => ('Failed', t.danger),
      TransferState.stopped => ('Stopped', t.faint),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(toPhone ? Icons.south_rounded : Icons.north_rounded, size: 18, color: Section.files.colour),
        const SizedBox(width: 8),
        Expanded(child: Text(x.name, style: t.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        Pill(label, colour: colour, pulse: x.state == TransferState.running),
      ]),
      const SizedBox(height: 4),
      Text(toPhone ? 'PC → phone' : 'Phone → PC · ${x.destDir}', style: t.tiny, maxLines: 1, overflow: TextOverflow.ellipsis),
      const SizedBox(height: 8),
      if (x.state == TransferState.running)
        Progress(fraction: x.fraction, elapsed: x.elapsed, left: x.left, detail: x.line, stalled: x.stalled, compact: true)
      else if (x.state == TransferState.queued)
        Text('${fmt.bytes(x.total)} · waits for the copy before it', style: t.small)
      else
        Text(
          x.state == TransferState.done ? '${x.result} · ${fmt.bytes(x.total)} · took ${fmt.clock(x.elapsed)}' : x.result,
          style: t.small.copyWith(color: x.state == TransferState.failed ? t.danger : t.sec),
        ),
      if (!x.active || x.state == TransferState.running)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 6, children: [
            if (x.state == TransferState.running) Btn('Stop', small: true, onTap: () => Transfers.I.stop(x)),
            if (x.state == TransferState.failed || x.state == TransferState.stopped)
              Btn('Retry', small: true, icon: Icons.refresh_rounded, onTap: () => Transfers.I.retry(x)),
            if (x.state == TransferState.done && x.localPath.isNotEmpty) ...[
              Btn('Open', small: true, icon: Icons.open_in_new_rounded, onTap: () => PlatformBits.openFile(x.localPath, mimeFor(x.name))),
              Btn('Share', small: true, icon: Icons.share_rounded, onTap: () => PlatformBits.shareFile(x.localPath, mimeFor(x.name))),
            ],
          ]),
        ),
    ]);
  }
}
