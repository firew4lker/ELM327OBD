import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';

import '../../state/diagnostics_controller.dart';
import '../common/page_frame.dart';
import '../common/status_colors.dart';

class ReadinessPage extends StatefulWidget {
  const ReadinessPage({super.key, required this.diag, this.onGoToConnection});

  final DiagnosticsController diag;
  final VoidCallback? onGoToConnection;

  @override
  State<ReadinessPage> createState() => _ReadinessPageState();
}

class _ReadinessPageState extends State<ReadinessPage> {
  bool _showUnsupported = false;

  @override
  Widget build(BuildContext context) {
    final diag = widget.diag;
    return ListenableBuilder(
      listenable: diag,
      builder: (context, _) {
        final s = diag.status.data;
        final sinceClear = s?.readinessSinceClear;
        final thisCycle = s?.readinessThisCycle;
        return PageFrame(
          available: diag.available,
          onGoToConnection: widget.onGoToConnection,
          sections: [diag.status],
          actions: [
            FilledButton.tonalIcon(
              onPressed: diag.status.loading ? null : diag.refreshStatus,
              icon: const Icon(Icons.refresh),
              label: const Text('Read monitors'),
            ),
            FilterChip(
              label: const Text('Show unsupported'),
              selected: _showUnsupported,
              onSelected: (v) => setState(() => _showUnsupported = v),
            ),
          ],
          children: [
            if (sinceClear == null && !diag.status.loading)
              const Text('Press "Read monitors" to query the vehicle.'),
            if (sinceClear != null) ...[
              _SummaryBanner(status: sinceClear, milOn: s!.milOn),
              const SizedBox(height: 12),
              LayoutBuilder(builder: (context, c) {
                final cards = [
                  _MonitorCard(
                    title: 'Since codes were cleared',
                    status: sinceClear,
                    showUnsupported: _showUnsupported,
                  ),
                  if (thisCycle != null)
                    _MonitorCard(
                      title: 'This drive cycle',
                      status: thisCycle,
                      showUnsupported: _showUnsupported,
                      supportedWord: 'enabled',
                    ),
                ];
                if (c.maxWidth < 700 || cards.length == 1) {
                  return Column(children: [
                    for (final card in cards) ...[card, const SizedBox(height: 12)],
                  ]);
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cards[0]),
                    const SizedBox(width: 12),
                    Expanded(child: cards[1]),
                  ],
                );
              }),
            ],
          ],
        );
      },
    );
  }
}

class _SummaryBanner extends StatelessWidget {
  const _SummaryBanner({required this.status, required this.milOn});
  final ReadinessStatus status;
  final bool milOn;

  @override
  Widget build(BuildContext context) {
    final ready = status.allComplete && !milOn;
    final sc = StatusColors.of(context);
    final reasons = [
      if (milOn) 'the check engine light is on',
      if (!status.allComplete)
        '${status.incompleteCount} monitor${status.incompleteCount == 1 ? ' is' : 's are'} incomplete',
    ];
    return Card(
      // Blend onto the plain surface: a translucent card mixes with the
      // card's own tint and turns muddy in the light theme.
      color: Color.alphaBlend(
        (ready ? sc.good : sc.warning).withValues(alpha: 0.15),
        Theme.of(context).colorScheme.surface,
      ),
      child: ListTile(
        leading: Icon(ready ? Icons.verified : Icons.pending_actions, color: ready ? sc.good : sc.warning),
        title: Text(ready ? 'Ready for an emissions inspection' : 'Probably not ready for an emissions inspection'),
        subtitle: Text(ready
            ? 'All supported monitors are complete and the check engine light is off.'
            : 'Because ${reasons.join(' and ')}. Rules vary: many US states allow one '
                'incomplete monitor (two for 1996-2000 models).'),
      ),
    );
  }
}

class _MonitorCard extends StatelessWidget {
  const _MonitorCard({
    required this.title,
    required this.status,
    required this.showUnsupported,
    this.supportedWord = 'supported',
  });

  final String title;
  final ReadinessStatus status;
  final bool showUnsupported;
  final String supportedWord;

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    final monitors = status.monitors.where((m) => showUnsupported || m.supported).toList();
    return TitledCard(
      title: title,
      trailing: Text(status.compressionIgnition ? 'Diesel' : 'Petrol', style: TextStyle(color: outline)),
      child: Column(
        children: [
          for (final m in monitors)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  _stateIcon(m.state, StatusColors.of(context), outline),
                  const SizedBox(width: 12),
                  Expanded(child: Text(m.name + (m.continuous ? '  (continuous)' : ''))),
                  Text(
                    switch (m.state) {
                      MonitorState.complete => 'Complete',
                      MonitorState.incomplete => 'Incomplete',
                      MonitorState.notSupported => 'Not $supportedWord',
                    },
                    style: TextStyle(
                      color: m.state == MonitorState.incomplete ? StatusColors.of(context).warningText : outline,
                      fontWeight: m.state == MonitorState.incomplete ? FontWeight.w600 : null,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static Widget _stateIcon(MonitorState s, StatusColors sc, Color outline) => switch (s) {
        MonitorState.complete => Icon(Icons.check_circle, color: sc.good, size: 20),
        MonitorState.incomplete => Icon(Icons.schedule, color: sc.warning, size: 20),
        MonitorState.notSupported => Icon(Icons.remove_circle_outline, color: outline, size: 20),
      };
}
