import 'package:material_ui/material_ui.dart';

import '../../state/connection_controller.dart';
import '../common/status_colors.dart';

/// Connection state, protocol and voltage, always visible in the app bar.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.controller});

  final ConnectionController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final sc = StatusColors.of(context);
        final info = controller.info;
        final (color, icon, text) = switch (controller.status) {
          LinkStatus.connected when info?.vehicleResponded == false =>
            (sc.warning, Icons.link, 'Adapter only'),
          LinkStatus.connected => (sc.good, Icons.link, 'Connected'),
          LinkStatus.connecting => (scheme.primary, Icons.sync, 'Connecting'),
          LinkStatus.reconnecting => (sc.warning, Icons.sync_problem, 'Reconnecting'),
          LinkStatus.error => (scheme.error, Icons.link_off, 'Error'),
          LinkStatus.disconnected => (scheme.outline, Icons.link_off, 'Offline'),
        };
        final details = [
          text,
          if (controller.isConnected && info?.protocol != null && info!.protocol!.isCan)
            'CAN',
          if (controller.isConnected && info?.voltage != null)
            '${info!.voltage!.toStringAsFixed(1)} V',
        ].join(' · ');
        if (MediaQuery.sizeOf(context).width < 600) {
          // Phones: keep the page title readable; details in the tooltip.
          return Tooltip(
            message: details,
            child: Chip(
              avatar: Icon(icon, size: 18, color: color),
              label: Text(controller.isConnected && info?.voltage != null
                  ? '${info!.voltage!.toStringAsFixed(1)} V'
                  : text),
              side: BorderSide(color: color.withValues(alpha: 0.6)),
            ),
          );
        }
        return Chip(
          avatar: Icon(icon, size: 18, color: color),
          label: Text(details),
          side: BorderSide(color: color.withValues(alpha: 0.6)),
        );
      },
    );
  }
}
