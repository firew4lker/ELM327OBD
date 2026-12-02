import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';

import '../../state/diagnostics_controller.dart';
import '../common/page_frame.dart';
import '../common/status_colors.dart';
import '../../state/units.dart';

/// Overview: check-engine light, code count, readiness summary, key values.
class StatusPage extends StatelessWidget {
  const StatusPage(
      {super.key,
      required this.diag,
      this.onGoToConnection,
      this.onOpenCodes,
      this.onOpenReadiness,
      this.onExportReport});

  final DiagnosticsController diag;
  final VoidCallback? onGoToConnection;
  final VoidCallback? onOpenCodes;
  final VoidCallback? onOpenReadiness;
  final VoidCallback? onExportReport;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: diag,
      builder: (context, _) {
        final s = diag.status.data;
        final dtcs = diag.dtcs.data;
        return PageFrame(
          available: diag.available,
          onGoToConnection: onGoToConnection,
          sections: [diag.status, diag.dtcs],
          actions: [
            FilledButton.tonalIcon(
              onPressed: diag.status.loading ? null : diag.refreshOverview,
              icon: const Icon(Icons.refresh),
              label: const Text('Read status'),
            ),
            if (onExportReport != null)
              OutlinedButton.icon(
                onPressed: onExportReport,
                icon: const Icon(Icons.description_outlined),
                label: const Text('Export report'),
              ),
          ],
          children: [
            if (s == null && !diag.status.loading)
              const Text('Press "Read status" to query the vehicle.'),
            if (s != null) ...[
              _MilCard(status: s, dtcs: dtcs, onOpenCodes: onOpenCodes),
              const SizedBox(height: 12),
              _ReadinessSummary(status: s, onOpen: onOpenReadiness),
              const SizedBox(height: 12),
              _ValuesCard(status: s),
              if (s.ecus.length > 1) ...[
                const SizedBox(height: 12),
                _EcuCard(status: s),
              ],
            ],
          ],
        );
      },
    );
  }
}

class _MilCard extends StatelessWidget {
  const _MilCard({required this.status, required this.dtcs, this.onOpenCodes});
  final VehicleStatus status;
  final DtcReport? dtcs;
  final VoidCallback? onOpenCodes;

  @override
  Widget build(BuildContext context) {
    final on = status.milOn;
    final sc = StatusColors.of(context);
    final color = on ? sc.serious : sc.good;
    final theme = Theme.of(context);
    final pending = dtcs?.pending.length ?? 0;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final permanent = dtcs?.permanent.length ?? 0;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.7), width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                    on
                        ? Icons.warning_amber_rounded
                        : Icons.check_circle_outline,
                    size: 56,
                    color: color),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        on
                            ? 'Check engine light is ON'
                            : 'Check engine light is off',
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          '${status.storedDtcCount} stored code${status.storedDtcCount == 1 ? '' : 's'}',
                          if (dtcs != null) '$pending pending',
                          if (dtcs != null) '$permanent permanent',
                        ].join(' · '),
                      ),
                    ],
                  ),
                ),
                if (onOpenCodes != null && !narrow)
                  OutlinedButton(
                      onPressed: onOpenCodes, child: const Text('View codes')),
              ],
            ),
            if (onOpenCodes != null && narrow) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                    onPressed: onOpenCodes, child: const Text('View codes')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReadinessSummary extends StatelessWidget {
  const _ReadinessSummary({required this.status, this.onOpen});
  final VehicleStatus status;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final r = status.readinessSinceClear;
    if (r == null) return const SizedBox.shrink();
    final supported = r.supported.length;
    final complete = supported - r.incompleteCount;
    final ok = r.allComplete;
    return Card(
      child: ListTile(
        leading: Icon(ok ? Icons.verified_outlined : Icons.pending_outlined,
            color: ok
                ? StatusColors.of(context).good
                : StatusColors.of(context).warning),
        title: Text('Readiness: $complete of $supported monitors complete'),
        subtitle: Text(ok
            ? 'All supported emission monitors have run.'
            : '${r.incompleteCount} incomplete. An emissions inspection may not pass until they complete.'),
        trailing: onOpen == null ? null : const Icon(Icons.chevron_right),
        onTap: onOpen,
      ),
    );
  }
}

class _ValuesCard extends StatelessWidget {
  const _ValuesCard({required this.status});
  final VehicleStatus status;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      for (final pid in const [0x21, 0x4D, 0x31, 0x30, 0x4E, 0x03, 0x1C, 0x51])
        if (status.values[pid] case final b?)
          (mode01ById[pid]!.name, _friendly(pid, units.formatBytes(mode01ById[pid]!, b))),
      if (status.voltage != null)
        (
          'Battery voltage (adapter)',
          '${status.voltage!.toStringAsFixed(1)} V'
        ),
    ];
    return TitledCard(
      title: 'Vehicle status',
      icon: Icons.info_outline,
      child: rows.isEmpty
          ? const Text('No status values reported.')
          : InfoTable(rows: rows, labelWidth: 230),
    );
  }

  static String _friendly(int pid, String v) {
    if (pid == 0x4E || pid == 0x4D) {
      final minutes = int.tryParse(v.split(' ').first);
      if (minutes != null && minutes >= 60) {
        final h = minutes ~/ 60;
        return h >= 48
            ? '$v (${(h / 24).toStringAsFixed(1)} days)'
            : '$v (${h}h ${minutes % 60}m)';
      }
    }
    return v;
  }
}

class _EcuCard extends StatelessWidget {
  const _EcuCard({required this.status});
  final VehicleStatus status;

  @override
  Widget build(BuildContext context) {
    return TitledCard(
      title: 'Control units',
      icon: Icons.memory,
      child: Column(
        children: [
          for (final e in status.ecus)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(e.milOn ? Icons.warning_amber_rounded : Icons.check,
                  color: e.milOn
                      ? StatusColors.of(context).serious
                      : StatusColors.of(context).good),
              title: Text(ecuDisplayName(e.ecu)),
              subtitle:
                  Text('${e.dtcCount} stored code${e.dtcCount == 1 ? '' : 's'}'
                      '${e.milOn ? ' · requests check engine light' : ''}'),
            ),
        ],
      ),
    );
  }
}
