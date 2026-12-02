import 'package:material_ui/material_ui.dart';

/// Status colors (good / warning / serious / critical) for icons and borders,
/// plus darker or lighter "text" variants that stay readable on the current
/// theme's surface. Always pair them with an icon or words, never color alone.
class StatusColors {
  const StatusColors._({
    required this.good,
    required this.warning,
    required this.serious,
    required this.critical,
    required this.goodText,
    required this.warningText,
    required this.seriousText,
    required this.criticalText,
  });

  final Color good;
  final Color warning;
  final Color serious;
  final Color critical;
  final Color goodText;
  final Color warningText;
  final Color seriousText;
  final Color criticalText;

  static const _dark = StatusColors._(
    good: Color(0xFF0CA30C),
    warning: Color(0xFFFAB219),
    serious: Color(0xFFEC835A),
    critical: Color(0xFFD03B3B),
    goodText: Color(0xFF3CC13C),
    warningText: Color(0xFFFAB219),
    seriousText: Color(0xFFEC835A),
    criticalText: Color(0xFFE66767),
  );

  static const _light = StatusColors._(
    good: Color(0xFF0CA30C),
    warning: Color(0xFFE09A00),
    serious: Color(0xFFEC835A),
    critical: Color(0xFFD03B3B),
    goodText: Color(0xFF006300),
    warningText: Color(0xFF8A5A00),
    seriousText: Color(0xFFB4471B),
    criticalText: Color(0xFFB52A2A),
  );

  static StatusColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _dark : _light;
}
