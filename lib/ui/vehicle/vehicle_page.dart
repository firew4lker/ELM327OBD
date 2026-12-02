import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';

import '../../state/diagnostics_controller.dart';
import '../common/page_frame.dart';

class VehiclePage extends StatelessWidget {
  const VehiclePage({super.key, required this.diag, this.onGoToConnection});

  final DiagnosticsController diag;
  final VoidCallback? onGoToConnection;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: diag,
      builder: (context, _) {
        final info = diag.info.data;
        final adapter = diag.connection.info;
        return PageFrame(
          available: diag.available,
          onGoToConnection: onGoToConnection,
          sections: [diag.info],
          actions: [
            FilledButton.tonalIcon(
              onPressed: diag.info.loading ? null : diag.refreshInfo,
              icon: const Icon(Icons.refresh),
              label: const Text('Read vehicle info'),
            ),
          ],
          children: [
            if (info == null && !diag.info.loading)
              const Text('Press "Read vehicle info" to read the VIN, calibration IDs and control units.'),
            if (info != null) ...[
              _VinCard(info: info),
              const SizedBox(height: 12),
              TitledCard(
                title: 'Vehicle',
                icon: Icons.directions_car_outlined,
                child: InfoTable(rows: [
                  ('OBD standard', info.obdStandard ?? 'Not reported'),
                  ('Fuel type', info.fuelType ?? 'Not reported'),
                  if (adapter != null)
                    ('Protocol', adapter.protocolDescription ?? adapter.protocol?.description ?? 'Unknown'),
                ]),
              ),
              const SizedBox(height: 12),
              for (final ecu in _ecus(info)) ...[
                _EcuCard(ecu: ecu, info: info),
                const SizedBox(height: 12),
              ],
            ],
          ],
        );
      },
    );
  }

  static List<String> _ecus(VehicleInfo info) {
    final out = <String>[];
    for (final m in [info.supportedPids, info.ecuNames, info.calibrationIds, info.cvns]) {
      for (final k in m.keys) {
        if (!out.contains(k)) out.add(k);
      }
    }
    return out;
  }
}

class _VinCard extends StatelessWidget {
  const _VinCard({required this.info});
  final VehicleInfo info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final v = info.vinInfo;
    if (v == null) {
      return const TitledCard(
        title: 'VIN',
        icon: Icons.badge_outlined,
        child: Text('The vehicle did not report a VIN (common on cars built before ~2005).'),
      );
    }
    final years = v.modelYears;
    return TitledCard(
      title: 'VIN',
      icon: Icons.badge_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            v.vin,
            style: theme.textTheme.headlineSmall?.copyWith(fontFamily: 'monospace', letterSpacing: 2),
          ),
          if (!v.isWellFormed)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('This VIN is not 17 valid characters.', style: TextStyle(color: theme.colorScheme.error)),
            ),
          const SizedBox(height: 12),
          InfoTable(rows: [
            ('Manufacturer (WMI ${v.wmi})', v.manufacturer ?? 'Not in the built-in list'),
            ('Country / region', v.country ?? 'Unknown'),
            if (years.isNotEmpty)
              ('Model year', years.length == 1 ? '${years.first}' : '${years.first} (or ${years.skip(1).join(', ')})'),
            if (v.checkDigitValid != null)
              (
                'Check digit',
                v.checkDigitValid!
                    ? 'Valid'
                    : 'Does not match (normal for many non-North-American vehicles)',
              ),
          ]),
        ],
      ),
    );
  }
}

class _EcuCard extends StatelessWidget {
  const _EcuCard({required this.ecu, required this.info});
  final String ecu;
  final VehicleInfo info;

  @override
  Widget build(BuildContext context) {
    final pids = info.supportedPids[ecu] ?? const <int>{};
    final known = pids.where((p) => p % 0x20 != 0).toList()..sort();
    return TitledCard(
      title: ecuDisplayName(ecu),
      icon: Icons.memory,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoTable(rows: [
            if (info.ecuNames[ecu] != null) ('ECU name', info.ecuNames[ecu]!),
            for (final id in info.calibrationIds[ecu] ?? const <String>[]) ('Calibration ID', id),
            for (final cvn in info.cvns[ecu] ?? const <String>[]) ('Calibration verification no.', cvn),
            ('Live data PIDs', '${known.length} supported'),
          ]),
          if (known.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Show supported PIDs'),
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final p in known)
                      Tooltip(
                        message: mode01ById[p]?.name ?? 'PID ${p.toRadixString(16).toUpperCase()}',
                        child: Chip(
                          label: Text(
                            mode01ById[p]?.name ?? '01${p.toRadixString(16).padLeft(2, '0').toUpperCase()}',
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
            ),
        ],
      ),
    );
  }
}
