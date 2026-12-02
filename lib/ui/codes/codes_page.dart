import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:obd_core/obd_core.dart';

import '../../state/diagnostics_controller.dart';
import '../common/page_frame.dart';
import '../common/status_colors.dart';
import '../../state/units.dart';

class CodesPage extends StatefulWidget {
  const CodesPage({super.key, required this.diag, this.onGoToConnection, this.onExportReport});

  final DiagnosticsController diag;
  final VoidCallback? onGoToConnection;
  final VoidCallback? onExportReport;

  @override
  State<CodesPage> createState() => _CodesPageState();
}

class _CodesPageState extends State<CodesPage> {
  DtcKind _kind = DtcKind.stored;

  DiagnosticsController get diag => widget.diag;

  Future<void> _confirmAndClear() async {
    final scheme = Theme.of(context).colorScheme;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(Icons.warning_amber_rounded, color: scheme.error, size: 36),
        title: const Text('Clear trouble codes?'),
        content: const SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('This will:'),
              SizedBox(height: 8),
              Text('•  erase stored and pending codes and the freeze frame'),
              Text('•  turn off the check engine light'),
              Text('•  reset every readiness monitor to "incomplete"'),
              SizedBox(height: 12),
              Text(
                'Until the car has been driven enough for the monitors to run again '
                '(often several days of mixed driving), it can fail an emissions inspection. '
                'If the fault is still present, the code will come back.',
              ),
              SizedBox(height: 12),
              Text('Permanent codes are not removed. Do this with the ignition ON and the engine OFF.'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear codes'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final error = await diag.clearDtcs();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(error == null ? 'Trouble codes cleared' : 'Could not clear codes: $error'),
      backgroundColor: error == null ? null : Theme.of(context).colorScheme.error,
    ));
  }

  void _copyReport() {
    final r = diag.dtcs.data;
    if (r == null) return;
    final b = StringBuffer('Trouble code report, ${r.readAt}\n');
    for (final kind in DtcKind.values) {
      final list = r.of(kind);
      b.writeln('\n${kind.label} (${list.length})');
      for (final d in list) {
        b.writeln('  ${d.code}  ${d.description}  [${ecuDisplayName(d.ecu)}]');
      }
    }
    for (final f in diag.freezeFrames.data ?? const <FreezeFrame>[]) {
      b.writeln('\nFreeze frame (${f.dtc}, ${ecuDisplayName(f.ecu)})');
      for (final v in f.values) {
        b.writeln('  ${v.def.name}: ${_ff(v)}');
      }
    }
    Clipboard.setData(ClipboardData(text: b.toString()));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Report copied to clipboard')));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: diag,
      builder: (context, _) {
        final report = diag.dtcs.data;
        final busy = diag.dtcs.loading || diag.clearing;
        final scheme = Theme.of(context).colorScheme;
        return PageFrame(
          available: diag.available,
          onGoToConnection: widget.onGoToConnection,
          sections: [diag.dtcs, diag.freezeFrames],
          actions: [
            FilledButton.tonalIcon(
              onPressed: busy ? null : diag.refreshDtcs,
              icon: const Icon(Icons.refresh),
              label: const Text('Read codes'),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : _confirmAndClear,
              style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
              icon: diag.clearing
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.delete_forever_outlined),
              label: const Text('Clear codes'),
            ),
            if (widget.onExportReport != null)
              IconButton(
                tooltip: 'Export report (HTML)',
                onPressed: busy ? null : widget.onExportReport,
                icon: const Icon(Icons.description_outlined),
              ),
            IconButton(
              tooltip: 'Copy report',
              onPressed: report == null ? null : _copyReport,
              icon: const Icon(Icons.copy_all),
            ),
          ],
          children: [
            SegmentedButton<DtcKind>(
              segments: [
                for (final k in DtcKind.values)
                  ButtonSegment(
                    value: k,
                    label: Text(report == null ? k.label : '${k.label} (${report.of(k).length})'),
                  ),
              ],
              selected: {_kind},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
            const SizedBox(height: 8),
            Text(_kind.explanation, style: TextStyle(color: scheme.outline)),
            const SizedBox(height: 12),
            if (report != null) ..._codeList(context, report),
            if (_kind == DtcKind.stored)
              for (final f in diag.freezeFrames.data ?? const <FreezeFrame>[]) ...[
                const SizedBox(height: 12),
                _FreezeFrameCard(frame: f),
              ],
          ],
        );
      },
    );
  }

  List<Widget> _codeList(BuildContext context, DtcReport report) {
    final list = report.of(_kind);
    final error = report.errors[_kind];
    if (error != null) {
      return [ErrorBanner(message: 'Could not read ${_kind.label.toLowerCase()} codes: $error')];
    }
    if (list.isEmpty) {
      return [
        Card(
          child: ListTile(
            leading: Icon(Icons.check_circle_outline, color: StatusColors.of(context).good),
            title: Text('No ${_kind.label.toLowerCase()} codes'),
          ),
        ),
      ];
    }
    return [for (final d in list) _DtcTile(dtc: d)];
  }
}

class _DtcTile extends StatelessWidget {
  const _DtcTile({required this.dtc});
  final Dtc dtc;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (dtc.kind) {
      DtcKind.stored => StatusColors.of(context).serious,
      DtcKind.pending => StatusColors.of(context).warning,
      DtcKind.permanent => theme.colorScheme.error,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: color),
              ),
              child: SelectableText(
                dtc.code,
                style: theme.textTheme.titleMedium?.copyWith(fontFamily: 'monospace', fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(dtc.description, style: theme.textTheme.bodyLarge),
                  const SizedBox(height: 4),
                  Text(
                    '${dtc.system} · ${ecuDisplayName(dtc.ecu)}',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FreezeFrameCard extends StatelessWidget {
  const _FreezeFrameCard({required this.frame});
  final FreezeFrame frame;

  @override
  Widget build(BuildContext context) {
    return TitledCard(
      title: 'Freeze frame: ${frame.dtc ?? '—'}',
      icon: Icons.ac_unit,
      trailing: Text(ecuDisplayName(frame.ecu), style: TextStyle(color: Theme.of(context).colorScheme.outline)),
      child: frame.values.isEmpty
          ? const Text('The ECU stored a freeze frame but reported no values.')
          : InfoTable(rows: [for (final v in frame.values) (v.def.name, _ff(v))], labelWidth: 240),
    );
  }
}

/// Freeze-frame value in the chosen units.
String _ff(FreezeFrameValue v) => v.bytes.isEmpty ? v.text : units.formatBytes(v.def, v.bytes);
