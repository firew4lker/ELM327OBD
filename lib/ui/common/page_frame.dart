import 'package:material_ui/material_ui.dart';

import '../../state/diagnostics_controller.dart';

/// Common layout for diagnostic pages: toolbar with actions and the time of
/// the last read, progress bar, error banner, centred content.
class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.available,
    required this.children,
    this.sections = const [],
    this.actions = const [],
    this.onGoToConnection,
    this.maxWidth = 900,
  });

  /// False when no vehicle connection exists; shows a hint instead.
  final bool available;
  final List<Section<Object?>> sections;
  final List<Widget> actions;
  final List<Widget> children;
  final VoidCallback? onGoToConnection;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (!available) {
      return NotConnectedView(onGoToConnection: onGoToConnection);
    }
    final loading = sections.any((s) => s.loading);
    final errors = sections.map((s) => s.error).whereType<String>().toSet();
    final updated =
        sections.map((s) => s.updated).whereType<DateTime>().fold<DateTime?>(
              null,
              (a, b) => a == null || b.isAfter(a) ? b : a,
            );

    return Column(
      children: [
        SizedBox(
            height: 3, child: loading ? const LinearProgressIndicator() : null),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ...actions,
                          if (updated != null)
                            Text(
                              'Last read ${formatTime(updated)}',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color:
                                        Theme.of(context).colorScheme.outline,
                                  ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      for (final e in errors) ...[
                        ErrorBanner(message: e),
                        const SizedBox(height: 12),
                      ],
                      ...children,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String formatTime(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

class NotConnectedView extends StatelessWidget {
  const NotConnectedView({super.key, this.onGoToConnection});
  final VoidCallback? onGoToConnection;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.link_off, size: 48, color: scheme.outline),
            const SizedBox(height: 12),
            Text('No vehicle connected',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Connect to an adapter (or the demo car) first.',
              style: TextStyle(color: scheme.outline),
              textAlign: TextAlign.center,
            ),
            if (onGoToConnection != null) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onGoToConnection,
                icon: const Icon(Icons.cable),
                label: const Text('Go to Connection'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ErrorBanner extends StatelessWidget {
  const ErrorBanner({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.errorContainer,
      child: ListTile(
        leading: Icon(Icons.error_outline, color: scheme.onErrorContainer),
        title: Text(message, style: TextStyle(color: scheme.onErrorContainer)),
      ),
    );
  }
}

/// Card with a title and arbitrary content.
class TitledCard extends StatelessWidget {
  const TitledCard(
      {super.key,
      required this.title,
      required this.child,
      this.trailing,
      this.icon});

  final String title;
  final Widget child;
  final Widget? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20),
                  const SizedBox(width: 8)
                ],
                Expanded(
                    child: Text(title,
                        style: Theme.of(context).textTheme.titleMedium)),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// Label/value rows, two columns.
class InfoTable extends StatelessWidget {
  const InfoTable({super.key, required this.rows, this.labelWidth = 200});

  final List<(String, String)> rows;
  final double labelWidth;

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    return LayoutBuilder(builder: (context, c) {
      // Narrow: label above value, so neither gets squeezed.
      if (c.maxWidth < labelWidth * 2.2) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: TextStyle(color: outline, fontSize: 13)),
                    SelectableText(value),
                  ],
                ),
              ),
          ],
        );
      }
      return Column(
        children: [
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                      width: labelWidth,
                      child: Text(label, style: TextStyle(color: outline))),
                  Expanded(child: SelectableText(value)),
                ],
              ),
            ),
        ],
      );
    });
  }
}
