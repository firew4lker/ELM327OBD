import 'package:material_ui/material_ui.dart';
import 'package:obd_core/obd_core.dart';

import '../../state/calculated_controller.dart';
import '../common/page_frame.dart';

/// Settings card listing calculated values, with add / edit / delete.
class CalculatedSection extends StatelessWidget {
  const CalculatedSection({super.key, required this.calc});
  final CalculatedController calc;

  Future<void> _edit(BuildContext context, {CalculatedPid? existing, CalculatedPid? copyOf}) async {
    final result = await showDialog<CalculatedPid>(
      context: context,
      builder: (_) => _CalcDialog(calc: calc, existing: existing, copyOf: copyOf),
    );
    if (result != null) await calc.put(result);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: calc,
      builder: (context, _) {
        final outline = Theme.of(context).colorScheme.outline;
        Widget tile(CalculatedPid c) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.functions),
              title: Text('${c.name}${c.unit.isEmpty ? '' : '  (${c.unit})'}'),
              subtitle: Text(c.formula, style: const TextStyle(fontFamily: 'monospace')),
              trailing: c.builtIn
                  ? IconButton(
                      tooltip: 'Copy and edit',
                      onPressed: () => _edit(context, copyOf: c),
                      icon: const Icon(Icons.copy_outlined),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Edit',
                          onPressed: () => _edit(context, existing: c),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: 'Delete',
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: Text('Delete "${c.name}"?'),
                                content: const Text('Charts and tiles that show it will show it as deleted.'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                                  FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
                                ],
                              ),
                            );
                            if (ok == true) await calc.delete(c.id);
                          },
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
            );
        return TitledCard(
          title: 'Calculated values',
          icon: Icons.functions,
          trailing: FilledButton.tonalIcon(
            onPressed: () => _edit(context),
            icon: const Icon(Icons.add),
            label: const Text('New'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Values computed from other PIDs. They appear under "Calculated" when choosing PIDs '
                'for the Live page, charts and gauges, and are recorded like any other value.',
                style: TextStyle(color: outline),
              ),
              const SizedBox(height: 8),
              for (final c in calc.user) tile(c),
              if (calc.user.isNotEmpty) const Divider(),
              Text('Built in', style: Theme.of(context).textTheme.labelLarge?.copyWith(color: outline)),
              for (final c in calc.builtIns) tile(c),
            ],
          ),
        );
      },
    );
  }
}

class _CalcDialog extends StatefulWidget {
  const _CalcDialog({required this.calc, this.existing, this.copyOf});
  final CalculatedController calc;
  final CalculatedPid? existing;
  final CalculatedPid? copyOf;

  @override
  State<_CalcDialog> createState() => _CalcDialogState();
}

class _CalcDialogState extends State<_CalcDialog> {
  late final CalculatedPid? _src = widget.existing ?? widget.copyOf;
  late final _name = TextEditingController(text: widget.copyOf != null ? '${_src!.name} (copy)' : _src?.name ?? '');
  late final _unit = TextEditingController(text: _src?.unit ?? '');
  late final _formula = TextEditingController(text: _src?.formula ?? '');
  late final _min = TextEditingController(text: _num(_src?.min ?? 0));
  late final _max = TextEditingController(text: _num(_src?.max ?? 100));
  late int _decimals = _src?.decimals ?? 1;
  String? _error;

  static String _num(double v) => v == v.roundToDouble() ? v.round().toString() : v.toString();

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void dispose() {
    for (final c in [_name, _unit, _formula, _min, _max]) {
      c.dispose();
    }
    super.dispose();
  }

  void _check() => setState(() => _error = _formula.text.trim().isEmpty ? null : validateFormula(_formula.text));

  /// Value of the formula from the latest live samples, if available.
  String? _preview() {
    if (_error != null || _formula.text.trim().isEmpty) return null;
    final e = Expression.parse(_formula.text);
    final store = widget.calc.live.store;
    final values = <int, double>{
      for (final pid in e.inputs)
        if (store[pid]?.latestValue case final v?) pid: v,
    };
    if (values.length < e.inputs.length) return null;
    final v = e.evaluate(values);
    if (v == null) return null;
    return '${v.toStringAsFixed(_decimals)} ${_unit.text}'.trim();
  }

  void _insertPid(PidDef d) {
    final token = '{${d.hex}}';
    final sel = _formula.selection;
    final text = _formula.text;
    final at = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    _formula.value = TextEditingValue(
      text: text.replaceRange(at, end, token),
      selection: TextSelection.collapsed(offset: at + token.length),
    );
    _check();
  }

  void _save() {
    final err = validateFormula(_formula.text);
    if (err != null || _name.text.trim().isEmpty) {
      setState(() => _error = err ?? 'Give it a name');
      return;
    }
    var min = double.tryParse(_min.text.replaceAll(',', '.')) ?? 0;
    var max = double.tryParse(_max.text.replaceAll(',', '.')) ?? 100;
    if (max <= min) max = min + 1;
    Navigator.pop(
      context,
      CalculatedPid(
        id: widget.existing?.id ?? widget.calc.nextUserId(),
        name: _name.text.trim(),
        unit: _unit.text.trim(),
        formula: _formula.text.trim(),
        decimals: _decimals,
        min: min,
        max: max,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    final preview = _preview();
    return AlertDialog(
      title: Text(widget.existing == null ? 'New calculated value' : 'Edit calculated value'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _name,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Name'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _unit,
                    decoration: const InputDecoration(labelText: 'Unit'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              TextField(
                controller: _formula,
                style: const TextStyle(fontFamily: 'monospace'),
                maxLines: 2,
                minLines: 1,
                decoration: InputDecoration(
                  labelText: 'Formula',
                  hintText: '{10} * 3600 / (14.7 * 745)',
                  errorText: _error,
                  helperText: preview == null ? null : 'Now: $preview',
                ),
                onChanged: (_) => _check(),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  PopupMenuButton<PidDef>(
                    tooltip: 'Insert a PID at the cursor',
                    onSelected: _insertPid,
                    itemBuilder: (_) => [
                      for (final d in mode01Pids.where((p) => p.isNumeric))
                        PopupMenuItem(value: d, child: Text('{${d.hex}}  ${d.name} (${d.unit.isEmpty ? '-' : d.unit})')),
                    ],
                    child: const Chip(avatar: Icon(Icons.add, size: 18), label: Text('Insert PID')),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Operators + − * / ^ and min, max, abs, sqrt, round. PIDs are read in metric units.',
                      style: TextStyle(color: outline, fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: TextField(controller: _min, decoration: const InputDecoration(labelText: 'Gauge min'))),
                const SizedBox(width: 12),
                Expanded(child: TextField(controller: _max, decoration: const InputDecoration(labelText: 'Gauge max'))),
                const SizedBox(width: 12),
                DropdownButton<int>(
                  value: _decimals,
                  items: [for (var d = 0; d <= 3; d++) DropdownMenuItem(value: d, child: Text('$d decimals'))],
                  onChanged: (d) => setState(() => _decimals = d!),
                ),
              ]),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
